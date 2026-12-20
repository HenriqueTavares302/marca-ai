begin;

do $$
begin
  if to_regclass('privado.links_do_horario') is null then
    raise exception 'Rode o 59 antes do 60.';
  end if;
  if to_regclass('privado.cobrancas_do_asaas') is not null then
    raise exception 'O 60 já rodou neste banco.';
  end if;
  if not exists (
    select 1 from pg_constraint c
    where c.conrelid = 'privado.registro_do_admin'::regclass and c.conname = 'registro_do_admin_origem_check'
  ) or not exists (
    select 1 from pg_constraint c
    where c.conrelid = 'privado.pagamentos_da_assinatura'::regclass and c.conname = 'cancelamento_completo'
  ) then
    raise exception 'Não achei as regras do registro e dos pagamentos que o 60 troca.';
  end if;
end;
$$;

alter table privado.registro_do_admin drop constraint registro_do_admin_origem_check;
alter table privado.registro_do_admin add constraint registro_do_admin_origem_check
  check (origem in ('api', 'sistema', 'sql_editor', 'asaas'));

create table privado.cobranca_pelo_asaas (
  id boolean primary key default true check (id),
  ligada boolean not null default false,
  ambiente text not null default 'sandbox' check (ambiente in ('sandbox', 'producao')),
  mudado_em timestamptz not null default now()
);
alter table privado.cobranca_pelo_asaas enable row level security;
revoke all on privado.cobranca_pelo_asaas from public, anon, authenticated, service_role;
insert into privado.cobranca_pelo_asaas (ligada) values (false);

create function privado.documento_valido(p_documento text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare
  v_soma integer;
  v_digito integer;
  v_tamanho integer;
  v_pesos integer[] := array[6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
begin
  if p_documento ~ '^[0-9]{11}$' then
    if p_documento ~ '^(.)\1{10}$' then
      return false;
    end if;
    for d in 1..2 loop
      v_tamanho := 8 + d;
      v_soma := 0;
      for i in 1..v_tamanho loop
        v_soma := v_soma + substr(p_documento, i, 1)::integer * (v_tamanho + 2 - i);
      end loop;
      v_digito := (v_soma * 10) % 11 % 10;
      if v_digito <> substr(p_documento, v_tamanho + 1, 1)::integer then
        return false;
      end if;
    end loop;
    return true;
  end if;
  if p_documento ~ '^[0-9A-Z]{12}[0-9]{2}$' then
    if p_documento ~ '^(.)\1{13}$' then
      return false;
    end if;
    for d in 1..2 loop
      v_tamanho := 11 + d;
      v_soma := 0;
      for i in 1..v_tamanho loop
        v_soma := v_soma + (ascii(substr(p_documento, i, 1)) - 48) * v_pesos[i + 13 - v_tamanho];
      end loop;
      v_digito := case when v_soma % 11 < 2 then 0 else 11 - v_soma % 11 end;
      if v_digito <> substr(p_documento, v_tamanho + 1, 1)::integer then
        return false;
      end if;
    end loop;
    return true;
  end if;
  return false;
end;
$$;

create function privado.documento_mascarado(p_tipo text, p_documento text) returns text
language sql immutable set search_path = '' as $$
  select case p_tipo
    when 'cpf' then '***.' || substr(p_documento, 4, 3) || '.' || substr(p_documento, 7, 3) || '-**'
    when 'cnpj' then '**.' || substr(p_documento, 3, 3) || '.' || substr(p_documento, 6, 3) || '/' || substr(p_documento, 9, 4) || '-**'
  end
$$;

create table privado.dados_de_cobranca (
  salao_id uuid primary key references public.salao (id) on delete cascade,
  tipo text not null check (tipo in ('cpf', 'cnpj')),
  documento text not null,
  nome text not null check (char_length(nome) between 2 and 100 and nome = btrim(nome) and nome !~ '[[:cntrl:]]'),
  versao integer not null default 1 check (versao >= 1),
  asaas_cliente text check (asaas_cliente ~ '^cus_[A-Za-z0-9_-]{1,60}$'),
  ambiente_do_cliente text check (ambiente_do_cliente in ('sandbox', 'producao')),
  enviada_a_versao integer,
  informado_por uuid not null,
  informado_em timestamptz not null default now(),
  constraint documento_do_tipo check (
    (tipo = 'cpf' and documento ~ '^[0-9]{11}$') or (tipo = 'cnpj' and documento ~ '^[0-9A-Z]{12}[0-9]{2}$')),
  constraint documento_conferido check (privado.documento_valido(documento)),
  constraint cliente_com_ambiente check ((asaas_cliente is null) = (ambiente_do_cliente is null))
);
alter table privado.dados_de_cobranca enable row level security;
revoke all on privado.dados_de_cobranca from public, anon, authenticated, service_role;

create table privado.cobrancas_do_asaas (
  id uuid primary key default gen_random_uuid(),
  salao_id uuid not null references public.salao (id) on delete cascade,
  ambiente text not null check (ambiente in ('sandbox', 'producao')),
  asaas_id text unique check (asaas_id ~ '^pay_[A-Za-z0-9_-]{1,60}$'),
  asaas_cliente text check (asaas_cliente ~ '^cus_[A-Za-z0-9_-]{1,60}$'),
  vencimento_referente date not null,
  periodo text not null check (periodo in ('mensal', 'anual')),
  plano text not null references privado.planos (codigo),
  valor numeric(10,2) not null check (valor > 0 and valor <= 100000),
  vence_em date not null,
  status text not null default 'criando'
    check (status in ('criando', 'pendente', 'vencida', 'cancelando', 'cancelada', 'paga', 'estornada', 'falhou')),
  pix_copia_e_cola text check (char_length(pix_copia_e_cola) between 20 and 1000 and pix_copia_e_cola !~ '[[:cntrl:]]'),
  pix_vence_em timestamptz,
  boleto_url text check (char_length(boleto_url) <= 300),
  fatura_url text check (char_length(fatura_url) <= 300),
  linha_digitavel text check (linha_digitavel ~ '^[0-9]{44,48}$'),
  paga_em date,
  forma text check (forma in ('pix', 'boleto')),
  valor_pago numeric(10,2) check (valor_pago > 0 and valor_pago <= 100000),
  aplicada boolean,
  ultimo_erro text check (char_length(ultimo_erro) <= 200),
  criada_em timestamptz not null default now(),
  atualizada_em timestamptz not null default now(),
  conferida_em timestamptz,
  falhas integer not null default 0 check (falhas between 0 and 1000),
  constraint links_do_ambiente check (
    (boleto_url is null or boleto_url ~ case ambiente
      when 'sandbox' then '^https://sandbox\.asaas\.com/[A-Za-z0-9/_.?=&-]*$'
      else '^https://(www\.)?asaas\.com/[A-Za-z0-9/_.?=&-]*$' end)
    and (fatura_url is null or fatura_url ~ case ambiente
      when 'sandbox' then '^https://sandbox\.asaas\.com/[A-Za-z0-9/_.?=&-]*$'
      else '^https://(www\.)?asaas\.com/[A-Za-z0-9/_.?=&-]*$' end)),
  constraint paga_completa check (
    (status in ('paga', 'estornada')) = (paga_em is not null and forma is not null and valor_pago is not null and aplicada is not null)),
  constraint aberta_com_id check (status not in ('pendente', 'vencida', 'paga', 'estornada')
    or (asaas_id is not null and asaas_cliente is not null))
);
create unique index cobranca_aberta_por_salao on privado.cobrancas_do_asaas (salao_id)
  where status in ('criando', 'pendente', 'vencida');
create index cobrancas_do_asaas_do_salao on privado.cobrancas_do_asaas (salao_id, criada_em desc);
alter table privado.cobrancas_do_asaas enable row level security;
revoke all on privado.cobrancas_do_asaas from public, anon, authenticated, service_role;

create table privado.eventos_do_asaas (
  evento_id text primary key check (evento_id ~ '^[A-Za-z0-9_&.:-]{1,120}$'),
  tipo text not null check (tipo ~ '^[A-Z_]{3,60}$'),
  ambiente text not null check (ambiente in ('sandbox', 'producao')),
  asaas_id text check (char_length(asaas_id) <= 60),
  resultado text not null default 'recebido' check (char_length(resultado) <= 40),
  recebido_em timestamptz not null default now()
);
create index eventos_do_asaas_por_data on privado.eventos_do_asaas (recebido_em);
alter table privado.eventos_do_asaas enable row level security;
revoke all on privado.eventos_do_asaas from public, anon, authenticated, service_role;

create table privado.avisos_do_asaas (
  id bigint generated always as identity primary key,
  tipo text not null check (tipo in ('chave_vai_vencer', 'chave_parou', 'chave_recusada', 'estorno', 'estorno_parcial',
    'contestacao', 'pagamento_sem_uso', 'valor_diferente', 'baixa_manual_no_asaas', 'falha_ao_gerar', 'cobranca_restaurada',
    'cobranca_desconhecida', 'cobranca_nao_confere')),
  salao_id uuid references public.salao (id) on delete set null,
  salao_slug text,
  cobranca_id uuid references privado.cobrancas_do_asaas (id) on delete set null,
  detalhe jsonb not null default '{}'::jsonb,
  criado_em timestamptz not null default now(),
  resolvido_em timestamptz,
  resolvido_por uuid,
  constraint resolucao_completa check ((resolvido_em is null) = (resolvido_por is null))
);
create index avisos_do_asaas_abertos on privado.avisos_do_asaas (criado_em desc) where resolvido_em is null;
alter table privado.avisos_do_asaas enable row level security;
revoke all on privado.avisos_do_asaas from public, anon, authenticated, service_role;

create table privado.pendencias_do_asaas (
  id bigint generated always as identity primary key,
  tipo text not null check (tipo in ('cancelar_cobranca', 'apagar_cliente')),
  ambiente text not null check (ambiente in ('sandbox', 'producao')),
  asaas_id text not null check (asaas_id ~ '^(pay|cus)_[A-Za-z0-9_-]{1,60}$'),
  criada_em timestamptz not null default now(),
  feita_em timestamptz,
  tentativas integer not null default 0 check (tentativas >= 0),
  ultimo_erro text check (char_length(ultimo_erro) <= 200),
  constraint pendencia_unica unique (tipo, asaas_id)
);
alter table privado.pendencias_do_asaas enable row level security;
revoke all on privado.pendencias_do_asaas from public, anon, authenticated, service_role;

alter table privado.pagamentos_da_assinatura
  add column origem text not null default 'admin' check (origem in ('admin', 'asaas')),
  add column cobranca_id uuid unique references privado.cobrancas_do_asaas (id) on delete set null;
alter table privado.pagamentos_da_assinatura drop constraint cancelamento_completo;
alter table privado.pagamentos_da_assinatura add constraint cancelamento_completo
  check (cancelado_por is null or cancelado_em is not null);

create function privado.interruptor_sem_inserir_nem_apagar() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'interruptor_unico';
end;
$$;

create function privado.registrar_mudanca_da_cobranca() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.ambiente is distinct from old.ambiente and exists (
    select 1 from privado.cobrancas_do_asaas c where c.status in ('criando', 'pendente', 'vencida', 'cancelando')
  ) then
    raise exception 'cobrancas_abertas';
  end if;
  if new.ligada is distinct from old.ligada or new.ambiente is distinct from old.ambiente then
    new.mudado_em := now();
    insert into privado.registro_do_admin (conta, acao, antes, depois, origem)
    values (auth.uid(),
      case when new.ligada and not old.ligada then 'ligar_cobranca'
        when old.ligada and not new.ligada then 'desligar_cobranca'
        else 'mudar_ambiente_da_cobranca' end,
      jsonb_build_object('ligada', old.ligada, 'ambiente', old.ambiente),
      jsonb_build_object('ligada', new.ligada, 'ambiente', new.ambiente),
      case when auth.uid() is null then 'sql_editor' else 'api' end);
  end if;
  return new;
end;
$$;

create trigger interruptor_sem_inserir_nem_apagar before insert or delete on privado.cobranca_pelo_asaas
  for each row execute function privado.interruptor_sem_inserir_nem_apagar();
create trigger interruptor_sem_esvaziar before truncate on privado.cobranca_pelo_asaas
  for each statement execute function privado.interruptor_sem_inserir_nem_apagar();
create trigger registrar_mudanca_da_cobranca before update on privado.cobranca_pelo_asaas
  for each row execute function privado.registrar_mudanca_da_cobranca();

create function privado.cobranca_ligada(p_ambiente text) returns boolean
language sql stable set search_path = '' as $$
  select coalesce((
    select c.ligada and (p_ambiente is null or c.ambiente = p_ambiente) from privado.cobranca_pelo_asaas c
  ), false)
$$;

create function privado.registrar_do_asaas(p_acao text, p_salao uuid, p_antes jsonb, p_depois jsonb) returns void
language sql volatile set search_path = '' as $$
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois, origem)
  values (null, p_acao, p_salao, (select s.slug from public.salao s where s.id = p_salao), p_antes, p_depois, 'asaas')
$$;

create function privado.avisar_admin_do_asaas(p_tipo text, p_salao uuid, p_cobranca uuid, p_detalhe jsonb) returns void
language sql volatile set search_path = '' as $$
  insert into privado.avisos_do_asaas (tipo, salao_id, salao_slug, cobranca_id, detalhe)
  values (p_tipo, p_salao, (select s.slug from public.salao s where s.id = p_salao), p_cobranca, coalesce(p_detalhe, '{}'::jsonb))
$$;

create function privado.cancelar_cobranca_aberta(p_salao uuid, p_motivo text) returns void
language plpgsql volatile set search_path = '' as $$
declare
  r record;
begin
  for r in
    select c.id, c.asaas_id, c.ambiente, c.status, c.vencimento_referente
    from privado.cobrancas_do_asaas c
    where c.salao_id = p_salao and c.status in ('criando', 'pendente', 'vencida')
    for update
  loop
    update privado.cobrancas_do_asaas set status = 'cancelando', atualizada_em = now() where id = r.id;
    if r.asaas_id is not null then
      insert into privado.pendencias_do_asaas (tipo, ambiente, asaas_id)
      values ('cancelar_cobranca', r.ambiente, r.asaas_id)
      on conflict (tipo, asaas_id) do nothing;
    end if;
    perform privado.registrar_do_asaas('asaas_cancelar_cobranca', p_salao,
      jsonb_build_object('cobranca', r.id, 'status', r.status, 'vencimento_referente', r.vencimento_referente),
      jsonb_build_object('status', 'cancelando', 'motivo', p_motivo));
  end loop;
end;
$$;

create function privado.cobranca_segue_a_assinatura() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.vencimento is distinct from old.vencimento
    or new.status is distinct from old.status
    or new.periodo is distinct from old.periodo
    or new.preco_personalizado is distinct from old.preco_personalizado
    or new.cancelada_em is distinct from old.cancelada_em
    or new.exclusao_pedida_em is distinct from old.exclusao_pedida_em then
    perform privado.cancelar_cobranca_aberta(new.salao_id, 'assinatura_mudou');
  end if;
  return null;
end;
$$;

create trigger cobranca_segue_a_assinatura after update on privado.assinaturas
  for each row execute function privado.cobranca_segue_a_assinatura();

create function privado.asaas_ao_apagar_cliente() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.asaas_cliente is not null then
    insert into privado.pendencias_do_asaas (tipo, ambiente, asaas_id)
    values ('apagar_cliente', old.ambiente_do_cliente, old.asaas_cliente)
    on conflict (tipo, asaas_id) do nothing;
  end if;
  return old;
end;
$$;

create trigger asaas_ao_apagar_cliente before delete on privado.dados_de_cobranca
  for each row execute function privado.asaas_ao_apagar_cliente();

create function privado.asaas_ao_apagar_cobranca() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.asaas_id is not null and old.status in ('criando', 'pendente', 'vencida', 'cancelando') then
    insert into privado.pendencias_do_asaas (tipo, ambiente, asaas_id)
    values ('cancelar_cobranca', old.ambiente, old.asaas_id)
    on conflict (tipo, asaas_id) do nothing;
  end if;
  return old;
end;
$$;

create trigger asaas_ao_apagar_cobranca before delete on privado.cobrancas_do_asaas
  for each row execute function privado.asaas_ao_apagar_cobranca();

create function privado.assinatura_das_cobrancas(p_chave text, p_horario bigint, p_nonce text, p_corpo text) returns text
language sql immutable set search_path = '' as $$
  select encode(
    extensions.hmac(
      convert_to(
        'marca-ai-cobrancas.v1.' || p_horario::text || '.' || p_nonce || '.'
          || encode(extensions.digest(convert_to(p_corpo, 'UTF8'), 'sha256'), 'hex'),
        'UTF8'
      ),
      convert_to(p_chave, 'UTF8'),
      'sha256'
    ),
    'hex'
  )
$$;

create function privado.pedir_cobrancas(p_corpo jsonb, p_prazo integer) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_chave text;
  v_url text;
  v_horario bigint := floor(extract(epoch from clock_timestamp()))::bigint;
  v_nonce text := encode(extensions.gen_random_bytes(16), 'hex');
begin
  select decrypted_secret into v_chave from vault.decrypted_secrets where name = 'cobrancas_chave';
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'cobrancas_url';
  if v_chave is null or char_length(v_chave) < 32 or v_url is null then
    raise exception 'configuracao_incompleta';
  end if;
  return net.http_post(
    url := v_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cobrancas-horario', v_horario::text,
      'x-cobrancas-nonce', v_nonce,
      'x-cobrancas-assinatura', privado.assinatura_das_cobrancas(v_chave, v_horario, v_nonce, p_corpo::text)
    ),
    body := p_corpo,
    timeout_milliseconds := p_prazo
  );
end;
$$;

create function privado.chamar_cobrancas(p_salao uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not privado.cobranca_ligada(null) then
    return;
  end if;
  begin
    perform privado.pedir_cobrancas(jsonb_build_object('salao', p_salao), 10000);
  exception when others then
    null;
  end;
end;
$$;

create function public.minha_cobranca() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_da_conta();
  v_dados privado.dados_de_cobranca;
  v_cobranca privado.cobrancas_do_asaas;
begin
  if v_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  select d.* into v_dados from privado.dados_de_cobranca d where d.salao_id = v_dono.salao_id;
  select c.* into v_cobranca from privado.cobrancas_do_asaas c
  where c.salao_id = v_dono.salao_id
    and (c.status in ('pendente', 'vencida') or (c.status = 'paga' and c.atualizada_em > now() - interval '40 days'))
  order by (c.status in ('pendente', 'vencida')) desc, c.criada_em desc
  limit 1;
  return jsonb_build_object(
    'cobranca_ligada', privado.cobranca_ligada(null),
    'dados', case when v_dados.salao_id is null then null else jsonb_build_object(
      'tipo', v_dados.tipo,
      'documento', privado.documento_mascarado(v_dados.tipo, v_dados.documento),
      'nome', v_dados.nome) end,
    'gerando', exists (select 1 from privado.cobrancas_do_asaas c where c.salao_id = v_dono.salao_id and c.status = 'criando'),
    'cobranca', case when v_cobranca.id is null then null else jsonb_build_object(
      'status', v_cobranca.status,
      'valor', v_cobranca.valor,
      'periodo', v_cobranca.periodo,
      'vence_em', v_cobranca.vence_em,
      'vencimento_referente', v_cobranca.vencimento_referente,
      'pix_copia_e_cola', v_cobranca.pix_copia_e_cola,
      'pix_vence_em', v_cobranca.pix_vence_em,
      'boleto_url', v_cobranca.boleto_url,
      'fatura_url', v_cobranca.fatura_url,
      'linha_digitavel', v_cobranca.linha_digitavel,
      'paga_em', v_cobranca.paga_em,
      'forma', v_cobranca.forma) end
  );
end;
$$;

create function public.salvar_dados_de_cobranca(p_documento text, p_nome text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_da_conta();
  v_documento text := upper(regexp_replace(coalesce(p_documento, ''), '[[:space:]./-]', '', 'g'));
  v_nome text := btrim(regexp_replace(coalesce(p_nome, ''), '[[:space:]]+', ' ', 'g'));
  v_tipo text;
  v_status text;
  v_antes privado.dados_de_cobranca;
begin
  if v_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  if not privado.cobranca_ligada(null) then
    raise exception 'cobranca_desligada';
  end if;
  select a.status into v_status from privado.assinaturas a where a.salao_id = v_dono.salao_id for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;
  if v_status = 'isenta' then
    raise exception 'salao_isento';
  end if;
  if (select count(*) from privado.registro_do_admin r
      where r.salao_id = v_dono.salao_id and r.acao = 'dono_salvou_dados_de_cobranca'
        and r.feito_em > now() - interval '1 day') >= 10 then
    raise exception 'mudancas_demais';
  end if;
  v_tipo := case when v_documento ~ '^[0-9]{11}$' then 'cpf' when v_documento ~ '^[0-9A-Z]{12}[0-9]{2}$' then 'cnpj' end;
  if v_tipo is null or not privado.documento_valido(v_documento) then
    raise exception 'documento_invalido';
  end if;
  if char_length(v_nome) not between 2 and 100 or v_nome ~ '[[:cntrl:]]' then
    raise exception 'nome_invalido';
  end if;
  select d.* into v_antes from privado.dados_de_cobranca d where d.salao_id = v_dono.salao_id for update;
  if v_antes.salao_id is not null and v_antes.documento = v_documento and v_antes.nome = v_nome then
    raise exception 'sem_mudanca';
  end if;
  insert into privado.dados_de_cobranca (salao_id, tipo, documento, nome, informado_por)
  values (v_dono.salao_id, v_tipo, v_documento, v_nome, auth.uid())
  on conflict (salao_id) do update
  set tipo = excluded.tipo, documento = excluded.documento, nome = excluded.nome,
    versao = privado.dados_de_cobranca.versao + 1, informado_por = excluded.informado_por, informado_em = now();
  if v_antes.salao_id is not null then
    perform privado.cancelar_cobranca_aberta(v_dono.salao_id, 'dados_de_cobranca_mudaram');
  end if;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  select auth.uid(), 'dono_salvou_dados_de_cobranca', s.id, s.slug,
    case when v_antes.salao_id is not null then jsonb_build_object('tipo', v_antes.tipo,
      'documento', privado.documento_mascarado(v_antes.tipo, v_antes.documento)) end,
    jsonb_build_object('tipo', v_tipo, 'documento', privado.documento_mascarado(v_tipo, v_documento))
  from public.salao s where s.id = v_dono.salao_id;
  perform privado.chamar_cobrancas(v_dono.salao_id);
  return public.minha_cobranca();
end;
$$;

create function public.asaas_reservar_cobrancas(p_ambiente text, p_salao uuid, p_limite integer) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  r record;
  v_id uuid;
  v_ids uuid[] := '{}';
  v_lista jsonb := '[]'::jsonb;
  v_limite integer := greatest(least(coalesce(p_limite, 20), 50), 1);
  v_marca text := (select m.nome from privado.marca m);
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  if not privado.cobranca_ligada(p_ambiente) then
    return jsonb_build_object('ligada', false, 'cobrancas', '[]'::jsonb);
  end if;
  for r in
    select a.salao_id, a.vencimento, a.periodo, a.dia_do_vencimento, a.plano_da_proxima_cobranca as plano,
      coalesce(a.preco_personalizado, privado.preco_do_plano(a.plano_da_proxima_cobranca, a.periodo)) as valor,
      (now() at time zone s.fuso_horario)::date as hoje, s.nome as salao_nome
    from privado.assinaturas a
    join public.salao s on s.id = a.salao_id
    join privado.dados_de_cobranca d on d.salao_id = a.salao_id
    where a.status in ('teste', 'ativa')
      and a.cancelada_em is null
      and a.exclusao_pedida_em is null
      and a.contado_para = a.vencimento
      and a.plano_da_proxima_cobranca is not null
      and (now() at time zone s.fuso_horario)::date >= a.vencimento - 7
      and (p_salao is null or a.salao_id = p_salao)
      and not exists (
        select 1 from privado.cobrancas_do_asaas c
        where c.salao_id = a.salao_id
          and (c.status in ('criando', 'pendente', 'vencida')
            or (c.vencimento_referente = a.vencimento and c.status in ('paga', 'estornada'))))
      and not exists (
        select 1 from privado.cobrancas_do_asaas c
        where c.salao_id = a.salao_id and c.vencimento_referente = a.vencimento and c.status = 'falhou'
          and (c.atualizada_em > now() - interval '1 hour' or c.falhas >= 5))
    order by a.vencimento, a.salao_id
    limit v_limite
    for update of a skip locked
  loop
    v_id := null;
    update privado.cobrancas_do_asaas c
    set status = 'criando', plano = r.plano, periodo = r.periodo, valor = r.valor,
      vence_em = greatest(r.vencimento, r.hoje), atualizada_em = now()
    where c.id = (
      select x.id from privado.cobrancas_do_asaas x
      where x.salao_id = r.salao_id and x.vencimento_referente = r.vencimento and x.status = 'falhou'
        and x.ambiente = p_ambiente and x.asaas_id is null
      order by x.criada_em desc
      limit 1)
    returning c.id into v_id;
    if v_id is not null then
      v_ids := v_ids || v_id;
      perform privado.registrar_do_asaas('asaas_reabrir_cobranca', r.salao_id,
        jsonb_build_object('cobranca', v_id, 'status', 'falhou'),
        jsonb_build_object('cobranca', v_id, 'status', 'criando', 'valor', r.valor, 'vencimento_referente', r.vencimento,
          'plano', r.plano, 'periodo', r.periodo));
      continue;
    end if;
    insert into privado.cobrancas_do_asaas (salao_id, ambiente, vencimento_referente, periodo, plano, valor, vence_em)
    values (r.salao_id, p_ambiente, r.vencimento, r.periodo, r.plano, r.valor, greatest(r.vencimento, r.hoje))
    on conflict do nothing
    returning id into v_id;
    if v_id is not null then
      v_ids := v_ids || v_id;
      perform privado.registrar_do_asaas('asaas_reservar_cobranca', r.salao_id, null,
        jsonb_build_object('cobranca', v_id, 'valor', r.valor, 'vencimento_referente', r.vencimento, 'plano', r.plano,
          'periodo', r.periodo));
    end if;
  end loop;
  with paradas as (
    select x.id from privado.cobrancas_do_asaas x
    where x.status = 'criando' and x.ambiente = p_ambiente
      and (p_salao is null or x.salao_id = p_salao)
      and x.atualizada_em < now() - interval '5 minutes'
    order by x.criada_em limit v_limite
    for update skip locked
  ), marcadas as (
    update privado.cobrancas_do_asaas c set atualizada_em = now()
    from paradas p where c.id = p.id
    returning c.id
  )
  select v_ids || coalesce(array_agg(m.id), '{}') into v_ids from marcadas m;
  select coalesce(jsonb_agg(jsonb_build_object(
      'cobranca', c.id,
      'valor', c.valor,
      'vence_em', c.vence_em,
      'descricao', format('Mensalidade %s: plano %s %s do salão %s, de %s a %s', v_marca, pl.nome, c.periodo, s.nome,
        to_char(c.vencimento_referente, 'DD/MM/YYYY'),
        to_char(privado.proximo_vencimento(c.vencimento_referente, c.periodo, a.dia_do_vencimento) - 1, 'DD/MM/YYYY')),
      'cliente', jsonb_build_object(
        'salao', c.salao_id,
        'asaas_cliente', case when d.ambiente_do_cliente = p_ambiente then d.asaas_cliente end,
        'atualizar', d.ambiente_do_cliente is distinct from p_ambiente or d.enviada_a_versao is distinct from d.versao,
        'versao', d.versao,
        'nome', case when d.ambiente_do_cliente is distinct from p_ambiente or d.enviada_a_versao is distinct from d.versao
          then d.nome end,
        'documento', case when d.ambiente_do_cliente is distinct from p_ambiente or d.enviada_a_versao is distinct from d.versao
          then d.documento end)
    ) order by c.criada_em), '[]'::jsonb)
  into v_lista
  from privado.cobrancas_do_asaas c
  join public.salao s on s.id = c.salao_id
  join privado.planos pl on pl.codigo = c.plano
  join privado.assinaturas a on a.salao_id = c.salao_id
  join privado.dados_de_cobranca d on d.salao_id = c.salao_id
  where c.status = 'criando' and c.id = any (v_ids);
  return jsonb_build_object('ligada', true, 'cobrancas', v_lista);
end;
$$;

create function public.asaas_guardar_cliente(p_salao uuid, p_ambiente text, p_cliente text, p_versao integer) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  if p_cliente is null or p_cliente !~ '^cus_[A-Za-z0-9_-]{1,60}$' then
    raise exception 'cliente_invalido';
  end if;
  update privado.dados_de_cobranca d
  set asaas_cliente = p_cliente, ambiente_do_cliente = p_ambiente,
    enviada_a_versao = case when d.versao = p_versao then p_versao else d.enviada_a_versao end
  where d.salao_id = p_salao;
  if not found then
    raise exception 'nao_encontrado';
  end if;
end;
$$;

create function public.asaas_guardar_cobranca(p_cobranca uuid, p_asaas_id text, p_cliente text, p_pix text,
  p_pix_vence_em timestamptz, p_boleto_url text, p_fatura_url text, p_linha text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_cobranca privado.cobrancas_do_asaas;
begin
  if p_asaas_id is null or p_asaas_id !~ '^pay_[A-Za-z0-9_-]{1,60}$' then
    raise exception 'cobranca_invalida';
  end if;
  if p_cliente is null or p_cliente !~ '^cus_[A-Za-z0-9_-]{1,60}$' then
    raise exception 'cliente_invalido';
  end if;
  select c.* into v_cobranca from privado.cobrancas_do_asaas c where c.id = p_cobranca for update;
  if not found then
    return jsonb_build_object('resultado', 'apagar');
  end if;
  if (v_cobranca.asaas_id is not null and v_cobranca.asaas_id <> p_asaas_id)
    or (v_cobranca.asaas_cliente is not null and v_cobranca.asaas_cliente <> p_cliente)
    or not exists (
      select 1 from privado.dados_de_cobranca d
      where d.salao_id = v_cobranca.salao_id and d.asaas_cliente = p_cliente and d.ambiente_do_cliente = v_cobranca.ambiente) then
    return jsonb_build_object('resultado', 'apagar');
  end if;
  if v_cobranca.status in ('cancelando', 'cancelada', 'falhou') then
    update privado.cobrancas_do_asaas
    set asaas_id = p_asaas_id, asaas_cliente = p_cliente,
      status = case when status = 'falhou' then 'cancelando' else status end, atualizada_em = now()
    where id = p_cobranca;
    insert into privado.pendencias_do_asaas (tipo, ambiente, asaas_id)
    values ('cancelar_cobranca', v_cobranca.ambiente, p_asaas_id)
    on conflict (tipo, asaas_id) do nothing;
    return jsonb_build_object('resultado', 'apagar');
  end if;
  begin
    update privado.cobrancas_do_asaas
    set asaas_id = p_asaas_id, asaas_cliente = p_cliente,
      status = case when status = 'criando' then 'pendente' else status end,
      pix_copia_e_cola = coalesce(p_pix, pix_copia_e_cola),
      pix_vence_em = coalesce(p_pix_vence_em, pix_vence_em),
      boleto_url = coalesce(p_boleto_url, boleto_url),
      fatura_url = coalesce(p_fatura_url, fatura_url),
      linha_digitavel = coalesce(p_linha, linha_digitavel),
      ultimo_erro = null,
      atualizada_em = now(),
      conferida_em = now()
    where id = p_cobranca;
  exception when check_violation then
    raise exception 'dados_invalidos';
  end;
  if v_cobranca.status = 'criando' then
    perform privado.registrar_do_asaas('asaas_cobranca_criada', v_cobranca.salao_id,
      jsonb_build_object('cobranca', v_cobranca.id, 'status', 'criando'),
      jsonb_build_object('cobranca', v_cobranca.id, 'status', 'pendente', 'asaas_id', p_asaas_id, 'valor', v_cobranca.valor,
        'vence_em', v_cobranca.vence_em));
  end if;
  return jsonb_build_object('resultado', 'ok');
end;
$$;

create function public.asaas_falhou(p_cobranca uuid, p_erro text) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_cobranca privado.cobrancas_do_asaas;
  v_falhas integer;
begin
  select c.* into v_cobranca from privado.cobrancas_do_asaas c where c.id = p_cobranca for update;
  if not found or v_cobranca.status <> 'criando' or v_cobranca.asaas_id is not null then
    return;
  end if;
  update privado.cobrancas_do_asaas
  set status = 'falhou', ultimo_erro = left(regexp_replace(coalesce(p_erro, 'erro'), '[^A-Za-z0-9_ :./-]', '', 'g'), 200),
    falhas = least(falhas + 1, 1000), atualizada_em = now()
  where id = p_cobranca
  returning falhas into v_falhas;
  if v_falhas >= 3 and not exists (
    select 1 from privado.avisos_do_asaas v
    where v.tipo = 'falha_ao_gerar' and v.salao_id = v_cobranca.salao_id and v.resolvido_em is null
  ) then
    perform privado.avisar_admin_do_asaas('falha_ao_gerar', v_cobranca.salao_id, v_cobranca.id,
      jsonb_build_object('falhas', v_falhas, 'ultimo_erro', left(coalesce(p_erro, 'erro'), 200)));
  end if;
end;
$$;

create function public.asaas_cobrancas_para_conferir(p_ambiente text, p_limite integer) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_lista jsonb;
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  with escolhidas as (
    select c.id from privado.cobrancas_do_asaas c
    where c.ambiente = p_ambiente and c.asaas_id is not null
      and c.status in ('pendente', 'vencida', 'cancelando')
      and (c.conferida_em is null or c.conferida_em < now() - interval '6 hours'
        or (c.pix_vence_em is not null and c.pix_vence_em < now() + interval '1 day'))
    order by c.conferida_em nulls first, c.criada_em
    limit greatest(least(coalesce(p_limite, 50), 100), 1)
    for update skip locked
  ), marcadas as (
    update privado.cobrancas_do_asaas c set conferida_em = now()
    from escolhidas e where c.id = e.id
    returning c.id, c.asaas_id, c.asaas_cliente, c.status
  )
  select coalesce(jsonb_agg(jsonb_build_object('cobranca', m.id, 'asaas_id', m.asaas_id, 'cliente', m.asaas_cliente, 'status', m.status)), '[]'::jsonb)
  into v_lista from marcadas m;
  return jsonb_build_object('cobrancas', v_lista);
end;
$$;

create function public.asaas_pendencias(p_ambiente text, p_limite integer) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  return jsonb_build_object('pendencias', coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'tipo', p.tipo, 'asaas_id', p.asaas_id) order by p.id)
    from (
      select x.* from privado.pendencias_do_asaas x
      where x.ambiente = p_ambiente and x.feita_em is null and x.tentativas < 20
      order by x.id limit greatest(least(coalesce(p_limite, 50), 100), 1)
    ) p
  ), '[]'::jsonb));
end;
$$;

create function public.asaas_pendencia_feita(p_pendencia bigint, p_ok boolean, p_erro text) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_pendencia privado.pendencias_do_asaas;
begin
  select p.* into v_pendencia from privado.pendencias_do_asaas p where p.id = p_pendencia for update;
  if not found or v_pendencia.feita_em is not null then
    return;
  end if;
  if coalesce(p_ok, false) then
    update privado.pendencias_do_asaas set feita_em = now(), ultimo_erro = null where id = p_pendencia;
    if v_pendencia.tipo = 'cancelar_cobranca' then
      update privado.cobrancas_do_asaas set status = 'cancelada', atualizada_em = now()
      where asaas_id = v_pendencia.asaas_id and status = 'cancelando';
    end if;
  else
    update privado.pendencias_do_asaas
    set tentativas = tentativas + 1,
      ultimo_erro = left(regexp_replace(coalesce(p_erro, 'erro'), '[^A-Za-z0-9_ :./-]', '', 'g'), 200)
    where id = p_pendencia;
  end if;
end;
$$;

create function privado.aplicar_pagamento_do_asaas(p_cobranca privado.cobrancas_do_asaas, p_valor numeric, p_forma text,
  p_pago_em date) returns text
language plpgsql volatile set search_path = '' as $$
declare
  v_assinatura privado.assinaturas;
  v_antes jsonb;
  v_novo date;
  v_pagamento bigint;
  v_motivo text;
begin
  if p_cobranca.status in ('paga', 'estornada') then
    return 'repetido';
  end if;
  if p_forma not in ('pix', 'boleto') or p_pago_em is null or p_valor is null or p_valor <= 0 then
    raise exception 'pagamento_invalido';
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = p_cobranca.salao_id;
  v_motivo := case
    when p_valor <> p_cobranca.valor then 'valor_diferente'
    when v_assinatura.salao_id is null or v_assinatura.status = 'isenta'
      or v_assinatura.vencimento is distinct from p_cobranca.vencimento_referente then 'pagamento_sem_uso'
  end;
  update privado.cobrancas_do_asaas
  set status = 'paga', paga_em = p_pago_em, forma = p_forma, valor_pago = p_valor, aplicada = v_motivo is null,
    atualizada_em = now()
  where id = p_cobranca.id;
  if v_motivo is not null then
    perform privado.avisar_admin_do_asaas(v_motivo, p_cobranca.salao_id, p_cobranca.id,
      jsonb_build_object('valor_da_cobranca', p_cobranca.valor, 'valor_pago', p_valor, 'pago_em', p_pago_em,
        'vencimento_referente', p_cobranca.vencimento_referente, 'vencimento_atual', v_assinatura.vencimento));
    perform privado.registrar_do_asaas('asaas_pagamento_sem_aplicar', p_cobranca.salao_id, null,
      jsonb_build_object('cobranca', p_cobranca.id, 'valor', p_valor, 'pago_em', p_pago_em, 'forma', p_forma, 'motivo', v_motivo));
    return v_motivo;
  end if;
  v_antes := privado.assinatura_no_registro(p_cobranca.salao_id);
  v_novo := privado.proximo_vencimento(v_assinatura.vencimento, v_assinatura.periodo, v_assinatura.dia_do_vencimento);
  update privado.assinaturas
  set status = 'ativa', vencimento = v_novo, plano = p_cobranca.plano,
    preco = coalesce(preco_personalizado, privado.preco_do_plano(p_cobranca.plano, periodo)),
    cancelada_em = null, cancelada_por = null, atualizada_em = now()
  where salao_id = p_cobranca.salao_id;
  insert into privado.pagamentos_da_assinatura (salao_id, valor, pago_em, forma, vencimento_anterior, vencimento_novo,
    status_anterior, plano_anterior, preco_anterior, registrado_por, origem, cobranca_id)
  values (p_cobranca.salao_id, p_valor, p_pago_em, p_forma, v_assinatura.vencimento, v_novo,
    v_assinatura.status, v_assinatura.plano, v_assinatura.preco, null, 'asaas', p_cobranca.id)
  returning id into v_pagamento;
  perform privado.registrar_do_asaas('asaas_pagamento', p_cobranca.salao_id, v_antes,
    privado.assinatura_no_registro(p_cobranca.salao_id) || jsonb_build_object('pagamento',
      jsonb_build_object('id', v_pagamento, 'cobranca', p_cobranca.id, 'valor', p_valor, 'pago_em', p_pago_em, 'forma', p_forma)));
  return 'aplicado';
end;
$$;

create function privado.estornar_do_asaas(p_cobranca privado.cobrancas_do_asaas) returns text
language plpgsql volatile set search_path = '' as $$
declare
  v_assinatura privado.assinaturas;
  v_pagamento privado.pagamentos_da_assinatura;
  v_antes jsonb;
  v_desfeito boolean := false;
begin
  if p_cobranca.status = 'estornada' then
    return 'repetido';
  end if;
  if p_cobranca.status <> 'paga' then
    return 'ignorado';
  end if;
  select a.* into v_assinatura from privado.assinaturas a where a.salao_id = p_cobranca.salao_id;
  select g.* into v_pagamento from privado.pagamentos_da_assinatura g
  where g.cobranca_id = p_cobranca.id and g.cancelado_em is null for update;
  update privado.cobrancas_do_asaas set status = 'estornada', atualizada_em = now() where id = p_cobranca.id;
  if v_pagamento.id is not null
    and not exists (
      select 1 from privado.pagamentos_da_assinatura d
      where d.salao_id = v_pagamento.salao_id and d.id > v_pagamento.id and d.cancelado_em is null)
    and v_assinatura.status = 'ativa' and v_assinatura.vencimento = v_pagamento.vencimento_novo then
    v_antes := privado.assinatura_no_registro(p_cobranca.salao_id);
    update privado.assinaturas
    set vencimento = v_pagamento.vencimento_anterior, status = v_pagamento.status_anterior,
      plano = v_pagamento.plano_anterior, preco = v_pagamento.preco_anterior, atualizada_em = now()
    where salao_id = p_cobranca.salao_id;
    update privado.pagamentos_da_assinatura set cancelado_em = now() where id = v_pagamento.id;
    v_desfeito := true;
    perform privado.registrar_do_asaas('asaas_estorno', p_cobranca.salao_id, v_antes,
      privado.assinatura_no_registro(p_cobranca.salao_id) || jsonb_build_object('pagamento_cancelado', v_pagamento.id));
  else
    perform privado.registrar_do_asaas('asaas_estorno', p_cobranca.salao_id, null,
      jsonb_build_object('cobranca', p_cobranca.id, 'vencimento_desfeito', false));
  end if;
  perform privado.avisar_admin_do_asaas('estorno', p_cobranca.salao_id, p_cobranca.id,
    jsonb_build_object('vencimento_desfeito', v_desfeito, 'valor', p_cobranca.valor_pago, 'pago_em', p_cobranca.paga_em));
  return case when v_desfeito then 'estorno_desfeito' else 'estorno_para_revisar' end;
end;
$$;

create function public.asaas_aplicar(p_evento text, p_tipo text, p_ambiente text, p_pagamento jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_asaas_id text := p_pagamento ->> 'id';
  v_status text := p_pagamento ->> 'status';
  v_referencia text := p_pagamento ->> 'externalReference';
  v_cliente text := p_pagamento ->> 'customer';
  v_apagada boolean := coalesce((p_pagamento ->> 'deleted')::boolean, false);
  v_ref uuid;
  v_achada privado.cobrancas_do_asaas;
  v_cobranca privado.cobrancas_do_asaas;
  v_cliente_do_salao text;
  v_resultado text;
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  if p_tipo is null or p_tipo !~ '^PAYMENT_[A-Z_]{3,50}$' then
    raise exception 'tipo_invalido';
  end if;
  if v_asaas_id is null or v_asaas_id !~ '^pay_[A-Za-z0-9_-]{1,60}$' or coalesce(v_status, '') !~ '^[A-Z_]{3,40}$' then
    raise exception 'pagamento_invalido';
  end if;
  if v_referencia ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_ref := v_referencia::uuid;
  end if;
  if v_cliente !~ '^cus_[A-Za-z0-9_-]{1,60}$' then
    v_cliente := null;
  end if;
  if p_evento is not null then
    insert into privado.eventos_do_asaas (evento_id, tipo, ambiente, asaas_id)
    values (p_evento, p_tipo, p_ambiente, v_asaas_id)
    on conflict (evento_id) do nothing;
    if not found then
      return jsonb_build_object('resultado', 'repetido');
    end if;
  end if;

  select c.* into v_achada from privado.cobrancas_do_asaas c where c.ambiente = p_ambiente and c.asaas_id = v_asaas_id;
  if v_achada.id is null and v_ref is not null and v_cliente is not null then
    select c.* into v_achada from privado.cobrancas_do_asaas c
    where c.ambiente = p_ambiente and c.asaas_id is null and c.id = v_ref
      and exists (
        select 1 from privado.dados_de_cobranca d
        where d.salao_id = c.salao_id and d.asaas_cliente = v_cliente and d.ambiente_do_cliente = p_ambiente);
  end if;
  if v_achada.id is not null then
    select d.asaas_cliente into v_cliente_do_salao from privado.dados_de_cobranca d where d.salao_id = v_achada.salao_id;
  end if;

  if v_achada.id is null then
    v_resultado := 'desconhecida';
    if not exists (
      select 1 from privado.avisos_do_asaas v
      where v.tipo = 'cobranca_desconhecida' and v.detalhe ->> 'asaas_id' = v_asaas_id and v.resolvido_em is null
    ) then
      perform privado.avisar_admin_do_asaas('cobranca_desconhecida', null, null,
        jsonb_build_object('asaas_id', v_asaas_id, 'status_no_asaas', v_status, 'tipo', p_tipo, 'ambiente', p_ambiente,
          'tem_referencia', v_referencia is not null));
    end if;
  elsif v_ref is distinct from v_achada.id
    or v_cliente is null
    or v_cliente is distinct from coalesce(v_achada.asaas_cliente, v_cliente_do_salao) then
    v_resultado := 'nao_confere';
    if not exists (
      select 1 from privado.avisos_do_asaas v
      where v.tipo = 'cobranca_nao_confere' and v.cobranca_id = v_achada.id and v.resolvido_em is null
    ) then
      perform privado.avisar_admin_do_asaas('cobranca_nao_confere', v_achada.salao_id, v_achada.id,
        jsonb_build_object('asaas_id', v_asaas_id, 'status_no_asaas', v_status, 'tipo', p_tipo,
          'referencia_confere', v_ref is not distinct from v_achada.id,
          'cliente_confere', v_cliente is not null and v_cliente = coalesce(v_achada.asaas_cliente, v_cliente_do_salao)));
    end if;
  else
    perform 1 from privado.assinaturas a where a.salao_id = v_achada.salao_id for update;
    select c.* into v_cobranca from privado.cobrancas_do_asaas c where c.id = v_achada.id for update;
    if v_cobranca.asaas_id is null or v_cobranca.asaas_cliente is null then
      update privado.cobrancas_do_asaas
      set asaas_id = v_asaas_id, asaas_cliente = v_cliente
      where id = v_cobranca.id;
      v_cobranca.asaas_id := v_asaas_id;
      v_cobranca.asaas_cliente := v_cliente;
    end if;
    v_resultado := case
      when v_apagada then 'apagada'
      when v_status in ('RECEIVED', 'CONFIRMED') then 'pagamento'
      when v_status = 'RECEIVED_IN_CASH' then 'baixa_manual'
      when v_status = 'OVERDUE' then 'vencida'
      when v_status = 'PENDING' then 'pendente'
      when v_status = 'REFUNDED' then 'estorno'
      when v_status like 'CHARGEBACK%' or v_status like 'AWAITING_CHARGEBACK%' then 'contestacao'
      else 'ignorado'
    end;
    if v_resultado = 'apagada' then
      if v_cobranca.status in ('criando', 'pendente', 'vencida', 'cancelando') then
        update privado.cobrancas_do_asaas set status = 'cancelada', atualizada_em = now() where id = v_cobranca.id;
        update privado.pendencias_do_asaas set feita_em = now()
        where tipo = 'cancelar_cobranca' and asaas_id = v_asaas_id and feita_em is null;
        v_resultado := 'cancelada';
      else
        v_resultado := 'ignorado';
      end if;
    elsif v_resultado = 'pagamento' then
      v_resultado := privado.aplicar_pagamento_do_asaas(v_cobranca,
        (p_pagamento ->> 'value')::numeric,
        case when p_pagamento ->> 'forma' in ('pix', 'boleto') then p_pagamento ->> 'forma' end,
        (p_pagamento ->> 'paymentDate')::date);
    elsif v_resultado = 'baixa_manual' then
      if v_cobranca.status not in ('paga', 'estornada') and not exists (
        select 1 from privado.avisos_do_asaas v where v.cobranca_id = v_cobranca.id and v.tipo = 'baixa_manual_no_asaas') then
        perform privado.avisar_admin_do_asaas('baixa_manual_no_asaas', v_cobranca.salao_id, v_cobranca.id,
          jsonb_build_object('valor', p_pagamento ->> 'value'));
      end if;
    elsif v_resultado = 'vencida' then
      if v_cobranca.status = 'pendente' then
        update privado.cobrancas_do_asaas set status = 'vencida', atualizada_em = now() where id = v_cobranca.id;
      else
        v_resultado := 'ignorado';
      end if;
    elsif v_resultado = 'pendente' then
      if v_cobranca.status = 'vencida' then
        update privado.cobrancas_do_asaas set status = 'pendente', atualizada_em = now() where id = v_cobranca.id;
      elsif v_cobranca.status = 'cancelada' then
        insert into privado.pendencias_do_asaas (tipo, ambiente, asaas_id)
        values ('cancelar_cobranca', v_cobranca.ambiente, v_asaas_id)
        on conflict (tipo, asaas_id) do update set feita_em = null, tentativas = 0, ultimo_erro = null;
        update privado.cobrancas_do_asaas set status = 'cancelando', atualizada_em = now() where id = v_cobranca.id;
        perform privado.avisar_admin_do_asaas('cobranca_restaurada', v_cobranca.salao_id, v_cobranca.id, '{}'::jsonb);
        v_resultado := 'restaurada_e_cancelada_de_novo';
      else
        v_resultado := 'ignorado';
      end if;
    elsif v_resultado = 'estorno' then
      v_resultado := privado.estornar_do_asaas(v_cobranca);
    elsif v_resultado = 'contestacao' then
      perform privado.avisar_admin_do_asaas('contestacao', v_cobranca.salao_id, v_cobranca.id,
        jsonb_build_object('status_no_asaas', v_status));
    end if;
    if p_tipo = 'PAYMENT_PARTIALLY_REFUNDED' and v_resultado in ('repetido', 'ignorado') then
      perform privado.avisar_admin_do_asaas('estorno_parcial', v_cobranca.salao_id, v_cobranca.id,
        jsonb_build_object('valor', v_cobranca.valor_pago));
      v_resultado := 'estorno_parcial';
    end if;
    if p_evento is not null or v_resultado not in ('ignorado', 'repetido') then
      perform privado.registrar_do_asaas('asaas_evento', v_cobranca.salao_id, null,
        jsonb_build_object('evento', p_evento, 'tipo', p_tipo, 'cobranca', v_cobranca.id, 'status_no_asaas', v_status,
          'resultado', v_resultado));
    end if;
  end if;
  if p_evento is not null then
    update privado.eventos_do_asaas set resultado = v_resultado where evento_id = p_evento;
  end if;
  return jsonb_build_object('resultado', v_resultado);
end;
$$;

create function public.asaas_evento_da_chave(p_evento text, p_tipo text, p_ambiente text, p_chave jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_detalhe jsonb;
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  if p_tipo is null or p_tipo not in ('ACCESS_TOKEN_CREATED', 'ACCESS_TOKEN_ENABLED', 'ACCESS_TOKEN_DISABLED',
    'ACCESS_TOKEN_DELETED', 'ACCESS_TOKEN_EXPIRING_SOON', 'ACCESS_TOKEN_EXPIRED') then
    raise exception 'tipo_invalido';
  end if;
  if p_evento is null then
    raise exception 'evento_invalido';
  end if;
  insert into privado.eventos_do_asaas (evento_id, tipo, ambiente, asaas_id)
  values (p_evento, p_tipo, p_ambiente, left(p_chave ->> 'id', 60))
  on conflict (evento_id) do nothing;
  if not found then
    return jsonb_build_object('resultado', 'repetido');
  end if;
  v_detalhe := jsonb_build_object(
    'ambiente', p_ambiente,
    'evento', p_tipo,
    'chave_id', left(p_chave ->> 'id', 60),
    'nome_da_chave', left(p_chave ->> 'name', 60),
    'expira_em', left(p_chave ->> 'expirationDate', 30),
    'expira_por_falta_de_uso', left(p_chave ->> 'projectedExpirationDateByLackOfUse', 30),
    'motivo', left(p_chave ->> 'disableReason', 30));
  if p_tipo = 'ACCESS_TOKEN_EXPIRING_SOON' then
    perform privado.avisar_admin_do_asaas('chave_vai_vencer', null, null, v_detalhe);
  elsif p_tipo in ('ACCESS_TOKEN_DISABLED', 'ACCESS_TOKEN_DELETED', 'ACCESS_TOKEN_EXPIRED') then
    perform privado.avisar_admin_do_asaas('chave_parou', null, null, v_detalhe);
  end if;
  insert into privado.registro_do_admin (conta, acao, antes, depois, origem)
  values (null, 'asaas_chave', null, v_detalhe, 'asaas');
  update privado.eventos_do_asaas set resultado = 'registrado' where evento_id = p_evento;
  return jsonb_build_object('resultado', 'registrado');
end;
$$;

create function public.asaas_chave_recusada(p_ambiente text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  if not exists (
    select 1 from privado.avisos_do_asaas v
    where v.tipo = 'chave_recusada' and v.resolvido_em is null and v.criado_em > now() - interval '1 day'
  ) then
    perform privado.avisar_admin_do_asaas('chave_recusada', null, null, jsonb_build_object('ambiente', p_ambiente));
  end if;
end;
$$;

create function public.admin_avisos_do_asaas() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not privado.admin_liberado('admin_avisos_do_asaas', null) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  return jsonb_build_object(
    'cobranca_ligada', (select c.ligada from privado.cobranca_pelo_asaas c),
    'ambiente', (select c.ambiente from privado.cobranca_pelo_asaas c),
    'avisos', coalesce((
      select jsonb_agg(jsonb_build_object('id', v.id, 'tipo', v.tipo, 'salao_id', v.salao_id, 'salao_slug', v.salao_slug,
        'detalhe', v.detalhe, 'criado_em', v.criado_em, 'resolvido_em', v.resolvido_em)
        order by (v.resolvido_em is null) desc, v.criado_em desc, v.id desc)
      from (
        select x.* from privado.avisos_do_asaas x
        where x.resolvido_em is null or x.resolvido_em > now() - interval '30 days'
        order by x.criado_em desc limit 200
      ) v
    ), '[]'::jsonb));
end;
$$;

create function public.admin_resolver_aviso_do_asaas(p_aviso bigint) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_aviso privado.avisos_do_asaas;
begin
  select v.* into v_aviso from privado.avisos_do_asaas v where v.id = p_aviso;
  if not privado.admin_liberado('admin_resolver_aviso_do_asaas', v_aviso.salao_id) then
    return jsonb_build_object('erro', 'acesso_negado');
  end if;
  if v_aviso.id is null then
    raise exception 'nao_encontrado';
  end if;
  if v_aviso.resolvido_em is not null then
    raise exception 'ja_resolvido';
  end if;
  update privado.avisos_do_asaas set resolvido_em = now(), resolvido_por = auth.uid() where id = p_aviso;
  insert into privado.registro_do_admin (conta, acao, salao_id, salao_slug, antes, depois)
  values (auth.uid(), 'resolver_aviso_do_asaas', v_aviso.salao_id, v_aviso.salao_slug,
    jsonb_build_object('aviso', v_aviso.id, 'tipo', v_aviso.tipo), jsonb_build_object('resolvido', true));
  return jsonb_build_object('id', p_aviso, 'resolvido', true);
end;
$$;

create or replace function privado.erro_ao_cancelar_pagamento(p_pagamento bigint) returns text
language sql stable set search_path = '' as $$
  select case
    when g.id is null then 'nao_encontrado'
    when g.cancelado_em is not null then 'ja_cancelado'
    when g.origem = 'asaas' then 'pagamento_do_asaas'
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

create or replace function public.admin_pagamentos(p_salao uuid) returns jsonb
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
  return jsonb_build_object(
    'pagamentos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', g.id, 'valor', g.valor, 'pago_em', g.pago_em, 'forma', g.forma,
        'vencimento_anterior', g.vencimento_anterior, 'vencimento_novo', g.vencimento_novo,
        'registrado_em', g.registrado_em, 'cancelado_em', g.cancelado_em,
        'origem', g.origem, 'asaas_id', c.asaas_id, 'status_da_cobranca', c.status,
        'pode_cancelar', privado.erro_ao_cancelar_pagamento(g.id) is null
      ) order by g.registrado_em desc, g.id desc)
      from privado.pagamentos_da_assinatura g
      left join privado.cobrancas_do_asaas c on c.id = g.cobranca_id
      where g.salao_id = p_salao
    ), '[]'::jsonb),
    'cobrancas', coalesce((
      select jsonb_agg(jsonb_build_object(
        'asaas_id', c.asaas_id, 'status', c.status, 'valor', c.valor, 'vence_em', c.vence_em,
        'vencimento_referente', c.vencimento_referente, 'paga_em', c.paga_em, 'forma', c.forma, 'aplicada', c.aplicada,
        'ambiente', c.ambiente, 'criada_em', c.criada_em, 'ultimo_erro', c.ultimo_erro
      ) order by c.criada_em desc)
      from (
        select x.* from privado.cobrancas_do_asaas x where x.salao_id = p_salao order by x.criada_em desc limit 12
      ) c
    ), '[]'::jsonb),
    'dados_de_cobranca', (
      select jsonb_build_object('tipo', d.tipo, 'documento', privado.documento_mascarado(d.tipo, d.documento),
        'cliente_no_asaas', d.asaas_cliente is not null)
      from privado.dados_de_cobranca d where d.salao_id = p_salao));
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
    'cobranca_ligada', (select c.ligada from privado.cobranca_pelo_asaas c),
    'ambiente_da_cobranca', (select c.ambiente from privado.cobranca_pelo_asaas c),
    'avisos_do_asaas', (select count(*) from privado.avisos_do_asaas v where v.resolvido_em is null),
    'saloes', coalesce((
      select jsonb_agg(
        jsonb_build_object('salao_id', s.id, 'slug', s.slug, 'nome', s.nome, 'criado_em', s.criado_em,
          'ultimo_pagamento', (
            select jsonb_build_object('valor', g.valor, 'pago_em', g.pago_em, 'forma', g.forma, 'origem', g.origem)
            from privado.pagamentos_da_assinatura g where g.salao_id = s.id and g.cancelado_em is null
            order by g.registrado_em desc, g.id desc limit 1),
          'cobranca_aberta', (
            select jsonb_build_object('status', c.status, 'valor', c.valor, 'vence_em', c.vence_em)
            from privado.cobrancas_do_asaas c
            where c.salao_id = s.id and c.status in ('criando', 'pendente', 'vencida')))
        || coalesce(privado.situacao_do_salao(s.id, now()), jsonb_build_object('status', 'sem_assinatura'))
        order by s.nome, s.slug)
      from public.salao s
    ), '[]'::jsonb));
end;
$$;

create or replace function privado.excluir_saloes_vencidos(p_agora timestamptz, p_saloes uuid[] default null) returns integer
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
          'registrado_em', g.registrado_em, 'cancelado_em', g.cancelado_em,
          'origem', g.origem, 'asaas_id', c.asaas_id, 'ambiente', c.ambiente) order by g.id)
        from privado.pagamentos_da_assinatura g
        left join privado.cobrancas_do_asaas c on c.id = g.cobranca_id
        where g.salao_id = r.salao_id), '[]'::jsonb),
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
  delete from privado.eventos_do_asaas where recebido_em < p_agora - interval '400 days';
  delete from privado.pendencias_do_asaas where feita_em < p_agora - interval '90 days';
  return v_total;
end;
$$;

revoke all on function privado.documento_valido(text) from public, anon, authenticated, service_role;
revoke all on function privado.documento_mascarado(text, text) from public, anon, authenticated, service_role;
revoke all on function privado.interruptor_sem_inserir_nem_apagar() from public, anon, authenticated, service_role;
revoke all on function privado.registrar_mudanca_da_cobranca() from public, anon, authenticated, service_role;
revoke all on function privado.cobranca_ligada(text) from public, anon, authenticated, service_role;
revoke all on function privado.registrar_do_asaas(text, uuid, jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.avisar_admin_do_asaas(text, uuid, uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.cancelar_cobranca_aberta(uuid, text) from public, anon, authenticated, service_role;
revoke all on function privado.cobranca_segue_a_assinatura() from public, anon, authenticated, service_role;
revoke all on function privado.asaas_ao_apagar_cliente() from public, anon, authenticated, service_role;
revoke all on function privado.asaas_ao_apagar_cobranca() from public, anon, authenticated, service_role;
revoke all on function privado.assinatura_das_cobrancas(text, bigint, text, text) from public, anon, authenticated, service_role;
revoke all on function privado.pedir_cobrancas(jsonb, integer) from public, anon, authenticated, service_role;
revoke all on function privado.chamar_cobrancas(uuid) from public, anon, authenticated, service_role;
revoke all on function privado.aplicar_pagamento_do_asaas(privado.cobrancas_do_asaas, numeric, text, date) from public, anon, authenticated, service_role;
revoke all on function privado.estornar_do_asaas(privado.cobrancas_do_asaas) from public, anon, authenticated, service_role;
revoke all on function privado.erro_ao_cancelar_pagamento(bigint) from public, anon, authenticated, service_role;
revoke all on function privado.excluir_saloes_vencidos(timestamptz, uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.minha_cobranca() from public, anon, authenticated, service_role;
revoke all on function public.salvar_dados_de_cobranca(text, text) from public, anon, authenticated, service_role;
revoke all on function public.asaas_reservar_cobrancas(text, uuid, integer) from public, anon, authenticated, service_role;
revoke all on function public.asaas_guardar_cliente(uuid, text, text, integer) from public, anon, authenticated, service_role;
revoke all on function public.asaas_guardar_cobranca(uuid, text, text, text, timestamptz, text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.asaas_falhou(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.asaas_cobrancas_para_conferir(text, integer) from public, anon, authenticated, service_role;
revoke all on function public.asaas_pendencias(text, integer) from public, anon, authenticated, service_role;
revoke all on function public.asaas_pendencia_feita(bigint, boolean, text) from public, anon, authenticated, service_role;
revoke all on function public.asaas_aplicar(text, text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.asaas_evento_da_chave(text, text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.asaas_chave_recusada(text) from public, anon, authenticated, service_role;
revoke all on function public.admin_avisos_do_asaas() from public, anon, authenticated, service_role;
revoke all on function public.admin_resolver_aviso_do_asaas(bigint) from public, anon, authenticated, service_role;
revoke all on function public.admin_pagamentos(uuid) from public, anon, authenticated, service_role;
revoke all on function public.admin_saloes() from public, anon, authenticated, service_role;

grant execute on function public.minha_cobranca() to authenticated;
grant execute on function public.salvar_dados_de_cobranca(text, text) to authenticated;
grant execute on function public.admin_avisos_do_asaas() to authenticated;
grant execute on function public.admin_resolver_aviso_do_asaas(bigint) to authenticated;
grant execute on function public.admin_pagamentos(uuid) to authenticated;
grant execute on function public.admin_saloes() to authenticated;
grant execute on function public.asaas_reservar_cobrancas(text, uuid, integer) to service_role;
grant execute on function public.asaas_guardar_cliente(uuid, text, text, integer) to service_role;
grant execute on function public.asaas_guardar_cobranca(uuid, text, text, text, timestamptz, text, text, text) to service_role;
grant execute on function public.asaas_falhou(uuid, text) to service_role;
grant execute on function public.asaas_cobrancas_para_conferir(text, integer) to service_role;
grant execute on function public.asaas_pendencias(text, integer) to service_role;
grant execute on function public.asaas_pendencia_feita(bigint, boolean, text) to service_role;
grant execute on function public.asaas_aplicar(text, text, text, jsonb) to service_role;
grant execute on function public.asaas_evento_da_chave(text, text, text, jsonb) to service_role;
grant execute on function public.asaas_chave_recusada(text) to service_role;

do $c$
begin
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'cron' and p.proname = 'schedule')
    or not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'net' and p.proname = 'http_post') then
    raise notice 'Sem pg_cron ou pg_net: o cron das cobranças não foi criado.';
    return;
  end if;
  if to_regclass('vault.decrypted_secrets') is null
    or (select count(*) from vault.decrypted_secrets where name in ('cobrancas_url', 'cobrancas_chave')) <> 2
    or (select char_length(decrypted_secret) from vault.decrypted_secrets where name = 'cobrancas_chave') < 32
    or exists (
      select 1 from vault.decrypted_secrets a join vault.decrypted_secrets b on a.decrypted_secret = b.decrypted_secret
      where a.name = 'cobrancas_chave' and b.name in ('lembretes_chave', 'lembretes_segredo')
    ) then
    raise notice 'Cron das cobranças NÃO criado: falta no Vault o cobrancas_url ou o cobrancas_chave (32 letras ou mais, diferente das chaves dos lembretes). Crie e rode o trecho do cron do como-rodar-e-publicar.';
    return;
  end if;
  perform cron.unschedule('cobrancas') where exists (select 1 from cron.job where jobname = 'cobrancas');
  perform cron.schedule('cobrancas', '15 * * * *', $j$select privado.pedir_cobrancas('{}'::jsonb, 30000)$j$);
end;
$c$;

commit;

select c.ligada, c.ambiente,
  (select count(*) from cron.job where jobname = 'cobrancas') as cron_das_cobrancas
from privado.cobranca_pelo_asaas c;
