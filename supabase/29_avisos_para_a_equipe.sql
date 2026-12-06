alter table public.salao add column avisar_dono_de_todos boolean not null default false;
grant update (avisar_dono_de_todos) on public.salao to authenticated;


create table privado.aparelhos_da_equipe (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  profissional_id bigint not null,
  conta uuid not null references auth.users (id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  criado_em timestamptz not null default now(),
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id) on delete cascade,
  constraint endpoint_de_servico_de_push check (
    char_length(endpoint) <= 1000
    and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
  ),
  constraint chaves_da_inscricao check (
    p256dh ~ '^[A-Za-z0-9_-]{86,88}={0,2}$' and auth ~ '^[A-Za-z0-9_-]{21,24}={0,2}$'
  )
);

create index on privado.aparelhos_da_equipe (profissional_id);

alter table privado.aparelhos_da_equipe enable row level security;
revoke all on privado.aparelhos_da_equipe from public, anon, authenticated;


create table privado.avisos_da_equipe (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  aparelho_id bigint not null references privado.aparelhos_da_equipe (id) on delete cascade,
  titulo text not null check (char_length(titulo) between 1 and 80),
  corpo text not null check (char_length(corpo) between 1 and 200),
  url text not null check (url ~ '^/salao\?data=[0-9]{4}-[0-9]{2}-[0-9]{2}(&todos=1)?$'),
  tentativas integer not null default 0,
  pego_em timestamptz,
  criado_em timestamptz not null default now()
);

create index on privado.avisos_da_equipe (aparelho_id);
create index on privado.avisos_da_equipe (salao_id, criado_em);

alter table privado.avisos_da_equipe enable row level security;
revoke all on privado.avisos_da_equipe from public, anon, authenticated;


create function privado.quando_do_aviso(p_inicio timestamptz, p_fuso text) returns text
language sql stable security definer set search_path = '' as $$
  select (array['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'])[extract(dow from p_inicio at time zone p_fuso)::integer + 1]
    || ' ' || to_char(p_inicio at time zone p_fuso, 'DD/MM HH24:MI')
$$;


create function privado.chamar_avisos_da_equipe() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(current_setting('marca_aviso.equipe', true), '') = 'chamado' then
    return;
  end if;
  perform set_config('marca_aviso.equipe', 'chamado', true);
  begin
    perform net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'lembretes_url'),
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-segredo-dos-lembretes', (select decrypted_secret from vault.decrypted_secrets where name = 'lembretes_segredo')
      ),
      body := '{"avisos": true}'::jsonb,
      timeout_milliseconds := 10000
    );
  exception when others then
    null;
  end;
end;
$$;


create function privado.avisar_equipe() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_tipo text;
  v_salao public.salao;
  v_servicos text;
  v_quando text;
  v_corpo text;
  v_url text;
  v_titulo text;
  v_nome text;
begin
  if new.codigo_hash is null then
    return null;
  end if;
  if tg_op = 'INSERT' then
    if new.status <> 'agendado' then
      return null;
    end if;
    v_tipo := 'novo';
  elsif old.status = 'agendado' and new.status = 'cancelado' then
    v_tipo := 'cancelado';
  elsif old.status = 'agendado' and new.status = 'agendado'
    and (new.inicio is distinct from old.inicio or new.profissional_id is distinct from old.profissional_id) then
    v_tipo := 'remarcado';
  else
    return null;
  end if;
  if privado.meu_profissional() is not null then
    return null;
  end if;

  select s.* into v_salao from public.salao s where s.id = new.salao_id;
  if (
    select count(*) from privado.avisos_da_equipe f
    where f.salao_id = new.salao_id and f.criado_em > now() - interval '1 hour'
  ) >= 300 then
    return null;
  end if;

  v_servicos := nullif(privado.servicos_do_agendamento(new.id), '');
  v_servicos := coalesce(v_servicos, 'Atendimento');
  if char_length(v_servicos) > 60 then
    v_servicos := left(v_servicos, 59) || '…';
  end if;
  v_quando := privado.quando_do_aviso(new.inicio, v_salao.fuso_horario);
  v_url := '/salao?data=' || to_char(new.inicio at time zone v_salao.fuso_horario, 'YYYY-MM-DD');
  v_titulo := case v_tipo when 'novo' then 'Novo agendamento' when 'remarcado' then 'Remarcado' else 'Cancelado' end;
  v_corpo := v_servicos || ' · ' || v_quando;
  if v_tipo = 'remarcado' and new.inicio is distinct from old.inicio then
    v_corpo := v_corpo || ' (era ' || privado.quando_do_aviso(old.inicio, v_salao.fuso_horario) || ')';
  end if;
  select left(p.nome, 30) into v_nome from public.profissionais p where p.id = new.profissional_id;

  insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
  select distinct on (a.id) new.salao_id, a.id, d.titulo, left(d.corpo, 200), d.url
  from (
    select 1 as ordem, new.profissional_id as profissional_id, v_titulo as titulo, v_corpo as corpo, v_url as url
    union all
    select 2, old.profissional_id, 'Saiu da sua agenda',
      v_servicos || ' · ' || privado.quando_do_aviso(old.inicio, v_salao.fuso_horario) || ' (remarcado com outro profissional)',
      '/salao?data=' || to_char(old.inicio at time zone v_salao.fuso_horario, 'YYYY-MM-DD')
    where v_tipo = 'remarcado' and old.profissional_id is distinct from new.profissional_id
    union all
    select 3, p.id, v_titulo, v_corpo || ' · com ' || v_nome, v_url || '&todos=1'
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

create constraint trigger avisar_equipe
after insert or update of inicio, profissional_id, status on public.agendamentos
deferrable initially deferred
for each row execute function privado.avisar_equipe();


create function privado.parar_avisos_do_profissional() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from privado.aparelhos_da_equipe a
  where a.profissional_id = new.id and (not new.ativo or new.user_id is distinct from a.conta);
  return null;
end;
$$;

create trigger parar_avisos_do_profissional
after update of ativo, user_id on public.profissionais
for each row when (old.ativo is distinct from new.ativo or old.user_id is distinct from new.user_id)
execute function privado.parar_avisos_do_profissional();


create function public.ligar_avisos_da_equipe(p_endpoint text, p_p256dh text, p_auth text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_eu public.profissionais;
begin
  select p.* into v_eu from public.profissionais p where p.user_id = auth.uid() and p.ativo;
  if v_eu.id is null then
    raise exception 'sem_permissao';
  end if;
  if p_endpoint is null or p_p256dh is null or p_auth is null
    or char_length(p_endpoint) > 1000
    or p_endpoint !~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
    or p_p256dh !~ '^[A-Za-z0-9_-]{86,88}={0,2}$'
    or p_auth !~ '^[A-Za-z0-9_-]{21,24}={0,2}$' then
    raise exception 'inscricao_invalida';
  end if;

  delete from privado.aparelhos_da_equipe a
  where a.endpoint = p_endpoint and (a.profissional_id <> v_eu.id or a.conta <> v_eu.user_id);

  insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
  values (v_eu.salao_id, v_eu.id, v_eu.user_id, p_endpoint, p_p256dh, p_auth)
  on conflict (endpoint) do update
    set p256dh = excluded.p256dh, auth = excluded.auth, criado_em = now();

  delete from privado.aparelhos_da_equipe a
  where a.profissional_id = v_eu.id
    and a.id not in (
      select x.id from privado.aparelhos_da_equipe x
      where x.profissional_id = v_eu.id
      order by x.criado_em desc, x.id desc
      limit 5
    );

  return jsonb_build_object('ligado', true);
end;
$$;


create function public.desligar_avisos_da_equipe(p_endpoint text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from privado.aparelhos_da_equipe a
  where a.endpoint = p_endpoint and a.conta = auth.uid();
  return jsonb_build_object('ligado', false);
end;
$$;


create function public.avisos_da_equipe_do_aparelho(p_endpoint text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_eu public.profissionais;
begin
  select p.* into v_eu from public.profissionais p where p.user_id = auth.uid() and p.ativo;
  if v_eu.id is null then
    raise exception 'sem_permissao';
  end if;
  return jsonb_build_object(
    'ligado', p_endpoint is not null and exists (
      select 1 from privado.aparelhos_da_equipe a
      where a.endpoint = p_endpoint and a.profissional_id = v_eu.id and a.conta = v_eu.user_id
    ),
    'aparelhos', (select count(*) from privado.aparelhos_da_equipe a where a.profissional_id = v_eu.id),
    'avisar_dono_de_todos', case when v_eu.papel = 'dono'
      then (select s.avisar_dono_de_todos from public.salao s where s.id = v_eu.salao_id) end
  );
end;
$$;


create function public.avisos_da_equipe_para_enviar() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_lista jsonb;
begin
  delete from privado.aparelhos_da_equipe a
  where not exists (
    select 1 from public.profissionais p
    where p.id = a.profissional_id and p.salao_id = a.salao_id and p.ativo and p.user_id = a.conta
  );
  delete from privado.avisos_da_equipe f
  where f.criado_em < now() - interval '1 day' or f.tentativas >= 3;

  with pegos as (
    update privado.avisos_da_equipe f
    set pego_em = now(), tentativas = f.tentativas + 1
    where f.id in (
      select x.id from privado.avisos_da_equipe x
      where x.pego_em is null or x.pego_em < now() - interval '2 minutes'
      order by x.id
      limit 200
      for update skip locked
    )
    returning f.*
  )
  select jsonb_agg(jsonb_build_object(
    'id', g.id,
    'aparelho', a.id,
    'endpoint', a.endpoint,
    'p256dh', a.p256dh,
    'auth', a.auth,
    'titulo', g.titulo,
    'corpo', g.corpo,
    'url', g.url
  ) order by g.id)
  into v_lista
  from pegos g
  join privado.aparelhos_da_equipe a on a.id = g.aparelho_id and a.salao_id = g.salao_id;

  return coalesce(v_lista, '[]'::jsonb);
end;
$$;


create function public.marcar_avisos_da_equipe(p_enviados bigint[], p_aparelhos_recusados bigint[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_enviados integer := 0;
  v_recusados integer := 0;
begin
  if p_enviados is not null and cardinality(p_enviados) > 0 then
    delete from privado.avisos_da_equipe f where f.id = any (p_enviados);
    get diagnostics v_enviados = row_count;
  end if;
  if p_aparelhos_recusados is not null and cardinality(p_aparelhos_recusados) > 0 then
    delete from privado.aparelhos_da_equipe a where a.id = any (p_aparelhos_recusados);
    get diagnostics v_recusados = row_count;
  end if;
  return jsonb_build_object('enviados', v_enviados, 'aparelhos_apagados', v_recusados);
end;
$$;


revoke all on function
  privado.quando_do_aviso(timestamptz, text),
  privado.chamar_avisos_da_equipe(),
  privado.avisar_equipe(),
  privado.parar_avisos_do_profissional()
from public, anon, authenticated, service_role;

revoke all on function
  public.ligar_avisos_da_equipe(text, text, text),
  public.desligar_avisos_da_equipe(text),
  public.avisos_da_equipe_do_aparelho(text),
  public.avisos_da_equipe_para_enviar(),
  public.marcar_avisos_da_equipe(bigint[], bigint[])
from public, anon, authenticated, service_role;

grant execute on function
  public.ligar_avisos_da_equipe(text, text, text),
  public.desligar_avisos_da_equipe(text),
  public.avisos_da_equipe_do_aparelho(text)
to authenticated;

grant execute on function
  public.avisos_da_equipe_para_enviar(),
  public.marcar_avisos_da_equipe(bigint[], bigint[])
to service_role;
