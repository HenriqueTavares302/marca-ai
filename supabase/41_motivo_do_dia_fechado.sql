alter table public.bloqueios
  add column motivo_para_cliente text not null default 'outro';

alter table public.bloqueios
  add constraint bloqueios_motivo_para_cliente
  check (motivo_para_cliente in ('folga', 'ferias', 'feriado', 'compromisso', 'curso', 'outro'));

update public.bloqueios b
set motivo_para_cliente = privado.texto_para_busca(btrim(b.motivo))
where privado.texto_para_busca(btrim(b.motivo)) in ('folga', 'ferias', 'feriado', 'compromisso', 'curso');

create function privado.expediente_todo_bloqueado(p_salao_id uuid, p_profissional_id bigint, p_dia date)
returns boolean
language sql stable set search_path = '' as $$
  with turnos as (
    select tstzrange((p_dia + t.inicio) at time zone s.fuso_horario, (p_dia + t.fim) at time zone s.fuso_horario) as faixa
    from public.salao s
    cross join lateral privado.turnos_do_dia(s.id, p_profissional_id, p_dia) t
    where s.id = p_salao_id
  ),
  bloqueado as (
    select range_agg(tstzrange(b.inicio, b.fim)) as faixas
    from public.bloqueios b
    where b.profissional_id = p_profissional_id
      and b.salao_id = p_salao_id
      and exists (select 1 from turnos t where tstzrange(b.inicio, b.fim) && t.faixa)
  )
  select exists (select 1 from turnos)
    and not exists (
      select 1
      from turnos t cross join bloqueado x
      where tstzmultirange(t.faixa) - coalesce(x.faixas, '{}'::tstzmultirange) <> '{}'::tstzmultirange
    )
$$;

create function privado.fechado_para_o_cliente(p_salao_id uuid, p_profissional_id bigint, p_dia date)
returns boolean
language sql stable set search_path = '' as $$
  select not exists (select 1 from privado.turnos_do_dia(p_salao_id, p_profissional_id, p_dia))
    or privado.dia_inteiro_bloqueado(p_salao_id, p_profissional_id, p_dia)
    or privado.expediente_todo_bloqueado(p_salao_id, p_profissional_id, p_dia)
$$;

create function privado.motivos_do_bloqueio(p_salao_id uuid, p_profissional_id bigint, p_dia date)
returns setof text
language sql stable set search_path = '' as $$
  select b.motivo_para_cliente
  from public.salao s
  join public.bloqueios b on b.profissional_id = p_profissional_id and b.salao_id = p_salao_id
  where s.id = p_salao_id
    and privado.dia_inteiro_bloqueado(p_salao_id, p_profissional_id, p_dia)
    and b.inicio <= (p_dia::timestamp at time zone s.fuso_horario)
    and b.fim >= ((p_dia + 1)::timestamp at time zone s.fuso_horario)
  union
  select b.motivo_para_cliente
  from public.salao s
  cross join lateral privado.turnos_do_dia(s.id, p_profissional_id, p_dia) t
  join public.bloqueios b on b.profissional_id = p_profissional_id and b.salao_id = p_salao_id
    and tstzrange(b.inicio, b.fim)
      && tstzrange((p_dia + t.inicio) at time zone s.fuso_horario, (p_dia + t.fim) at time zone s.fuso_horario)
  where s.id = p_salao_id
    and not privado.dia_inteiro_bloqueado(p_salao_id, p_profissional_id, p_dia)
    and privado.expediente_todo_bloqueado(p_salao_id, p_profissional_id, p_dia)
$$;

create function privado.motivo_do_dia_fechado(p_salao_id uuid, p_profissionais bigint[], p_dia date)
returns text
language sql stable set search_path = '' as $$
  with categorias as (
    select distinct m.motivo
    from unnest(p_profissionais) as p (id)
    cross join lateral privado.motivos_do_bloqueio(p_salao_id, p.id, p_dia) as m (motivo)
  )
  select case
    when (select count(*) from categorias) = 1 then (select c.motivo from categorias c)
    when exists (select 1 from categorias) then 'outro'
    when not exists (
      select 1
      from public.profissionais x
      join public.horarios_trabalho h on h.profissional_id = x.id and h.salao_id = x.salao_id
      where x.salao_id = p_salao_id and x.ativo and h.dia_semana = extract(dow from p_dia)
    ) then 'sem_expediente'
    when not exists (
      select 1
      from unnest(p_profissionais) as p (id)
      join public.horarios_trabalho h on h.profissional_id = p.id and h.salao_id = p_salao_id
      where h.dia_semana = extract(dow from p_dia)
    ) then 'profissional_sem_expediente'
    else 'outro'
  end
$$;

create function privado.outros_atendem(
  p_salao_id uuid,
  p_profissional_id bigint,
  p_itens jsonb,
  p_dia date,
  p_minimo timestamptz,
  p_maximo timestamptz
) returns boolean
language sql stable set search_path = '' as $$
  select exists (
    select 1
    from privado.candidatos(p_salao_id, null, p_itens) c
    where c.profissional_id <> p_profissional_id
      and exists (
        select 1 from privado.livres(p_salao_id, array[c.profissional_id], c.duracao_min, p_dia, null, p_minimo, p_maximo)
      )
  )
$$;

revoke all on function privado.expediente_todo_bloqueado(uuid, bigint, date) from public, anon, authenticated;
revoke all on function privado.fechado_para_o_cliente(uuid, bigint, date) from public, anon, authenticated;
revoke all on function privado.motivos_do_bloqueio(uuid, bigint, date) from public, anon, authenticated;
revoke all on function privado.motivo_do_dia_fechado(uuid, bigint[], date) from public, anon, authenticated;
revoke all on function privado.outros_atendem(uuid, bigint, jsonb, date, timestamptz, timestamptz) from public, anon, authenticated;

create or replace function public.dias_abertos(
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_de date,
  p_ate date,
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
  v_dias jsonb;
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

  v_dias := privado.montar_dias(
    v_salao.id, p_profissional_id,
    v_itens,
    p_de, p_ate,
    v_ignorar,
    v_duracao,
    v_minimo,
    v_maximo
  );

  v_hoje := (now() at time zone v_salao.fuso_horario)::date;
  v_ultimo_dia := (v_maximo at time zone v_salao.fuso_horario)::date;

  select array_agg(c.profissional_id order by c.profissional_id) into v_candidatos
  from privado.candidatos(v_salao.id, p_profissional_id, v_itens) c;

  return (
    select jsonb_agg(
      case
        when x.data < v_hoje or x.data > v_ultimo_dia then x.dia
        when (x.dia ->> 'tem_horario_livre')::boolean then x.dia
        when (x.dia ->> 'aberto')::boolean and exists (
          select 1 from unnest(v_candidatos) as c (id)
          where not privado.fechado_para_o_cliente(v_salao.id, c.id, x.data)
        ) then x.dia
        else jsonb_build_object(
            'data', x.dia -> 'data',
            'aberto', false,
            'tem_horario_livre', false,
            'motivo', privado.motivo_do_dia_fechado(v_salao.id, v_candidatos, x.data)
          )
          || case
               when p_profissional_id is not null and p_remarcar_id is null then jsonb_build_object(
                 'outros_atendem',
                 privado.outros_atendem(v_salao.id, p_profissional_id, v_itens, x.data, v_minimo, v_maximo)
               )
               else '{}'::jsonb
             end
      end
      order by x.ordem
    )
    from jsonb_array_elements(v_dias) with ordinality as d (dia, ordem)
    cross join lateral (select d.dia, d.ordem, (d.dia ->> 'data')::date as data) x
  );
end;
$$;
