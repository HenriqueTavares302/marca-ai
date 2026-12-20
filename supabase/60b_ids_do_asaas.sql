begin;

do $$
begin
  if to_regclass('privado.cobrancas_do_asaas') is null then
    raise exception 'Rode antes o 60_cobranca_pelo_asaas.sql.';
  end if;
  if exists (select 1 from information_schema.columns
             where table_schema = 'privado' and table_name = 'cobrancas_do_asaas' and column_name = 'falhas') then
    raise exception 'Este banco já tem os ids novos do Asaas (o 60b já rodou, ou o 60 já veio com eles). Nada mudou.';
  end if;
end;
$$;

alter table privado.dados_de_cobranca
  drop constraint dados_de_cobranca_asaas_cliente_check,
  add constraint dados_de_cobranca_asaas_cliente_check check (asaas_cliente ~ '^cus_[A-Za-z0-9_-]{1,60}$');

alter table privado.pendencias_do_asaas
  drop constraint pendencias_do_asaas_asaas_id_check,
  add constraint pendencias_do_asaas_asaas_id_check check (asaas_id ~ '^(pay|cus)_[A-Za-z0-9_-]{1,60}$');

alter table privado.cobrancas_do_asaas
  drop constraint cobrancas_do_asaas_asaas_id_check,
  drop constraint cobrancas_do_asaas_asaas_cliente_check,
  drop constraint cobrancas_do_asaas_boleto_url_check,
  drop constraint cobrancas_do_asaas_fatura_url_check,
  add column falhas integer not null default 0 check (falhas between 0 and 1000),
  add constraint cobrancas_do_asaas_asaas_id_check check (asaas_id ~ '^pay_[A-Za-z0-9_-]{1,60}$'),
  add constraint cobrancas_do_asaas_asaas_cliente_check check (asaas_cliente ~ '^cus_[A-Za-z0-9_-]{1,60}$'),
  add constraint cobrancas_do_asaas_boleto_url_check check (char_length(boleto_url) <= 300),
  add constraint cobrancas_do_asaas_fatura_url_check check (char_length(fatura_url) <= 300),
  add constraint links_do_ambiente check (
    (boleto_url is null or boleto_url ~ case ambiente
      when 'sandbox' then '^https://sandbox\.asaas\.com/[A-Za-z0-9/_.?=&-]*$'
      else '^https://(www\.)?asaas\.com/[A-Za-z0-9/_.?=&-]*$' end)
    and (fatura_url is null or fatura_url ~ case ambiente
      when 'sandbox' then '^https://sandbox\.asaas\.com/[A-Za-z0-9/_.?=&-]*$'
      else '^https://(www\.)?asaas\.com/[A-Za-z0-9/_.?=&-]*$' end));

update privado.cobrancas_do_asaas set falhas = 1 where status = 'falhou';

create or replace function public.asaas_reservar_cobrancas(p_ambiente text, p_salao uuid, p_limite integer) returns jsonb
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

create or replace function public.asaas_guardar_cliente(p_salao uuid, p_ambiente text, p_cliente text, p_versao integer) returns void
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

create or replace function public.asaas_guardar_cobranca(p_cobranca uuid, p_asaas_id text, p_cliente text, p_pix text,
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

create or replace function public.asaas_falhou(p_cobranca uuid, p_erro text) returns void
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

create or replace function public.asaas_pendencia_feita(p_pendencia bigint, p_ok boolean, p_erro text) returns void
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

create or replace function public.asaas_aplicar(p_evento text, p_tipo text, p_ambiente text, p_pagamento jsonb) returns jsonb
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

select status, falhas, ultimo_erro, vence_em, valor
from privado.cobrancas_do_asaas
order by criada_em;

commit;
