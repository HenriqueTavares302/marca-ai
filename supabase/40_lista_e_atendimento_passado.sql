create or replace function privado.texto_para_busca(p_texto text) returns text
language sql immutable set search_path = '' as $$
  select lower(translate(coalesce(p_texto, ''),
    'ÁÀÂÃÄáàâãäÉÈÊËéèêëÍÌÎÏíìîïÓÒÔÕÖóòôõöÚÙÛÜúùûüÇçÑñ',
    'AAAAAaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCcNn'))
$$;


create or replace function privado.sair_da_espera_ao_agendar() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'agendado' and new.inicio > now() then
    delete from privado.lista_de_espera e
    using public.clientes c, public.salao s
    where c.id = new.cliente_id and s.id = new.salao_id
      and e.salao_id = new.salao_id
      and e.telefone = c.telefone
      and e.data = (new.inicio at time zone s.fuso_horario)::date;
  end if;
  return null;
end;
$$;


create function privado.criar_pelo_balcao(
  p_itens jsonb,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_cliente_id bigint,
  p_nome text,
  p_telefone text,
  p_observacoes text,
  p_forma_pagamento text,
  p_duracao_min integer,
  p_passado boolean
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_fuso text;
  v_nome text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
  v_telefone text := nullif(btrim(p_telefone), '');
  v_observacoes text := nullif(btrim(p_observacoes), '');
  v_sem_servico boolean := p_itens is null or jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) = 0;
  v_escolha record;
  v_profissional_id bigint;
  v_duracao integer;
  v_cliente_id bigint;
  v_agendamento_id bigint;
  v_valor numeric;
  v_valor_pix numeric;
begin
  if v_eu is null then
    raise exception 'sem_permissao';
  end if;
  if p_profissional_id is null or (p_profissional_id <> v_eu and not privado.sou_dono()) then
    raise exception 'sem_permissao';
  end if;
  if char_length(v_observacoes) > 200 then
    raise exception 'observacoes_invalidas';
  end if;
  if coalesce(p_forma_pagamento, '') not in ('salao', 'pix') or (
    p_forma_pagamento = 'pix' and (p_passado or not (select s.pix_ativo from public.salao s where s.id = v_salao_id))
  ) then
    raise exception 'forma_de_pagamento_invalida';
  end if;

  select s.fuso_horario into v_fuso from public.salao s where s.id = v_salao_id;
  if p_inicio is null then
    raise exception 'horario_invalido';
  end if;
  if p_passado then
    if p_inicio > now() then
      raise exception 'nao_passou';
    end if;
    if (p_inicio at time zone v_fuso)::date < (now() at time zone v_fuso)::date - 30 then
      raise exception 'muito_antigo';
    end if;
  end if;

  if v_sem_servico then
    if not exists (
      select 1 from public.profissionais p
      where p.id = p_profissional_id and p.salao_id = v_salao_id and p.ativo
    ) then
      raise exception 'profissional_invalido';
    end if;
    select coalesce(p_duracao_min, s.intervalo_minutos) into v_duracao from public.salao s where s.id = v_salao_id;
    if v_duracao is null or v_duracao not between 5 and 720 then
      raise exception 'horario_invalido';
    end if;
    if not p_passado and p_inicio + make_interval(mins => v_duracao) <= now() then
      raise exception 'ja_passou';
    end if;
    if p_inicio > now() + interval '1 year' then
      raise exception 'muito_distante';
    end if;
    perform privado.validar_horario(
      v_salao_id, p_profissional_id, p_inicio, p_inicio + make_interval(mins => v_duracao), null, true
    );
    v_profissional_id := p_profissional_id;
  end if;

  if p_cliente_id is not null then
    if not privado.vejo_cliente(p_cliente_id) or exists (
      select 1 from public.clientes c where c.id = p_cliente_id and c.removido_em is not null
    ) then
      raise exception 'cliente_nao_encontrado';
    end if;
    v_cliente_id := p_cliente_id;
  else
    if char_length(v_nome) not between 2 and 80 then
      raise exception 'nome_invalido';
    end if;
    if v_telefone is null then
      insert into public.clientes (salao_id, nome, telefone, criado_por_profissional_id)
      values (v_salao_id, v_nome, null, v_eu)
      returning id into v_cliente_id;
    else
      if v_telefone !~ '^[0-9]{10,11}$' then
        raise exception 'telefone_invalido';
      end if;
      insert into public.clientes (salao_id, nome, telefone, criado_por_profissional_id)
      values (v_salao_id, v_nome, v_telefone, v_eu)
      on conflict (salao_id, telefone) do nothing
      returning id into v_cliente_id;
      if v_cliente_id is null then
        select c.id into v_cliente_id from public.clientes c where c.salao_id = v_salao_id and c.telefone = v_telefone;
      end if;
    end if;
  end if;

  if not v_sem_servico then
    select e.* into v_escolha
    from privado.escolher_profissional(v_salao_id, p_profissional_id, p_itens, p_inicio, null, true) e;
    v_profissional_id := v_escolha.profissional_id;
    select sum((e.value ->> 'duracao_min')::integer) into v_duracao from jsonb_array_elements(v_escolha.itens) e;
    if not p_passado and p_inicio + make_interval(mins => v_duracao) <= now() then
      raise exception 'ja_passou';
    end if;
  end if;

  begin
    insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, forma_pagamento, observacoes)
    values (
      v_salao_id, v_cliente_id, v_profissional_id, p_inicio, p_inicio + make_interval(mins => v_duracao),
      p_forma_pagamento, v_observacoes
    )
    returning id into v_agendamento_id;
  exception when exclusion_violation then
    raise exception 'horario_ocupado';
  end;

  if not v_sem_servico then
    v_valor := privado.gravar_itens(v_salao_id, v_agendamento_id, v_escolha.itens);
    update public.agendamentos a set valor_total = v_valor where a.id = v_agendamento_id;
  end if;

  if p_forma_pagamento = 'pix' then
    v_valor_pix := privado.valor_do_pix(v_agendamento_id);
    if v_valor_pix is null then
      raise exception 'forma_de_pagamento_invalida';
    end if;
    update public.agendamentos a set valor_pix = v_valor_pix where a.id = v_agendamento_id;
  end if;
  return v_agendamento_id;
end;
$$;


create or replace function public.salao_criar_agendamento(
  p_itens jsonb,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_cliente_id bigint default null,
  p_nome text default null,
  p_telefone text default null,
  p_observacoes text default null,
  p_forma_pagamento text default 'salao',
  p_duracao_min integer default null
) returns bigint
language plpgsql security definer set search_path = '' as $$
begin
  return privado.criar_pelo_balcao(
    p_itens, p_profissional_id, p_inicio, p_cliente_id, p_nome, p_telefone, p_observacoes, p_forma_pagamento, p_duracao_min, false
  );
end;
$$;


create function public.salao_registrar_atendimento(
  p_itens jsonb,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_cliente_id bigint,
  p_nome text,
  p_telefone text,
  p_observacoes text,
  p_duracao_min integer,
  p_status text,
  p_valor numeric default null,
  p_forma_recebida text default null
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_id bigint;
begin
  if coalesce(p_status, '') not in ('concluido', 'faltou') then
    raise exception 'status_invalido';
  end if;
  if p_status = 'concluido' and (
    p_valor is null or p_valor < 0 or p_valor > 100000
    or coalesce(p_forma_recebida, '') not in ('dinheiro', 'pix', 'debito', 'credito')
  ) then
    raise exception 'recebimento_invalido';
  end if;

  v_id := privado.criar_pelo_balcao(
    p_itens, p_profissional_id, p_inicio, p_cliente_id, p_nome, p_telefone, p_observacoes, 'salao', p_duracao_min, true
  );
  perform public.mudar_status_agendamento(
    v_id, p_status,
    case when p_status = 'concluido' then p_valor end,
    case when p_status = 'concluido' then p_forma_recebida end
  );
  return v_id;
end;
$$;


create function public.salao_horarios_passados(p_itens jsonb, p_profissional_id bigint, p_data date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.conferir_permissao_de_agenda(p_profissional_id);
  v_fuso text;
  v_hoje date;
begin
  select s.fuso_horario into v_fuso from public.salao s where s.id = v_salao_id;
  v_hoje := (now() at time zone v_fuso)::date;
  if p_data is null or p_data > v_hoje or p_data < v_hoje - 30 then
    raise exception 'data_invalida';
  end if;
  return privado.montar_horarios(
    v_salao_id, p_profissional_id, p_itens, p_data, null, null,
    (v_hoje - 30)::timestamp at time zone v_fuso, now()
  );
end;
$$;


create or replace function public.conferir_encaixe(p_profissional_id bigint, p_inicio timestamptz, p_duracao_min integer) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid;
  v_fuso text;
  v_fim timestamptz;
  v_conflito jsonb;
begin
  if p_profissional_id is null then
    raise exception 'profissional_invalido';
  end if;
  v_salao_id := privado.conferir_permissao_de_agenda(p_profissional_id);
  if p_inicio is null or p_duracao_min is null or p_duracao_min not between 5 and 720 then
    raise exception 'horario_invalido';
  end if;
  if p_inicio > now() + interval '1 year' then
    raise exception 'muito_distante';
  end if;

  select s.fuso_horario into v_fuso from public.salao s where s.id = v_salao_id;
  if (p_inicio at time zone v_fuso)::date < (now() at time zone v_fuso)::date - 30 then
    return jsonb_build_object('erro', 'muito_antigo');
  end if;
  v_fim := p_inicio + make_interval(mins => p_duracao_min);

  select jsonb_build_object('tipo', 'atendimento', 'nome', c.nome, 'inicio', a.inicio, 'fim', a.fim)
  into v_conflito
  from public.agendamentos a
  join public.clientes c on c.id = a.cliente_id
  where a.profissional_id = p_profissional_id
    and a.status <> 'cancelado'
    and tstzrange(a.inicio, a.fim) && tstzrange(p_inicio, v_fim)
  order by a.inicio
  limit 1;
  if v_conflito is not null then
    return jsonb_build_object('erro', 'conflito', 'conflito', v_conflito);
  end if;

  select jsonb_build_object('tipo', 'bloqueio', 'nome', b.motivo, 'inicio', b.inicio, 'fim', b.fim)
  into v_conflito
  from public.bloqueios b
  where b.profissional_id = p_profissional_id
    and tstzrange(b.inicio, b.fim) && tstzrange(p_inicio, v_fim)
  order by b.inicio
  limit 1;
  if v_conflito is not null then
    return jsonb_build_object('erro', 'conflito', 'conflito', v_conflito);
  end if;

  return jsonb_build_object(
    'livre', true,
    'fora_do_expediente', not privado.dentro_do_expediente(v_salao_id, p_profissional_id, p_inicio, v_fim)
  ) || case when p_inicio <= now() then jsonb_build_object('passou', true) else '{}'::jsonb end;
end;
$$;


create function public.agenda_em_lista(
  p_filtro text,
  p_busca text default null,
  p_profissional_id bigint default null,
  p_depois_de_inicio timestamptz default null,
  p_depois_de_id bigint default null,
  p_limite integer default 30
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.conferir_permissao_de_agenda(p_profissional_id);
  v_busca text := btrim(regexp_replace(coalesce(p_busca, ''), '\s+', ' ', 'g'));
  v_texto text;
  v_digitos text;
  v_limite integer := coalesce(p_limite, 30);
  v_sinal integer := case when p_filtro = 'proximos' then 1 else -1 end;
  v_fuso text;
  v_desde timestamptz;
  v_resultado jsonb;
begin
  if coalesce(p_filtro, '') not in ('proximos', 'recentes', 'todos') then
    raise exception 'filtro_invalido';
  end if;
  if char_length(v_busca) > 80 then
    raise exception 'busca_invalida';
  end if;
  if v_limite not between 1 and 50 or (p_depois_de_inicio is null) <> (p_depois_de_id is null) then
    raise exception 'pedido_invalido';
  end if;
  v_texto := privado.texto_para_busca(v_busca);
  v_digitos := regexp_replace(v_busca, '\D', '', 'g');
  select s.fuso_horario into v_fuso from public.salao s where s.id = v_salao_id;
  v_desde := ((now() at time zone v_fuso)::date - 30)::timestamp at time zone v_fuso;

  with escolhidos as (
    select a.id, a.inicio, a.fim, a.status, a.valor_total, a.valor_a_combinar, a.profissional_id,
      c.nome as cliente, c.removido_em is not null as cliente_removido,
      v_sinal * extract(epoch from a.inicio) as ordem_1, v_sinal * a.id as ordem_2
    from public.agendamentos a
    join public.clientes c on c.id = a.cliente_id
    where a.salao_id = v_salao_id
      and a.removido_da_agenda_em is null
      and (p_profissional_id is null or a.profissional_id = p_profissional_id)
      and case p_filtro
        when 'proximos' then a.inicio >= now()
        when 'recentes' then a.inicio < now() and a.inicio >= v_desde
        else true
      end
      and (p_depois_de_id is null
        or (v_sinal * extract(epoch from a.inicio), v_sinal * a.id)
          > (v_sinal * extract(epoch from p_depois_de_inicio), v_sinal * p_depois_de_id))
      and (v_busca = ''
        or strpos(privado.texto_para_busca(c.nome), v_texto) > 0
        or (char_length(v_digitos) >= 2 and strpos(coalesce(c.telefone, ''), v_digitos) > 0))
    order by ordem_1, ordem_2
    limit v_limite + 1
  ),
  numerados as (
    select e.*, row_number() over (order by e.ordem_1, e.ordem_2) as n from escolhidos e
  )
  select jsonb_build_object(
    'itens', coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id,
      'inicio', x.inicio,
      'fim', x.fim,
      'status', x.status,
      'valor_total', x.valor_total,
      'valor_a_combinar', x.valor_a_combinar,
      'tem_sob_consulta', exists (
        select 1 from public.agendamento_servicos i where i.agendamento_id = x.id and i.preco is null
      ),
      'cliente', x.cliente,
      'cliente_removido', x.cliente_removido,
      'profissional_id', x.profissional_id,
      'profissional', p.nome,
      'servicos', privado.servicos_do_agendamento(x.id)
    ) order by x.n) filter (where x.n <= v_limite), '[]'::jsonb),
    'tem_mais', count(*) > v_limite
  )
  into v_resultado
  from numerados x
  join public.profissionais p on p.id = x.profissional_id;
  return v_resultado;
end;
$$;


revoke all on function
  privado.texto_para_busca(text),
  privado.sair_da_espera_ao_agendar(),
  privado.criar_pelo_balcao(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, boolean)
from public, anon, authenticated, service_role;

revoke all on function
  public.salao_registrar_atendimento(jsonb, bigint, timestamptz, bigint, text, text, text, integer, text, numeric, text),
  public.salao_horarios_passados(jsonb, bigint, date),
  public.agenda_em_lista(text, text, bigint, timestamptz, bigint, integer)
from public, anon, authenticated, service_role;

grant execute on function
  public.salao_registrar_atendimento(jsonb, bigint, timestamptz, bigint, text, text, text, integer, text, numeric, text),
  public.salao_horarios_passados(jsonb, bigint, date),
  public.agenda_em_lista(text, text, bigint, timestamptz, bigint, integer)
to authenticated;
