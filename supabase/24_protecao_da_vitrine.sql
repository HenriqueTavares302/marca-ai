create table privado.envios_da_vitrine (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  tipo text not null check (tipo in ('agendamento', 'espera')),
  ip_hash bytea,
  chave_hash bytea,
  telefone text,
  agendamento_id bigint,
  criado_em timestamptz not null default now(),
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade
);

create unique index envios_da_vitrine_chave on privado.envios_da_vitrine (chave_hash) where chave_hash is not null;
create index on privado.envios_da_vitrine (salao_id, tipo, criado_em);
create index on privado.envios_da_vitrine (salao_id, tipo, ip_hash, criado_em);
create index on privado.envios_da_vitrine (criado_em);

alter table privado.envios_da_vitrine enable row level security;
revoke all on privado.envios_da_vitrine from public, anon, authenticated;


create function privado.conferir_limites_da_vitrine(p_salao_id uuid, p_tipo text, p_ip bytea) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.salao s where s.id = p_salao_id for update;
  delete from privado.envios_da_vitrine e where e.criado_em < now() - interval '1 day';
  if p_ip is not null and (
    select count(*) from privado.envios_da_vitrine e
    where e.salao_id = p_salao_id and e.tipo = p_tipo and e.ip_hash = p_ip and e.criado_em > now() - interval '1 hour'
  ) >= 10 then
    raise exception 'muitos_pedidos';
  end if;
  if p_tipo = 'agendamento' and (
    select count(*) from privado.envios_da_vitrine e
    where e.salao_id = p_salao_id and e.tipo = 'agendamento' and e.criado_em > now() - interval '1 hour'
  ) >= 30 then
    raise exception 'agenda_movimentada';
  end if;
end;
$$;


create function public.agendar_pela_vitrine(
  p_ip_hash text,
  p_chave_envio text,
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_nome text,
  p_telefone text,
  p_observacoes text default null,
  p_forma_pagamento text default 'salao'
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid;
  v_ip bytea;
  v_chave bytea;
  v_envio privado.envios_da_vitrine;
  v_codigo text;
  v_resultado jsonb;
begin
  if p_chave_envio is null or p_chave_envio !~ '^[0-9a-f]{64}$'
    or (p_ip_hash is not null and p_ip_hash !~ '^[0-9a-f]{64}$') then
    raise exception 'pedido_invalido';
  end if;
  select s.id into v_salao_id from public.salao s where s.slug = p_slug;
  if v_salao_id is null then
    raise exception 'salao_nao_encontrado';
  end if;
  v_chave := extensions.digest(p_chave_envio, 'sha256');
  v_ip := decode(p_ip_hash, 'hex');
  perform pg_advisory_xact_lock(hashtextextended(p_chave_envio, 44));

  select e.* into v_envio from privado.envios_da_vitrine e where e.chave_hash = v_chave;
  if v_envio.id is not null then
    if v_envio.tipo <> 'agendamento' or v_envio.salao_id <> v_salao_id
      or v_envio.telefone is distinct from p_telefone
      or v_envio.criado_em < now() - interval '30 minutes' then
      raise exception 'pedido_invalido';
    end if;
    v_codigo := encode(extensions.gen_random_bytes(32), 'hex');
    update public.agendamentos a set codigo_hash = extensions.digest(v_codigo, 'sha256')
    where a.id = v_envio.agendamento_id and a.status = 'agendado' and a.inicio = p_inicio;
    if not found then
      raise exception 'pedido_invalido';
    end if;
    return privado.agendamento_para_o_cliente(v_envio.agendamento_id)
      || jsonb_build_object('codigo', v_codigo, 'cliente', jsonb_build_object('nome', btrim(p_nome), 'telefone', p_telefone));
  end if;

  perform privado.conferir_limites_da_vitrine(v_salao_id, 'agendamento', v_ip);
  v_resultado := public.criar_agendamento(
    p_slug, p_itens, p_profissional_id, p_inicio, p_nome, p_telefone, p_observacoes, p_forma_pagamento
  );
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, chave_hash, telefone, agendamento_id)
  values (v_salao_id, 'agendamento', v_ip, v_chave, p_telefone, (v_resultado ->> 'id')::bigint);
  return v_resultado;
end;
$$;


create function public.esperar_pela_vitrine(
  p_ip_hash text,
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_data date,
  p_periodo text,
  p_nome text,
  p_telefone text,
  p_endpoint text default null,
  p_p256dh text default null,
  p_auth text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid;
  v_ip bytea;
  v_resultado jsonb;
begin
  if p_ip_hash is not null and p_ip_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'pedido_invalido';
  end if;
  select s.id into v_salao_id from public.salao s where s.slug = p_slug;
  if v_salao_id is null then
    raise exception 'salao_nao_encontrado';
  end if;
  v_ip := decode(p_ip_hash, 'hex');
  perform privado.conferir_limites_da_vitrine(v_salao_id, 'espera', v_ip);
  v_resultado := public.entrar_na_lista_de_espera(
    p_slug, p_itens, p_profissional_id, p_data, p_periodo, p_nome, p_telefone, p_endpoint, p_p256dh, p_auth
  );
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone)
  values (v_salao_id, 'espera', v_ip, p_telefone);
  return v_resultado;
end;
$$;


revoke all on function privado.conferir_limites_da_vitrine(uuid, text, bytea)
from public, anon, authenticated, service_role;

revoke all on function
  public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text),
  public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text),
  public.agendar_pela_vitrine(text, text, text, jsonb, bigint, timestamptz, text, text, text, text),
  public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text)
from public, anon, authenticated, service_role;

grant execute on function
  public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text),
  public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text),
  public.agendar_pela_vitrine(text, text, text, jsonb, bigint, timestamptz, text, text, text, text),
  public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text)
to service_role;
