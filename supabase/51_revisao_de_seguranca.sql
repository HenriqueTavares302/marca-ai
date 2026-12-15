begin;

create or replace function privado.contar_avaliacoes_da_vitrine(p_salao_id uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('total', count(*), 'soma', coalesce(sum(v.nota), 0))
  from public.avaliacoes v
  join public.profissionais p on p.salao_id = v.salao_id and p.id = v.profissional_id
  join public.agendamentos a on a.salao_id = v.salao_id and a.id = v.agendamento_id
  where v.salao_id = p_salao_id and p.ativo and v.atendimento_em >= now() - interval '12 months'
    and a.status = 'concluido' and a.concluido_sozinho_em is null
$$;

revoke all on function privado.contar_avaliacoes_da_vitrine(uuid) from public, anon, authenticated, service_role;


create table privado.avisos_do_fusivel (
  salao_id uuid primary key references public.salao (id) on delete cascade,
  avisado_em timestamptz not null default now()
);

alter table privado.avisos_do_fusivel enable row level security;
revoke all on privado.avisos_do_fusivel from public, anon, authenticated, service_role;

create function privado.avisar_fusivel(p_salao_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_fuso text;
begin
  if exists (
    select 1 from privado.avisos_do_fusivel f
    where f.salao_id = p_salao_id and f.avisado_em > now() - interval '6 hours'
  ) then
    return;
  end if;
  insert into privado.avisos_do_fusivel (salao_id, avisado_em) values (p_salao_id, now())
  on conflict (salao_id) do update set avisado_em = excluded.avisado_em;

  if (
    select count(*) from privado.avisos_da_equipe f
    where f.salao_id = p_salao_id and f.criado_em > now() - interval '1 hour'
  ) >= 300 then
    return;
  end if;

  select s.fuso_horario into v_fuso from public.salao s where s.id = p_salao_id;
  insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
  select p_salao_id, a.id, 'Muitos agendamentos pela vitrine',
    '100 agendamentos pelo app na última hora. Novos pedidos ficam recusados até o movimento baixar. Confira a agenda.',
    '/salao?data=' || to_char(now() at time zone v_fuso, 'YYYY-MM-DD') || '&todos=1'
  from public.profissionais p
  join privado.aparelhos_da_equipe a on a.profissional_id = p.id and a.salao_id = p.salao_id and a.conta = p.user_id
  where p.salao_id = p_salao_id and p.papel = 'dono' and p.ativo and p.user_id is not null;

  if found then
    perform privado.chamar_avisos_da_equipe();
  end if;
end;
$$;

revoke all on function privado.avisar_fusivel(uuid) from public, anon, authenticated, service_role;

create or replace function privado.conferir_limites_da_vitrine(p_salao_id uuid, p_tipo text, p_ip bytea) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_do_salao bigint;
begin
  perform 1 from public.salao s where s.id = p_salao_id for update;
  delete from privado.envios_da_vitrine e where e.criado_em < now() - interval '1 day';
  if p_ip is not null and (
    select count(*) from privado.envios_da_vitrine e
    where e.salao_id = p_salao_id and e.tipo = p_tipo and e.ip_hash = p_ip and e.criado_em > now() - interval '1 hour'
  ) >= (case when p_tipo = 'agendamento' then 50 else 10 end) then
    raise exception 'muitos_pedidos';
  end if;
  select count(*) into v_do_salao from privado.envios_da_vitrine e
  where e.salao_id = p_salao_id and e.tipo = p_tipo and e.criado_em > now() - interval '1 hour';
  if p_tipo = 'agendamento' and (v_do_salao) >= 100 then
    raise exception 'agenda_movimentada';
  end if;
  if p_tipo = 'agendamento' and v_do_salao = 99 then
    perform privado.avisar_fusivel(p_salao_id);
  end if;
  if p_tipo = 'espera' and (v_do_salao) >= 50 then
    raise exception 'lista_movimentada';
  end if;
end;
$$;

revoke all on function privado.conferir_limites_da_vitrine(uuid, text, bytea)
from public, anon, authenticated, service_role;

create function public.aviso_do_fusivel() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('avisado_em', (
    select f.avisado_em from privado.avisos_do_fusivel f
    where privado.sou_dono() and f.salao_id = privado.meu_salao() and f.avisado_em > now() - interval '24 hours'
  ))
$$;

revoke all on function public.aviso_do_fusivel() from public, anon, authenticated, service_role;
grant execute on function public.aviso_do_fusivel() to authenticated;


drop function public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text);

create function public.esperar_pela_vitrine(
  p_ip_hash text,
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_data date,
  p_periodo text,
  p_nome text,
  p_telefone text,
  p_endpoint text default null,
  p_p256dh text default null,
  p_auth text default null,
  p_codigos text[] default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid;
  v_ip bytea;
  v_resultado jsonb;
begin
  if p_ip_hash is not null and p_ip_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'pedido_invalido';
  end if;
  if coalesce(cardinality(p_codigos), 0) > 20
    or exists (select 1 from unnest(p_codigos) c where c is null or c !~ '^[0-9a-f]{64}$') then
    raise exception 'pedido_invalido';
  end if;
  select s.id into v_salao_id from public.salao s where s.slug = p_slug;
  if v_salao_id is null then
    raise exception 'salao_nao_encontrado';
  end if;
  v_ip := decode(p_ip_hash, 'hex');
  perform privado.conferir_limites_da_vitrine(v_salao_id, 'espera', v_ip);
  if exists (
    select 1 from privado.lista_de_espera e
    where e.salao_id = v_salao_id and e.telefone = p_telefone and e.data = p_data
      and not (e.codigo_hash = any (
        select extensions.digest(c, 'sha256') from unnest(coalesce(p_codigos, '{}'::text[])) c
      ))
  ) then
    insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone)
    values (v_salao_id, 'espera', v_ip, p_telefone);
    return jsonb_build_object('erro', 'ja_na_lista');
  end if;
  v_resultado := public.entrar_na_lista_de_espera(
    p_slug, p_itens, p_profissional_id, p_data, p_periodo, p_nome, p_telefone, p_endpoint, p_p256dh, p_auth
  );
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone)
  values (v_salao_id, 'espera', v_ip, p_telefone);
  return v_resultado;
end;
$$;

revoke all on function public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])
from public, anon, authenticated, service_role;
grant execute on function public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])
to service_role;


create table privado.clientes_avisados_do_balcao (
  salao_id uuid not null,
  cliente_id bigint not null,
  profissional_id bigint not null,
  avisado_em timestamptz not null default now(),
  primary key (cliente_id, profissional_id),
  foreign key (salao_id, cliente_id) references public.clientes (salao_id, id) on delete cascade,
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id) on delete cascade
);

alter table privado.clientes_avisados_do_balcao enable row level security;
revoke all on privado.clientes_avisados_do_balcao from public, anon, authenticated, service_role;

create function privado.avisar_dono_do_balcao(p_salao_id uuid, p_cliente_id bigint, p_profissional_id bigint, p_inicio timestamptz)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_fuso text;
  v_nome text;
begin
  insert into privado.clientes_avisados_do_balcao (salao_id, cliente_id, profissional_id)
  values (p_salao_id, p_cliente_id, p_profissional_id)
  on conflict (cliente_id, profissional_id) do nothing;
  if not found then
    return;
  end if;

  if (
    select count(*) from privado.avisos_da_equipe f
    where f.salao_id = p_salao_id and f.criado_em > now() - interval '1 hour'
  ) >= 300 then
    return;
  end if;

  select s.fuso_horario into v_fuso from public.salao s where s.id = p_salao_id;
  select left(p.nome, 30) into v_nome from public.profissionais p where p.id = p_profissional_id and p.salao_id = p_salao_id;

  insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
  select p_salao_id, a.id, 'Cliente de outro profissional',
    left(v_nome || ' marcou pelo balcão, para ' || privado.quando_do_aviso(p_inicio, v_fuso)
      || ', um cliente que já era do salão e agora vê a ficha dele.', 200),
    '/salao?data=' || to_char(p_inicio at time zone v_fuso, 'YYYY-MM-DD') || '&todos=1'
  from public.profissionais p
  join privado.aparelhos_da_equipe a on a.profissional_id = p.id and a.salao_id = p.salao_id and a.conta = p.user_id
  where p.salao_id = p_salao_id and p.papel = 'dono' and p.ativo and p.user_id is not null;

  if found then
    perform privado.chamar_avisos_da_equipe();
  end if;
end;
$$;

revoke all on function privado.avisar_dono_do_balcao(uuid, bigint, bigint, timestamptz)
from public, anon, authenticated, service_role;

create or replace function privado.criar_pelo_balcao(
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
  v_avisar_dono boolean := false;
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
        v_avisar_dono := not privado.sou_dono() and not privado.vejo_cliente(v_cliente_id);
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

  if v_avisar_dono then
    perform privado.avisar_dono_do_balcao(v_salao_id, v_cliente_id, v_eu, p_inicio);
  end if;
  return v_agendamento_id;
end;
$$;

revoke all on function
  privado.criar_pelo_balcao(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, boolean)
from public, anon, authenticated, service_role;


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
  delete from privado.retornos_avisados r
  using public.agendamentos a
  where a.id = r.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.pedidos_de_avaliacao p
  using public.agendamentos a
  where a.id = p.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.codigos_da_conta k
  using public.agendamentos a
  where a.id = k.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.clientes_avisados_do_balcao b where b.cliente_id = p_cliente_id;
  update public.avaliacoes v set comentario = null, atualizado_em = now()
  from public.agendamentos a
  where a.id = v.agendamento_id and a.cliente_id = p_cliente_id and v.comentario is not null;
  update public.agendamentos a set observacoes = null
  where a.cliente_id = p_cliente_id and a.observacoes is not null;

  if exists (select 1 from public.agendamentos a where a.cliente_id = p_cliente_id) then
    update public.clientes c
    set nome = 'Cliente removido', telefone = null, email = null, observacoes = null, user_id = null,
        sem_retorno_em = null, aniversario_dia = null, aniversario_mes = null,
        removido_em = coalesce(c.removido_em, now())
    where c.id = p_cliente_id;
    return 'anonimizado';
  end if;

  delete from public.clientes c where c.id = p_cliente_id;
  return 'apagado';
end;
$$;

revoke all on function public.remover_dados_do_cliente(bigint) from public, anon, authenticated, service_role;
grant execute on function public.remover_dados_do_cliente(bigint) to authenticated;


create or replace function public.ligar_avisos_da_equipe(p_endpoint text, p_p256dh text, p_auth text) returns jsonb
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

  if exists (
    select 1 from privado.aparelhos_da_equipe a
    where a.endpoint = p_endpoint and (a.profissional_id <> v_eu.id or a.conta <> v_eu.user_id)
      and (a.p256dh <> p_p256dh or a.auth <> p_auth)
  ) then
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

revoke all on function public.ligar_avisos_da_equipe(text, text, text) from public, anon, authenticated, service_role;
grant execute on function public.ligar_avisos_da_equipe(text, text, text) to authenticated;


create function privado.conta_sem_uso(p_conta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.users u
    where u.id = p_conta
      and u.invited_at is null
      and u.email_confirmed_at is null
      and u.last_sign_in_at is null
      and u.created_at < now() - interval '1 hour'
  )
  and not exists (select 1 from public.clientes c where c.user_id = p_conta)
  and not exists (select 1 from privado.codigos_da_conta k where k.conta = p_conta)
  and not exists (select 1 from public.profissionais p where p.user_id = p_conta)
  and not exists (select 1 from privado.convites c where c.conta = p_conta)
$$;

revoke all on function privado.conta_sem_uso(uuid) from public, anon, authenticated, service_role;

create or replace function public.convite_preparar(p_quem_pede uuid, p_profissional_id bigint, p_email text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_que_pede(p_quem_pede);
  v_profissional public.profissionais;
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_outra uuid;
  v_sem_uso uuid;
  v_convite bigint;
begin
  v_profissional := privado.profissional_do_dono(v_dono, p_profissional_id);
  if not v_profissional.ativo then
    raise exception 'profissional_desativado';
  end if;
  if char_length(v_email) > 254 or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$' then
    raise exception 'email_invalido';
  end if;
  if v_profissional.user_id is not null and privado.conta_usada(v_profissional.user_id) then
    raise exception 'ja_tem_acesso';
  end if;

  select u.id into v_outra from auth.users u
  where lower(u.email) = v_email and u.id is distinct from v_profissional.user_id
  limit 1;
  if v_outra is not null then
    if exists (select 1 from public.profissionais p where p.user_id = v_outra) then
      raise exception 'email_da_equipe';
    end if;
    if not privado.conta_sem_uso(v_outra) then
      raise exception 'email_com_conta';
    end if;
    v_sem_uso := v_outra;
  end if;

  perform 1 from public.salao s where s.id = v_dono.salao_id for update;
  if (
    select count(*) from privado.convites c
    where c.profissional_id = v_profissional.id and c.criado_em > now() - interval '1 day'
  ) >= 3 or (
    select count(*) from privado.convites c
    where c.salao_id = v_dono.salao_id and c.criado_em > now() - interval '1 day'
  ) >= 10 then
    raise exception 'convites_demais';
  end if;

  insert into privado.convites (salao_id, profissional_id, email, pedido_por)
  values (v_dono.salao_id, v_profissional.id, v_email, v_dono.id)
  returning id into v_convite;

  return jsonb_build_object(
    'convite', v_convite,
    'email', v_email,
    'conta_antiga', v_profissional.user_id,
    'conta_sem_uso', v_sem_uso,
    'nome', v_profissional.nome,
    'salao', (select s.nome from public.salao s where s.id = v_dono.salao_id)
  );
end;
$$;

revoke all on function public.convite_preparar(uuid, bigint, text) from public, anon, authenticated, service_role;
grant execute on function public.convite_preparar(uuid, bigint, text) to service_role;

commit;
