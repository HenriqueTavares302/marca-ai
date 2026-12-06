create table public.series (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  frequencia text not null check (frequencia in ('semanal', '2_semanas', '3_semanas', '4_semanas', 'mensal')),
  criada_em timestamptz not null default now(),
  unique (salao_id, id)
);

alter table public.series enable row level security;
revoke all on public.series from public, anon, authenticated;
grant select on public.series to authenticated;

create policy "equipe le as series do salao" on public.series for select to authenticated
  using (salao_id = (select privado.meu_salao()));

alter table public.agendamentos add column serie_id bigint;
alter table public.agendamentos add constraint agendamentos_da_serie
  foreign key (salao_id, serie_id) references public.series (salao_id, id);
create index on public.agendamentos (serie_id, inicio) where serie_id is not null;
grant select (serie_id) on public.agendamentos to authenticated;


create function privado.data_da_repeticao(p_primeira date, p_frequencia text, p_vez integer) returns date
language sql immutable set search_path = '' as $$
  select case p_frequencia
    when 'semanal' then p_primeira + 7 * p_vez
    when '2_semanas' then p_primeira + 14 * p_vez
    when '3_semanas' then p_primeira + 21 * p_vez
    when '4_semanas' then p_primeira + 28 * p_vez
    when 'mensal' then (p_primeira + make_interval(months => p_vez))::date
  end
$$;

create function privado.horarios_da_repeticao(p_salao_id uuid, p_inicio timestamptz, p_repeticao jsonb)
returns setof timestamptz
language plpgsql stable set search_path = '' as $$
declare
  v_fuso text;
  v_local timestamp;
  v_frequencia text;
  v_vezes integer;
  v_ate date;
  v_limite date;
  v_dia date;
  v_vez integer := 1;
begin
  select s.fuso_horario into v_fuso from public.salao s where s.id = p_salao_id;
  if v_fuso is null or p_inicio is null or p_repeticao is null or jsonb_typeof(p_repeticao) <> 'object'
    or jsonb_typeof(p_repeticao -> 'frequencia') is distinct from 'string'
    or (p_repeticao ->> 'frequencia') not in ('semanal', '2_semanas', '3_semanas', '4_semanas', 'mensal')
    or (p_repeticao ? 'vezes') = (p_repeticao ? 'ate') then
    raise exception 'repeticao_invalida';
  end if;
  v_frequencia := p_repeticao ->> 'frequencia';
  v_local := p_inicio at time zone v_fuso;
  v_limite := ((now() at time zone v_fuso)::date + interval '1 year')::date;

  if p_repeticao ? 'vezes' then
    if jsonb_typeof(p_repeticao -> 'vezes') is distinct from 'number'
      or (p_repeticao ->> 'vezes')::numeric not between 2 and 52
      or (p_repeticao ->> 'vezes')::numeric <> trunc((p_repeticao ->> 'vezes')::numeric) then
      raise exception 'repeticao_invalida';
    end if;
    v_vezes := (p_repeticao ->> 'vezes')::integer;
  else
    if jsonb_typeof(p_repeticao -> 'ate') is distinct from 'string'
      or (p_repeticao ->> 'ate') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
      raise exception 'repeticao_invalida';
    end if;
    begin
      v_ate := (p_repeticao ->> 'ate')::date;
    exception when others then
      raise exception 'repeticao_invalida';
    end;
    if v_ate > v_limite then
      raise exception 'repeticao_muito_longa';
    end if;
  end if;

  loop
    v_dia := privado.data_da_repeticao(v_local::date, v_frequencia, v_vez);
    exit when (v_vezes is not null and v_vez >= v_vezes) or (v_ate is not null and v_dia > v_ate);
    if v_dia > v_limite then
      raise exception 'repeticao_muito_longa';
    end if;
    return next (v_dia + v_local::time) at time zone v_fuso;
    v_vez := v_vez + 1;
  end loop;

  if v_vez = 1 then
    raise exception 'repeticao_invalida';
  end if;
end;
$$;

create function privado.situacao_do_horario(
  p_salao_id uuid,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_fim timestamptz,
  p_ignorar bigint[]
) returns text
language plpgsql stable set search_path = '' as $$
declare
  v_fuso text;
begin
  select s.fuso_horario into v_fuso from public.salao s where s.id = p_salao_id;
  if p_fim <= now() then
    return 'ja_passou';
  end if;
  if (p_inicio at time zone v_fuso)::date > ((now() at time zone v_fuso)::date + interval '1 year')::date then
    return 'muito_distante';
  end if;
  if exists (
    select 1 from public.agendamentos a
    where a.profissional_id = p_profissional_id
      and a.status <> 'cancelado'
      and tstzrange(a.inicio, a.fim) && tstzrange(p_inicio, p_fim)
      and not (a.id = any (coalesce(p_ignorar, '{}'::bigint[])))
  ) then
    return 'ocupado';
  end if;
  if exists (
    select 1 from public.bloqueios b
    where b.profissional_id = p_profissional_id and tstzrange(b.inicio, b.fim) && tstzrange(p_inicio, p_fim)
  ) then
    return 'bloqueado';
  end if;
  if not exists (
    select 1 from privado.turnos_do_dia(p_salao_id, p_profissional_id, (p_inicio at time zone v_fuso)::date)
  ) then
    return 'folga';
  end if;
  if not privado.dentro_do_expediente(p_salao_id, p_profissional_id, p_inicio, p_fim) then
    return 'fora_do_expediente';
  end if;
  return 'livre';
end;
$$;

create function privado.pode_marcar(p_situacao text, p_marcar_fora boolean) returns boolean
language sql immutable set search_path = '' as $$
  select p_situacao = 'livre' or (coalesce(p_marcar_fora, false) and p_situacao in ('folga', 'fora_do_expediente'))
$$;

create function privado.copiar_para_a_serie(p_original public.agendamentos, p_serie_id bigint, p_inicio timestamptz)
returns bigint
language plpgsql set search_path = '' as $$
declare
  v_id bigint;
  v_pix boolean;
begin
  v_pix := p_original.forma_pagamento = 'pix'
    and coalesce((select s.pix_ativo from public.salao s where s.id = p_original.salao_id), false);

  insert into public.agendamentos (
    salao_id, cliente_id, profissional_id, inicio, fim, forma_pagamento, observacoes, serie_id
  ) values (
    p_original.salao_id, p_original.cliente_id, p_original.profissional_id, p_inicio,
    p_inicio + (p_original.fim - p_original.inicio), case when v_pix then 'pix' else 'salao' end,
    p_original.observacoes, p_serie_id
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

create function privado.este_e_os_proximos(p_agendamento public.agendamentos)
returns setof public.agendamentos
language sql stable set search_path = '' as $$
  select a.*
  from public.agendamentos a
  where a.salao_id = p_agendamento.salao_id
    and (
      a.id = p_agendamento.id
      or (
        p_agendamento.serie_id is not null
        and a.serie_id = p_agendamento.serie_id
        and a.status = 'agendado'
        and a.inicio > p_agendamento.inicio
        and a.inicio > now()
        and (a.profissional_id = privado.meu_profissional() or privado.sou_dono())
      )
    )
$$;

create function privado.trocar_horario(p_agendamento public.agendamentos, p_inicio timestamptz, p_profissional_id bigint)
returns void
language plpgsql set search_path = '' as $$
declare
  v_itens jsonb;
  v_item record;
  v_valor numeric := p_agendamento.valor_total;
begin
  if p_profissional_id <> p_agendamento.profissional_id then
    select jsonb_agg(jsonb_build_object('servico_id', i.servico_id, 'variacao_id', i.variacao_id) order by i.id)
    into v_itens
    from public.agendamento_servicos i
    where i.agendamento_id = p_agendamento.id;

    if v_itens is not null then
      for v_item in select c.* from privado.calcular_itens(p_agendamento.salao_id, p_profissional_id, v_itens) c loop
        update public.agendamento_servicos i
        set preco = v_item.preco
        where i.agendamento_id = p_agendamento.id and i.servico_id = v_item.servico_id;
      end loop;
      select sum(i.preco) into v_valor from public.agendamento_servicos i where i.agendamento_id = p_agendamento.id;
    end if;
  end if;

  update public.agendamentos a
  set profissional_id = p_profissional_id,
      inicio = p_inicio,
      fim = p_inicio + (p_agendamento.fim - p_agendamento.inicio),
      valor_total = v_valor
  where a.id = p_agendamento.id;

  if v_valor is distinct from p_agendamento.valor_total
    and p_agendamento.forma_pagamento = 'pix' and not p_agendamento.pago then
    update public.agendamentos a
    set valor_pix = coalesce(privado.valor_do_pix(a.id), a.valor_pix)
    where a.id = p_agendamento.id;
  end if;
end;
$$;

create function privado.agendamento_da_equipe(p_agendamento_id bigint) returns public.agendamentos
language sql stable set search_path = '' as $$
  select a.*
  from public.agendamentos a
  where a.id = p_agendamento_id
    and a.salao_id = privado.meu_salao()
    and (a.profissional_id = privado.meu_profissional() or privado.sou_dono())
$$;

create function privado.conferir_novo_profissional(p_profissional_id bigint) returns uuid
language plpgsql stable set search_path = '' as $$
declare
  v_salao_id uuid;
begin
  if p_profissional_id is null then
    raise exception 'profissional_invalido';
  end if;
  v_salao_id := privado.conferir_permissao_de_agenda(p_profissional_id);
  if not exists (select 1 from public.profissionais p where p.id = p_profissional_id and p.ativo) then
    raise exception 'profissional_invalido';
  end if;
  return v_salao_id;
end;
$$;


create function public.previa_da_repeticao(
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_duracao_min integer,
  p_repeticao jsonb
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.conferir_novo_profissional(p_profissional_id);
begin
  if p_duracao_min is null or p_duracao_min not between 5 and 720 then
    raise exception 'horario_invalido';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'inicio', h,
      'situacao', privado.situacao_do_horario(v_salao_id, p_profissional_id, h, h + make_interval(mins => p_duracao_min), null)
    ) order by h), '[]'::jsonb)
    from privado.horarios_da_repeticao(v_salao_id, p_inicio, p_repeticao) h
  );
end;
$$;

create function public.repetir_agendamento(
  p_agendamento_id bigint,
  p_repeticao jsonb,
  p_marcar_fora boolean default false
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_original public.agendamentos;
  v_horarios timestamptz[];
  v_inicio timestamptz;
  v_situacao text;
  v_serie_id bigint;
  v_id bigint;
  v_criados jsonb := '[]'::jsonb;
  v_pulados jsonb := '[]'::jsonb;
begin
  v_original := privado.agendamento_da_equipe(p_agendamento_id);
  if v_original.id is null then
    raise exception 'nao_encontrado';
  end if;
  perform 1 from public.agendamentos a where a.id = v_original.id for update;
  select a.* into v_original from public.agendamentos a where a.id = v_original.id;

  if v_original.status = 'cancelado' then
    raise exception 'mudanca_invalida';
  end if;
  if v_original.serie_id is not null and exists (
    select 1 from public.agendamentos a
    where a.serie_id = v_original.serie_id and a.status = 'agendado' and a.inicio > v_original.inicio
  ) then
    raise exception 'ja_repete';
  end if;
  if not exists (select 1 from public.profissionais p where p.id = v_original.profissional_id and p.ativo) then
    raise exception 'profissional_invalido';
  end if;
  if exists (select 1 from public.clientes c where c.id = v_original.cliente_id and c.removido_em is not null) then
    raise exception 'cliente_nao_encontrado';
  end if;

  select array_agg(h order by h) into v_horarios
  from privado.horarios_da_repeticao(v_original.salao_id, v_original.inicio, p_repeticao) h;

  insert into public.series (salao_id, frequencia)
  values (v_original.salao_id, p_repeticao ->> 'frequencia')
  returning id into v_serie_id;

  foreach v_inicio in array v_horarios loop
    v_situacao := privado.situacao_do_horario(
      v_original.salao_id, v_original.profissional_id, v_inicio, v_inicio + (v_original.fim - v_original.inicio), null
    );
    v_id := null;
    if privado.pode_marcar(v_situacao, p_marcar_fora) then
      begin
        v_id := privado.copiar_para_a_serie(v_original, v_serie_id, v_inicio);
      exception when exclusion_violation then
        v_situacao := 'ocupado';
      end;
    end if;
    if v_id is not null then
      v_criados := v_criados || jsonb_build_object('id', v_id, 'inicio', v_inicio, 'situacao', v_situacao);
    else
      v_pulados := v_pulados || jsonb_build_object('inicio', v_inicio, 'situacao', v_situacao);
    end if;
  end loop;

  if jsonb_array_length(v_criados) = 0 then
    raise exception 'nenhuma_data_livre';
  end if;

  update public.agendamentos a set serie_id = v_serie_id where a.id = v_original.id;

  return jsonb_build_object('serie_id', v_serie_id, 'criados', v_criados, 'pulados', v_pulados);
end;
$$;

create function public.salao_criar_agendamento_repetido(
  p_itens jsonb,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_cliente_id bigint,
  p_nome text,
  p_telefone text,
  p_observacoes text,
  p_forma_pagamento text,
  p_duracao_min integer,
  p_repeticao jsonb,
  p_marcar_fora boolean
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_id bigint;
begin
  v_id := public.salao_criar_agendamento(
    p_itens, p_profissional_id, p_inicio, p_cliente_id, p_nome, p_telefone, p_observacoes, p_forma_pagamento, p_duracao_min
  );
  return jsonb_build_object('agendamento_id', v_id) || public.repetir_agendamento(v_id, p_repeticao, p_marcar_fora);
end;
$$;

create function public.cancelar_este_e_os_proximos(p_agendamento_id bigint) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
  v_quantos integer;
begin
  v_agendamento := privado.agendamento_da_equipe(p_agendamento_id);
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  perform 1 from public.agendamentos a where a.id = v_agendamento.id for update;
  select a.* into v_agendamento from public.agendamentos a where a.id = v_agendamento.id;

  if v_agendamento.status <> 'agendado' then
    raise exception 'mudanca_invalida';
  end if;
  if v_agendamento.serie_id is null then
    raise exception 'nao_e_serie';
  end if;

  update public.agendamentos a
  set status = 'cancelado'
  where a.id in (select x.id from privado.este_e_os_proximos(v_agendamento) x)
    and a.status = 'agendado';
  get diagnostics v_quantos = row_count;
  return v_quantos;
end;
$$;

create function privado.conferir_remarcacao(
  p_agendamento_id bigint,
  p_inicio timestamptz,
  p_profissional_id bigint,
  p_proximos boolean
) returns public.agendamentos
language plpgsql stable set search_path = '' as $$
declare
  v_agendamento public.agendamentos := privado.agendamento_da_equipe(p_agendamento_id);
begin
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  if v_agendamento.status <> 'agendado' then
    raise exception 'mudanca_invalida';
  end if;
  if v_agendamento.inicio <= now() then
    raise exception 'ja_passou';
  end if;
  perform privado.conferir_novo_profissional(p_profissional_id);
  if p_inicio is null then
    raise exception 'horario_invalido';
  end if;
  if coalesce(p_proximos, false) and v_agendamento.serie_id is null then
    raise exception 'nao_e_serie';
  end if;
  return v_agendamento;
end;
$$;

create function public.previa_da_remarcacao(
  p_agendamento_id bigint,
  p_inicio timestamptz,
  p_profissional_id bigint,
  p_proximos boolean default false
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos := privado.conferir_remarcacao(p_agendamento_id, p_inicio, p_profissional_id, p_proximos);
  v_fuso text;
  v_desvio interval;
  v_ids bigint[];
begin
  select s.fuso_horario into v_fuso from public.salao s where s.id = v_agendamento.salao_id;
  v_desvio := (p_inicio at time zone v_fuso) - (v_agendamento.inicio at time zone v_fuso);

  select array_agg(x.id) into v_ids
  from privado.este_e_os_proximos(v_agendamento) x
  where x.id = v_agendamento.id or coalesce(p_proximos, false);

  return (
    select jsonb_agg(jsonb_build_object(
      'id', m.id, 'de', m.de, 'para', m.para,
      'situacao', privado.situacao_do_horario(v_agendamento.salao_id, p_profissional_id, m.para, m.para + m.duracao, v_ids)
    ) order by m.de)
    from (
      select a.id, a.inicio as de, ((a.inicio at time zone v_fuso) + v_desvio) at time zone v_fuso as para,
        a.fim - a.inicio as duracao
      from public.agendamentos a
      where a.id = any (v_ids)
    ) m
  );
end;
$$;

create function public.salao_remarcar_agendamento(
  p_agendamento_id bigint,
  p_inicio timestamptz,
  p_profissional_id bigint,
  p_proximos boolean default false,
  p_marcar_fora boolean default false
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
  v_fuso text;
  v_desvio interval;
  v_alvo public.agendamentos;
  v_novo timestamptz;
  v_situacao text;
  v_moveu boolean;
  v_situacao_deste text;
  v_movidos jsonb := '[]'::jsonb;
  v_pulados jsonb := '[]'::jsonb;
begin
  v_agendamento := privado.agendamento_da_equipe(p_agendamento_id);
  if v_agendamento.id is not null then
    perform 1 from public.agendamentos a where a.id = v_agendamento.id for update;
  end if;
  v_agendamento := privado.conferir_remarcacao(p_agendamento_id, p_inicio, p_profissional_id, p_proximos);

  select s.fuso_horario into v_fuso from public.salao s where s.id = v_agendamento.salao_id;
  v_desvio := (p_inicio at time zone v_fuso) - (v_agendamento.inicio at time zone v_fuso);

  for v_alvo in
    select a.*
    from public.agendamentos a
    where a.id in (
      select x.id from privado.este_e_os_proximos(v_agendamento) x
      where x.id = v_agendamento.id or coalesce(p_proximos, false)
    )
    order by case when v_desvio > interval '0' then a.inicio end desc nulls last, a.inicio
    for update
  loop
    v_novo := ((v_alvo.inicio at time zone v_fuso) + v_desvio) at time zone v_fuso;
    v_situacao := privado.situacao_do_horario(
      v_alvo.salao_id, p_profissional_id, v_novo, v_novo + (v_alvo.fim - v_alvo.inicio), array[v_alvo.id]
    );
    v_moveu := false;
    if privado.pode_marcar(v_situacao, p_marcar_fora) then
      begin
        perform privado.trocar_horario(v_alvo, v_novo, p_profissional_id);
        v_moveu := true;
      exception
        when exclusion_violation then
          v_situacao := 'ocupado';
        when raise_exception then
          v_situacao := sqlerrm;
      end;
    end if;

    if v_moveu then
      v_movidos := v_movidos || jsonb_build_object('id', v_alvo.id, 'de', v_alvo.inicio, 'para', v_novo);
    elsif v_alvo.id = v_agendamento.id then
      v_situacao_deste := v_situacao;
    else
      v_pulados := v_pulados || jsonb_build_object('id', v_alvo.id, 'de', v_alvo.inicio, 'para', v_novo, 'situacao', v_situacao);
    end if;
  end loop;

  if v_situacao_deste is not null then
    raise exception '%', case v_situacao_deste
      when 'ocupado' then 'horario_ocupado'
      when 'bloqueado' then 'horario_bloqueado'
      when 'folga' then 'fora_do_expediente'
      else v_situacao_deste
    end;
  end if;

  return jsonb_build_object('movidos', v_movidos, 'pulados', v_pulados);
end;
$$;


create or replace function public.criar_agendamento(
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
  v_salao public.salao;
  v_nome text := btrim(p_nome);
  v_observacoes text := nullif(btrim(p_observacoes), '');
  v_escolha record;
  v_duracao integer;
  v_cliente_id bigint;
  v_agendamento_id bigint;
  v_codigo text;
  v_valor numeric;
  v_valor_pix numeric;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;

  if v_nome is null or char_length(v_nome) not between 2 and 80 then
    raise exception 'nome_invalido';
  end if;
  if p_telefone is null or p_telefone !~ '^[0-9]{10,11}$' then
    raise exception 'telefone_invalido';
  end if;
  if char_length(v_observacoes) > 200 then
    raise exception 'observacoes_invalidas';
  end if;
  if coalesce(p_forma_pagamento, '') not in ('salao', 'pix') or (p_forma_pagamento = 'pix' and not v_salao.pix_ativo) then
    raise exception 'forma_de_pagamento_invalida';
  end if;

  if (
    select count(*) from public.agendamentos a
    join public.clientes c on c.id = a.cliente_id
    where c.salao_id = v_salao.id and c.telefone = p_telefone
      and a.status = 'agendado' and a.inicio > now() and a.serie_id is null
  ) >= 3 then
    raise exception 'limite_de_agendamentos';
  end if;

  select e.* into v_escolha
  from privado.escolher_profissional(v_salao.id, p_profissional_id, p_itens, p_inicio, null, false) e;

  select sum((e.value ->> 'duracao_min')::integer) into v_duracao from jsonb_array_elements(v_escolha.itens) e;

  insert into public.clientes (salao_id, nome, telefone)
  values (v_salao.id, v_nome, p_telefone)
  on conflict (salao_id, telefone) do nothing
  returning id into v_cliente_id;
  if v_cliente_id is null then
    select c.id into v_cliente_id from public.clientes c where c.salao_id = v_salao.id and c.telefone = p_telefone;
  end if;

  v_codigo := encode(extensions.gen_random_bytes(32), 'hex');

  begin
    insert into public.agendamentos (
      salao_id, cliente_id, profissional_id, inicio, fim, forma_pagamento, observacoes, codigo_hash
    ) values (
      v_salao.id, v_cliente_id, v_escolha.profissional_id, p_inicio, p_inicio + make_interval(mins => v_duracao),
      p_forma_pagamento, v_observacoes, extensions.digest(v_codigo, 'sha256')
    )
    returning id into v_agendamento_id;
  exception when exclusion_violation then
    raise exception 'horario_ocupado';
  end;

  v_valor := privado.gravar_itens(v_salao.id, v_agendamento_id, v_escolha.itens);
  update public.agendamentos a set valor_total = v_valor where a.id = v_agendamento_id;

  if p_forma_pagamento = 'pix' then
    v_valor_pix := privado.valor_do_pix(v_agendamento_id);
    if v_valor_pix is null then
      raise exception 'forma_de_pagamento_invalida';
    end if;
    update public.agendamentos a set valor_pix = v_valor_pix where a.id = v_agendamento_id;
  end if;

  return privado.agendamento_para_o_cliente(v_agendamento_id)
    || jsonb_build_object('codigo', v_codigo, 'cliente', jsonb_build_object('nome', v_nome, 'telefone', p_telefone));
end;
$$;


revoke all on function
  privado.data_da_repeticao(date, text, integer),
  privado.horarios_da_repeticao(uuid, timestamptz, jsonb),
  privado.situacao_do_horario(uuid, bigint, timestamptz, timestamptz, bigint[]),
  privado.pode_marcar(text, boolean),
  privado.copiar_para_a_serie(public.agendamentos, bigint, timestamptz),
  privado.este_e_os_proximos(public.agendamentos),
  privado.trocar_horario(public.agendamentos, timestamptz, bigint),
  privado.agendamento_da_equipe(bigint),
  privado.conferir_novo_profissional(bigint),
  privado.conferir_remarcacao(bigint, timestamptz, bigint, boolean)
from public, anon, authenticated;

revoke all on function
  public.previa_da_repeticao(bigint, timestamptz, integer, jsonb),
  public.repetir_agendamento(bigint, jsonb, boolean),
  public.salao_criar_agendamento_repetido(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, jsonb, boolean),
  public.cancelar_este_e_os_proximos(bigint),
  public.previa_da_remarcacao(bigint, timestamptz, bigint, boolean),
  public.salao_remarcar_agendamento(bigint, timestamptz, bigint, boolean, boolean)
from public, anon, authenticated;

grant execute on function
  public.previa_da_repeticao(bigint, timestamptz, integer, jsonb),
  public.repetir_agendamento(bigint, jsonb, boolean),
  public.salao_criar_agendamento_repetido(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, jsonb, boolean),
  public.cancelar_este_e_os_proximos(bigint),
  public.previa_da_remarcacao(bigint, timestamptz, bigint, boolean),
  public.salao_remarcar_agendamento(bigint, timestamptz, bigint, boolean, boolean)
to authenticated;
