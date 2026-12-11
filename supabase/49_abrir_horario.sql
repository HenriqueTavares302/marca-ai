create temp table permissoes_antes_do_49 as
select p.oid::regprocedure::text as funcao, p.proacl::text as acl
from pg_proc p
where p.oid in (
  'privado.turnos_do_dia(uuid, bigint, date)'::regprocedure,
  'privado.motivo_do_dia_fechado(uuid, bigint[], date)'::regprocedure
);


create table public.horarios_abertos (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  profissional_id bigint not null,
  data date not null,
  inicio time not null,
  fim time not null,
  aberto_por bigint references public.profissionais (id) on delete set null,
  criado_em timestamptz not null default now(),
  constraint horario_aberto_valido check (
    fim > inicio
    and fim < time '24:00'
    and extract(epoch from (fim - inicio)) between 300 and 43200
    and extract(epoch from inicio)::integer % 300 = 0
    and extract(epoch from fim)::integer % 300 = 0
  ),
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id) on delete cascade
);

create index on public.horarios_abertos (salao_id, profissional_id, data);

alter table public.horarios_abertos enable row level security;

create policy "dono todos, profissional os proprios" on public.horarios_abertos for select to authenticated
  using (
    salao_id = (select privado.meu_salao())
    and ((select privado.sou_dono()) or profissional_id = (select privado.meu_profissional()))
  );

revoke all on table public.horarios_abertos from public, anon, authenticated;
grant select on table public.horarios_abertos to authenticated;

create trigger avisar_mudanca
after insert or update or delete on public.horarios_abertos
for each row execute function privado.avisar_mudanca('horarios');


create or replace function privado.turnos_do_dia(p_salao_id uuid, p_profissional_id bigint, p_dia date)
returns table (inicio time, fim time)
language sql stable set search_path = '' as $$
  with normais as (
    select e.inicio, e.fim
    from public.horarios_especiais e
    where e.salao_id = p_salao_id and e.profissional_id = p_profissional_id and e.data = p_dia
    union all
    select h.inicio, h.fim
    from public.horarios_trabalho h
    where h.salao_id = p_salao_id and h.profissional_id = p_profissional_id
      and h.dia_semana = extract(dow from p_dia)
      and not exists (
        select 1 from public.horarios_especiais e
        where e.salao_id = p_salao_id and e.profissional_id = p_profissional_id and e.data = p_dia
      )
  ),
  abertos as (
    select a.inicio, a.fim
    from public.horarios_abertos a
    where a.salao_id = p_salao_id and a.profissional_id = p_profissional_id and a.data = p_dia
  )
  select n.inicio, n.fim
  from normais n
  where not exists (select 1 from abertos)
  union all
  select lower(j.faixa)::time,
    case when upper(j.faixa) = (p_dia + 1)::timestamp then time '24:00' else upper(j.faixa)::time end
  from (
    select unnest(range_agg(tsrange(p_dia + x.inicio, p_dia + x.fim))) as faixa
    from (select * from normais union all select * from abertos) x
  ) j
  where exists (select 1 from abertos)
$$;


create or replace function privado.motivo_do_dia_fechado(p_salao_id uuid, p_profissionais bigint[], p_dia date)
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
    ) and not exists (
      select 1
      from public.profissionais x
      join public.horarios_abertos a on a.profissional_id = x.id and a.salao_id = x.salao_id
      where x.salao_id = p_salao_id and x.ativo and a.data = p_dia
    ) then 'sem_expediente'
    when not exists (
      select 1
      from unnest(p_profissionais) as p (id)
      join public.horarios_trabalho h on h.profissional_id = p.id and h.salao_id = p_salao_id
      where h.dia_semana = extract(dow from p_dia)
    ) and not exists (
      select 1
      from unnest(p_profissionais) as p (id)
      join public.horarios_abertos a on a.profissional_id = p.id and a.salao_id = p_salao_id
      where a.data = p_dia
    ) then 'profissional_sem_expediente'
    else 'outro'
  end
$$;


create function public.abrir_horario(p_profissional_id bigint, p_data date, p_inicio time, p_duracao_min integer)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.conferir_permissao_de_agenda(p_profissional_id);
  v_salao public.salao;
  v_fim time;
  v_agora timestamp;
  v_faixa tstzrange;
  v_id bigint;
begin
  if p_profissional_id is null or p_data is null or p_inicio is null or p_duracao_min is null then
    raise exception 'pedido_invalido';
  end if;
  if not exists (
    select 1 from public.profissionais p where p.id = p_profissional_id and p.salao_id = v_salao_id and p.ativo
  ) then
    raise exception 'profissional_invalido';
  end if;
  if p_duracao_min < 5 or p_duracao_min > 720 or p_duracao_min % 5 <> 0 then
    raise exception 'duracao_invalida';
  end if;
  if extract(epoch from p_inicio)::integer % 300 <> 0 then
    raise exception 'horario_invalido';
  end if;
  if (extract(epoch from p_inicio) / 60)::integer + p_duracao_min > 23 * 60 + 55 then
    raise exception 'passa_do_dia';
  end if;
  v_fim := p_inicio + make_interval(mins => p_duracao_min);

  select s.* into v_salao from public.salao s where s.id = v_salao_id for update;
  v_agora := now() at time zone v_salao.fuso_horario;
  if p_data + p_inicio <= v_agora then
    raise exception 'ja_passou';
  end if;
  if p_data > v_agora::date + 365 then
    raise exception 'muito_distante';
  end if;

  if tsmultirange(tsrange(p_data + p_inicio, p_data + v_fim)) - coalesce((
    select range_agg(tsrange(p_data + t.inicio, p_data + t.fim))
    from privado.turnos_do_dia(v_salao_id, p_profissional_id, p_data) t
  ), '{}'::tsmultirange) = '{}'::tsmultirange then
    raise exception 'ja_esta_aberto';
  end if;

  if (
    select count(*) from public.horarios_abertos a
    where a.salao_id = v_salao_id and a.profissional_id = p_profissional_id and a.data = p_data
  ) >= 6 then
    raise exception 'horarios_abertos_demais';
  end if;

  insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim, aberto_por)
  values (v_salao_id, p_profissional_id, p_data, p_inicio, v_fim, privado.meu_profissional())
  returning id into v_id;

  v_faixa := tstzrange(
    (p_data + p_inicio) at time zone v_salao.fuso_horario,
    (p_data + v_fim) at time zone v_salao.fuso_horario
  );

  return jsonb_build_object(
    'id', v_id,
    'data', p_data,
    'inicio', to_char(p_inicio, 'HH24:MI'),
    'fim', to_char(v_fim, 'HH24:MI'),
    'bloqueios', coalesce((
      select jsonb_agg(jsonb_build_object(
        'inicio', b.inicio,
        'fim', b.fim,
        'motivo', b.motivo,
        'motivo_para_cliente', b.motivo_para_cliente
      ) order by b.inicio)
      from public.bloqueios b
      where b.salao_id = v_salao_id and b.profissional_id = p_profissional_id
        and tstzrange(b.inicio, b.fim) && v_faixa
    ), '[]'::jsonb)
  );
end;
$$;


create function public.fechar_horario_aberto(p_id bigint)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_aberto public.horarios_abertos;
  v_salao public.salao;
  v_perdido tsmultirange;
begin
  if privado.meu_profissional() is null then
    raise exception 'sem_permissao';
  end if;

  select a.* into v_aberto
  from public.horarios_abertos a
  where a.id = p_id
    and a.salao_id = privado.meu_salao()
    and (privado.sou_dono() or a.profissional_id = privado.meu_profissional());
  if not found then
    raise exception 'nao_encontrado';
  end if;

  select s.* into v_salao from public.salao s where s.id = v_aberto.salao_id for update;
  if ((v_aberto.data + v_aberto.fim) at time zone v_salao.fuso_horario) <= now() then
    raise exception 'ja_passou';
  end if;

  delete from public.horarios_abertos a where a.id = v_aberto.id;

  v_perdido := tsmultirange(tsrange(v_aberto.data + v_aberto.inicio, v_aberto.data + v_aberto.fim)) - coalesce((
    select range_agg(tsrange(v_aberto.data + t.inicio, v_aberto.data + t.fim))
    from privado.turnos_do_dia(v_aberto.salao_id, v_aberto.profissional_id, v_aberto.data) t
  ), '{}'::tsmultirange);

  if exists (
    select 1 from public.agendamentos a
    where a.salao_id = v_aberto.salao_id
      and a.profissional_id = v_aberto.profissional_id
      and a.status = 'agendado'
      and a.fim > now()
      and tsmultirange(tsrange(a.inicio at time zone v_salao.fuso_horario, a.fim at time zone v_salao.fuso_horario)) && v_perdido
  ) then
    raise exception 'tem_agendamento_no_periodo';
  end if;

  return jsonb_build_object('id', v_aberto.id);
end;
$$;


revoke all on function public.abrir_horario(bigint, date, time, integer) from public, anon, authenticated;
revoke all on function public.fechar_horario_aberto(bigint) from public, anon, authenticated;
grant execute on function public.abrir_horario(bigint, date, time, integer) to authenticated;
grant execute on function public.fechar_horario_aberto(bigint) to authenticated;


do $$
begin
  if exists (
    select 1
    from pg_temp.permissoes_antes_do_49 a
    join pg_proc p on p.oid = a.funcao::regprocedure
    where p.proacl::text is distinct from a.acl
  ) or (select count(*) from pg_temp.permissoes_antes_do_49) <> 2 then
    raise exception 'as permissoes de turnos_do_dia ou motivo_do_dia_fechado mudaram';
  end if;
end;
$$;

drop table pg_temp.permissoes_antes_do_49;
