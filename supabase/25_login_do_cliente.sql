create table privado.codigos_da_conta (
  conta uuid not null references auth.users (id) on delete cascade,
  salao_id uuid not null,
  agendamento_id bigint not null,
  codigo text not null check (codigo ~ '^[0-9a-f]{64}$'),
  guardado_em timestamptz not null default now(),
  primary key (conta, agendamento_id),
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade
);

create index on privado.codigos_da_conta (agendamento_id);

alter table privado.codigos_da_conta enable row level security;
revoke all on privado.codigos_da_conta from public, anon, authenticated;


create function privado.conta_do_salao(p_conta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_conta is null
    or exists (select 1 from public.profissionais p where p.user_id = p_conta)
    or exists (
      select 1 from auth.users u
      join privado.convites c on c.email = lower(u.email)
      where u.id = p_conta and c.conta is null and c.criado_em > now() - interval '10 minutes'
    )
$$;


create function privado.cliente_logado() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  v_conta uuid := auth.uid();
begin
  if v_conta is null then
    raise exception 'sem_conta';
  end if;
  if privado.conta_do_salao(v_conta) then
    raise exception 'conta_da_equipe';
  end if;
  return v_conta;
end;
$$;


create function privado.arrumar_codigos_da_conta(p_conta uuid) returns void
language sql security definer set search_path = '' as $$
  delete from privado.codigos_da_conta k
  using public.agendamentos a
  where k.conta = p_conta and a.id = k.agendamento_id
    and (a.codigo_hash is distinct from extensions.digest(k.codigo, 'sha256')
      or a.inicio < now() - interval '30 days');
  delete from privado.codigos_da_conta k
  where k.conta = p_conta and k.agendamento_id not in (
    select k2.agendamento_id
    from privado.codigos_da_conta k2
    join public.agendamentos a on a.id = k2.agendamento_id
    where k2.conta = p_conta
    order by a.inicio desc, k2.agendamento_id desc
    limit 50
  );
$$;


create function public.guardar_codigos_na_conta(p_codigos text[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid := privado.cliente_logado();
  v_guardados integer;
begin
  if p_codigos is null or cardinality(p_codigos) = 0 then
    return 0;
  end if;
  if cardinality(p_codigos) > 50 then
    raise exception 'pedido_invalido';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('codigos_da_conta:' || v_conta::text, 0));

  insert into privado.codigos_da_conta (conta, salao_id, agendamento_id, codigo)
  select distinct on (a.id) v_conta, a.salao_id, a.id, c.codigo
  from unnest(p_codigos) c(codigo)
  join public.agendamentos a on a.codigo_hash = extensions.digest(c.codigo, 'sha256')
  where c.codigo ~ '^[0-9a-f]{64}$' and a.inicio >= now() - interval '30 days'
  order by a.id
  on conflict (conta, agendamento_id) do update
    set codigo = excluded.codigo, guardado_em = now();
  get diagnostics v_guardados = row_count;

  perform privado.arrumar_codigos_da_conta(v_conta);
  return v_guardados;
end;
$$;


create function public.codigos_da_conta() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid := privado.cliente_logado();
begin
  perform privado.arrumar_codigos_da_conta(v_conta);
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', k.agendamento_id, 'codigo', k.codigo) order by k.guardado_em, k.agendamento_id)
    from privado.codigos_da_conta k
    where k.conta = v_conta
  ), '[]'::jsonb);
end;
$$;


create function public.esquecer_codigos_da_conta(p_codigos text[]) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_conta uuid := privado.cliente_logado();
begin
  if p_codigos is null or cardinality(p_codigos) = 0 then
    return;
  end if;
  if cardinality(p_codigos) > 100 then
    raise exception 'pedido_invalido';
  end if;
  delete from privado.codigos_da_conta k
  where k.conta = v_conta and k.codigo = any (p_codigos);
end;
$$;


create function public.conta_pode_ser_apagada(p_conta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select not privado.conta_do_salao(p_conta)
    and exists (select 1 from auth.users u where u.id = p_conta)
$$;


create or replace function public.remover_dados_do_cliente(p_cliente_id bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if not exists (select 1 from public.clientes c where c.id = p_cliente_id and c.salao_id = v_salao_id) then
    raise exception 'cliente_nao_encontrado';
  end if;

  if exists (
    select 1 from public.agendamentos a
    where a.cliente_id = p_cliente_id and a.status = 'agendado' and a.inicio > now()
  ) then
    raise exception 'tem_agendamento_futuro';
  end if;

  delete from public.fichas_do_atendimento f where f.cliente_id = p_cliente_id;
  delete from public.fotos_da_galeria g where g.cliente_id = p_cliente_id;
  delete from privado.lista_de_espera e
  using public.clientes c
  where c.id = p_cliente_id and e.salao_id = c.salao_id and e.telefone = c.telefone;
  delete from privado.retornos_avisados r
  using public.agendamentos a
  where a.id = r.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.pedidos_de_avaliacao p
  using public.agendamentos a
  where a.id = p.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.codigos_da_conta k
  using public.agendamentos a
  where a.id = k.agendamento_id and a.cliente_id = p_cliente_id;
  update public.avaliacoes v set comentario = null, atualizado_em = now()
  from public.agendamentos a
  where a.id = v.agendamento_id and a.cliente_id = p_cliente_id and v.comentario is not null;

  if exists (select 1 from public.agendamentos a where a.cliente_id = p_cliente_id) then
    update public.clientes c
    set nome = 'Cliente removido', telefone = null, email = null, observacoes = null, user_id = null,
        sem_retorno_em = null, removido_em = coalesce(c.removido_em, now())
    where c.id = p_cliente_id;
    return 'anonimizado';
  end if;

  delete from public.clientes c where c.id = p_cliente_id;
  return 'apagado';
end;
$$;


revoke all on function
  privado.conta_do_salao(uuid),
  privado.cliente_logado(),
  privado.arrumar_codigos_da_conta(uuid)
from public, anon, authenticated, service_role;

revoke all on function
  public.guardar_codigos_na_conta(text[]),
  public.codigos_da_conta(),
  public.esquecer_codigos_da_conta(text[]),
  public.conta_pode_ser_apagada(uuid)
from public, anon, authenticated, service_role;

grant execute on function
  public.guardar_codigos_na_conta(text[]),
  public.codigos_da_conta(),
  public.esquecer_codigos_da_conta(text[])
to authenticated;

grant execute on function
  public.conta_pode_ser_apagada(uuid)
to service_role;
