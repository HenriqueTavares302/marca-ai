begin;

do $$
begin
  if to_regprocedure('public.informar_forma_recebida(bigint, text)') is null then
    raise exception 'Rode o 58 antes do 59.';
  end if;
  if to_regclass('privado.links_do_horario') is not null then
    raise exception 'O 59 já rodou neste banco.';
  end if;
  if not exists (
    select 1 from pg_constraint c
    where c.conrelid = 'privado.envios_da_vitrine'::regclass and c.conname = 'envios_da_vitrine_tipo_check'
  ) then
    raise exception 'Não achei a regra do tipo em privado.envios_da_vitrine.';
  end if;
end;
$$;

create table privado.links_do_horario (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  token_hash bytea not null unique,
  criado_por bigint references public.profissionais (id) on delete set null,
  criado_em timestamptz not null default now(),
  vence_em timestamptz not null,
  usado_em timestamptz,
  usado_ip_hash bytea,
  usos integer not null default 0 check (usos between 0 and 3)
);

create index on privado.links_do_horario (salao_id, criado_em);

create table privado.itens_do_link (
  link_id bigint not null references privado.links_do_horario (id) on delete cascade,
  salao_id uuid not null,
  agendamento_id bigint not null,
  primary key (link_id, agendamento_id),
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade
);

create index on privado.itens_do_link (agendamento_id);

alter table privado.links_do_horario enable row level security;
alter table privado.itens_do_link enable row level security;
revoke all on privado.links_do_horario, privado.itens_do_link from public, anon, authenticated;

alter table privado.envios_da_vitrine drop constraint envios_da_vitrine_tipo_check;
alter table privado.envios_da_vitrine
  add constraint envios_da_vitrine_tipo_check check (tipo in ('agendamento', 'espera', 'link'));
create index on privado.envios_da_vitrine (tipo, ip_hash, criado_em);


create function public.gerar_link_do_horario(p_agendamento_id bigint) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
  v_dono boolean := coalesce(privado.sou_dono(), false);
  v_eu bigint := privado.meu_profissional();
  v_ids bigint[];
  v_link_id bigint;
  v_token text;
begin
  select a.* into v_agendamento
  from public.agendamentos a
  where a.id = p_agendamento_id
    and a.salao_id = privado.meu_salao()
    and (a.profissional_id = v_eu or v_dono)
  for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;

  if v_agendamento.status <> 'agendado' or v_agendamento.inicio <= now() then
    raise exception 'mudanca_invalida';
  end if;
  if v_agendamento.origem = 'app' and v_agendamento.codigo_hash is not null then
    raise exception 'horario_do_app';
  end if;

  select array_agg(a.id order by a.inicio, a.id) into v_ids
  from (
    select a.id, a.inicio
    from public.agendamentos a
    where a.id = v_agendamento.id
    union
    select a.id, a.inicio
    from public.agendamentos a
    where v_agendamento.serie_id is not null
      and a.salao_id = v_agendamento.salao_id
      and a.serie_id = v_agendamento.serie_id
      and a.cliente_id = v_agendamento.cliente_id
      and a.status = 'agendado'
      and a.inicio > v_agendamento.inicio
      and (a.profissional_id = v_eu or v_dono)
      and not (a.origem = 'app' and a.codigo_hash is not null)
    order by inicio, id
    limit 60
  ) a;

  delete from privado.links_do_horario l
  where l.salao_id = v_agendamento.salao_id and l.criado_em < now() - interval '30 days';

  delete from privado.itens_do_link i where i.agendamento_id = any (v_ids);

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into privado.links_do_horario (salao_id, token_hash, criado_por, vence_em)
  values (v_agendamento.salao_id, extensions.digest(v_token, 'sha256'), v_eu, now() + interval '7 days')
  returning id into v_link_id;

  insert into privado.itens_do_link (link_id, salao_id, agendamento_id)
  select v_link_id, v_agendamento.salao_id, unnest(v_ids);

  return v_token;
end;
$$;


create function public.situacao_do_link(p_agendamento_id bigint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'criado_em', l.criado_em,
    'usado_em', l.usado_em,
    'usos', l.usos,
    'vence_em', l.vence_em
  )
  from public.agendamentos a
  join privado.itens_do_link i on i.agendamento_id = a.id
  join privado.links_do_horario l on l.id = i.link_id
  where a.id = p_agendamento_id
    and a.salao_id = privado.meu_salao()
    and (a.profissional_id = privado.meu_profissional() or coalesce(privado.sou_dono(), false))
  order by l.criado_em desc
  limit 1
$$;


create function public.usar_link_do_horario(p_ip_hash text, p_slug text, p_token text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_salao_id uuid;
  v_ip bytea;
  v_link privado.links_do_horario;
  v_reuso boolean;
  v_id bigint;
  v_codigo text;
  v_lista jsonb := '[]'::jsonb;
begin
  if p_ip_hash is null or p_ip_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'pedido_invalido';
  end if;
  select s.id into v_salao_id from public.salao s where s.slug = p_slug;
  if v_salao_id is null then
    raise exception 'salao_nao_encontrado';
  end if;
  v_ip := decode(p_ip_hash, 'hex');

  perform pg_advisory_xact_lock(hashtextextended('link:' || p_ip_hash, 59));
  delete from privado.envios_da_vitrine e where e.criado_em < now() - interval '1 day';
  if (
    select count(*) from privado.envios_da_vitrine e
    where e.tipo = 'link' and e.ip_hash = v_ip and e.criado_em > now() - interval '1 hour'
  ) >= 10 then
    raise exception 'muitos_pedidos';
  end if;
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash) values (v_salao_id, 'link', v_ip);

  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('erro', 'link_invalido');
  end if;

  select l.* into v_link
  from privado.links_do_horario l
  where l.token_hash = extensions.digest(p_token, 'sha256') and l.salao_id = v_salao_id
  for update;
  if not found or v_link.vence_em <= now() then
    return jsonb_build_object('erro', 'link_invalido');
  end if;

  v_reuso := v_link.usado_em is not null;
  if v_reuso and not (
    v_link.usado_em > now() - interval '15 minutes'
    and v_link.usado_ip_hash = v_ip
    and v_link.usos < 3
  ) then
    return jsonb_build_object('erro', 'link_usado');
  end if;

  for v_id in
    select a.id
    from privado.itens_do_link i
    join public.agendamentos a on a.id = i.agendamento_id and a.salao_id = i.salao_id
    where i.link_id = v_link.id and a.status = 'agendado' and a.inicio > now()
    order by a.inicio, a.id
    for update of a
  loop
    v_codigo := encode(extensions.gen_random_bytes(32), 'hex');
    update public.agendamentos a set codigo_hash = extensions.digest(v_codigo, 'sha256') where a.id = v_id;
    delete from privado.codigos_da_conta k where k.agendamento_id = v_id;
    if not v_reuso then
      delete from privado.lembretes r where r.agendamento_id = v_id;
    end if;
    v_lista := v_lista || jsonb_build_array(privado.agendamento_para_o_cliente(v_id) || jsonb_build_object('codigo', v_codigo));
  end loop;

  if jsonb_array_length(v_lista) = 0 then
    return jsonb_build_object('erro', 'link_invalido');
  end if;

  update privado.links_do_horario l
  set usado_em = case when v_reuso then l.usado_em else now() end,
      usado_ip_hash = v_ip,
      usos = l.usos + 1
  where l.id = v_link.id;

  return jsonb_build_object('agendamentos', v_lista, 'reuso', v_reuso);
end;
$$;


create function privado.soltar_link_ao_trocar_cliente() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from privado.itens_do_link i where i.agendamento_id = new.id;
  return null;
end;
$$;

create trigger soltar_link_ao_trocar_cliente
  after update of cliente_id on public.agendamentos
  for each row when (old.cliente_id is distinct from new.cliente_id)
  execute function privado.soltar_link_ao_trocar_cliente();


revoke all on function public.gerar_link_do_horario(bigint) from public, anon, authenticated, service_role;
revoke all on function public.situacao_do_link(bigint) from public, anon, authenticated, service_role;
revoke all on function public.usar_link_do_horario(text, text, text) from public, anon, authenticated, service_role;
revoke all on function privado.soltar_link_ao_trocar_cliente() from public, anon, authenticated, service_role;
grant execute on function public.gerar_link_do_horario(bigint) to authenticated;
grant execute on function public.situacao_do_link(bigint) to authenticated;
grant execute on function public.usar_link_do_horario(text, text, text) to service_role;

commit;

select p.proname, p.prosecdef as security_definer, p.proconfig as configuracao
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname in ('gerar_link_do_horario', 'situacao_do_link', 'usar_link_do_horario')
order by p.proname;
