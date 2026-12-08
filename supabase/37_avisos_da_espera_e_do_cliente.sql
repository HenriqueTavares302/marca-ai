alter table privado.avisos_da_equipe drop constraint avisos_da_equipe_url_check;
alter table privado.avisos_da_equipe add constraint avisos_da_equipe_url_check
  check (url ~ '^/salao\?data=[0-9]{4}-[0-9]{2}-[0-9]{2}(&todos=1)?(&espera=1)?$');


create function privado.avisar_equipe_da_espera() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_servicos text;
  v_nome text;
  v_corpo text;
  v_dia text;
begin
  select s.* into v_salao from public.salao s where s.id = new.salao_id;
  if (
    select count(*) from privado.avisos_da_equipe f
    where f.salao_id = new.salao_id and f.criado_em > now() - interval '1 hour'
  ) >= 300 then
    return null;
  end if;

  v_servicos := nullif(privado.servicos_da_espera(new.itens), '');
  if char_length(v_servicos) > 60 then
    v_servicos := left(v_servicos, 59) || '…';
  end if;
  select left(p.nome, 30) into v_nome from public.profissionais p
  where p.id = new.profissional_id and p.salao_id = new.salao_id;
  v_dia := to_char(new.data, 'YYYY-MM-DD');
  v_corpo := (array['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'])[extract(dow from new.data)::integer + 1]
    || ' ' || to_char(new.data, 'DD/MM') || coalesce(' · ' || v_servicos, '') || coalesce(' · com ' || v_nome, '');

  insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
  select distinct on (a.id) new.salao_id, a.id, 'Lista de espera', left(v_corpo, 200), d.url
  from (
    select 1 as ordem, p.id as profissional_id, '/salao?data=' || v_dia || '&espera=1' as url
    from public.profissionais p
    where p.salao_id = new.salao_id and p.ativo
      and (p.id = new.profissional_id
        or (new.profissional_id is null and privado.faz_tudo_da_espera(new.salao_id, p.id, new.itens)))
    union all
    select 2, p.id, '/salao?data=' || v_dia || '&todos=1&espera=1'
    from public.profissionais p
    where v_salao.avisar_dono_de_todos and p.salao_id = new.salao_id and p.papel = 'dono' and p.ativo
  ) d
  join public.profissionais p on p.id = d.profissional_id and p.salao_id = new.salao_id and p.ativo and p.user_id is not null
  join privado.aparelhos_da_equipe a on a.profissional_id = p.id and a.salao_id = p.salao_id and a.conta = p.user_id
  order by a.id, d.ordem;

  if found then
    perform privado.chamar_avisos_da_equipe();
  end if;
  return null;
end;
$$;

create trigger avisar_equipe_da_espera
after insert on privado.lista_de_espera
for each row execute function privado.avisar_equipe_da_espera();


create table privado.avisos_do_cliente (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  lote text not null,
  tipo text not null check (tipo in ('remarcado', 'cancelado')),
  endpoint text not null,
  p256dh text not null,
  auth text not null,
  agendamentos bigint[] not null check (cardinality(agendamentos) between 1 and 400),
  primeiro_inicio timestamptz not null,
  tentativas integer not null default 0,
  pego_em timestamptz,
  criado_em timestamptz not null default now(),
  unique (lote, endpoint, tipo),
  constraint endpoint_de_servico_de_push check (
    char_length(endpoint) <= 1000
    and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
  ),
  constraint chaves_da_inscricao check (
    p256dh ~ '^[A-Za-z0-9_-]{86,88}={0,2}$' and auth ~ '^[A-Za-z0-9_-]{21,24}={0,2}$'
  )
);

create index on privado.avisos_do_cliente (salao_id, criado_em);

alter table privado.avisos_do_cliente enable row level security;
revoke all on privado.avisos_do_cliente from public, anon, authenticated;


create function privado.avisar_cliente_da_mudanca() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_tipo text;
begin
  if old.status <> 'agendado' or old.inicio <= now() then
    return null;
  end if;
  if new.status = 'cancelado' then
    v_tipo := 'cancelado';
  elsif new.status = 'agendado' and new.inicio is distinct from old.inicio then
    v_tipo := 'remarcado';
  else
    return null;
  end if;
  if privado.meu_profissional() is null then
    return null;
  end if;
  if (
    select count(*) from privado.avisos_do_cliente f
    where f.salao_id = new.salao_id and f.criado_em > now() - interval '1 hour'
  ) >= 300 then
    return null;
  end if;

  insert into privado.avisos_do_cliente as f (salao_id, lote, tipo, endpoint, p256dh, auth, agendamentos, primeiro_inicio)
  select new.salao_id, pg_current_xact_id()::text, v_tipo, l.endpoint, l.p256dh, l.auth, array[new.id],
    case when v_tipo = 'cancelado' then old.inicio else new.inicio end
  from privado.lembretes l
  where l.agendamento_id = new.id and l.salao_id = new.salao_id
  on conflict (lote, endpoint, tipo) do update
    set agendamentos = case when excluded.agendamentos[1] = any (f.agendamentos) then f.agendamentos
                            else f.agendamentos || excluded.agendamentos end,
        primeiro_inicio = least(f.primeiro_inicio, excluded.primeiro_inicio);

  if found then
    perform privado.chamar_avisos_da_equipe();
  end if;
  return null;
end;
$$;

create trigger avisar_cliente_da_mudanca
after update of inicio, status on public.agendamentos
for each row
when (old.status = 'agendado' and (new.status is distinct from old.status or new.inicio is distinct from old.inicio))
execute function privado.avisar_cliente_da_mudanca();


create function privado.quando_para_o_cliente(p_inicio timestamptz, p_fuso text) returns text
language sql stable security definer set search_path = '' as $$
  select (array['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'])[extract(dow from p_inicio at time zone p_fuso)::integer + 1]
    || ' ' || to_char(p_inicio at time zone p_fuso, 'DD/MM') || ' às ' || to_char(p_inicio at time zone p_fuso, 'HH24:MI')
$$;

create function privado.texto_do_aviso_do_cliente(p_tipo text, p_quantos bigint, p_salao text, p_quando text) returns text
language sql immutable security definer set search_path = '' as $$
  select case
    when p_tipo = 'remarcado' and p_quantos = 1 then 'Seu horário no ' || p_salao || ' mudou para ' || p_quando || '.'
    when p_tipo = 'remarcado' then 'Seus ' || p_quantos || ' horários no ' || p_salao || ' mudaram. O primeiro agora é ' || p_quando || '.'
    when p_quantos = 1 then 'Seu horário no ' || p_salao || ' de ' || p_quando || ' foi cancelado.'
    else 'Seus ' || p_quantos || ' horários no ' || p_salao || ' a partir de ' || p_quando || ' foram cancelados.'
  end
$$;


create function public.avisos_do_cliente_para_enviar() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_lista jsonb;
begin
  delete from privado.avisos_do_cliente f
  where f.criado_em < now() - interval '1 day' or f.tentativas >= 3;

  with pegos as (
    update privado.avisos_do_cliente f
    set pego_em = now(), tentativas = f.tentativas + 1
    where f.id in (
      select x.id from privado.avisos_do_cliente x
      where x.pego_em is null or x.pego_em < now() - interval '2 minutes'
      order by x.id
      limit 200
      for update skip locked
    )
    returning f.*
  ),
  montados as (
    select g.id, g.tipo, g.endpoint, g.p256dh, g.auth, s.nome as salao, s.slug, s.fuso_horario as fuso,
      case when g.tipo = 'remarcado' then (
        select min(a.inicio) from public.agendamentos a
        where a.id = any (g.agendamentos) and a.salao_id = g.salao_id and a.status = 'agendado'
      ) else g.primeiro_inicio end as quando,
      case when g.tipo = 'remarcado' then (
        select count(*) from public.agendamentos a
        where a.id = any (g.agendamentos) and a.salao_id = g.salao_id and a.status = 'agendado'
      ) else cardinality(g.agendamentos) end as quantos
    from pegos g
    join public.salao s on s.id = g.salao_id
  )
  select jsonb_agg(jsonb_build_object(
    'id', m.id,
    'endpoint', m.endpoint,
    'p256dh', m.p256dh,
    'auth', m.auth,
    'slug', m.slug,
    'titulo', case m.tipo when 'remarcado' then 'Horário remarcado' else 'Horário cancelado' end,
    'corpo', left(privado.texto_do_aviso_do_cliente(m.tipo, m.quantos, m.salao, privado.quando_para_o_cliente(m.quando, m.fuso)), 200)
  ) order by m.id)
  into v_lista
  from montados m
  where m.quantos > 0 and m.quando is not null;

  return coalesce(v_lista, '[]'::jsonb);
end;
$$;


create function public.marcar_avisos_do_cliente(p_enviados bigint[], p_endpoints_recusados text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_enviados integer := 0;
  v_lembretes integer := 0;
begin
  if p_enviados is not null and cardinality(p_enviados) > 0 then
    delete from privado.avisos_do_cliente f where f.id = any (p_enviados);
    get diagnostics v_enviados = row_count;
  end if;
  if p_endpoints_recusados is not null and cardinality(p_endpoints_recusados) > 0 then
    delete from privado.avisos_do_cliente f where f.endpoint = any (p_endpoints_recusados);
    delete from privado.lembretes l where l.endpoint = any (p_endpoints_recusados);
    get diagnostics v_lembretes = row_count;
  end if;
  return jsonb_build_object('enviados', v_enviados, 'lembretes_apagados', v_lembretes);
end;
$$;


revoke all on function
  privado.avisar_equipe_da_espera(),
  privado.avisar_cliente_da_mudanca(),
  privado.quando_para_o_cliente(timestamptz, text),
  privado.texto_do_aviso_do_cliente(text, bigint, text, text)
from public, anon, authenticated, service_role;

revoke all on function
  public.avisos_do_cliente_para_enviar(),
  public.marcar_avisos_do_cliente(bigint[], text[])
from public, anon, authenticated, service_role;

grant execute on function
  public.avisos_do_cliente_para_enviar(),
  public.marcar_avisos_do_cliente(bigint[], text[])
to service_role;
