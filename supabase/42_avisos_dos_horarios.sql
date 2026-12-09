create function privado.pausas_do_dia(p_salao_id uuid, p_profissionais bigint[], p_dia date, p_minimo timestamptz)
returns jsonb
language sql stable set search_path = '' as $$
  with turnos as (
    select p.id as profissional_id,
      tstzrange((p_dia + t.inicio) at time zone s.fuso_horario, (p_dia + t.fim) at time zone s.fuso_horario) as faixa
    from public.salao s
    cross join unnest(p_profissionais) as p (id)
    cross join lateral privado.turnos_do_dia(s.id, p.id, p_dia) t
    where s.id = p_salao_id
  ),
  expedientes as (
    select t.profissional_id, range_agg(t.faixa) as expediente
    from turnos t
    group by t.profissional_id
  ),
  parados as (
    select e.profissional_id, e.expediente,
      e.expediente * coalesce((
        select range_agg(tstzrange(b.inicio, b.fim))
        from public.bloqueios b
        where b.salao_id = p_salao_id and b.profissional_id = e.profissional_id
          and tstzmultirange(tstzrange(b.inicio, b.fim)) && e.expediente
      ), '{}'::tstzmultirange) as parado
    from expedientes e
  ),
  geral as (
    select
      (select range_agg(u.r) from parados x cross join lateral unnest(x.expediente) as u (r)) as expediente,
      coalesce(
        (select range_agg(u.r) from parados x cross join lateral unnest(x.expediente - x.parado) as u (r)),
        '{}'::tstzmultirange
      ) as livre
  ),
  pedacos as (
    select tstzmultirange(p.faixa) * g.expediente as dentro
    from geral g
    cross join lateral unnest(tstzmultirange(tstzrange(lower(g.expediente), upper(g.expediente))) - g.livre) as p (faixa)
    where g.expediente is not null
  ),
  medidos as (
    select lower(d.dentro) as inicio, upper(d.dentro) as fim, d.dentro,
      (select sum(upper(u.q) - lower(u.q)) from unnest(d.dentro) as u (q)) as tempo
    from pedacos d
    where not isempty(d.dentro)
  ),
  escolhidos as (
    select m.inicio, m.fim, m.dentro
    from medidos m
    where m.tempo >= interval '60 minutes' and m.fim > p_minimo
    order by m.inicio
    limit 3
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'inicio', to_char(e.inicio at time zone s.fuso_horario, 'HH24:MI'),
    'fim', to_char(e.fim at time zone s.fuso_horario, 'HH24:MI'),
    'desde_o_inicio', e.inicio = lower(g.expediente),
    'ate_o_fim', e.fim = upper(g.expediente),
    'motivo', (
      select case when count(distinct b.motivo_para_cliente) = 1 then min(b.motivo_para_cliente) else 'outro' end
      from parados x
      join public.bloqueios b on b.salao_id = p_salao_id and b.profissional_id = x.profissional_id
      where tstzmultirange(tstzrange(b.inicio, b.fim)) * x.parado * e.dentro <> '{}'::tstzmultirange
    )
  ) order by e.inicio), '[]'::jsonb)
  from escolhidos e
  cross join geral g
  cross join public.salao s
  where s.id = p_salao_id
$$;

create function privado.antecedencia_de_hoje(
  p_salao_id uuid,
  p_profissionais bigint[],
  p_dia date,
  p_duracao_min integer,
  p_minimo timestamptz,
  p_maximo timestamptz
) returns jsonb
language sql stable set search_path = '' as $$
  with grade as (
    select g.inicio
    from unnest(p_profissionais) as p (id)
    cross join lateral privado.grade_do_dia(p_salao_id, p.id, p_dia, p_duracao_min) as g (inicio)
  )
  select case
    when exists (select 1 from grade g where g.inicio >= now() and g.inicio < p_minimo) then jsonb_build_object(
      'a_partir', (
        select to_char(min(g.inicio) at time zone s.fuso_horario, 'HH24:MI')
        from grade g
        where g.inicio >= p_minimo and g.inicio <= p_maximo
      ),
      'minutos', s.antecedencia_minima_minutos
    )
  end
  from public.salao s
  where s.id = p_salao_id
$$;

revoke all on function privado.pausas_do_dia(uuid, bigint[], date, timestamptz) from public, anon, authenticated;
revoke all on function privado.antecedencia_de_hoje(uuid, bigint[], date, integer, timestamptz, timestamptz) from public, anon, authenticated;

create or replace function public.horarios_livres(
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_data date,
  p_remarcar_id bigint default null,
  p_codigo text default null
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_itens jsonb := p_itens;
  v_ignorar bigint;
  v_duracao integer;
  v_minimo timestamptz;
  v_maximo timestamptz;
  v_hoje date;
  v_ultimo_dia date;
  v_candidatos bigint[];
  v_horarios jsonb;
  v_pausas jsonb := '[]'::jsonb;
  v_antecedencia jsonb;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;

  if p_remarcar_id is not null then
    select r.id, r.itens, r.duracao_min into v_ignorar, v_itens, v_duracao
    from privado.agendamento_para_remarcar(v_salao.id, p_remarcar_id, p_codigo) r;
    if not found then
      raise exception 'nao_encontrado';
    end if;
  end if;

  v_minimo := now() + make_interval(mins => v_salao.antecedencia_minima_minutos);
  v_maximo := now() + make_interval(days => v_salao.prazo_para_agendar_dias);

  v_horarios := privado.montar_horarios(
    v_salao.id, p_profissional_id,
    v_itens,
    p_data,
    v_ignorar,
    v_duracao,
    v_minimo,
    v_maximo
  );

  select array_agg(c.profissional_id order by c.profissional_id) into v_candidatos
  from privado.candidatos(v_salao.id, p_profissional_id, v_itens) c;

  v_hoje := (now() at time zone v_salao.fuso_horario)::date;
  v_ultimo_dia := (v_maximo at time zone v_salao.fuso_horario)::date;

  if p_data between v_hoje and v_ultimo_dia then
    if exists (
      select 1 from unnest(v_candidatos) as c (id)
      where not privado.fechado_para_o_cliente(v_salao.id, c.id, p_data)
    ) then
      v_pausas := privado.pausas_do_dia(v_salao.id, v_candidatos, p_data, v_minimo);
    end if;

    if p_data = v_hoje then
      v_antecedencia := privado.antecedencia_de_hoje(
        v_salao.id, v_candidatos, p_data, (v_horarios ->> 'duracao_min')::integer, v_minimo, v_maximo
      );
    end if;
  end if;

  return v_horarios || jsonb_build_object(
    'pausas', v_pausas,
    'candidatos', coalesce(cardinality(v_candidatos), 0),
    'antecedencia', v_antecedencia
  );
end;
$$;
