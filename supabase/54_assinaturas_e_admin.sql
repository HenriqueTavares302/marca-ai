create table privado.planos (
  codigo text primary key check (codigo ~ '^[a-z]+(_[a-z]+)*$'),
  nome text not null unique check (char_length(nome) between 2 and 40),
  minimo_de_profissionais integer not null check (minimo_de_profissionais >= 1),
  maximo_de_profissionais integer check (maximo_de_profissionais >= minimo_de_profissionais),
  preco_mensal numeric(10,2) not null check (preco_mensal > 0),
  preco_anual numeric(10,2) not null check (preco_anual > 0),
  constraint planos_sem_sobreposicao exclude using gist (
    int4range(minimo_de_profissionais, maximo_de_profissionais, '[]') with &&
  )
);
alter table privado.planos enable row level security;
revoke all on privado.planos from public, anon, authenticated, service_role;
insert into privado.planos (codigo, nome, minimo_de_profissionais, maximo_de_profissionais, preco_mensal, preco_anual) values
  ('individual', 'Individual', 1, 1, 29.90, 299.00),
  ('salao', 'Salão', 2, 4, 49.90, 499.00),
  ('salao_plus', 'Salão Plus', 5, null, 69.90, 699.00);

create table privado.bloqueio_das_assinaturas (
  id boolean primary key default true check (id),
  bloqueio_ligado boolean not null default false,
  mudado_em timestamptz not null default now()
);
alter table privado.bloqueio_das_assinaturas enable row level security;
revoke all on privado.bloqueio_das_assinaturas from public, anon, authenticated, service_role;
insert into privado.bloqueio_das_assinaturas (bloqueio_ligado) values (false);

create table privado.assinaturas (
  salao_id uuid primary key references public.salao (id) on delete cascade,
  status text not null check (status in ('teste', 'ativa', 'isenta')),
  plano text not null references privado.planos (codigo),
  periodo text not null default 'mensal' check (periodo in ('mensal', 'anual')),
  preco numeric(10,2) not null check (preco >= 0),
  preco_personalizado numeric(10,2) check (preco_personalizado > 0 and preco_personalizado <= 100000),
  vencimento date,
  dia_do_vencimento smallint check (dia_do_vencimento between 1 and 31),
  teste_inicio date,
  plano_da_proxima_cobranca text references privado.planos (codigo),
  profissionais_contados integer check (profissionais_contados >= 0),
  contado_em timestamptz,
  contado_para date,
  criada_em timestamptz not null default now(),
  atualizada_em timestamptz not null default now(),
  constraint assinatura_com_vencimento check (status = 'isenta' or (vencimento is not null and dia_do_vencimento is not null)),
  constraint teste_com_inicio check (status <> 'teste' or teste_inicio is not null)
);
alter table privado.assinaturas enable row level security;
revoke all on privado.assinaturas from public, anon, authenticated, service_role;

create table privado.pagamentos_da_assinatura (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  valor numeric(10,2) not null check (valor > 0 and valor <= 100000),
  pago_em date not null,
  forma text not null check (forma in ('pix', 'dinheiro', 'transferencia', 'cartao', 'boleto', 'outra')),
  vencimento_anterior date not null,
  vencimento_novo date not null check (vencimento_novo > vencimento_anterior),
  status_anterior text not null check (status_anterior in ('teste', 'ativa')),
  plano_anterior text not null references privado.planos (codigo),
  preco_anterior numeric(10,2) not null check (preco_anterior >= 0),
  registrado_por uuid,
  registrado_em timestamptz not null default now(),
  cancelado_em timestamptz,
  cancelado_por uuid,
  constraint cancelamento_completo check ((cancelado_em is null) = (cancelado_por is null))
);
create index pagamentos_da_assinatura_do_salao on privado.pagamentos_da_assinatura (salao_id, registrado_em desc);
alter table privado.pagamentos_da_assinatura enable row level security;
revoke all on privado.pagamentos_da_assinatura from public, anon, authenticated, service_role;

create table privado.administradores (
  conta uuid primary key references auth.users (id) on delete cascade,
  factor_id uuid not null unique,
  incluido_em timestamptz not null default now()
);
alter table privado.administradores enable row level security;
revoke all on privado.administradores from public, anon, authenticated, service_role;

create table privado.registro_do_admin (
  id bigint generated always as identity primary key,
  feito_em timestamptz not null default clock_timestamp(),
  conta uuid,
  acao text not null check (char_length(acao) between 1 and 60),
  salao_id uuid,
  salao_slug text,
  antes jsonb,
  depois jsonb,
  recusado boolean not null default false,
  motivo text,
  origem text not null default 'api' check (origem in ('api', 'sistema'))
);
create index registro_do_admin_por_data on privado.registro_do_admin (feito_em desc);
alter table privado.registro_do_admin enable row level security;
revoke all on privado.registro_do_admin from public, anon, authenticated, service_role;

create function privado.registro_so_aceita_insercao() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'registro_imutavel';
end;
$$;
create trigger registro_sem_alterar before update or delete on privado.registro_do_admin
  for each row execute function privado.registro_so_aceita_insercao();
create trigger registro_sem_esvaziar before truncate on privado.registro_do_admin
  for each statement execute function privado.registro_so_aceita_insercao();

create function privado.profissionais_que_contam(p_salao uuid) returns integer
language sql stable set search_path = '' as $$
  select count(*)::integer
  from public.profissionais p
  where p.salao_id = p_salao and p.ativo
    and (p.papel = 'profissional'
      or exists (select 1 from public.horarios_trabalho h where h.profissional_id = p.id)
      or exists (select 1 from public.profissional_servicos ps where ps.profissional_id = p.id))
$$;

create function privado.plano_para(p_profissionais integer) returns text
language sql stable set search_path = '' as $$
  select p.codigo from privado.planos p
  where int4range(p.minimo_de_profissionais, p.maximo_de_profissionais, '[]') @> greatest(coalesce(p_profissionais, 0), 1)
$$;

create function privado.preco_do_plano(p_plano text, p_periodo text) returns numeric
language sql stable set search_path = '' as $$
  select case p_periodo when 'anual' then p.preco_anual else p.preco_mensal end
  from privado.planos p where p.codigo = p_plano
$$;

create function privado.proximo_vencimento(p_vencimento date, p_periodo text, p_dia integer) returns date
language sql immutable set search_path = '' as $$
  select x.mes + (least(p_dia, extract(day from x.mes + interval '1 month' - interval '1 day')::integer) - 1)
  from (
    select (date_trunc('month', p_vencimento::timestamp)
      + make_interval(months => case p_periodo when 'anual' then 12 else 1 end))::date as mes
  ) x
$$;

create function privado.calcular_situacao(p_status text, p_vencimento date, p_hoje date, p_bloqueio_ligado boolean) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object(
    'status', case when d.isenta then 'isenta' when d.atraso > 0 then 'atrasada' else p_status end,
    'fase', case
      when d.isenta then 'isenta'
      when d.atraso >= 31 then 'vitrine_fechada'
      when d.atraso >= 8 then 'painel_bloqueado'
      when d.atraso >= 1 then 'tolerancia'
      when d.faltam <= 7 then 'aviso'
      else 'em_dia' end,
    'dias_de_atraso', d.atraso,
    'dias_para_vencer', case when d.isenta then null else greatest(d.faltam, 0) end,
    'painel_bloqueavel', not d.isenta and d.atraso >= 8,
    'vitrine_fechavel', not d.isenta and d.atraso >= 31,
    'bloqueio_ligado', coalesce(p_bloqueio_ligado, false),
    'bloqueia_painel', coalesce(p_bloqueio_ligado, false) and not d.isenta and d.atraso >= 8,
    'fecha_vitrine', coalesce(p_bloqueio_ligado, false) and not d.isenta and d.atraso >= 31
  )
  from (
    select p_status = 'isenta' or p_vencimento is null as isenta,
      case when p_status = 'isenta' or p_vencimento is null then 0 else greatest(p_hoje - p_vencimento, 0) end as atraso,
      case when p_status = 'isenta' or p_vencimento is null then null else p_vencimento - p_hoje end as faltam
  ) d
$$;

create function privado.situacao_do_salao(p_salao uuid, p_agora timestamptz) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'plano', a.plano,
    'nome_do_plano', pl.nome,
    'periodo', a.periodo,
    'preco', a.preco,
    'preco_personalizado', a.preco_personalizado,
    'vencimento', a.vencimento,
    'teste_inicio', a.teste_inicio,
    'profissionais_agora', c.agora,
    'plano_definido', a.status <> 'isenta' and a.contado_para is not distinct from a.vencimento,
    'plano_da_proxima_cobranca', case when a.status = 'isenta' then null else c.plano end,
    'valor_da_proxima_cobranca', case when a.status = 'isenta' then null
      else coalesce(a.preco_personalizado, privado.preco_do_plano(c.plano, a.periodo)) end
  ) || privado.calcular_situacao(a.status, a.vencimento, (p_agora at time zone s.fuso_horario)::date, b.bloqueio_ligado)
  from privado.assinaturas a
  join public.salao s on s.id = a.salao_id
  join privado.planos pl on pl.codigo = a.plano
  cross join privado.bloqueio_das_assinaturas b
  cross join lateral (
    select privado.profissionais_que_contam(a.salao_id) as agora,
      case when a.contado_para is not distinct from a.vencimento then a.plano_da_proxima_cobranca
        else privado.plano_para(privado.profissionais_que_contam(a.salao_id)) end as plano
  ) c
  where a.salao_id = p_salao
$$;

create function privado.criar_assinatura_de_teste(p_salao uuid, p_agora timestamptz) returns void
language sql volatile set search_path = '' as $$
  insert into privado.assinaturas (salao_id, status, plano, periodo, preco, vencimento, dia_do_vencimento, teste_inicio)
  select s.id, 'teste', x.plano, 'mensal', privado.preco_do_plano(x.plano, 'mensal'),
    x.hoje + 30, extract(day from x.hoje + 30)::smallint, x.hoje
  from public.salao s
  cross join lateral (
    select (p_agora at time zone s.fuso_horario)::date as hoje,
      privado.plano_para(privado.profissionais_que_contam(s.id)) as plano
  ) x
  where s.id = p_salao
  on conflict (salao_id) do nothing
$$;

create function privado.definir_planos(p_agora timestamptz) returns integer
language plpgsql volatile set search_path = '' as $$
declare
  r record;
  v_profissionais integer;
  v_plano text;
  v_total integer := 0;
begin
  for r in
    select a.salao_id, a.vencimento, a.plano_da_proxima_cobranca, a.contado_para, s.slug
    from privado.assinaturas a
    join public.salao s on s.id = a.salao_id
    where a.status <> 'isenta'
      and (p_agora at time zone s.fuso_horario)::date >= a.vencimento - 10
      and a.contado_para is distinct from a.vencimento
    order by a.salao_id
    for update of a
  loop
    v_profissionais := privado.profissionais_que_contam(r.salao_id);
    v_plano := privado.plano_para(v_profissionais);
    update privado.assinaturas
    set plano_da_proxima_cobranca = v_plano, profissionais_contados = v_profissionais,
      contado_em = p_agora, contado_para = r.vencimento, atualizada_em = now()
    where salao_id = r.salao_id;
    insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois, origem)
    values (null, 'definir_plano', r.salao_id, r.slug,
      jsonb_build_object('plano_da_proxima_cobranca', r.plano_da_proxima_cobranca, 'contado_para', r.contado_para),
      jsonb_build_object('plano_da_proxima_cobranca', v_plano, 'profissionais_contados', v_profissionais, 'contado_para', r.vencimento),
      'sistema');
    v_total := v_total + 1;
  end loop;
  return v_total;
end;
$$;

create function privado.admin_liberado(p_acao text, p_salao uuid) returns boolean
language plpgsql volatile set search_path = '' as $$
declare
  v_conta uuid := auth.uid();
  v_jwt jsonb := coalesce(auth.jwt(), '{}'::jsonb);
  v_sessao uuid;
  v_fator uuid;
  v_motivo text;
begin
  if coalesce(v_jwt ->> 'session_id', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_sessao := (v_jwt ->> 'session_id')::uuid;
  end if;
  select a.factor_id into v_fator from privado.administradores a where a.conta = v_conta;
  if v_conta is null then
    v_motivo := 'sem_login';
  elsif v_fator is null then
    v_motivo := 'nao_e_admin';
  elsif coalesce(v_jwt ->> 'aal', '') <> 'aal2' then
    v_motivo := 'sem_aal2';
  elsif not exists (
    select 1 from auth.mfa_factors f
    where f.id = v_fator and f.user_id = v_conta and f.factor_type = 'totp' and f.status = 'verified'
  ) then
    v_motivo := 'fator_invalido';
  elsif not exists (
    select 1 from auth.sessions s
    where s.id = v_sessao and s.user_id = v_conta and s.aal = 'aal2' and s.factor_id = v_fator
      and (s.not_after is null or s.not_after > now())
  ) then
    v_motivo := 'sessao_invalida';
  elsif not exists (
    select 1 from auth.mfa_amr_claims m
    where m.session_id = v_sessao and m.authentication_method = 'totp'
      and coalesce(m.updated_at, m.created_at) > now() - interval '8 hours'
  ) then
    v_motivo := 'totp_vencido';
  elsif exists (select 1 from public.profissionais p where p.user_id = v_conta)
    or exists (select 1 from public.clientes c where c.user_id = v_conta)
    or exists (select 1 from privado.codigos_da_conta k where k.conta = v_conta) then
    v_motivo := 'conta_com_vinculo';
  end if;
  if v_motivo is null then
    return true;
  end if;
  insert into privado.registro_do_admin (conta, acao, salao_id, recusado, motivo)
  values (v_conta, p_acao, p_salao, true, v_motivo);
  return false;
end;
$$;

create function privado.assinatura_no_registro(p_salao uuid) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(a) - 'salao_id' - 'criada_em' - 'atualizada_em' from privado.assinaturas a where a.salao_id = p_salao
$$;

create function public.admin_saloes() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not privado.admin_liberado('admin_saloes', null) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  insert into privado.registro_do_admin (conta, acao) values (auth.uid(), 'admin_saloes');
  return jsonb_build_object('saloes', coalesce((
    select jsonb_agg(
      jsonb_build_object('salao_id', s.id, 'slug', s.slug, 'nome', s.nome, 'criado_em', s.criado_em,
        'ultimo_pagamento', (
          select jsonb_build_object('valor', g.valor, 'pago_em', g.pago_em, 'forma', g.forma)
          from privado.pagamentos_da_assinatura g where g.salao_id = s.id and g.cancelado_em is null
          order by g.registrado_em desc, g.id desc limit 1))
      || coalesce(privado.situacao_do_salao(s.id, now()), jsonb_build_object('status', 'sem_assinatura'))
      order by s.nome, s.slug)
    from public.salao s
  ), '[]'::jsonb));
end;
$$;

create function public.admin_registrar_pagamento(p_salao uuid, p_valor numeric, p_pago_em date, p_forma text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_assinatura privado.assinaturas;
  v_slug text;
  v_hoje date;
  v_novo date;
  v_plano text;
  v_antes jsonb;
  v_pagamento bigint;
begin
  if not privado.admin_liberado('admin_registrar_pagamento', p_salao) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = p_salao for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  select s.slug, (now() at time zone s.fuso_horario)::date into v_slug, v_hoje from public.salao s where s.id = p_salao;
  if v_assinatura.status = 'isenta' then
    raise exception 'salao_isento';
  end if;
  if p_valor is null or p_valor <= 0 or p_valor > 100000 or p_valor <> round(p_valor, 2) then
    raise exception 'valor_invalido';
  end if;
  if p_pago_em is null or p_pago_em > v_hoje or p_pago_em < v_hoje - 366 then
    raise exception 'data_invalida';
  end if;
  if p_forma is null or p_forma not in ('pix', 'dinheiro', 'transferencia', 'cartao', 'boleto', 'outra') then
    raise exception 'forma_invalida';
  end if;
  if exists (
    select 1 from privado.pagamentos_da_assinatura g
    where g.salao_id = p_salao and g.cancelado_em is null and g.registrado_em > now() - interval '2 minutes'
  ) then
    raise exception 'pagamento_repetido';
  end if;
  v_antes := privado.assinatura_no_registro(p_salao);
  v_novo := privado.proximo_vencimento(v_assinatura.vencimento, v_assinatura.periodo, v_assinatura.dia_do_vencimento);
  v_plano := case when v_assinatura.contado_para is not distinct from v_assinatura.vencimento
    then v_assinatura.plano_da_proxima_cobranca
    else privado.plano_para(privado.profissionais_que_contam(p_salao)) end;
  update privado.assinaturas
  set status = 'ativa', vencimento = v_novo, plano = v_plano,
    preco = coalesce(preco_personalizado, privado.preco_do_plano(v_plano, periodo)), atualizada_em = now()
  where salao_id = p_salao;
  insert into privado.pagamentos_da_assinatura (salao_id, valor, pago_em, forma, vencimento_anterior, vencimento_novo,
    status_anterior, plano_anterior, preco_anterior, registrado_por)
  values (p_salao, p_valor, p_pago_em, p_forma, v_assinatura.vencimento, v_novo,
    v_assinatura.status, v_assinatura.plano, v_assinatura.preco, auth.uid())
  returning id into v_pagamento;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  values (auth.uid(), 'registrar_pagamento', p_salao, v_slug, v_antes,
    privado.assinatura_no_registro(p_salao) || jsonb_build_object('pagamento',
      jsonb_build_object('id', v_pagamento, 'valor', p_valor, 'pago_em', p_pago_em, 'forma', p_forma)));
  return privado.situacao_do_salao(p_salao, now());
end;
$$;

create function public.admin_mudar_preco(p_salao uuid, p_preco numeric) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_assinatura privado.assinaturas;
  v_antes jsonb;
begin
  if not privado.admin_liberado('admin_mudar_preco', p_salao) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = p_salao for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if p_preco is not null and (p_preco <= 0 or p_preco > 100000 or p_preco <> round(p_preco, 2)) then
    raise exception 'preco_invalido';
  end if;
  if p_preco is not distinct from v_assinatura.preco_personalizado then
    raise exception 'sem_mudanca';
  end if;
  v_antes := privado.assinatura_no_registro(p_salao);
  update privado.assinaturas set preco_personalizado = p_preco, atualizada_em = now() where salao_id = p_salao;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'mudar_preco', p_salao, s.slug, v_antes, privado.assinatura_no_registro(p_salao)
  from public.salao s where s.id = p_salao;
  return privado.situacao_do_salao(p_salao, now());
end;
$$;

create function public.admin_isentar(p_salao uuid, p_isenta boolean, p_vencimento date default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_assinatura privado.assinaturas;
  v_hoje date;
  v_antes jsonb;
begin
  if not privado.admin_liberado('admin_isentar', p_salao) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = p_salao for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if p_isenta is null or p_isenta = (v_assinatura.status = 'isenta') then
    raise exception 'sem_mudanca';
  end if;
  select (now() at time zone s.fuso_horario)::date into v_hoje from public.salao s where s.id = p_salao;
  v_antes := privado.assinatura_no_registro(p_salao);
  if p_isenta then
    update privado.assinaturas set status = 'isenta', atualizada_em = now() where salao_id = p_salao;
  else
    if p_vencimento is null or p_vencimento < v_hoje or p_vencimento > v_hoje + 366 then
      raise exception 'vencimento_invalido';
    end if;
    update privado.assinaturas
    set status = 'ativa', vencimento = p_vencimento, dia_do_vencimento = extract(day from p_vencimento)::smallint,
      atualizada_em = now()
    where salao_id = p_salao;
  end if;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), case when p_isenta then 'isentar' else 'tirar_isencao' end, p_salao, s.slug,
    v_antes, privado.assinatura_no_registro(p_salao)
  from public.salao s where s.id = p_salao;
  return privado.situacao_do_salao(p_salao, now());
end;
$$;

create function public.admin_estender_teste(p_salao uuid, p_dias integer) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_assinatura privado.assinaturas;
  v_novo date;
  v_antes jsonb;
begin
  if not privado.admin_liberado('admin_estender_teste', p_salao) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = p_salao for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if v_assinatura.status <> 'teste' then
    raise exception 'fora_do_teste';
  end if;
  if p_dias is null or p_dias not between 1 and 90 then
    raise exception 'dias_invalidos';
  end if;
  v_antes := privado.assinatura_no_registro(p_salao);
  v_novo := v_assinatura.vencimento + p_dias;
  update privado.assinaturas
  set vencimento = v_novo, dia_do_vencimento = extract(day from v_novo)::smallint, atualizada_em = now()
  where salao_id = p_salao;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'estender_teste', p_salao, s.slug, v_antes, privado.assinatura_no_registro(p_salao)
  from public.salao s where s.id = p_salao;
  return privado.situacao_do_salao(p_salao, now());
end;
$$;

create function public.admin_mudar_periodo(p_salao uuid, p_periodo text, p_preco numeric default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_assinatura privado.assinaturas;
  v_antes jsonb;
begin
  if not privado.admin_liberado('admin_mudar_periodo', p_salao) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = p_salao for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if p_periodo is null or p_periodo not in ('mensal', 'anual') then
    raise exception 'periodo_invalido';
  end if;
  if p_periodo = v_assinatura.periodo then
    raise exception 'sem_mudanca';
  end if;
  if v_assinatura.preco_personalizado is null and p_preco is not null then
    raise exception 'preco_invalido';
  end if;
  if v_assinatura.preco_personalizado is not null
    and (p_preco is null or p_preco <= 0 or p_preco > 100000 or p_preco <> round(p_preco, 2)) then
    raise exception 'preco_obrigatorio';
  end if;
  v_antes := privado.assinatura_no_registro(p_salao);
  update privado.assinaturas
  set periodo = p_periodo, preco_personalizado = coalesce(p_preco, preco_personalizado), atualizada_em = now()
  where salao_id = p_salao;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'mudar_periodo', p_salao, s.slug, v_antes, privado.assinatura_no_registro(p_salao)
  from public.salao s where s.id = p_salao;
  return privado.situacao_do_salao(p_salao, now());
end;
$$;

create function public.admin_pagamentos(p_salao uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not privado.admin_liberado('admin_pagamentos', p_salao) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  if not exists (select 1 from privado.assinaturas a where a.salao_id = p_salao) then
    raise exception 'nao_encontrado';
  end if;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug)
  select auth.uid(), 'admin_pagamentos', p_salao, s.slug from public.salao s where s.id = p_salao;
  return jsonb_build_object('pagamentos', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', g.id, 'valor', g.valor, 'pago_em', g.pago_em, 'forma', g.forma,
      'vencimento_anterior', g.vencimento_anterior, 'vencimento_novo', g.vencimento_novo,
      'registrado_em', g.registrado_em, 'cancelado_em', g.cancelado_em,
      'pode_cancelar', privado.erro_ao_cancelar_pagamento(g.id) is null
    ) order by g.registrado_em desc, g.id desc)
    from privado.pagamentos_da_assinatura g where g.salao_id = p_salao
  ), '[]'::jsonb));
end;
$$;

create function privado.erro_ao_cancelar_pagamento(p_pagamento bigint) returns text
language sql stable set search_path = '' as $$
  select case
    when g.id is null then 'nao_encontrado'
    when g.cancelado_em is not null then 'ja_cancelado'
    when exists (
      select 1 from privado.pagamentos_da_assinatura d
      where d.salao_id = g.salao_id and d.id > g.id and d.cancelado_em is null
    ) then 'nao_e_o_ultimo'
    when g.registrado_em < now() - interval '24 hours' then 'prazo_vencido'
    when a.status is distinct from 'ativa' or a.vencimento is distinct from g.vencimento_novo then 'assinatura_mudou'
  end
  from (select p_pagamento as id) x
  left join privado.pagamentos_da_assinatura g on g.id = x.id
  left join privado.assinaturas a on a.salao_id = g.salao_id
$$;

create function public.admin_cancelar_pagamento(p_pagamento bigint) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_salao uuid;
  v_pagamento privado.pagamentos_da_assinatura;
  v_erro text;
  v_antes jsonb;
begin
  select g.salao_id into v_salao from privado.pagamentos_da_assinatura g where g.id = p_pagamento;
  if not privado.admin_liberado('admin_cancelar_pagamento', v_salao) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  if v_salao is null then
    raise exception 'nao_encontrado';
  end if;
  perform 1 from privado.assinaturas a where a.salao_id = v_salao for update;
  select g.* into v_pagamento from privado.pagamentos_da_assinatura g where g.id = p_pagamento for update;
  v_erro := privado.erro_ao_cancelar_pagamento(p_pagamento);
  if v_erro is not null then
    raise exception '%', v_erro;
  end if;
  v_antes := privado.assinatura_no_registro(v_salao);
  update privado.assinaturas
  set vencimento = v_pagamento.vencimento_anterior, status = v_pagamento.status_anterior,
    plano = v_pagamento.plano_anterior, preco = v_pagamento.preco_anterior, atualizada_em = now()
  where salao_id = v_salao;
  update privado.pagamentos_da_assinatura set cancelado_em = now(), cancelado_por = auth.uid() where id = p_pagamento;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'cancelar_pagamento', v_salao, s.slug,
    v_antes || jsonb_build_object('pagamento', jsonb_build_object('id', v_pagamento.id, 'valor', v_pagamento.valor,
      'pago_em', v_pagamento.pago_em, 'forma', v_pagamento.forma)),
    privado.assinatura_no_registro(v_salao) || jsonb_build_object('pagamento_cancelado', v_pagamento.id)
  from public.salao s where s.id = v_salao;
  return privado.situacao_do_salao(v_salao, now());
end;
$$;

create function public.minha_assinatura() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao uuid := privado.meu_salao();
  v_situacao jsonb;
begin
  if v_salao is null or not privado.sou_dono() then
    return null;
  end if;
  v_situacao := privado.situacao_do_salao(v_salao, now());
  if v_situacao is null then
    return null;
  end if;
  if v_situacao ->> 'status' = 'isenta' then
    return jsonb_build_object('status', 'isenta', 'fase', 'isenta');
  end if;
  return jsonb_build_object(
    'status', v_situacao -> 'status',
    'fase', v_situacao -> 'fase',
    'nome_do_plano', v_situacao -> 'nome_do_plano',
    'periodo', v_situacao -> 'periodo',
    'vencimento', v_situacao -> 'vencimento',
    'dias_para_vencer', v_situacao -> 'dias_para_vencer',
    'dias_de_atraso', v_situacao -> 'dias_de_atraso',
    'profissionais_agora', v_situacao -> 'profissionais_agora',
    'valor_da_proxima_cobranca', v_situacao -> 'valor_da_proxima_cobranca'
  );
end;
$$;

create or replace function privado.criar_salao(p_nome text, p_slug text, p_nome_do_dono text, p_email_do_dono text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_nome text := btrim(coalesce(p_nome, ''));
  v_slug text := btrim(coalesce(p_slug, ''));
  v_nome_do_dono text := btrim(coalesce(p_nome_do_dono, ''));
  v_email text := lower(btrim(coalesce(p_email_do_dono, '')));
  v_erro_do_link text;
  v_conta uuid;
  v_criada_em timestamptz;
  v_convidada_em timestamptz;
  v_salao_id uuid;
  v_dono_id bigint;
begin
  if char_length(v_nome) not between 2 and 80 then
    raise exception 'nome_do_salao_invalido';
  end if;
  if char_length(v_nome_do_dono) not between 2 and 80 then
    raise exception 'nome_do_dono_invalido';
  end if;
  v_erro_do_link := privado.link_livre(v_slug);
  if v_erro_do_link is not null then
    raise exception '%', v_erro_do_link;
  end if;
  select u.id, u.created_at, u.invited_at into v_conta, v_criada_em, v_convidada_em
  from auth.users u where lower(u.email) = v_email;
  if v_conta is null then
    raise exception 'conta_nao_encontrada';
  end if;
  if exists (select 1 from public.profissionais p where p.user_id = v_conta) then
    raise exception 'conta_ja_e_da_equipe';
  end if;
  if exists (select 1 from privado.codigos_da_conta k where k.conta = v_conta)
    or exists (select 1 from public.clientes c where c.user_id = v_conta) then
    raise exception 'conta_de_cliente';
  end if;
  if v_convidada_em is null then
    raise exception 'conta_sem_convite';
  end if;
  if v_criada_em < v_convidada_em - interval '5 minutes' then
    raise exception 'conta_criada_antes_do_convite';
  end if;

  begin
    insert into public.salao (slug, nome) values (v_slug, v_nome) returning id into v_salao_id;
  exception
    when check_violation then
      raise exception 'link_invalido';
    when unique_violation then
      raise exception 'link_em_uso';
  end;

  insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
  values (v_salao_id, v_conta, v_nome_do_dono, 'dono', true)
  returning id into v_dono_id;

  perform privado.criar_assinatura_de_teste(v_salao_id, now());

  return jsonb_build_object('salao_id', v_salao_id, 'slug', v_slug, 'dono_id', v_dono_id, 'link', '/' || v_slug);
end;
$$;

revoke all on function privado.registro_so_aceita_insercao() from public, anon, authenticated, service_role;
revoke all on function privado.profissionais_que_contam(uuid) from public, anon, authenticated, service_role;
revoke all on function privado.plano_para(integer) from public, anon, authenticated, service_role;
revoke all on function privado.preco_do_plano(text, text) from public, anon, authenticated, service_role;
revoke all on function privado.proximo_vencimento(date, text, integer) from public, anon, authenticated, service_role;
revoke all on function privado.calcular_situacao(text, date, date, boolean) from public, anon, authenticated, service_role;
revoke all on function privado.situacao_do_salao(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function privado.criar_assinatura_de_teste(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function privado.definir_planos(timestamptz) from public, anon, authenticated, service_role;
revoke all on function privado.admin_liberado(text, uuid) from public, anon, authenticated, service_role;
revoke all on function privado.assinatura_no_registro(uuid) from public, anon, authenticated, service_role;
revoke all on function privado.erro_ao_cancelar_pagamento(bigint) from public, anon, authenticated, service_role;
revoke all on function public.admin_saloes() from public, anon, authenticated, service_role;
revoke all on function public.admin_registrar_pagamento(uuid, numeric, date, text) from public, anon, authenticated, service_role;
revoke all on function public.admin_mudar_preco(uuid, numeric) from public, anon, authenticated, service_role;
revoke all on function public.admin_isentar(uuid, boolean, date) from public, anon, authenticated, service_role;
revoke all on function public.admin_estender_teste(uuid, integer) from public, anon, authenticated, service_role;
revoke all on function public.admin_mudar_periodo(uuid, text, numeric) from public, anon, authenticated, service_role;
revoke all on function public.admin_pagamentos(uuid) from public, anon, authenticated, service_role;
revoke all on function public.admin_cancelar_pagamento(bigint) from public, anon, authenticated, service_role;
revoke all on function public.minha_assinatura() from public, anon, authenticated, service_role;
grant execute on function public.admin_saloes() to authenticated;
grant execute on function public.admin_registrar_pagamento(uuid, numeric, date, text) to authenticated;
grant execute on function public.admin_mudar_preco(uuid, numeric) to authenticated;
grant execute on function public.admin_isentar(uuid, boolean, date) to authenticated;
grant execute on function public.admin_estender_teste(uuid, integer) to authenticated;
grant execute on function public.admin_mudar_periodo(uuid, text, numeric) to authenticated;
grant execute on function public.admin_pagamentos(uuid) to authenticated;
grant execute on function public.admin_cancelar_pagamento(bigint) to authenticated;
grant execute on function public.minha_assinatura() to authenticated;

select privado.criar_assinatura_de_teste(s.id, now()) from public.salao s order by s.criado_em;

select privado.definir_planos(now());

do $$
begin
  if to_regnamespace('cron') is null then
    raise notice 'Sem pg_cron: rode select privado.definir_planos(now()) todo dia, até ligar o pg_cron.';
    return;
  end if;
  perform cron.unschedule('definir-planos') where exists (select 1 from cron.job where jobname = 'definir-planos');
  perform cron.schedule('definir-planos', '5 3 * * *', $c$select privado.definir_planos(now())$c$);
end;
$$;

select s.slug, a.status, a.plano, a.periodo, a.preco, a.vencimento, a.teste_inicio
from privado.assinaturas a join public.salao s on s.id = a.salao_id
order by s.criado_em;
