begin;

do $$
begin
  if to_regclass('privado.assinaturas') is null
    or not exists (select 1 from information_schema.columns
                   where table_schema = 'public' and table_name = 'salao' and column_name = 'nome_curto') then
    raise exception 'Rode o 54 e o 55 antes do 56.';
  end if;
  if to_regclass('privado.marca') is not null then
    raise exception 'O 56 já rodou neste banco.';
  end if;
end;
$$;

create table privado.marca (
  id boolean primary key default true check (id),
  nome text not null check (char_length(nome) between 2 and 40 and nome = btrim(nome)),
  nome_da_equipe text not null check (char_length(nome_da_equipe) between 2 and 40 and nome_da_equipe = btrim(nome_da_equipe)),
  whatsapp_do_suporte text check (whatsapp_do_suporte ~ '^55[0-9]{10,11}$'),
  email_do_suporte text check (char_length(email_do_suporte) <= 254
    and email_do_suporte ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$'),
  mudado_em timestamptz not null default now()
);
alter table privado.marca enable row level security;
revoke all on privado.marca from public, anon, authenticated, service_role;
insert into privado.marca (nome, nome_da_equipe) values ('Marca Aí', 'Marca Aí Equipe');

alter table privado.registro_do_admin drop constraint registro_do_admin_origem_check;
alter table privado.registro_do_admin add constraint registro_do_admin_origem_check
  check (origem in ('api', 'sistema', 'sql_editor'));

alter table privado.assinaturas
  add column cancelada_em timestamptz,
  add column cancelada_por uuid,
  add constraint cancelamento_completo check ((cancelada_em is null) = (cancelada_por is null)),
  add column exclusao_pedida_em timestamptz,
  add column exclusao_pedida_por uuid,
  add column exclusao_em timestamptz,
  add constraint isenta_sem_cancelamento check (status <> 'isenta' or cancelada_em is null),
  add constraint exclusao_completa check (
    (exclusao_pedida_em is null and exclusao_pedida_por is null and exclusao_em is null)
    or (exclusao_pedida_em is not null and exclusao_pedida_por is not null and exclusao_em > exclusao_pedida_em)),
  add constraint isenta_sem_exclusao check (status <> 'isenta' or exclusao_pedida_em is null);

create table privado.saloes_excluidos (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  slug text not null,
  nome text not null,
  email_do_dono text,
  pagamentos jsonb not null default '[]'::jsonb,
  aceites jsonb not null default '[]'::jsonb,
  exclusao_pedida_em timestamptz not null,
  excluido_em timestamptz not null default now(),
  guardar_ate date not null
);
alter table privado.saloes_excluidos enable row level security;
revoke all on privado.saloes_excluidos from public, anon, authenticated, service_role;

create function privado.bloqueio_sem_inserir_nem_apagar() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'bloqueio_unico';
end;
$$;

create function privado.registrar_mudanca_do_bloqueio() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.bloqueio_ligado is distinct from old.bloqueio_ligado then
    new.mudado_em := now();
    insert into privado.registro_do_admin (conta, acao, antes, depois, origem)
    values (auth.uid(), case when new.bloqueio_ligado then 'ligar_bloqueio' else 'desligar_bloqueio' end,
      jsonb_build_object('bloqueio_ligado', old.bloqueio_ligado),
      jsonb_build_object('bloqueio_ligado', new.bloqueio_ligado),
      case when auth.uid() is null then 'sql_editor' else 'api' end);
  end if;
  return new;
end;
$$;

create trigger bloqueio_sem_inserir_nem_apagar before insert or delete on privado.bloqueio_das_assinaturas
  for each row execute function privado.bloqueio_sem_inserir_nem_apagar();
create trigger bloqueio_sem_esvaziar before truncate on privado.bloqueio_das_assinaturas
  for each statement execute function privado.bloqueio_sem_inserir_nem_apagar();
create trigger registrar_mudanca_do_bloqueio before update on privado.bloqueio_das_assinaturas
  for each row execute function privado.registrar_mudanca_do_bloqueio();

create function privado.trava_do_salao(p_salao uuid, p_agora timestamptz, p_dias integer) returns boolean
language sql stable as $$
  select coalesce((
    select case
      when a.status = 'isenta' then false
      when a.exclusao_pedida_em is not null then true
      when a.cancelada_em is null and not b.bloqueio_ligado then false
      else (
        select (a.cancelada_em is not null and (p_agora at time zone s.fuso_horario)::date > a.vencimento)
          or (b.bloqueio_ligado and (p_agora at time zone s.fuso_horario)::date - a.vencimento >= p_dias)
        from public.salao s where s.id = a.salao_id)
      end
    from privado.assinaturas a
    cross join privado.bloqueio_das_assinaturas b
    where a.salao_id = p_salao
  ), false)
$$;

create function privado.painel_bloqueado(p_salao uuid, p_agora timestamptz) returns boolean
language sql stable as $$
  select privado.trava_do_salao(p_salao, p_agora, 8)
$$;

create function privado.vitrine_fechada(p_salao uuid, p_agora timestamptz) returns boolean
language sql stable as $$
  select privado.trava_do_salao(p_salao, p_agora, 31)
$$;

create or replace function privado.meu_profissional() returns bigint
language sql stable security definer set search_path = '' as $$
  select p.id from public.profissionais p
  where p.user_id = auth.uid() and p.ativo and not privado.painel_bloqueado(p.salao_id, now())
$$;

create or replace function privado.meu_salao() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.salao_id from public.profissionais p
  where p.user_id = auth.uid() and p.ativo and not privado.painel_bloqueado(p.salao_id, now())
$$;

create or replace function privado.sou_dono() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profissionais p
    where p.user_id = auth.uid() and p.ativo and p.papel = 'dono' and not privado.painel_bloqueado(p.salao_id, now())
  )
$$;

create or replace function privado.clientes_que_vejo() returns setof bigint
language sql stable security definer set search_path = '' as $$
  with eu as materialized (
    select p.id, p.salao_id, p.papel = 'dono' as dono
    from public.profissionais p
    where p.user_id = auth.uid() and p.ativo and not privado.painel_bloqueado(p.salao_id, now())
  )
  select c.id
  from eu
  join public.clientes c on c.salao_id = eu.salao_id
  where eu.dono or c.criado_por_profissional_id = eu.id
  union
  select a.cliente_id
  from eu
  join public.agendamentos a on a.salao_id = eu.salao_id and a.profissional_id = eu.id
$$;

create or replace function privado.dono_que_pede(p_conta uuid) returns public.profissionais
language sql stable security definer set search_path = '' as $$
  select p.* from public.profissionais p
  where p_conta is not null and p.user_id = p_conta and p.ativo and p.papel = 'dono'
    and not privado.painel_bloqueado(p.salao_id, now())
$$;

create or replace function public.equipe_do_salao() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id,
      'nome', p.nome,
      'telefone', p.telefone,
      'papel', p.papel,
      'ativo', p.ativo,
      'acesso', case
        when p.user_id is null then 'sem_acesso'
        when privado.conta_usada(p.user_id) then 'ativo'
        else 'convite'
      end,
      'email', u.email,
      'convidado_em', (
        select max(c.criado_em) from privado.convites c
        where c.profissional_id = p.id and c.conta = p.user_id
      )
    ) order by p.ativo desc, p.nome, p.id)
    from public.profissionais p
    left join auth.users u on u.id = p.user_id
    where p.salao_id = (select privado.meu_salao())
  ), '[]'::jsonb);
end;
$$;

create or replace function public.aviso_do_fusivel() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('avisado_em', (
    select f.avisado_em from privado.avisos_do_fusivel f
    where (select privado.sou_dono()) and f.salao_id = (select privado.meu_salao()) and f.avisado_em > now() - interval '24 hours'
  ))
$$;

create function privado.dono_da_conta() returns public.profissionais
language sql stable security definer set search_path = '' as $$
  select p.* from public.profissionais p
  where auth.uid() is not null and p.user_id = auth.uid() and p.ativo and p.papel = 'dono'
$$;

create function privado.chamada_pela_api() returns boolean
language sql stable set search_path = '' as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role', '') <> ''
$$;

create function privado.conferir_vitrine_aberta() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (new.status <> 'agendado'
    or (new.inicio is not distinct from old.inicio and new.fim is not distinct from old.fim
      and new.profissional_id is not distinct from old.profissional_id and old.status = 'agendado')) then
    return new;
  end if;
  if privado.chamada_pela_api() and privado.vitrine_fechada(new.salao_id, now()) then
    raise exception 'agendamentos_pausados';
  end if;
  return new;
end;
$$;

create trigger conferir_vitrine_aberta before insert or update of inicio, fim, profissional_id, status on public.agendamentos
  for each row execute function privado.conferir_vitrine_aberta();

create function privado.conferir_vitrine_aberta_na_espera() returns trigger
language plpgsql set search_path = '' as $$
begin
  if privado.chamada_pela_api() and privado.vitrine_fechada(new.salao_id, now()) then
    raise exception 'agendamentos_pausados';
  end if;
  return new;
end;
$$;

create trigger conferir_vitrine_aberta_na_espera before insert on privado.lista_de_espera
  for each row execute function privado.conferir_vitrine_aberta_na_espera();

create function privado.conferir_painel_ao_ligar_avisos() returns trigger
language plpgsql set search_path = '' as $$
begin
  if privado.chamada_pela_api() and privado.painel_bloqueado(new.salao_id, now()) then
    raise exception 'sem_permissao';
  end if;
  return new;
end;
$$;

create trigger conferir_painel_ao_ligar_avisos before insert or update of profissional_id, conta on privado.aparelhos_da_equipe
  for each row execute function privado.conferir_painel_ao_ligar_avisos();

create or replace function privado.situacao_do_salao(p_salao uuid, p_agora timestamptz) returns jsonb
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
    || jsonb_build_object(
      'cancelada_em', a.cancelada_em,
      'exclusao_pedida_em', a.exclusao_pedida_em,
      'exclusao_em', a.exclusao_em,
      'cancelamento_encerrado', a.cancelada_em is not null and (p_agora at time zone s.fuso_horario)::date > a.vencimento,
      'bloqueia_painel', privado.painel_bloqueado(a.salao_id, p_agora),
      'fecha_vitrine', privado.vitrine_fechada(a.salao_id, p_agora))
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

create or replace function public.minha_assinatura() returns jsonb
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
    'valor_da_proxima_cobranca', v_situacao -> 'valor_da_proxima_cobranca',
    'bloqueio_ligado', v_situacao -> 'bloqueio_ligado',
    'cancelada_em', v_situacao -> 'cancelada_em',
    'exclusao_em', v_situacao -> 'exclusao_em',
    'whatsapp_do_suporte', (select m.whatsapp_do_suporte from privado.marca m),
    'email_do_suporte', (select m.email_do_suporte from privado.marca m)
  );
end;
$$;

create function public.situacao_do_painel() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_eu public.profissionais;
  v_situacao jsonb;
  v_marca privado.marca;
  v_resposta jsonb;
begin
  select p.* into v_eu from public.profissionais p where auth.uid() is not null and p.user_id = auth.uid() and p.ativo;
  if v_eu.id is null then
    return null;
  end if;
  if not privado.painel_bloqueado(v_eu.salao_id, now()) then
    return jsonb_build_object('bloqueado', false);
  end if;
  v_situacao := privado.situacao_do_salao(v_eu.salao_id, now());
  select m.* into v_marca from privado.marca m;
  v_resposta := jsonb_build_object(
    'bloqueado', true,
    'motivo', case
      when v_situacao ->> 'exclusao_em' is not null then 'exclusao'
      when (v_situacao ->> 'cancelamento_encerrado')::boolean then 'cancelada'
      else 'atraso' end,
    'dono', v_eu.papel = 'dono',
    'profissional_id', v_eu.id,
    'nome', v_eu.nome,
    'slug', (select s.slug from public.salao s where s.id = v_eu.salao_id),
    'marca', v_marca.nome,
    'whatsapp_do_suporte', v_marca.whatsapp_do_suporte,
    'email_do_suporte', v_marca.email_do_suporte
  );
  if v_eu.papel = 'dono' then
    v_resposta := v_resposta || jsonb_build_object(
      'vencimento', v_situacao -> 'vencimento',
      'dias_de_atraso', v_situacao -> 'dias_de_atraso',
      'valor_da_proxima_cobranca', v_situacao -> 'valor_da_proxima_cobranca',
      'vitrine_fechada', v_situacao -> 'fecha_vitrine',
      'cancelada_em', v_situacao -> 'cancelada_em',
      'exclusao_em', v_situacao -> 'exclusao_em'
    );
  end if;
  return v_resposta;
end;
$$;

create function public.agenda_do_painel_bloqueado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_eu public.profissionais;
  v_fuso text;
  v_ate timestamptz;
begin
  select p.* into v_eu from public.profissionais p where auth.uid() is not null and p.user_id = auth.uid() and p.ativo;
  if v_eu.id is null then
    raise exception 'sem_permissao';
  end if;
  if not privado.painel_bloqueado(v_eu.salao_id, now()) then
    return jsonb_build_object('agendamentos', '[]'::jsonb);
  end if;
  select s.fuso_horario into v_fuso from public.salao s where s.id = v_eu.salao_id;
  v_ate := (((now() at time zone v_fuso)::date + 31)::timestamp) at time zone v_fuso;
  return jsonb_build_object('agendamentos', coalesce((
    select jsonb_agg(jsonb_build_object(
      'inicio', l.inicio,
      'fim', l.fim,
      'cliente', l.cliente,
      'servicos', l.servicos,
      'profissional', l.profissional
    ) order by l.inicio, l.id)
    from (
      select a.id, a.inicio, a.fim,
        case when c.removido_em is not null then 'Cliente removido' else c.nome end as cliente,
        nullif(privado.servicos_do_agendamento(a.id), '') as servicos,
        p.nome as profissional
      from public.agendamentos a
      join public.clientes c on c.salao_id = a.salao_id and c.id = a.cliente_id
      join public.profissionais p on p.salao_id = a.salao_id and p.id = a.profissional_id
      where a.salao_id = v_eu.salao_id
        and a.status = 'agendado'
        and a.inicio >= now()
        and a.inicio < v_ate
        and (v_eu.papel = 'dono' or a.profissional_id = v_eu.id)
      order by a.inicio, a.id
      limit 500
    ) l
  ), '[]'::jsonb));
end;
$$;

create function public.cancelar_assinatura() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_da_conta();
  v_assinatura privado.assinaturas;
  v_antes jsonb;
begin
  if v_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = v_dono.salao_id for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if v_assinatura.status = 'isenta' then
    raise exception 'salao_isento';
  end if;
  if v_assinatura.cancelada_em is not null then
    raise exception 'ja_cancelada';
  end if;
  v_antes := privado.assinatura_no_registro(v_dono.salao_id);
  update privado.assinaturas
  set cancelada_em = now(), cancelada_por = auth.uid(), atualizada_em = now()
  where salao_id = v_dono.salao_id;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'dono_cancelou_assinatura', s.id, s.slug, v_antes, privado.assinatura_no_registro(s.id)
  from public.salao s where s.id = v_dono.salao_id;
  return jsonb_build_object('cancelada_em', now(), 'funciona_ate', v_assinatura.vencimento);
end;
$$;

create function public.reativar_assinatura() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_da_conta();
  v_assinatura privado.assinaturas;
  v_antes jsonb;
begin
  if v_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = v_dono.salao_id for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if v_assinatura.cancelada_em is null then
    raise exception 'nao_cancelada';
  end if;
  v_antes := privado.assinatura_no_registro(v_dono.salao_id);
  update privado.assinaturas
  set cancelada_em = null, cancelada_por = null, atualizada_em = now()
  where salao_id = v_dono.salao_id;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'dono_reativou_assinatura', s.id, s.slug, v_antes, privado.assinatura_no_registro(s.id)
  from public.salao s where s.id = v_dono.salao_id;
  return jsonb_build_object('cancelada_em', null, 'vencimento', v_assinatura.vencimento);
end;
$$;

create function public.exportar_dados_do_salao() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_da_conta();
  v_fuso text;
  v_clientes jsonb;
  v_agendamentos jsonb;
begin
  if v_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  perform 1 from public.salao s where s.id = v_dono.salao_id for update;
  if (select count(*) from privado.registro_do_admin r
      where r.salao_id = v_dono.salao_id and r.acao = 'dono_exportou_dados' and r.feito_em > now() - interval '1 day') >= 10 then
    raise exception 'exportacoes_demais';
  end if;
  select s.fuso_horario into v_fuso from public.salao s where s.id = v_dono.salao_id;
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', c.id,
      'nome', case when c.removido_em is null then c.nome else 'Cliente removido' end,
      'celular', case when c.removido_em is null then c.telefone end,
      'aniversario', case when c.removido_em is null and c.aniversario_dia is not null
        then lpad(c.aniversario_dia::text, 2, '0') || '/' || lpad(c.aniversario_mes::text, 2, '0') end,
      'observacoes', case when c.removido_em is null then c.observacoes end,
      'cadastrado_em', to_char(c.criado_em at time zone v_fuso, 'YYYY-MM-DD HH24:MI'),
      'removido', c.removido_em is not null
    ) order by c.id), '[]'::jsonb)
  into v_clientes
  from public.clientes c where c.salao_id = v_dono.salao_id;
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id,
      'inicio', to_char(a.inicio at time zone v_fuso, 'YYYY-MM-DD HH24:MI'),
      'fim', to_char(a.fim at time zone v_fuso, 'YYYY-MM-DD HH24:MI'),
      'status', a.status,
      'cliente_id', a.cliente_id,
      'cliente', case when c.removido_em is null then c.nome else 'Cliente removido' end,
      'profissional', p.nome,
      'servicos', (
        select string_agg(sv.nome || coalesce(' (' || v.nome || ')', ''), ', ' order by i.id)
        from public.agendamento_servicos i
        join public.servicos sv on sv.id = i.servico_id
        left join public.servico_variacoes v on v.id = i.variacao_id
        where i.salao_id = a.salao_id and i.agendamento_id = a.id),
      'valor_total', a.valor_total,
      'forma_de_pagamento', a.forma_pagamento,
      'forma_recebida', a.forma_recebida,
      'observacoes', case when c.removido_em is null then a.observacoes end,
      'marcado_em', to_char(a.criado_em at time zone v_fuso, 'YYYY-MM-DD HH24:MI')
    ) order by a.inicio, a.id), '[]'::jsonb)
  into v_agendamentos
  from public.agendamentos a
  join public.clientes c on c.id = a.cliente_id
  join public.profissionais p on p.id = a.profissional_id
  where a.salao_id = v_dono.salao_id;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, depois)
  select auth.uid(), 'dono_exportou_dados', s.id, s.slug,
    jsonb_build_object('clientes', jsonb_array_length(v_clientes), 'agendamentos', jsonb_array_length(v_agendamentos))
  from public.salao s where s.id = v_dono.salao_id;
  return jsonb_build_object('clientes', v_clientes, 'agendamentos', v_agendamentos);
end;
$$;

create function public.pedir_exclusao_do_salao(p_link text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_da_conta();
  v_jwt jsonb := coalesce(auth.jwt(), '{}'::jsonb);
  v_sessao uuid;
  v_assinatura privado.assinaturas;
  v_slug text;
  v_antes jsonb;
begin
  if v_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = v_dono.salao_id for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if v_assinatura.status = 'isenta' then
    raise exception 'salao_isento';
  end if;
  select s.slug into v_slug from public.salao s where s.id = v_dono.salao_id;
  if p_link is null or lower(btrim(p_link)) <> v_slug then
    raise exception 'confirmacao_invalida';
  end if;
  if coalesce(v_jwt ->> 'session_id', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_sessao := (v_jwt ->> 'session_id')::uuid;
  end if;
  if v_sessao is null or not exists (
    select 1 from auth.sessions s
    join auth.mfa_amr_claims m on m.session_id = s.id
    where s.id = v_sessao and s.user_id = auth.uid() and m.authentication_method = 'password'
      and coalesce(m.updated_at, m.created_at) > now() - interval '10 minutes'
  ) then
    raise exception 'senha_necessaria';
  end if;
  if v_assinatura.exclusao_pedida_em is not null then
    raise exception 'ja_pedida';
  end if;
  v_antes := privado.assinatura_no_registro(v_dono.salao_id);
  update privado.assinaturas
  set exclusao_pedida_em = now(), exclusao_pedida_por = auth.uid(), exclusao_em = now() + interval '30 days',
    atualizada_em = now()
  where salao_id = v_dono.salao_id;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  values (auth.uid(), 'dono_pediu_exclusao', v_dono.salao_id, v_slug, v_antes, privado.assinatura_no_registro(v_dono.salao_id));
  return jsonb_build_object('exclusao_em', now() + interval '30 days');
end;
$$;

create function public.desistir_da_exclusao() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_da_conta();
  v_assinatura privado.assinaturas;
  v_antes jsonb;
begin
  if v_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = v_dono.salao_id for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if v_assinatura.exclusao_pedida_em is null then
    raise exception 'nao_pedida';
  end if;
  if now() >= v_assinatura.exclusao_em then
    raise exception 'prazo_encerrado';
  end if;
  v_antes := privado.assinatura_no_registro(v_dono.salao_id);
  update privado.assinaturas
  set exclusao_pedida_em = null, exclusao_pedida_por = null, exclusao_em = null, atualizada_em = now()
  where salao_id = v_dono.salao_id;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'dono_desistiu_da_exclusao', s.id, s.slug, v_antes, privado.assinatura_no_registro(s.id)
  from public.salao s where s.id = v_dono.salao_id;
  return jsonb_build_object('exclusao_em', null);
end;
$$;

create function privado.excluir_saloes_vencidos(p_agora timestamptz, p_saloes uuid[] default null) returns integer
language plpgsql volatile set search_path = '' as $$
declare
  r record;
  v_salao public.salao;
  v_contagem jsonb;
  v_logins jsonb;
  v_total integer := 0;
  v_vencidos integer;
begin
  for r in
    select a.salao_id from privado.assinaturas a
    where a.exclusao_pedida_em is not null and a.exclusao_em <= p_agora and a.status <> 'isenta'
      and (p_saloes is null or a.salao_id = any (p_saloes))
    order by a.exclusao_em, a.salao_id
    for update of a skip locked
  loop
    if not exists (
      select 1 from privado.assinaturas a
      where a.salao_id = r.salao_id and a.exclusao_pedida_em is not null and a.exclusao_em <= p_agora and a.status <> 'isenta'
    ) then
      continue;
    end if;
    select s.* into v_salao from public.salao s where s.id = r.salao_id for update;
    v_contagem := jsonb_build_object(
      'clientes', (select count(*) from public.clientes c where c.salao_id = r.salao_id),
      'agendamentos', (select count(*) from public.agendamentos g where g.salao_id = r.salao_id),
      'profissionais', (select count(*) from public.profissionais p where p.salao_id = r.salao_id),
      'fotos', (select count(*) from public.fotos_da_galeria f where f.salao_id = r.salao_id));
    select coalesce(jsonb_agg(u.email order by u.email), '[]'::jsonb) into v_logins
    from public.profissionais p join auth.users u on u.id = p.user_id
    where p.salao_id = r.salao_id;
    insert into privado.saloes_excluidos (salao_id, slug, nome, email_do_dono, pagamentos, aceites,
      exclusao_pedida_em, excluido_em, guardar_ate)
    select v_salao.id, v_salao.slug, v_salao.nome,
      (select u.email from public.profissionais p join auth.users u on u.id = p.user_id
       where p.salao_id = r.salao_id and p.papel = 'dono' and p.ativo order by p.id limit 1),
      coalesce((select jsonb_agg(jsonb_build_object('valor', g.valor, 'pago_em', g.pago_em, 'forma', g.forma,
          'vencimento_anterior', g.vencimento_anterior, 'vencimento_novo', g.vencimento_novo,
          'registrado_em', g.registrado_em, 'cancelado_em', g.cancelado_em) order by g.id)
        from privado.pagamentos_da_assinatura g where g.salao_id = r.salao_id), '[]'::jsonb),
      coalesce((select jsonb_agg(jsonb_build_object('documento', k.documento, 'versao', k.versao, 'aceito_em', k.aceito_em,
          'conta', k.conta) order by k.aceito_em, k.documento)
        from privado.aceites k where k.salao_id = r.salao_id), '[]'::jsonb),
      a.exclusao_pedida_em, p_agora, (p_agora + interval '5 years')::date
    from privado.assinaturas a where a.salao_id = r.salao_id;
    delete from public.agendamentos g where g.salao_id = r.salao_id;
    delete from public.salao s where s.id = r.salao_id;
    insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, depois, origem)
    values (null, 'excluir_salao', v_salao.id, v_salao.slug,
      v_contagem || jsonb_build_object('logins_para_apagar_no_painel', v_logins,
        'foto_da_capa_para_apagar_no_storage', v_salao.foto_capa_url), 'sistema');
    v_total := v_total + 1;
  end loop;
  delete from privado.saloes_excluidos e
  where e.guardar_ate < (p_agora at time zone 'America/Sao_Paulo')::date
    and (p_saloes is null or e.salao_id = any (p_saloes));
  get diagnostics v_vencidos = row_count;
  if v_vencidos > 0 then
    insert into privado.registro_do_admin (conta, acao, depois, origem)
    values (null, 'apagar_guarda_vencida', jsonb_build_object('saloes', v_vencidos), 'sistema');
  end if;
  return v_total;
end;
$$;

create function public.admin_ligar_bloqueio(p_ligado boolean) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not privado.admin_liberado('admin_ligar_bloqueio', null) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  perform 1 from privado.bloqueio_das_assinaturas b for update;
  if p_ligado is null or p_ligado = (select b.bloqueio_ligado from privado.bloqueio_das_assinaturas b) then
    raise exception 'sem_mudanca';
  end if;
  update privado.bloqueio_das_assinaturas set bloqueio_ligado = p_ligado;
  return jsonb_build_object('bloqueio_ligado', p_ligado);
end;
$$;

create or replace function public.admin_saloes() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not privado.admin_liberado('admin_saloes', null) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  insert into privado.registro_do_admin (conta, acao) values (auth.uid(), 'admin_saloes');
  return jsonb_build_object(
    'bloqueio_ligado', (select b.bloqueio_ligado from privado.bloqueio_das_assinaturas b),
    'saloes', coalesce((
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

create or replace function public.admin_registrar_pagamento(p_salao uuid, p_valor numeric, p_pago_em date, p_forma text) returns jsonb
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
    preco = coalesce(preco_personalizado, privado.preco_do_plano(v_plano, periodo)),
    cancelada_em = null, cancelada_por = null, atualizada_em = now()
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

create or replace function public.vitrine(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_hoje date;
  v_avaliacoes jsonb;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;
  v_hoje := (now() at time zone v_salao.fuso_horario)::date;
  if v_salao.mostrar_avaliacoes then
    v_avaliacoes := privado.contar_avaliacoes_da_vitrine(v_salao.id);
    if (v_avaliacoes ->> 'total')::integer < privado.minimo_de_avaliacoes() then
      v_avaliacoes := null;
    end if;
  end if;

  return jsonb_build_object(
    'salao', jsonb_build_object(
      'id', v_salao.id,
      'nome', v_salao.nome,
      'descricao', v_salao.descricao,
      'foto_capa_url', v_salao.foto_capa_url,
      'endereco', v_salao.endereco,
      'telefone', v_salao.telefone,
      'whatsapp', v_salao.whatsapp,
      'intervalo_minutos', v_salao.intervalo_minutos,
      'antecedencia_minima_minutos', v_salao.antecedencia_minima_minutos,
      'cancelamento_minimo_minutos', v_salao.cancelamento_minimo_minutos,
      'prazo_para_agendar_dias', v_salao.prazo_para_agendar_dias,
      'pix_ativo', v_salao.pix_ativo,
      'pix_cobranca', case when v_salao.pix_ativo then v_salao.pix_cobranca end,
      'pix_sinal', case when v_salao.pix_ativo then v_salao.pix_sinal end,
      'fuso_horario', v_salao.fuso_horario,
      'lista_de_espera', v_salao.oferecer_lista_de_espera,
      'aceita_agendamentos', not privado.vitrine_fechada(v_salao.id, now())
    ),
    'profissionais', (
      select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nome', p.nome, 'foto_url', p.foto_url) order by p.id), '[]'::jsonb)
      from public.profissionais p
      where p.salao_id = v_salao.id and p.ativo
    ),
    'categorias', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'nome', c.nome, 'ordem', c.ordem) order by c.ordem, c.id), '[]'::jsonb)
      from public.categorias c
      where c.salao_id = v_salao.id
    ),
    'servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', s.id, 'categoria_id', s.categoria_id, 'nome', s.nome, 'descricao', s.descricao,
        'foto_url', s.foto_url, 'duracao_min', s.duracao_min, 'preco', s.preco,
        'tipo_preco', s.tipo_preco, 'ordem', s.ordem
      ) order by s.ordem, s.id), '[]'::jsonb)
      from public.servicos s
      where s.salao_id = v_salao.id and s.ativo
    ),
    'variacoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', v.id, 'servico_id', v.servico_id, 'nome', v.nome, 'preco', v.preco,
        'duracao_min', v.duracao_min, 'ordem', v.ordem
      ) order by v.servico_id, v.ordem, v.id), '[]'::jsonb)
      from public.servico_variacoes v
      join public.servicos s on s.id = v.servico_id
      where v.salao_id = v_salao.id and v.ativa and s.ativo
    ),
    'profissional_servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', ps.profissional_id, 'servico_id', ps.servico_id, 'preco', ps.preco
      ) order by ps.profissional_id, ps.servico_id), '[]'::jsonb)
      from public.profissional_servicos ps
      join public.profissionais p on p.id = ps.profissional_id
      join public.servicos s on s.id = ps.servico_id
      where ps.salao_id = v_salao.id and p.ativo and s.ativo
    ),
    'profissional_variacoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', pv.profissional_id, 'variacao_id', pv.variacao_id, 'preco', pv.preco
      ) order by pv.profissional_id, pv.variacao_id), '[]'::jsonb)
      from public.profissional_variacoes pv
      join public.profissionais p on p.id = pv.profissional_id
      join public.servico_variacoes v on v.id = pv.variacao_id
      join public.servicos s on s.id = v.servico_id
      where pv.salao_id = v_salao.id and p.ativo and v.ativa and s.ativo
    ),
    'horarios_trabalho', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', h.profissional_id, 'dia_semana', h.dia_semana, 'inicio', h.inicio, 'fim', h.fim
      ) order by h.profissional_id, h.dia_semana, h.inicio), '[]'::jsonb)
      from public.horarios_trabalho h
      join public.profissionais p on p.id = h.profissional_id
      where h.salao_id = v_salao.id and p.ativo
    ),
    'horarios_especiais', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', e.profissional_id, 'data', e.data, 'inicio', e.inicio, 'fim', e.fim
      ) order by e.data, e.profissional_id, e.inicio), '[]'::jsonb)
      from public.horarios_especiais e
      join public.profissionais p on p.id = e.profissional_id
      where e.salao_id = v_salao.id and p.ativo
        and e.data between v_hoje and v_hoje + 90
    ),
    'avaliacoes', v_avaliacoes,
    'mais_pedidos', (
      select coalesce(jsonb_agg(x.id order by x.posicao), '[]'::jsonb)
      from (
        select s.id, row_number() over (order by coalesce(c.vezes, 0) desc, s.ordem, s.id) as posicao
        from public.servicos s
        left join (
          select i.servico_id, count(*) as vezes
          from public.agendamento_servicos i
          join public.agendamentos a on a.salao_id = i.salao_id and a.id = i.agendamento_id
          where i.salao_id = v_salao.id
            and a.status <> 'cancelado'
            and a.inicio >= now() - interval '90 days'
          group by i.servico_id
        ) c on c.servico_id = s.id
        where s.salao_id = v_salao.id and s.ativo
        order by posicao
        limit 4
      ) x
    )
  );
end;
$$;

revoke all on function privado.bloqueio_sem_inserir_nem_apagar() from public, anon, authenticated, service_role;
revoke all on function privado.registrar_mudanca_do_bloqueio() from public, anon, authenticated, service_role;
revoke all on function privado.trava_do_salao(uuid, timestamptz, integer) from public, anon, authenticated, service_role;
revoke all on function privado.painel_bloqueado(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function privado.vitrine_fechada(uuid, timestamptz) from public, anon, authenticated, service_role;
revoke all on function privado.dono_da_conta() from public, anon, authenticated, service_role;
revoke all on function privado.chamada_pela_api() from public, anon, authenticated, service_role;
revoke all on function privado.conferir_vitrine_aberta() from public, anon, authenticated, service_role;
revoke all on function privado.conferir_vitrine_aberta_na_espera() from public, anon, authenticated, service_role;
revoke all on function privado.conferir_painel_ao_ligar_avisos() from public, anon, authenticated, service_role;
revoke all on function public.situacao_do_painel() from public, anon, authenticated, service_role;
revoke all on function public.agenda_do_painel_bloqueado() from public, anon, authenticated, service_role;
revoke all on function public.cancelar_assinatura() from public, anon, authenticated, service_role;
revoke all on function public.reativar_assinatura() from public, anon, authenticated, service_role;
revoke all on function public.pedir_exclusao_do_salao(text) from public, anon, authenticated, service_role;
revoke all on function public.desistir_da_exclusao() from public, anon, authenticated, service_role;
revoke all on function privado.excluir_saloes_vencidos(timestamptz, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.exportar_dados_do_salao() from public, anon, authenticated, service_role;
revoke all on function public.admin_ligar_bloqueio(boolean) from public, anon, authenticated, service_role;
grant execute on function public.situacao_do_painel() to authenticated;
grant execute on function public.agenda_do_painel_bloqueado() to authenticated;
grant execute on function public.cancelar_assinatura() to authenticated;
grant execute on function public.reativar_assinatura() to authenticated;
grant execute on function public.pedir_exclusao_do_salao(text) to authenticated;
grant execute on function public.desistir_da_exclusao() to authenticated;
grant execute on function public.exportar_dados_do_salao() to authenticated;
grant execute on function public.admin_ligar_bloqueio(boolean) to authenticated;

do $c$
begin
  if to_regnamespace('cron') is null then
    raise notice 'Sem pg_cron: rode select privado.excluir_saloes_vencidos(now()) todo dia, até ligar o pg_cron.';
    return;
  end if;
  perform cron.unschedule('excluir-saloes') where exists (select 1 from cron.job where jobname = 'excluir-saloes');
  perform cron.schedule('excluir-saloes', '20 3 * * *', $j$select privado.excluir_saloes_vencidos(now())$j$);
end;
$c$;

commit;

select b.bloqueio_ligado, m.nome, m.nome_da_equipe,
  m.whatsapp_do_suporte is not null as tem_whatsapp_do_suporte, m.email_do_suporte is not null as tem_email_do_suporte
from privado.bloqueio_das_assinaturas b cross join privado.marca m;
