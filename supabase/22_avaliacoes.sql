create table public.avaliacoes (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  agendamento_id bigint not null unique,
  profissional_id bigint not null,
  atendimento_em timestamptz not null,
  nota integer not null check (nota between 1 and 5),
  comentario text check (char_length(comentario) between 1 and 300),
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade,
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id)
);

create index on public.avaliacoes (salao_id, atendimento_em);

alter table public.avaliacoes enable row level security;
revoke all on public.avaliacoes from public, anon, authenticated;
grant select on public.avaliacoes to authenticated;

create policy "equipe le as avaliacoes que pode ver" on public.avaliacoes for select to authenticated
  using (
    salao_id = (select privado.meu_salao())
    and ((select privado.sou_dono()) or profissional_id = (select privado.meu_profissional()))
  );

create trigger avisar_mudanca
after insert or update or delete on public.avaliacoes
for each row execute function privado.avisar_mudanca('agendamentos');


create table privado.pedidos_de_avaliacao (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  agendamento_id bigint not null,
  token_hash bytea not null unique,
  pedido_por bigint references public.profissionais (id) on delete set null,
  criado_em timestamptz not null default now(),
  usado_em timestamptz,
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade
);

create index on privado.pedidos_de_avaliacao (agendamento_id);

alter table privado.pedidos_de_avaliacao enable row level security;
revoke all on privado.pedidos_de_avaliacao from public, anon, authenticated;


create function privado.erro_da_avaliacao(p_agendamento public.agendamentos) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when p_agendamento.id is null then 'nao_encontrado'
    when exists (
      select 1 from public.clientes c where c.id = p_agendamento.cliente_id and c.removido_em is not null
    ) then 'nao_encontrado'
    when not (p_agendamento.status = 'concluido' or (p_agendamento.status = 'agendado' and p_agendamento.fim <= now()))
      then 'nao_atendido'
    when now() > p_agendamento.fim + interval '30 days' then 'fora_do_prazo'
  end
$$;


create function privado.gravar_avaliacao(p_agendamento public.agendamentos, p_nota integer, p_comentario text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_comentario text := nullif(btrim(coalesce(p_comentario, '')), '');
  v_avaliacao public.avaliacoes;
begin
  if p_nota is null or p_nota not between 1 and 5 or char_length(coalesce(v_comentario, '')) > 300 then
    raise exception 'avaliacao_invalida';
  end if;
  insert into public.avaliacoes (salao_id, agendamento_id, profissional_id, atendimento_em, nota, comentario)
  values (p_agendamento.salao_id, p_agendamento.id, p_agendamento.profissional_id, p_agendamento.inicio, p_nota, v_comentario)
  on conflict (agendamento_id) do update
    set nota = excluded.nota, comentario = excluded.comentario, atualizado_em = now()
  returning * into v_avaliacao;
  return jsonb_build_object('agendamento_id', v_avaliacao.agendamento_id, 'nota', v_avaliacao.nota, 'comentario', v_avaliacao.comentario);
end;
$$;


create function privado.pedido_pelo_token(p_token text) returns privado.pedidos_de_avaliacao
language sql stable security definer set search_path = '' as $$
  select p.* from privado.pedidos_de_avaliacao p
  where p.token_hash = extensions.digest(coalesce(p_token, ''), 'sha256')
$$;


create function public.avaliar_atendimento(p_agendamento_id bigint, p_codigo text, p_nota integer, p_comentario text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos := privado.agendamento_pelo_codigo(p_agendamento_id, p_codigo);
  v_erro text := privado.erro_da_avaliacao(v_agendamento);
begin
  if v_erro is not null then
    raise exception '%', v_erro;
  end if;
  return privado.gravar_avaliacao(v_agendamento, p_nota, p_comentario);
end;
$$;


create function public.minhas_avaliacoes(p_codigos text[]) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_codigos is null or cardinality(p_codigos) = 0 then
    return '[]'::jsonb;
  end if;
  if cardinality(p_codigos) > 50 then
    raise exception 'codigos_demais';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('agendamento_id', v.agendamento_id, 'nota', v.nota, 'comentario', v.comentario) order by v.agendamento_id)
    from public.agendamentos a
    join public.avaliacoes v on v.agendamento_id = a.id
    where a.codigo_hash in (select extensions.digest(c, 'sha256') from unnest(p_codigos) c)
  ), '[]'::jsonb);
end;
$$;


create function public.atendimento_do_link(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_pedido privado.pedidos_de_avaliacao := privado.pedido_pelo_token(p_token);
  v_agendamento public.agendamentos;
  v_erro text;
  v_salao public.salao;
begin
  if v_pedido.id is null then
    raise exception 'link_invalido';
  end if;
  select a.* into v_agendamento from public.agendamentos a where a.id = v_pedido.agendamento_id;
  v_erro := privado.erro_da_avaliacao(v_agendamento);
  if v_erro = 'fora_do_prazo' then
    raise exception 'link_vencido';
  end if;
  if v_erro is not null then
    raise exception 'link_invalido';
  end if;
  select s.* into v_salao from public.salao s where s.id = v_agendamento.salao_id;
  return jsonb_build_object(
    'salao', v_salao.nome,
    'dia', (v_agendamento.inicio at time zone v_salao.fuso_horario)::date,
    'hora', to_char(v_agendamento.inicio at time zone v_salao.fuso_horario, 'HH24:MI'),
    'servicos', privado.servicos_do_agendamento(v_agendamento.id),
    'profissional', (select p.nome from public.profissionais p where p.id = v_agendamento.profissional_id),
    'avaliado', v_pedido.usado_em is not null or exists (select 1 from public.avaliacoes v where v.agendamento_id = v_agendamento.id)
  );
end;
$$;


create function public.avaliar_pelo_link(p_token text, p_nota integer, p_comentario text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_pedido privado.pedidos_de_avaliacao;
  v_agendamento public.agendamentos;
  v_erro text;
  v_resultado jsonb;
begin
  select p.* into v_pedido from privado.pedidos_de_avaliacao p
  where p.token_hash = extensions.digest(coalesce(p_token, ''), 'sha256')
  for update;
  if v_pedido.id is null then
    raise exception 'link_invalido';
  end if;
  select a.* into v_agendamento from public.agendamentos a where a.id = v_pedido.agendamento_id;
  v_erro := privado.erro_da_avaliacao(v_agendamento);
  if v_erro = 'fora_do_prazo' then
    raise exception 'link_vencido';
  end if;
  if v_erro is not null then
    raise exception 'link_invalido';
  end if;
  if v_pedido.usado_em is not null or exists (select 1 from public.avaliacoes v where v.agendamento_id = v_agendamento.id) then
    raise exception 'ja_avaliado';
  end if;
  v_resultado := privado.gravar_avaliacao(v_agendamento, p_nota, p_comentario);
  update privado.pedidos_de_avaliacao p set usado_em = now() where p.id = v_pedido.id;
  return v_resultado;
end;
$$;


create function public.pedir_avaliacao(p_agendamento_id bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_eu bigint := privado.meu_profissional();
  v_agendamento public.agendamentos;
  v_erro text;
  v_token text;
begin
  if v_salao_id is null or v_eu is null then
    raise exception 'sem_permissao';
  end if;
  select a.* into v_agendamento from public.agendamentos a
  where a.id = p_agendamento_id and a.salao_id = v_salao_id
  for update;
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  if not privado.sou_dono() and v_agendamento.profissional_id <> v_eu then
    raise exception 'sem_permissao';
  end if;
  v_erro := privado.erro_da_avaliacao(v_agendamento);
  if v_erro is not null then
    raise exception '%', v_erro;
  end if;
  if exists (select 1 from public.avaliacoes v where v.agendamento_id = v_agendamento.id) then
    raise exception 'ja_avaliado';
  end if;
  if (select count(*) from privado.pedidos_de_avaliacao p where p.agendamento_id = v_agendamento.id) >= 5 then
    raise exception 'pedidos_demais';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into privado.pedidos_de_avaliacao (salao_id, agendamento_id, token_hash, pedido_por)
  values (v_salao_id, v_agendamento.id, extensions.digest(v_token, 'sha256'), v_eu);
  return v_token;
end;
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
  privado.erro_da_avaliacao(public.agendamentos),
  privado.gravar_avaliacao(public.agendamentos, integer, text),
  privado.pedido_pelo_token(text)
from public, anon, authenticated, service_role;

revoke all on function
  public.avaliar_atendimento(bigint, text, integer, text),
  public.minhas_avaliacoes(text[]),
  public.atendimento_do_link(text),
  public.avaliar_pelo_link(text, integer, text),
  public.pedir_avaliacao(bigint)
from public, anon, authenticated, service_role;

grant execute on function
  public.avaliar_atendimento(bigint, text, integer, text),
  public.minhas_avaliacoes(text[]),
  public.atendimento_do_link(text),
  public.avaliar_pelo_link(text, integer, text)
to anon, authenticated;

grant execute on function
  public.pedir_avaliacao(bigint)
to authenticated;
