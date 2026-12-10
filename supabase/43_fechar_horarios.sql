alter table public.bloqueios drop constraint bloqueios_motivo_para_cliente;

alter table public.bloqueios
  add constraint bloqueios_motivo_para_cliente
  check (motivo_para_cliente in ('folga', 'ferias', 'feriado', 'compromisso', 'curso', 'outro', 'ocupado'));

create function privado.conferir_bloqueio()
returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.fim > new.inicio + interval '365 days' then
    raise exception 'bloqueio_longo_demais';
  end if;

  if new.motivo_para_cliente = 'ocupado' and new.fim > new.inicio + interval '20 hours' then
    raise exception 'bloqueio_longo_demais';
  end if;

  if tg_op = 'UPDATE' then
    if new.inicio = old.inicio and new.fim = old.fim and new.profissional_id = old.profissional_id then
      return new;
    end if;
  end if;

  if privado.meu_profissional() is null then
    return new;
  end if;

  perform 1 from public.salao s where s.id = new.salao_id for update;

  if exists (
    select 1
    from public.agendamentos a
    where a.salao_id = new.salao_id
      and a.profissional_id = new.profissional_id
      and a.status = 'agendado'
      and tstzrange(a.inicio, a.fim) && tstzrange(new.inicio, new.fim)
  ) then
    raise exception 'tem_agendamento_no_periodo';
  end if;

  return new;
end;
$$;

revoke all on function privado.conferir_bloqueio() from public, anon, authenticated;

create trigger conferir_bloqueio
before insert or update of inicio, fim, profissional_id, motivo_para_cliente on public.bloqueios
for each row execute function privado.conferir_bloqueio();

create or replace function privado.expediente_todo_bloqueado(p_salao_id uuid, p_profissional_id bigint, p_dia date)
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
      and b.motivo_para_cliente <> 'ocupado'
      and exists (select 1 from turnos t where tstzrange(b.inicio, b.fim) && t.faixa)
  )
  select exists (select 1 from turnos)
    and not exists (
      select 1
      from turnos t cross join bloqueado x
      where tstzmultirange(t.faixa) - coalesce(x.faixas, '{}'::tstzmultirange) <> '{}'::tstzmultirange
    )
$$;

create or replace function privado.motivos_do_bloqueio(p_salao_id uuid, p_profissional_id bigint, p_dia date)
returns setof text
language sql stable set search_path = '' as $$
  select b.motivo_para_cliente
  from public.salao s
  join public.bloqueios b on b.profissional_id = p_profissional_id and b.salao_id = p_salao_id
  where s.id = p_salao_id
    and b.motivo_para_cliente <> 'ocupado'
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
    and b.motivo_para_cliente <> 'ocupado'
    and not privado.dia_inteiro_bloqueado(p_salao_id, p_profissional_id, p_dia)
    and privado.expediente_todo_bloqueado(p_salao_id, p_profissional_id, p_dia)
$$;

create or replace function privado.pausas_do_dia(p_salao_id uuid, p_profissionais bigint[], p_dia date, p_minimo timestamptz)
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
          and b.motivo_para_cliente <> 'ocupado'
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
      where b.motivo_para_cliente <> 'ocupado'
        and tstzmultirange(tstzrange(b.inicio, b.fim)) * x.parado * e.dentro <> '{}'::tstzmultirange
    )
  ) order by e.inicio), '[]'::jsonb)
  from escolhidos e
  cross join geral g
  cross join public.salao s
  where s.id = p_salao_id
$$;
