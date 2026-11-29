create table privado.lembretes (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  agendamento_id bigint not null,
  endpoint text not null,
  p256dh text not null,
  auth text not null,
  marcado_em timestamptz not null,
  enviado_1d_em timestamptz,
  enviado_2h_em timestamptz,
  criado_em timestamptz not null default now(),
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade,
  unique (agendamento_id, endpoint),
  constraint endpoint_de_servico_de_push check (
    char_length(endpoint) <= 1000
    and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
  ),
  constraint chaves_da_inscricao check (
    p256dh ~ '^[A-Za-z0-9_-]{86,88}={0,2}$' and auth ~ '^[A-Za-z0-9_-]{21,24}={0,2}$'
  )
);

create index on privado.lembretes (agendamento_id);

alter table privado.lembretes enable row level security;
revoke all on privado.lembretes from public, anon, authenticated;


create function privado.agendamento_pelo_codigo(p_agendamento_id bigint, p_codigo text) returns public.agendamentos
language sql stable security definer set search_path = '' as $$
  select a.* from public.agendamentos a
  where a.id = p_agendamento_id and a.codigo_hash = extensions.digest(coalesce(p_codigo, ''), 'sha256')
$$;


create function public.ligar_lembrete(
  p_agendamento_id bigint,
  p_codigo text,
  p_endpoint text,
  p_p256dh text,
  p_auth text
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
begin
  v_agendamento := privado.agendamento_pelo_codigo(p_agendamento_id, p_codigo);
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  if v_agendamento.status <> 'agendado' or v_agendamento.inicio <= now() then
    raise exception 'nao_agendado';
  end if;
  if p_endpoint is null or p_p256dh is null or p_auth is null
    or char_length(p_endpoint) > 1000
    or p_endpoint !~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
    or p_p256dh !~ '^[A-Za-z0-9_-]{86,88}={0,2}$'
    or p_auth !~ '^[A-Za-z0-9_-]{21,24}={0,2}$' then
    raise exception 'inscricao_invalida';
  end if;
  if (select count(*) from privado.lembretes l
      where l.agendamento_id = v_agendamento.id and l.endpoint <> p_endpoint) >= 3 then
    raise exception 'lembretes_demais';
  end if;

  insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
  values (v_agendamento.salao_id, v_agendamento.id, p_endpoint, p_p256dh, p_auth, v_agendamento.criado_em)
  on conflict (agendamento_id, endpoint) do update
    set p256dh = excluded.p256dh, auth = excluded.auth;

  return jsonb_build_object('ligado', true);
end;
$$;


create function public.desligar_lembrete(p_agendamento_id bigint, p_codigo text, p_endpoint text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
begin
  v_agendamento := privado.agendamento_pelo_codigo(p_agendamento_id, p_codigo);
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  delete from privado.lembretes l where l.agendamento_id = v_agendamento.id and l.endpoint = p_endpoint;
  return jsonb_build_object('ligado', false);
end;
$$;


create function public.lembretes_ligados(p_codigos text[], p_endpoint text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_codigos is null or cardinality(p_codigos) = 0 or p_endpoint is null then
    return '[]'::jsonb;
  end if;
  if cardinality(p_codigos) > 100 then
    raise exception 'codigos_demais';
  end if;
  return coalesce((
    select jsonb_agg(a.id order by a.id)
    from public.agendamentos a
    where a.codigo_hash in (select extensions.digest(c, 'sha256') from unnest(p_codigos) c)
      and exists (select 1 from privado.lembretes l where l.agendamento_id = a.id and l.endpoint = p_endpoint)
  ), '[]'::jsonb);
end;
$$;


create function public.lembretes_para_enviar() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from privado.lembretes l
  using public.agendamentos a
  where a.id = l.agendamento_id and (a.status <> 'agendado' or a.inicio <= now());

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', x.id,
      'tipo', x.tipo,
      'endpoint', x.endpoint,
      'p256dh', x.p256dh,
      'auth', x.auth,
      'dia', case when (x.inicio at time zone x.fuso)::date = (now() at time zone x.fuso)::date then 'hoje' else 'amanha' end,
      'hora', to_char(x.inicio at time zone x.fuso, 'HH24:MI'),
      'servicos', x.servicos,
      'salao', x.salao
    ) order by x.inicio)
    from (
      select l.id, l.endpoint, l.p256dh, l.auth, a.inicio, s.fuso_horario as fuso, s.nome as salao,
        case
          when l.enviado_2h_em is null and a.inicio <= now() + interval '2 hours'
            and l.marcado_em <= a.inicio - interval '2 hours' then '2h'
          else '1d'
        end as tipo,
        coalesce((
          select string_agg(case when v.id is null then sv.nome else sv.nome || ' · ' || v.nome end, ' + ' order by i.id)
          from public.agendamento_servicos i
          join public.servicos sv on sv.id = i.servico_id
          left join public.servico_variacoes v on v.id = i.variacao_id
          where i.agendamento_id = a.id
        ), '') as servicos
      from privado.lembretes l
      join public.agendamentos a on a.id = l.agendamento_id
      join public.salao s on s.id = a.salao_id
      where a.status = 'agendado' and a.inicio > now()
        and (
          (l.enviado_2h_em is null and a.inicio <= now() + interval '2 hours'
            and l.marcado_em <= a.inicio - interval '2 hours')
          or (l.enviado_1d_em is null and a.inicio <= now() + interval '24 hours' and a.inicio > now() + interval '2 hours'
            and l.marcado_em <= a.inicio - interval '24 hours')
        )
      limit 500
    ) x
  ), '[]'::jsonb);
end;
$$;


create function public.marcar_lembretes(p_enviados jsonb, p_apagar bigint[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_marcados integer := 0;
  v_apagados integer := 0;
begin
  if p_enviados is not null and jsonb_typeof(p_enviados) = 'array' then
    update privado.lembretes l
    set enviado_1d_em = case when e.tipo = '1d' then now() else l.enviado_1d_em end,
        enviado_2h_em = case when e.tipo = '2h' then now() else l.enviado_2h_em end
    from jsonb_to_recordset(p_enviados) as e (id bigint, tipo text)
    where l.id = e.id and e.tipo in ('1d', '2h');
    get diagnostics v_marcados = row_count;
  end if;
  if p_apagar is not null and cardinality(p_apagar) > 0 then
    delete from privado.lembretes l where l.id = any (p_apagar);
    get diagnostics v_apagados = row_count;
  end if;
  return jsonb_build_object('marcados', v_marcados, 'apagados', v_apagados);
end;
$$;


create function privado.zerar_lembretes() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'agendado' then
    delete from privado.lembretes l where l.agendamento_id = new.id;
  elsif new.inicio is distinct from old.inicio then
    update privado.lembretes l
    set enviado_1d_em = null, enviado_2h_em = null, marcado_em = now()
    where l.agendamento_id = new.id;
  end if;
  return null;
end;
$$;

create trigger zerar_lembretes
after update of inicio, status on public.agendamentos
for each row execute function privado.zerar_lembretes();


revoke all on function
  privado.agendamento_pelo_codigo(bigint, text),
  privado.zerar_lembretes()
from public, anon, authenticated, service_role;

revoke all on function
  public.ligar_lembrete(bigint, text, text, text, text),
  public.desligar_lembrete(bigint, text, text),
  public.lembretes_ligados(text[], text),
  public.lembretes_para_enviar(),
  public.marcar_lembretes(jsonb, bigint[])
from public, anon, authenticated, service_role;

grant execute on function
  public.ligar_lembrete(bigint, text, text, text, text),
  public.desligar_lembrete(bigint, text, text),
  public.lembretes_ligados(text[], text)
to anon, authenticated;

grant execute on function
  public.lembretes_para_enviar(),
  public.marcar_lembretes(jsonb, bigint[])
to service_role;
