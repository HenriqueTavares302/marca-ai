alter table public.agendamentos
  add column valor_combinado numeric(10, 2) check (valor_combinado >= 0 and valor_combinado <= 100000),
  add column valor_a_combinar boolean not null default false,
  add constraint combinado_ou_a_combinar check (not (valor_a_combinar and valor_combinado is not null));

grant select (valor_combinado, valor_a_combinar) on public.agendamentos to authenticated;


create function privado.manter_valor_combinado() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.status = 'agendado' and new.valor_a_combinar then
    new.valor_total := null;
  elsif new.status = 'agendado' and new.valor_combinado is not null then
    new.valor_total := new.valor_combinado;
  end if;
  return new;
end;
$$;

create trigger manter_valor_combinado
  before insert or update on public.agendamentos
  for each row execute function privado.manter_valor_combinado();


create or replace function privado.valor_do_pix(p_agendamento_id bigint) returns numeric
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_combinado numeric;
  v_a_combinar boolean;
  v_base numeric;
  v_valor numeric;
begin
  select s.* into v_salao
  from public.salao s
  join public.agendamentos a on a.salao_id = s.id
  where a.id = p_agendamento_id;

  select a.valor_combinado, a.valor_a_combinar into v_combinado, v_a_combinar
  from public.agendamentos a where a.id = p_agendamento_id;

  if v_a_combinar then
    v_base := null;
  elsif v_combinado is not null then
    v_base := v_combinado;
  else
    select case when count(*) > 0 and count(*) = count(i.preco) then sum(i.preco) end into v_base
    from public.agendamento_servicos i
    where i.agendamento_id = p_agendamento_id;
  end if;

  v_valor := case v_salao.pix_cobranca
    when 'inteiro' then v_base
    when 'porcentagem' then case when v_base is not null then greatest(round(v_base * v_salao.pix_sinal / 100, 2), 1) end
    else v_salao.pix_sinal
  end;
  if v_base is not null then
    v_valor := least(v_valor, v_base);
  end if;
  if v_valor < 1 then
    return null;
  end if;
  return v_valor;
end;
$$;


create or replace function privado.agendamento_para_o_cliente(p_agendamento_id bigint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', a.id,
    'salao_slug', s.slug,
    'inicio', a.inicio,
    'fim', a.fim,
    'status', a.status,
    'valor_total', a.valor_total,
    'valor_combinado', a.valor_combinado,
    'valor_a_combinar', a.valor_a_combinar,
    'forma_pagamento', a.forma_pagamento,
    'pago', a.pago,
    'valor_pix', a.valor_pix,
    'pix', case when a.forma_pagamento = 'pix' and not a.pago and a.status = 'agendado' and s.pix_chave is not null
      then jsonb_build_object('chave', s.pix_chave, 'nome', s.pix_nome, 'cidade', s.pix_cidade) end,
    'pode_alterar', a.status = 'agendado' and a.inicio - now() >= make_interval(mins => s.cancelamento_minimo_minutos),
    'profissional', jsonb_build_object('id', p.id, 'nome', p.nome, 'foto_url', p.foto_url),
    'servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'servico_id', i.servico_id,
        'nome', sv.nome,
        'variacao_id', i.variacao_id,
        'variacao', v.nome,
        'preco', i.preco,
        'duracao_min', i.duracao_min
      ) order by i.id), '[]'::jsonb)
      from public.agendamento_servicos i
      join public.servicos sv on sv.id = i.servico_id
      left join public.servico_variacoes v on v.id = i.variacao_id
      where i.agendamento_id = a.id
    )
  )
  from public.agendamentos a
  join public.salao s on s.id = a.salao_id
  join public.profissionais p on p.id = a.profissional_id
  where a.id = p_agendamento_id
$$;


create or replace function privado.copiar_para_a_serie(p_original public.agendamentos, p_serie_id bigint, p_inicio timestamptz)
returns bigint
language plpgsql set search_path = '' as $$
declare
  v_id bigint;
  v_pix boolean;
begin
  v_pix := p_original.forma_pagamento = 'pix'
    and coalesce((select s.pix_ativo from public.salao s where s.id = p_original.salao_id), false);

  insert into public.agendamentos (
    salao_id, cliente_id, profissional_id, inicio, fim, forma_pagamento, observacoes, serie_id, valor_combinado, valor_a_combinar
  ) values (
    p_original.salao_id, p_original.cliente_id, p_original.profissional_id, p_inicio,
    p_inicio + (p_original.fim - p_original.inicio), case when v_pix then 'pix' else 'salao' end,
    p_original.observacoes, p_serie_id, p_original.valor_combinado, p_original.valor_a_combinar
  )
  returning id into v_id;

  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, variacao_id, preco, duracao_min)
  select i.salao_id, v_id, i.servico_id, i.variacao_id, i.preco, i.duracao_min
  from public.agendamento_servicos i
  where i.agendamento_id = p_original.id
  order by i.id;

  update public.agendamentos a
  set valor_total = (select sum(i.preco) from public.agendamento_servicos i where i.agendamento_id = v_id)
  where a.id = v_id;

  if v_pix then
    update public.agendamentos a
    set valor_pix = privado.valor_do_pix(v_id),
        forma_pagamento = case when privado.valor_do_pix(v_id) is null then 'salao' else 'pix' end
    where a.id = v_id;
  end if;
  return v_id;
end;
$$;


create function privado.gravar_comissao(p_agendamento_id bigint, p_do_dia boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
  v_antiga public.comissoes;
  v_valor numeric;
  v_padrao numeric;
  v_sem_servico numeric;
  v_itens jsonb;
  v_total numeric;
begin
  select a.* into v_agendamento from public.agendamentos a where a.id = p_agendamento_id;
  select c.* into v_antiga from public.comissoes c where c.agendamento_id = p_agendamento_id;
  if p_do_dia and v_antiga.agendamento_id is null then
    return;
  end if;

  delete from public.comissoes c where c.agendamento_id = p_agendamento_id;
  if v_agendamento.status <> 'concluido' then
    return;
  end if;

  v_valor := coalesce(v_agendamento.valor_total, 0);
  select r.percentual into v_padrao
  from public.regras_de_comissao r
  where r.profissional_id = v_agendamento.profissional_id and r.servico_id is null;
  v_padrao := coalesce(v_padrao, 0);

  with itens as (
    select i.id, i.servico_id, s.nome, coalesce(i.preco, 0) as preco,
      coalesce(
        case when p_do_dia then (
          select (e ->> 'percentual')::numeric from jsonb_array_elements(v_antiga.itens) e
          where (e ->> 'servico_id')::bigint = i.servico_id limit 1
        ) end,
        r.percentual,
        v_padrao
      ) as percentual,
      sum(coalesce(i.preco, 0)) over (order by i.id) as acumulado,
      row_number() over (order by i.id) as ordem
    from public.agendamento_servicos i
    join public.servicos s on s.id = i.servico_id
    left join public.regras_de_comissao r on r.profissional_id = v_agendamento.profissional_id and r.servico_id = i.servico_id
    where i.agendamento_id = v_agendamento.id
  ),
  totais as (
    select sum(preco) as soma, count(*) as quantos from itens
  ),
  limites as (
    select it.*,
      case when t.soma > 0 then round(v_valor * it.acumulado / t.soma, 2)
        else round(v_valor * it.ordem / t.quantos, 2) end as ate_aqui
    from itens it, totais t
  ),
  partes as (
    select l.*, l.ate_aqui - coalesce(lag(l.ate_aqui) over (order by l.id), 0) as base from limites l
  )
  select jsonb_agg(jsonb_build_object('servico_id', p.servico_id, 'servico', p.nome, 'percentual', p.percentual,
           'base', p.base, 'comissao', round(p.base * p.percentual / 100, 2)) order by p.id),
         sum(round(p.base * p.percentual / 100, 2))
  into v_itens, v_total
  from partes p;

  if v_itens is null then
    if p_do_dia then
      select (e ->> 'percentual')::numeric into v_sem_servico
      from jsonb_array_elements(v_antiga.itens) e
      where e ->> 'servico_id' is null
      limit 1;
    end if;
    v_padrao := coalesce(v_sem_servico, v_padrao);
    v_total := round(v_valor * v_padrao / 100, 2);
    v_itens := jsonb_build_array(jsonb_build_object('servico_id', null, 'servico', null, 'percentual', v_padrao,
      'base', v_valor, 'comissao', v_total));
  end if;

  insert into public.comissoes (agendamento_id, salao_id, profissional_id, atendimento_em, valor_cobrado, valor, itens)
  values (v_agendamento.id, v_agendamento.salao_id, v_agendamento.profissional_id, v_agendamento.inicio, v_valor,
    coalesce(v_total, 0), v_itens);
end;
$$;


create or replace function privado.registrar_comissao() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.status <> 'concluido' and new.status <> 'concluido' then
    return null;
  end if;
  if old.status = 'concluido' and new.status = 'concluido'
    and new.valor_total is not distinct from old.valor_total
    and new.profissional_id = old.profissional_id
    and new.inicio = old.inicio then
    return null;
  end if;

  if exists (select 1 from public.comissoes c where c.agendamento_id = new.id and c.pagamento_id is not null) then
    if privado.meu_profissional() is not null then
      raise exception 'comissao_paga';
    end if;
    return null;
  end if;

  perform privado.gravar_comissao(new.id, old.status = 'concluido' and new.status = 'concluido');
  return null;
end;
$$;


create function privado.itens_da_edicao(p_agendamento public.agendamentos, p_itens jsonb)
returns table (ordem bigint, servico_id bigint, variacao_id bigint, preco numeric, duracao_min integer)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_item jsonb;
  v_ordem bigint;
  v_guardado public.agendamento_servicos;
  v_novo record;
begin
  if p_itens is null or jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) > 10 then
    raise exception 'servicos_invalidos';
  end if;
  if jsonb_array_length(p_itens) = 0
    and exists (select 1 from public.agendamento_servicos i where i.agendamento_id = p_agendamento.id) then
    raise exception 'servicos_invalidos';
  end if;
  for v_item in select e.value from jsonb_array_elements(p_itens) e loop
    if jsonb_typeof(v_item) <> 'object'
      or jsonb_typeof(v_item -> 'servico_id') is distinct from 'number'
      or (v_item ->> 'servico_id') !~ '^\d{1,18}$'
      or coalesce(jsonb_typeof(v_item -> 'variacao_id'), 'null') not in ('number', 'null')
      or (jsonb_typeof(v_item -> 'variacao_id') = 'number' and (v_item ->> 'variacao_id') !~ '^\d{1,18}$') then
      raise exception 'servicos_invalidos';
    end if;
  end loop;
  if (select count(distinct e.value ->> 'servico_id') from jsonb_array_elements(p_itens) e) <> jsonb_array_length(p_itens) then
    raise exception 'servicos_invalidos';
  end if;

  for v_item, v_ordem in select e.value, e.n from jsonb_array_elements(p_itens) with ordinality e(value, n) order by e.n loop
    select i.* into v_guardado
    from public.agendamento_servicos i
    where i.agendamento_id = p_agendamento.id
      and i.servico_id = (v_item ->> 'servico_id')::bigint
      and i.variacao_id is not distinct from (v_item ->> 'variacao_id')::bigint;
    if found then
      ordem := v_ordem;
      servico_id := v_guardado.servico_id;
      variacao_id := v_guardado.variacao_id;
      preco := v_guardado.preco;
      duracao_min := v_guardado.duracao_min;
    else
      select c.* into v_novo
      from privado.calcular_itens(p_agendamento.salao_id, p_agendamento.profissional_id, jsonb_build_array(v_item)) c;
      ordem := v_ordem;
      servico_id := v_novo.servico_id;
      variacao_id := v_novo.variacao_id;
      preco := v_novo.preco;
      duracao_min := v_novo.duracao_min;
    end if;
    return next;
  end loop;
end;
$$;


create function privado.situacao_da_edicao(p_agendamento public.agendamentos, p_fim timestamptz) returns text
language plpgsql stable set search_path = '' as $$
declare
  v_fuso text;
begin
  if p_agendamento.status <> 'agendado' or p_fim <= p_agendamento.fim then
    return 'livre';
  end if;
  select s.fuso_horario into v_fuso from public.salao s where s.id = p_agendamento.salao_id;
  if exists (
    select 1 from public.bloqueios b
    where b.profissional_id = p_agendamento.profissional_id
      and tstzrange(b.inicio, b.fim) && tstzrange(p_agendamento.fim, p_fim)
  ) then
    return 'bloqueado';
  end if;
  if not privado.sem_conflito(p_agendamento.profissional_id, p_agendamento.fim, p_fim, p_agendamento.id) then
    return 'ocupado';
  end if;
  if not exists (
    select 1 from privado.turnos_do_dia(p_agendamento.salao_id, p_agendamento.profissional_id,
      (p_agendamento.inicio at time zone v_fuso)::date)
  ) then
    return 'folga';
  end if;
  if not privado.dentro_do_expediente(p_agendamento.salao_id, p_agendamento.profissional_id, p_agendamento.fim, p_fim) then
    return 'fora_do_expediente';
  end if;
  return 'livre';
end;
$$;


create function public.previa_da_edicao(p_agendamento_id bigint, p_itens jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos := privado.agendamento_da_equipe(p_agendamento_id);
  v_lista jsonb;
  v_duracao integer;
  v_tabela numeric;
  v_consulta boolean;
  v_fim timestamptz;
begin
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  if v_agendamento.status not in ('agendado', 'concluido') then
    raise exception 'mudanca_invalida';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'servico_id', n.servico_id, 'variacao_id', n.variacao_id, 'servico', s.nome, 'variacao', v.nome,
           'preco', n.preco, 'duracao_min', n.duracao_min) order by n.ordem), '[]'::jsonb),
         sum(n.duracao_min), sum(n.preco), coalesce(bool_or(n.preco is null), false)
  into v_lista, v_duracao, v_tabela, v_consulta
  from privado.itens_da_edicao(v_agendamento, p_itens) n
  join public.servicos s on s.id = n.servico_id
  left join public.servico_variacoes v on v.id = n.variacao_id;

  v_fim := case when v_agendamento.status = 'agendado' and v_duracao is not null
    then v_agendamento.inicio + make_interval(mins => v_duracao) else v_agendamento.fim end;

  return jsonb_build_object(
    'itens', v_lista,
    'duracao_min', extract(epoch from v_fim - v_agendamento.inicio)::integer / 60,
    'fim', v_fim,
    'preco_da_tabela', v_tabela,
    'tem_consulta', v_consulta,
    'situacao', privado.situacao_da_edicao(v_agendamento, v_fim)
  );
end;
$$;


create function public.editar_agendamento(p_agendamento_id bigint, p_dados jsonb, p_marcar_fora boolean default false)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
  v_novo public.agendamentos;
  v_chave text;
  v_valor numeric;
  v_valor_modo text;
  v_pix numeric;
  v_cliente_id bigint;
  v_trocou_cliente boolean := false;
  v_observacoes text;
  v_itens jsonb;
  v_itens_antes jsonb;
  v_itens_mudaram boolean := false;
  v_duracao integer;
  v_fim timestamptz;
  v_situacao text;
  v_mudou text[] := '{}';
begin
  v_agendamento := privado.agendamento_da_equipe(p_agendamento_id);
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  select a.* into v_agendamento from public.agendamentos a where a.id = v_agendamento.id for update;
  if v_agendamento.status not in ('agendado', 'concluido') then
    raise exception 'mudanca_invalida';
  end if;

  if p_dados is null or jsonb_typeof(p_dados) <> 'object' or p_dados = '{}'::jsonb then
    raise exception 'pedido_invalido';
  end if;
  for v_chave in select jsonb_object_keys(p_dados) loop
    if v_chave not in ('itens', 'valor', 'cliente_id', 'observacoes') then
      raise exception 'pedido_invalido';
    end if;
  end loop;

  if p_dados ? 'valor' then
    if jsonb_typeof(p_dados -> 'valor') = 'number' then
      v_valor_modo := 'combinado';
      v_valor := (p_dados ->> 'valor')::numeric;
      if v_valor < 0 or v_valor > 100000 or v_valor <> round(v_valor, 2) then
        raise exception 'valor_invalido';
      end if;
    elsif v_agendamento.status = 'agendado' and jsonb_typeof(p_dados -> 'valor') = 'null' then
      v_valor_modo := 'a_combinar';
    elsif v_agendamento.status = 'agendado' and p_dados -> 'valor' = '"tabela"'::jsonb then
      v_valor_modo := 'tabela';
    else
      raise exception 'valor_invalido';
    end if;
  end if;

  if p_dados ? 'observacoes' then
    if jsonb_typeof(p_dados -> 'observacoes') = 'null' then
      v_observacoes := null;
    elsif jsonb_typeof(p_dados -> 'observacoes') = 'string' then
      v_observacoes := nullif(btrim(p_dados ->> 'observacoes'), '');
      if char_length(v_observacoes) > 200 then
        raise exception 'observacoes_invalidas';
      end if;
    else
      raise exception 'observacoes_invalidas';
    end if;
  end if;

  if p_dados ? 'cliente_id' then
    if jsonb_typeof(p_dados -> 'cliente_id') is distinct from 'number' or (p_dados ->> 'cliente_id') !~ '^\d{1,18}$' then
      raise exception 'cliente_nao_encontrado';
    end if;
    v_cliente_id := (p_dados ->> 'cliente_id')::bigint;
    if v_cliente_id <> v_agendamento.cliente_id then
      if not exists (
        select 1 from public.clientes c
        where c.id = v_cliente_id and c.salao_id = v_agendamento.salao_id and c.removido_em is null
      ) or not privado.vejo_cliente(v_cliente_id) then
        raise exception 'cliente_nao_encontrado';
      end if;
      if exists (select 1 from public.avaliacoes v where v.agendamento_id = v_agendamento.id) then
        raise exception 'ja_avaliado';
      end if;
      v_trocou_cliente := true;
    end if;
  end if;

  if p_dados ? 'itens' then
    select jsonb_agg(jsonb_build_object('servico_id', n.servico_id, 'variacao_id', n.variacao_id,
             'preco', n.preco, 'duracao_min', n.duracao_min) order by n.ordem),
           sum(n.duracao_min)
    into v_itens, v_duracao
    from privado.itens_da_edicao(v_agendamento, p_dados -> 'itens') n;

    select jsonb_agg(jsonb_build_object('servico_id', i.servico_id, 'variacao_id', i.variacao_id,
             'preco', i.preco, 'duracao_min', i.duracao_min) order by i.id)
    into v_itens_antes
    from public.agendamento_servicos i
    where i.agendamento_id = v_agendamento.id;

    v_itens_mudaram := v_itens is distinct from v_itens_antes;
  end if;

  if v_agendamento.status = 'concluido'
    and (v_itens_mudaram or (v_valor_modo is not null and v_valor is distinct from v_agendamento.valor_total))
    and exists (select 1 from public.comissoes c where c.agendamento_id = v_agendamento.id and c.pagamento_id is not null) then
    raise exception 'comissao_paga';
  end if;

  if v_itens_mudaram then
    v_fim := case when v_agendamento.status = 'agendado' and v_duracao is not null
      then v_agendamento.inicio + make_interval(mins => v_duracao) else v_agendamento.fim end;
    v_situacao := privado.situacao_da_edicao(v_agendamento, v_fim);
    if not privado.pode_marcar(v_situacao, p_marcar_fora) then
      raise exception '%', case v_situacao
        when 'ocupado' then 'horario_ocupado'
        when 'bloqueado' then 'horario_bloqueado'
        else 'fora_do_expediente'
      end;
    end if;

    delete from public.agendamento_servicos i where i.agendamento_id = v_agendamento.id;
    insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, variacao_id, preco, duracao_min)
    select v_agendamento.salao_id, v_agendamento.id, (x.e ->> 'servico_id')::bigint, (x.e ->> 'variacao_id')::bigint,
      (x.e ->> 'preco')::numeric, (x.e ->> 'duracao_min')::integer
    from jsonb_array_elements(v_itens) with ordinality x(e, n)
    order by x.n;
  end if;

  begin
    update public.agendamentos a
    set fim = coalesce(v_fim, a.fim),
        valor_combinado = case
          when a.status = 'agendado' and v_valor_modo is not null then v_valor
          else a.valor_combinado
        end,
        valor_a_combinar = case
          when a.status = 'agendado' and v_valor_modo is not null then v_valor_modo = 'a_combinar'
          else a.valor_a_combinar
        end,
        valor_total = case
          when a.status = 'concluido' then coalesce(v_valor, a.valor_total)
          else (select sum(i.preco) from public.agendamento_servicos i where i.agendamento_id = a.id)
        end,
        cliente_id = case when v_trocou_cliente then v_cliente_id else a.cliente_id end,
        codigo_hash = case when v_trocou_cliente then null else a.codigo_hash end,
        observacoes = case when p_dados ? 'observacoes' then v_observacoes else a.observacoes end
    where a.id = v_agendamento.id
    returning a.* into v_novo;
  exception when exclusion_violation then
    raise exception 'horario_ocupado';
  end;

  if v_trocou_cliente then
    delete from privado.lembretes l where l.agendamento_id = v_agendamento.id;
    delete from privado.codigos_da_conta k where k.agendamento_id = v_agendamento.id;
    delete from privado.pedidos_de_avaliacao p where p.agendamento_id = v_agendamento.id;
    update privado.envios_da_vitrine e set chave_hash = null where e.agendamento_id = v_agendamento.id;
    update public.fotos_da_galeria f set cliente_id = v_cliente_id where f.agendamento_id = v_agendamento.id;
  end if;

  if v_novo.status = 'agendado' and v_novo.forma_pagamento = 'pix' and not v_novo.pago
    and (v_novo.valor_total is distinct from v_agendamento.valor_total
      or v_novo.valor_a_combinar is distinct from v_agendamento.valor_a_combinar) then
    v_pix := privado.valor_do_pix(v_novo.id);
    update public.agendamentos a
    set valor_pix = v_pix,
        forma_pagamento = case when v_pix is null then 'salao' else 'pix' end
    where a.id = v_novo.id
    returning a.* into v_novo;
    if v_pix is null then
      v_mudou := v_mudou || 'pix_removido'::text;
    end if;
  end if;

  if v_novo.status = 'concluido' and v_itens_mudaram then
    perform privado.gravar_comissao(v_novo.id, true);
  end if;

  if v_itens_mudaram then
    v_mudou := v_mudou || 'servicos'::text;
  end if;
  if v_novo.fim <> v_agendamento.fim then
    v_mudou := v_mudou || 'duracao'::text;
  end if;
  if v_novo.valor_total is distinct from v_agendamento.valor_total
    or v_novo.valor_combinado is distinct from v_agendamento.valor_combinado
    or v_novo.valor_a_combinar is distinct from v_agendamento.valor_a_combinar then
    v_mudou := v_mudou || 'valor'::text;
  end if;
  if v_trocou_cliente then
    v_mudou := v_mudou || 'cliente'::text;
  end if;
  if v_novo.observacoes is distinct from v_agendamento.observacoes then
    v_mudou := v_mudou || 'observacoes'::text;
  end if;

  return jsonb_build_object(
    'id', v_novo.id,
    'mudou', to_jsonb(v_mudou),
    'fim', v_novo.fim,
    'valor_total', v_novo.valor_total,
    'valor_combinado', v_novo.valor_combinado,
    'valor_a_combinar', v_novo.valor_a_combinar,
    'forma_pagamento', v_novo.forma_pagamento,
    'valor_pix', v_novo.valor_pix
  );
end;
$$;


revoke all on function
  privado.manter_valor_combinado(),
  privado.gravar_comissao(bigint, boolean),
  privado.itens_da_edicao(public.agendamentos, jsonb),
  privado.situacao_da_edicao(public.agendamentos, timestamptz)
from public, anon, authenticated, service_role;

revoke all on function
  public.previa_da_edicao(bigint, jsonb),
  public.editar_agendamento(bigint, jsonb, boolean)
from public, anon, authenticated, service_role;

grant execute on function
  public.previa_da_edicao(bigint, jsonb),
  public.editar_agendamento(bigint, jsonb, boolean)
to authenticated;
