create table privado.lista_de_espera (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  data date not null,
  profissional_id bigint,
  itens jsonb not null,
  periodo text not null check (periodo in ('manha', 'tarde', 'qualquer')),
  nome text not null check (char_length(nome) between 2 and 80),
  telefone text not null check (telefone ~ '^[0-9]{10,11}$'),
  codigo_hash bytea not null unique,
  endpoint text,
  p256dh text,
  auth text,
  tinha_vaga boolean not null default false,
  avisos_enviados integer not null default 0 check (avisos_enviados between 0 and 3),
  avisado_whatsapp_em timestamptz,
  criado_em timestamptz not null default now(),
  unique (salao_id, telefone, data),
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id) on delete cascade,
  constraint notificacao_completa check (
    (endpoint is null and p256dh is null and auth is null)
    or (endpoint is not null and p256dh is not null and auth is not null)
  ),
  constraint endpoint_de_servico_de_push check (
    endpoint is null or (
      char_length(endpoint) <= 1000
      and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
    )
  ),
  constraint chaves_da_inscricao check (
    p256dh is null or (p256dh ~ '^[A-Za-z0-9_-]{86,88}={0,2}$' and auth ~ '^[A-Za-z0-9_-]{21,24}={0,2}$')
  )
);

create index on privado.lista_de_espera (salao_id, data);

alter table privado.lista_de_espera enable row level security;
revoke all on privado.lista_de_espera from public, anon, authenticated;

create trigger avisar_mudanca
after insert or update or delete on privado.lista_de_espera
for each row execute function privado.avisar_mudanca('agendamentos');


create function privado.faz_tudo_da_espera(p_salao_id uuid, p_profissional_id bigint, p_itens jsonb) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  perform 1 from privado.candidatos(p_salao_id, p_profissional_id, p_itens);
  return true;
exception when raise_exception then
  return false;
end;
$$;


create function privado.vaga_na_espera(p_espera privado.lista_de_espera) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_horarios jsonb;
begin
  select s.* into v_salao from public.salao s where s.id = p_espera.salao_id;
  v_horarios := privado.montar_horarios(
    p_espera.salao_id, p_espera.profissional_id, p_espera.itens, p_espera.data, null, null,
    now() + make_interval(mins => v_salao.antecedencia_minima_minutos),
    now() + interval '90 days'
  ) -> 'horarios';
  return exists (
    select 1 from jsonb_array_elements(v_horarios) h
    where p_espera.periodo = 'qualquer'
      or (p_espera.periodo = 'manha' and h ->> 'hora' < '12:00')
      or (p_espera.periodo = 'tarde' and h ->> 'hora' >= '12:00')
  );
exception when raise_exception then
  return false;
end;
$$;


create function privado.servicos_da_espera(p_itens jsonb) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(string_agg(case when v.id is null then s.nome else s.nome || ' · ' || v.nome end, ' + ' order by e.ordem), '')
  from jsonb_array_elements(p_itens) with ordinality as e (item, ordem)
  join public.servicos s on s.id = (e.item ->> 'servico_id')::bigint
  left join public.servico_variacoes v on v.id = (e.item ->> 'variacao_id')::bigint
$$;


create function privado.dia_da_espera(p_data date) returns text
language sql immutable set search_path = '' as $$
  select (array['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'])[extract(dow from p_data)::integer + 1]
    || ', ' || to_char(p_data, 'DD/MM')
$$;


create function privado.espera_para_o_cliente(p_espera privado.lista_de_espera) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p_espera.id,
    'data', p_espera.data,
    'periodo', p_espera.periodo,
    'itens', p_espera.itens,
    'servicos', privado.servicos_da_espera(p_espera.itens),
    'profissional', case when p.id is null then null else jsonb_build_object('id', p.id, 'nome', p.nome) end,
    'notificacao', p_espera.endpoint is not null,
    'tem_vaga', privado.vaga_na_espera(p_espera)
  )
  from (select 1) x
  left join public.profissionais p on p.id = p_espera.profissional_id
$$;


create function public.entrar_na_lista_de_espera(
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_data date,
  p_periodo text,
  p_nome text,
  p_telefone text,
  p_endpoint text default null,
  p_p256dh text default null,
  p_auth text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_nome text := btrim(p_nome);
  v_hoje date;
  v_codigo text;
  v_espera privado.lista_de_espera;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;
  v_hoje := (now() at time zone v_salao.fuso_horario)::date;

  if v_nome is null or char_length(v_nome) not between 2 and 80 then
    raise exception 'nome_invalido';
  end if;
  if p_telefone is null or p_telefone !~ '^[0-9]{10,11}$' then
    raise exception 'telefone_invalido';
  end if;
  if p_data is null or p_data < v_hoje or p_data > v_hoje + 90 then
    raise exception 'data_invalida';
  end if;
  if coalesce(p_periodo, '') not in ('manha', 'tarde', 'qualquer') then
    raise exception 'periodo_invalido';
  end if;
  if p_endpoint is not null or p_p256dh is not null or p_auth is not null then
    if p_endpoint is null or p_p256dh is null or p_auth is null
      or char_length(p_endpoint) > 1000
      or p_endpoint !~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
      or p_p256dh !~ '^[A-Za-z0-9_-]{86,88}={0,2}$'
      or p_auth !~ '^[A-Za-z0-9_-]{21,24}={0,2}$' then
      raise exception 'inscricao_invalida';
    end if;
  end if;

  perform 1 from privado.candidatos(v_salao.id, p_profissional_id, p_itens);

  if (
    select count(*) from privado.lista_de_espera e
    where e.salao_id = v_salao.id and e.telefone = p_telefone and e.data >= v_hoje and e.data <> p_data
  ) >= 3 then
    raise exception 'limite_da_lista';
  end if;
  if (
    select count(*) from privado.lista_de_espera e
    where e.salao_id = v_salao.id and e.data = p_data and e.telefone <> p_telefone
  ) >= 30 then
    raise exception 'lista_cheia';
  end if;

  v_codigo := encode(extensions.gen_random_bytes(32), 'hex');

  insert into privado.lista_de_espera (
    salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash, endpoint, p256dh, auth
  ) values (
    v_salao.id, p_data, p_profissional_id, p_itens, p_periodo, v_nome, p_telefone,
    extensions.digest(v_codigo, 'sha256'), p_endpoint, p_p256dh, p_auth
  )
  on conflict (salao_id, telefone, data) do update
    set profissional_id = excluded.profissional_id,
        itens = excluded.itens,
        periodo = excluded.periodo,
        nome = excluded.nome,
        codigo_hash = excluded.codigo_hash,
        endpoint = excluded.endpoint,
        p256dh = excluded.p256dh,
        auth = excluded.auth,
        avisos_enviados = 0,
        avisado_whatsapp_em = null,
        criado_em = now()
  returning * into v_espera;

  update privado.lista_de_espera e set tinha_vaga = privado.vaga_na_espera(v_espera)
  where e.id = v_espera.id
  returning * into v_espera;

  return privado.espera_para_o_cliente(v_espera) || jsonb_build_object('codigo', v_codigo);
end;
$$;


create function public.minhas_esperas(p_codigos text[]) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_codigos is null or cardinality(p_codigos) = 0 then
    return '[]'::jsonb;
  end if;
  if cardinality(p_codigos) > 20 then
    raise exception 'codigos_demais';
  end if;
  return coalesce((
    select jsonb_agg(privado.espera_para_o_cliente(e) order by e.data, e.id)
    from privado.lista_de_espera e
    join public.salao s on s.id = e.salao_id
    where e.codigo_hash in (select extensions.digest(c, 'sha256') from unnest(p_codigos) c)
      and e.data >= (now() at time zone s.fuso_horario)::date
  ), '[]'::jsonb);
end;
$$;


create function public.sair_da_lista_de_espera(p_id bigint, p_codigo text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  delete from privado.lista_de_espera e
  where e.id = p_id and e.codigo_hash = extensions.digest(coalesce(p_codigo, ''), 'sha256');
  if not found then
    raise exception 'nao_encontrado';
  end if;
  return true;
end;
$$;


create function privado.vejo_a_espera(p_espera privado.lista_de_espera) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_espera.salao_id = privado.meu_salao()
    and (
      privado.sou_dono()
      or p_espera.profissional_id = privado.meu_profissional()
      or (p_espera.profissional_id is null
        and privado.faz_tudo_da_espera(p_espera.salao_id, privado.meu_profissional(), p_espera.itens))
    )
$$;


create function public.lista_de_espera_do_dia(p_data date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if privado.meu_profissional() is null then
    raise exception 'sem_permissao';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', e.id,
      'data', e.data,
      'nome', e.nome,
      'telefone', e.telefone,
      'periodo', e.periodo,
      'servicos', privado.servicos_da_espera(e.itens),
      'profissional_id', e.profissional_id,
      'profissional', (select p.nome from public.profissionais p where p.id = e.profissional_id),
      'avisado_whatsapp_em', e.avisado_whatsapp_em,
      'criado_em', e.criado_em,
      'tem_vaga', privado.vaga_na_espera(e)
    ) order by e.criado_em, e.id)
    from privado.lista_de_espera e
    where e.data = p_data and privado.vejo_a_espera(e)
  ), '[]'::jsonb);
end;
$$;


create function public.marcar_avisado_na_espera(p_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_espera privado.lista_de_espera;
begin
  if privado.meu_profissional() is null then
    raise exception 'sem_permissao';
  end if;
  select e.* into v_espera from privado.lista_de_espera e where e.id = p_id;
  if v_espera.id is null or not privado.vejo_a_espera(v_espera) then
    raise exception 'nao_encontrado';
  end if;
  update privado.lista_de_espera e set avisado_whatsapp_em = now() where e.id = v_espera.id;
  return true;
end;
$$;


create function public.esperas_para_avisar() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_espera record;
  v_tem boolean;
  v_lista jsonb := '[]'::jsonb;
begin
  delete from privado.lista_de_espera e
  using public.salao s
  where s.id = e.salao_id and e.data < (now() at time zone s.fuso_horario)::date;

  for v_espera in
    select e.*, s.nome as salao
    from privado.lista_de_espera e
    join public.salao s on s.id = e.salao_id
    where e.endpoint is not null and e.avisos_enviados < 3
    order by e.data, e.id
    limit 200
  loop
    v_tem := privado.vaga_na_espera(
      (select x from privado.lista_de_espera x where x.id = v_espera.id)
    );
    if v_tem and not v_espera.tinha_vaga then
      v_lista := v_lista || jsonb_build_array(jsonb_build_object(
        'id', v_espera.id,
        'endpoint', v_espera.endpoint,
        'p256dh', v_espera.p256dh,
        'auth', v_espera.auth,
        'dia', privado.dia_da_espera(v_espera.data),
        'salao', v_espera.salao
      ));
    end if;
    if v_tem is distinct from v_espera.tinha_vaga then
      update privado.lista_de_espera e set tinha_vaga = v_tem where e.id = v_espera.id;
    end if;
  end loop;

  return v_lista;
end;
$$;


create function public.marcar_esperas_avisadas(p_enviados bigint[], p_sem_notificacao bigint[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_marcados integer := 0;
  v_desligados integer := 0;
begin
  if p_enviados is not null and cardinality(p_enviados) > 0 then
    update privado.lista_de_espera e set avisos_enviados = least(e.avisos_enviados + 1, 3)
    where e.id = any (p_enviados);
    get diagnostics v_marcados = row_count;
  end if;
  if p_sem_notificacao is not null and cardinality(p_sem_notificacao) > 0 then
    update privado.lista_de_espera e set endpoint = null, p256dh = null, auth = null
    where e.id = any (p_sem_notificacao);
    get diagnostics v_desligados = row_count;
  end if;
  return jsonb_build_object('marcados', v_marcados, 'desligados', v_desligados);
end;
$$;


create function privado.sair_da_espera_ao_agendar() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'agendado' then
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

create trigger sair_da_espera_ao_agendar
after insert or update of inicio, status on public.agendamentos
for each row execute function privado.sair_da_espera_ao_agendar();


create or replace function public.remover_dados_do_cliente(p_cliente_id bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if not exists (select 1 from public.clientes c where c.id = p_cliente_id and c.salao_id = v_salao_id) then
    raise exception 'cliente_nao_encontrado';
  end if;

  if exists (
    select 1 from public.agendamentos a
    where a.cliente_id = p_cliente_id and a.status = 'agendado' and a.inicio > now()
  ) then
    raise exception 'tem_agendamento_futuro';
  end if;

  delete from public.fichas_do_atendimento f where f.cliente_id = p_cliente_id;
  delete from public.fotos_da_galeria g where g.cliente_id = p_cliente_id;
  delete from privado.lista_de_espera e
  using public.clientes c
  where c.id = p_cliente_id and e.salao_id = c.salao_id and e.telefone = c.telefone;

  if exists (select 1 from public.agendamentos a where a.cliente_id = p_cliente_id) then
    update public.clientes c
    set nome = 'Cliente removido', telefone = null, email = null, observacoes = null, user_id = null,
        removido_em = coalesce(c.removido_em, now())
    where c.id = p_cliente_id;
    return 'anonimizado';
  end if;

  delete from public.clientes c where c.id = p_cliente_id;
  return 'apagado';
end;
$$;


revoke all on function
  privado.faz_tudo_da_espera(uuid, bigint, jsonb),
  privado.vaga_na_espera(privado.lista_de_espera),
  privado.servicos_da_espera(jsonb),
  privado.dia_da_espera(date),
  privado.espera_para_o_cliente(privado.lista_de_espera),
  privado.vejo_a_espera(privado.lista_de_espera),
  privado.sair_da_espera_ao_agendar()
from public, anon, authenticated, service_role;

revoke all on function
  public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text),
  public.minhas_esperas(text[]),
  public.sair_da_lista_de_espera(bigint, text),
  public.lista_de_espera_do_dia(date),
  public.marcar_avisado_na_espera(bigint),
  public.esperas_para_avisar(),
  public.marcar_esperas_avisadas(bigint[], bigint[])
from public, anon, authenticated, service_role;

grant execute on function
  public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text),
  public.minhas_esperas(text[]),
  public.sair_da_lista_de_espera(bigint, text)
to anon, authenticated;

grant execute on function
  public.lista_de_espera_do_dia(date),
  public.marcar_avisado_na_espera(bigint)
to authenticated;

grant execute on function
  public.esperas_para_avisar(),
  public.marcar_esperas_avisadas(bigint[], bigint[])
to service_role;
