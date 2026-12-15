begin;

create temp table resultados (n serial, resultado text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.rodar(p_papel text, p_usuario uuid, p_comando text) returns jsonb
language plpgsql as $$
declare
  v_resultado jsonb;
begin
  begin
    perform set_config('request.jwt.claims',
      case when p_usuario is null then '' else json_build_object('sub', p_usuario, 'role', p_papel)::text end, true);
    execute format('set local role %I', p_papel);
    if p_comando ~* '^\s*(select|with)' then
      execute p_comando into v_resultado;
    else
      execute p_comando;
    end if;
    set constraints public.avisar_equipe immediate;
    set constraints public.avisar_equipe deferred;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.aceita(p_nome text, p_papel text, p_usuario uuid, p_comando text) returns jsonb
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean, r ->> 'erro');
  return r -> 'resultado';
end;
$$;

create function pg_temp.recusa(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_erro text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(p_nome, not (r ->> 'ok')::boolean and r ->> 'erro' like '%' || p_erro || '%',
    coalesce(r ->> 'erro', 'foi aceito'));
end;
$$;

create function pg_temp.na_lista(p_nome text, p_comando text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar('service_role', null, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r -> 'resultado' = '{"erro": "ja_na_lista"}'::jsonb,
    coalesce(r ->> 'erro', r ->> 'resultado'));
end;
$$;

create temp table valores (chave text primary key, valor text);

create function pg_temp.guarde(p_chave text, p_valor text) returns void
language sql as $$
  insert into pg_temp.valores values (p_chave, p_valor) on conflict (chave) do update set valor = excluded.valor
$$;

create function pg_temp.lido(p_chave text) returns text
language sql as $$
  select valor from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.momento(p_passos integer, p_hora time) returns timestamptz
language sql as $$
  select (d::date + p_hora) at time zone 'America/Sao_Paulo'
  from generate_series((now() at time zone 'America/Sao_Paulo')::date + 1,
    (now() at time zone 'America/Sao_Paulo')::date + 120, interval '1 day') d
  where extract(dow from d)::integer between 1 and 5
  order by d offset p_passos limit 1
$$;

create function pg_temp.dia(p_passos integer) returns date
language sql as $$
  select (pg_temp.momento(p_passos, '09:00') at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.chave() returns text
language sql as $$
  select encode(extensions.gen_random_bytes(32), 'hex')
$$;

create function pg_temp.salao_a() returns uuid
language sql as $$ select id from public.salao where slug = 'salao-a51-exemplo' $$;

create function pg_temp.salao_b() returns uuid
language sql as $$ select id from public.salao where slug = 'salao-b51-exemplo' $$;

create function pg_temp.dono() returns bigint
language sql as $$ select pg_temp.lido('a_dono')::bigint $$;

create function pg_temp.ana() returns bigint
language sql as $$ select pg_temp.lido('a_ana')::bigint $$;

create function pg_temp.itens_a() returns text
language sql as $$ select jsonb_build_array(jsonb_build_object('servico_id', pg_temp.lido('a_servico')::bigint))::text $$;

create function pg_temp.servico_de(p_slug text) returns bigint
language sql as $$
  select case when p_slug = 'salao-a51-exemplo' then pg_temp.lido('a_servico')::bigint else pg_temp.lido('b_servico')::bigint end
$$;

create function pg_temp.limpar_envios() returns void
language sql as $$
  delete from privado.envios_da_vitrine where salao_id in (pg_temp.salao_a(), pg_temp.salao_b())
$$;

create function pg_temp.limpar_avisos() returns void
language sql as $$
  delete from privado.avisos_da_equipe where salao_id in (pg_temp.salao_a(), pg_temp.salao_b());
  delete from privado.avisos_do_fusivel where salao_id in (pg_temp.salao_a(), pg_temp.salao_b());
$$;

create function pg_temp.pela_vitrine(p_slug text, p_ip text, p_telefone text, p_passos integer, p_hora time) returns text
language sql as $$
  select format(
    $c$select public.agendar_pela_vitrine(%s, %L, %L, %L, null, %L, 'Cliente Revisao Exemplo', %L)$c$,
    coalesce(quote_literal(p_ip), 'null'), pg_temp.chave(), p_slug,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.servico_de(p_slug))), pg_temp.momento(p_passos, p_hora), p_telefone)
$$;

create function pg_temp.esperar(p_slug text, p_ip text, p_telefone text, p_passos integer, p_codigos text[] default null) returns text
language sql as $$
  select format(
    $c$select public.esperar_pela_vitrine(%s, %L, %L, null, %L::date, 'qualquer', 'Cliente Espera Exemplo', %L, null, null, null, %s)$c$,
    coalesce(quote_literal(p_ip), 'null'), p_slug,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.servico_de(p_slug))), pg_temp.dia(p_passos), p_telefone,
    case when p_codigos is null then 'null' else quote_literal(p_codigos::text) || '::text[]' end)
$$;

create function pg_temp.semear(p_salao uuid, p_tipo text, p_ip text, p_quantos integer) returns void
language sql as $$
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone, criado_em)
  select p_salao, p_tipo, decode(coalesce(p_ip, encode(extensions.gen_random_bytes(32), 'hex')), 'hex'), '00900005199',
    now() - interval '5 minutes'
  from generate_series(1, p_quantos)
$$;

create function pg_temp.semear_varios(p_salao uuid, p_tipo text, p_quantos integer) returns void
language sql as $$
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone, criado_em)
  select p_salao, p_tipo, extensions.gen_random_bytes(32), '00900005199', now() - interval '5 minutes'
  from generate_series(1, p_quantos)
$$;

create function pg_temp.livre_no_passado(p_profissional bigint) returns timestamptz
language sql as $$
  select x.t from (
    select (d::date + time '08:00' + n * interval '30 minutes') at time zone 'America/Sao_Paulo' as t
    from generate_series((now() at time zone 'America/Sao_Paulo')::date - 25,
      (now() at time zone 'America/Sao_Paulo')::date - 1, interval '1 day') d,
      generate_series(0, 23) n
    where extract(isodow from d) between 1 and 5
  ) x
  where not exists (
    select 1 from public.agendamentos a
    where a.profissional_id = p_profissional and a.status <> 'cancelado'
      and tstzrange(a.inicio, a.fim) && tstzrange(x.t, x.t + interval '30 minutes'))
  order by x.t desc
  limit 1
$$;

create function pg_temp.agendamento_no_passado(p_chave text, p_cliente bigint, p_profissional bigint, p_status text,
  p_observacoes text default null) returns void
language plpgsql as $$
declare
  v_inicio timestamptz := pg_temp.livre_no_passado(p_profissional);
  v_id bigint;
begin
  if v_inicio is null then
    raise exception 'sem horário livre nos últimos 25 dias para o profissional %', p_profissional;
  end if;
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, observacoes)
  values (pg_temp.salao_a(), p_cliente, p_profissional, v_inicio, v_inicio + interval '30 minutes',
    p_status, 'salao', p_observacoes)
  returning id into v_id;
  perform pg_temp.guarde(p_chave, v_id::text);
end;
$$;

create function pg_temp.agendamento(p_chave text) returns bigint
language sql as $$ select pg_temp.lido(p_chave)::bigint $$;

create function pg_temp.avisos(p_titulo text) returns bigint
language sql as $$
  select count(*) from privado.avisos_da_equipe
  where titulo = p_titulo and salao_id in (pg_temp.salao_a(), pg_temp.salao_b())
$$;

create function pg_temp.montar_salao(p_letra text, p_nome text, p_slug text, p_dono text, p_email text) returns void
language plpgsql as $$
declare
  v_criado jsonb := privado.criar_salao(p_nome, p_slug, p_dono, p_email);
  v_salao uuid := (v_criado ->> 'salao_id')::uuid;
  v_categoria bigint;
  v_servico bigint;
begin
  update public.salao
  set fuso_horario = 'America/Sao_Paulo', intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 365,
    limite_de_agendamentos_futuros = null, oferecer_lista_de_espera = true, avisar_dono_de_todos = false
  where id = v_salao;
  insert into public.categorias (salao_id, nome) values (v_salao, 'Cabelo ' || upper(p_letra) || '51exemplo')
  returning id into v_categoria;
  insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values (v_salao, v_categoria, 'Corte ' || upper(p_letra) || '51exemplo', 30, 50)
  returning id into v_servico;
  perform pg_temp.guarde(p_letra || '_dono', v_criado ->> 'dono_id');
  perform pg_temp.guarde(p_letra || '_servico', v_servico::text);
end;
$$;

create function pg_temp.dar_expediente(p_salao uuid, p_profissional bigint, p_servico bigint) returns void
language sql as $$
  insert into public.profissional_servicos (salao_id, profissional_id, servico_id) values (p_salao, p_profissional, p_servico);
  insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
  select p_salao, p_profissional, d, time '08:00', time '20:00' from generate_series(1, 5) d;
$$;


insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a5100000-0000-4000-8000-000000000001', 'dono51@exemplo.com', now(), now(), now(), now()),
  ('a5100000-0000-4000-8000-000000000002', 'ana51@exemplo.com', now(), now(), now(), now()),
  ('a5100000-0000-4000-8000-000000000003', 'dono.b51@exemplo.com', null, null, now(), now()),
  ('a5100000-0000-4000-8000-000000000011', 'sem.uso@exemplo.com', null, null, now() - interval '2 hours', null),
  ('a5100000-0000-4000-8000-000000000012', 'recente@exemplo.com', null, null, now() - interval '10 minutes', null),
  ('a5100000-0000-4000-8000-000000000013', 'confirmada@exemplo.com', null, now() - interval '2 hours', now() - interval '2 hours', null),
  ('a5100000-0000-4000-8000-000000000014', 'entrou@exemplo.com', now() - interval '1 hour', null, now() - interval '2 hours', null),
  ('a5100000-0000-4000-8000-000000000015', 'convidada@exemplo.com', null, null, now() - interval '2 hours', now() - interval '2 hours'),
  ('a5100000-0000-4000-8000-000000000016', 'com.codigos@exemplo.com', null, null, now() - interval '2 hours', null),
  ('a5100000-0000-4000-8000-000000000017', 'ligada.a.cliente@exemplo.com', null, null, now() - interval '2 hours', null),
  ('a5100000-0000-4000-8000-000000000018', 'da.equipe@exemplo.com', null, null, now() - interval '2 hours', null);

select pg_temp.montar_salao('a', 'Salão A51exemplo', 'salao-a51-exemplo', 'Dono A51exemplo', 'dono51@exemplo.com');
select pg_temp.montar_salao('b', 'Salão B51exemplo', 'salao-b51-exemplo', 'Dona B51exemplo', 'dono.b51@exemplo.com');
with x as (insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
  values (pg_temp.salao_a(), 'a5100000-0000-4000-8000-000000000002', 'Ana Exemplo', 'profissional', true) returning id)
select pg_temp.guarde('a_ana', id::text) from x;
select pg_temp.dar_expediente(pg_temp.salao_a(), pg_temp.dono(), pg_temp.lido('a_servico')::bigint);
select pg_temp.dar_expediente(pg_temp.salao_a(), pg_temp.ana(), pg_temp.lido('a_servico')::bigint);
select pg_temp.dar_expediente(pg_temp.salao_b(), pg_temp.lido('b_dono')::bigint, pg_temp.lido('b_servico')::bigint);

insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth) values
  (pg_temp.salao_a(), pg_temp.dono(), 'a5100000-0000-4000-8000-000000000001',
   'https://fcm.googleapis.com/fcm/send/dono51', repeat('D', 87), repeat('d', 22)),
  (pg_temp.salao_a(), pg_temp.ana(), 'a5100000-0000-4000-8000-000000000002',
   'https://fcm.googleapis.com/fcm/send/ana51', repeat('N', 87), repeat('n', 22));


select pg_temp.confere('--- O SCRIPT', true);

select pg_temp.confere('as tabelas novas ficam fora da API, com RLS e sem permissão para ninguém',
  (select bool_and(c.relrowsecurity) and count(*) = 2 from pg_class c
   where c.oid in ('privado.avisos_do_fusivel'::regclass, 'privado.clientes_avisados_do_balcao'::regclass))
  and (select bool_and(not has_table_privilege(r, t, 'select, insert, update, delete'))
       from unnest(array['anon', 'authenticated', 'service_role']) r,
            unnest(array['privado.avisos_do_fusivel', 'privado.clientes_avisados_do_balcao']) t));
select pg_temp.confere('as funções novas e recriadas são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 10 from pg_proc p
   where p.oid in (
     'privado.contar_avaliacoes_da_vitrine(uuid)'::regprocedure,
     'privado.avisar_fusivel(uuid)'::regprocedure,
     'privado.conferir_limites_da_vitrine(uuid, text, bytea)'::regprocedure,
     'public.aviso_do_fusivel()'::regprocedure,
     'public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])'::regprocedure,
     'privado.avisar_dono_do_balcao(uuid, bigint, bigint, timestamptz)'::regprocedure,
     'privado.criar_pelo_balcao(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, boolean)'::regprocedure,
     'public.remover_dados_do_cliente(bigint)'::regprocedure,
     'public.ligar_avisos_da_equipe(text, text, text)'::regprocedure,
     'privado.conta_sem_uso(uuid)'::regprocedure)));
select pg_temp.confere('as funções internas não são liberadas para ninguém',
  (select bool_and(not has_function_privilege(r, f, 'execute'))
   from unnest(array['anon', 'authenticated', 'service_role']) r,
        unnest(array['privado.contar_avaliacoes_da_vitrine(uuid)', 'privado.avisar_fusivel(uuid)',
          'privado.conferir_limites_da_vitrine(uuid, text, bytea)', 'privado.avisar_dono_do_balcao(uuid, bigint, bigint, timestamptz)',
          'privado.criar_pelo_balcao(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, boolean)',
          'privado.conta_sem_uso(uuid)']) f));
select pg_temp.confere('o aviso do fusível na tela só para quem está logado',
  has_function_privilege('authenticated', 'public.aviso_do_fusivel()', 'execute')
  and not has_function_privilege('anon', 'public.aviso_do_fusivel()', 'execute')
  and not has_function_privilege('service_role', 'public.aviso_do_fusivel()', 'execute'));
select pg_temp.confere('esperar pela vitrine só para a service_role, e a assinatura antiga saiu',
  has_function_privilege('service_role', 'public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])', 'execute')
  and not has_function_privilege('anon', 'public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])', 'execute')
  and not has_function_privilege('authenticated', 'public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])', 'execute')
  and (select count(*) from pg_proc where proname = 'esperar_pela_vitrine') = 1);
select pg_temp.confere('as outras recriadas continuam com as mesmas permissões',
  has_function_privilege('authenticated', 'public.remover_dados_do_cliente(bigint)', 'execute')
  and not has_function_privilege('anon', 'public.remover_dados_do_cliente(bigint)', 'execute')
  and has_function_privilege('authenticated', 'public.ligar_avisos_da_equipe(text, text, text)', 'execute')
  and not has_function_privilege('anon', 'public.ligar_avisos_da_equipe(text, text, text)', 'execute')
  and has_function_privilege('service_role', 'public.convite_preparar(uuid, bigint, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.convite_preparar(uuid, bigint, text)', 'execute')
  and not has_function_privilege('anon', 'public.convite_preparar(uuid, bigint, text)', 'execute'));
select pg_temp.confere('nenhuma função do public e do privado liberada para public',
  (select bool_and(p.proacl is not null and not exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0))
   from pg_proc p where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace)));


select pg_temp.confere('--- AVALIAÇÕES NA VITRINE (ITEM 2)', true);

update public.salao set mostrar_avaliacoes = true where id = pg_temp.salao_a();
with x as (insert into public.clientes (salao_id, nome, telefone)
  values (pg_temp.salao_a(), 'Cliente Avaliacao Exemplo', '00900005161') returning id)
select pg_temp.guarde('avaliado', id::text) from x;
select pg_temp.agendamento_no_passado('av1', pg_temp.lido('avaliado')::bigint, pg_temp.dono(), 'concluido');
select pg_temp.agendamento_no_passado('av2', pg_temp.lido('avaliado')::bigint, pg_temp.dono(), 'concluido');
select pg_temp.agendamento_no_passado('av3', pg_temp.lido('avaliado')::bigint, pg_temp.dono(), 'concluido');
select pg_temp.agendamento_no_passado('av4', pg_temp.lido('avaliado')::bigint, pg_temp.dono(), 'concluido');
select pg_temp.agendamento_no_passado('av5', pg_temp.lido('avaliado')::bigint, pg_temp.dono(), 'concluido');
insert into public.avaliacoes (salao_id, agendamento_id, profissional_id, atendimento_em, nota)
select pg_temp.salao_a(), a.id, pg_temp.dono(), a.inicio, 5 from public.agendamentos a
where a.id in (select pg_temp.agendamento('av' || n) from generate_series(1, 5) n);

select pg_temp.confere('5 avaliações de atendimentos concluídos pela equipe aparecem',
  public.vitrine('salao-a51-exemplo') -> 'avaliacoes' = '{"total": 5, "soma": 25}'::jsonb,
  (public.vitrine('salao-a51-exemplo') -> 'avaliacoes')::text);
update public.agendamentos set concluido_sozinho_em = now() where id = pg_temp.agendamento('av5');
select pg_temp.confere('a avaliação do concluído sozinho não conta (e a média some abaixo de 5)',
  coalesce(public.vitrine('salao-a51-exemplo') -> 'avaliacoes', 'null'::jsonb) = 'null'::jsonb
  and (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000001', 'select public.avaliacoes_para_a_vitrine()') -> 'resultado')
    = '{"total": 4, "soma": 20, "minimo": 5}'::jsonb);
update public.agendamentos set concluido_sozinho_em = null where id = pg_temp.agendamento('av5');
update public.agendamentos set status = 'faltou' where id = pg_temp.agendamento('av4');
select pg_temp.confere('marcar Faltou depois tira a avaliação da média na hora',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000001', 'select public.avaliacoes_para_a_vitrine()') -> 'resultado')
    = '{"total": 4, "soma": 20, "minimo": 5}'::jsonb);
update public.agendamentos set status = 'agendado' where id = pg_temp.agendamento('av3');
select pg_temp.confere('agendado que já passou não conta',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000001', 'select public.avaliacoes_para_a_vitrine()') -> 'resultado')
    = '{"total": 3, "soma": 15, "minimo": 5}'::jsonb);
select pg_temp.confere('o dono continua vendo todas as avaliações na tabela',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000001',
    format('select to_jsonb(count(*)) from public.avaliacoes where salao_id = %L', pg_temp.salao_a())) -> 'resultado') = '5');


select pg_temp.confere('--- AVISO DO FUSÍVEL (ITEM 3)', true);

select pg_temp.limpar_envios();
select pg_temp.semear_varios(pg_temp.salao_a(), 'agendamento', 98);
select pg_temp.aceita('o 99º agendamento da hora passa', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('a', 64), '00900005101', 0, '09:00'));
select pg_temp.confere('... sem aviso', pg_temp.avisos('Muitos agendamentos pela vitrine') = 0
  and not exists (select 1 from privado.avisos_do_fusivel where salao_id in (pg_temp.salao_a(), pg_temp.salao_b())));
select pg_temp.aceita('o 100º agendamento da hora passa', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('a', 64), '00900005102', 0, '10:00'));
select pg_temp.confere('... e avisa só os aparelhos do dono',
  (select count(*) = 1 and bool_and(a.profissional_id = pg_temp.dono()) from privado.avisos_da_equipe f
   join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
   where f.titulo = 'Muitos agendamentos pela vitrine' and f.salao_id in (pg_temp.salao_a(), pg_temp.salao_b())));
select pg_temp.confere('... com o texto, sem dados de cliente, e o link da agenda de hoje com todos',
  (select f.corpo = '100 agendamentos pelo app na última hora. Novos pedidos ficam recusados até o movimento baixar. Confira a agenda.'
     and f.url = '/salao?data=' || to_char(now() at time zone 'America/Sao_Paulo', 'YYYY-MM-DD') || '&todos=1'
   from privado.avisos_da_equipe f where f.titulo = 'Muitos agendamentos pela vitrine' and f.salao_id = pg_temp.salao_a()));
select pg_temp.confere('... e guarda quando avisou',
  (select avisado_em > now() - interval '1 minute' from privado.avisos_do_fusivel
   where salao_id = pg_temp.salao_a()));
select pg_temp.recusa('o 101º é recusado pelo fusível', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('b', 64), '00900005103', 0, '11:00'), 'agenda_movimentada');
select pg_temp.confere('a recusa não avisa de novo', pg_temp.avisos('Muitos agendamentos pela vitrine') = 1);

select pg_temp.limpar_envios();
select pg_temp.semear_varios(pg_temp.salao_a(), 'agendamento', 99);
select pg_temp.aceita('com o fusível de novo em 99, o 100º passa', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('c', 64), '00900005104', 0, '12:00'));
select pg_temp.confere('... e não avisa antes de 6 horas', pg_temp.avisos('Muitos agendamentos pela vitrine') = 1);

update privado.avisos_do_fusivel set avisado_em = now() - interval '6 hours 1 minute' where salao_id = pg_temp.salao_a();
select pg_temp.limpar_envios();
select pg_temp.semear_varios(pg_temp.salao_a(), 'agendamento', 99);
select pg_temp.aceita('depois de 6 horas, o 100º passa', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('d', 64), '00900005105', 0, '13:00'));
select pg_temp.confere('... e avisa de novo', pg_temp.avisos('Muitos agendamentos pela vitrine') = 2);

select pg_temp.confere('a tela do dono mostra o aviso',
  ((pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000001', 'select public.aviso_do_fusivel()') -> 'resultado') ->> 'avisado_em')::timestamptz
    > now() - interval '1 minute');
select pg_temp.confere('a tela da profissional não mostra',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000002', 'select public.aviso_do_fusivel()') -> 'resultado')
    = '{"avisado_em": null}'::jsonb);
select pg_temp.confere('a dona do outro salão não vê o aviso deste',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000003', 'select public.aviso_do_fusivel()') -> 'resultado')
    = '{"avisado_em": null}'::jsonb);
select pg_temp.recusa('o visitante não lê o aviso', 'anon', null, 'select public.aviso_do_fusivel()', 'permission denied');
update privado.avisos_do_fusivel set avisado_em = now() - interval '23 hours 59 minutes' where salao_id = pg_temp.salao_a();
select pg_temp.confere('com 23 h 59 min, a tela ainda mostra',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000001', 'select public.aviso_do_fusivel()') -> 'resultado') ->> 'avisado_em' is not null);
update privado.avisos_do_fusivel set avisado_em = now() - interval '24 hours 1 minute' where salao_id = pg_temp.salao_a();
select pg_temp.confere('depois de 24 horas, a tela não mostra mais',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000001', 'select public.aviso_do_fusivel()') -> 'resultado')
    = '{"avisado_em": null}'::jsonb);

select pg_temp.limpar_avisos();
insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
select pg_temp.salao_a(), (select id from privado.aparelhos_da_equipe where profissional_id = pg_temp.ana()), 'Novo agendamento',
  'Atendimento', '/salao?data=' || to_char(current_date, 'YYYY-MM-DD')
from generate_series(1, 300);
select pg_temp.limpar_envios();
select pg_temp.semear_varios(pg_temp.salao_a(), 'agendamento', 99);
select pg_temp.aceita('com 300 avisos na hora, o 100º passa', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('e', 64), '00900005106', 0, '14:00'));
select pg_temp.confere('... sem passar do limite de 300 avisos, mas a tela mostra',
  pg_temp.avisos('Muitos agendamentos pela vitrine') = 0
  and exists (select 1 from privado.avisos_do_fusivel where salao_id = pg_temp.salao_a()));
select pg_temp.limpar_avisos();


select pg_temp.confere('--- LIMITES COM DOIS SALÕES (TESTE 6)', true);

select pg_temp.limpar_envios();
select pg_temp.semear(pg_temp.salao_a(), 'agendamento', repeat('1', 64), 50);
select pg_temp.recusa('A: a conexão com 50 agendamentos na hora é barrada', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('1', 64), '00900005111', 1, '09:00'), 'muitos_pedidos');
select pg_temp.aceita('B: a mesma conexão agenda no outro salão', 'service_role', null,
  pg_temp.pela_vitrine('salao-b51-exemplo', repeat('1', 64), '00900005111', 1, '09:00'));

select pg_temp.limpar_envios();
select pg_temp.semear_varios(pg_temp.salao_a(), 'agendamento', 100);
select pg_temp.recusa('A: com 100 na hora, o fusível barra', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('2', 64), '00900005112', 1, '10:00'), 'agenda_movimentada');
select pg_temp.aceita('B: o fusível de A não barra o outro salão', 'service_role', null,
  pg_temp.pela_vitrine('salao-b51-exemplo', repeat('2', 64), '00900005112', 1, '10:00'));
select pg_temp.confere('B: o aviso do fusível de A não vai para B',
  not exists (select 1 from privado.avisos_do_fusivel where salao_id = pg_temp.salao_b()));

select pg_temp.limpar_envios();
select pg_temp.semear(pg_temp.salao_a(), 'espera', repeat('3', 64), 10);
select pg_temp.recusa('A: a conexão com 10 entradas na lista na hora é barrada', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('3', 64), '00900005113', 2), 'muitos_pedidos');
select pg_temp.aceita('B: a mesma conexão entra na lista do outro salão', 'service_role', null,
  pg_temp.esperar('salao-b51-exemplo', repeat('3', 64), '00900005113', 2));

select pg_temp.limpar_envios();
select pg_temp.semear_varios(pg_temp.salao_a(), 'espera', 49);
select pg_temp.aceita('A: a 50ª entrada na lista na hora passa', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('4', 64), '00900005114', 2));
select pg_temp.recusa('A: a 51ª é recusada pelo fusível da lista', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('5', 64), '00900005115', 2), 'lista_movimentada');
select pg_temp.recusa('A: ... também sem conexão conhecida', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', null, '00900005115', 2), 'lista_movimentada');
select pg_temp.confere('A: a recusa não guarda envio nem espera',
  (select count(*) from privado.envios_da_vitrine where salao_id = pg_temp.salao_a() and tipo = 'espera') = 50
  and not exists (select 1 from privado.lista_de_espera where salao_id = pg_temp.salao_a() and telefone = '00900005115'));
select pg_temp.aceita('B: o fusível da lista de A não barra o outro salão', 'service_role', null,
  pg_temp.esperar('salao-b51-exemplo', repeat('5', 64), '00900005115', 2));
select pg_temp.aceita('A: as 50 entradas na lista não barram agendamento', 'service_role', null,
  pg_temp.pela_vitrine('salao-a51-exemplo', repeat('5', 64), '00900005116', 1, '11:00'));
update privado.envios_da_vitrine set criado_em = now() - interval '61 minutes'
where salao_id = pg_temp.salao_a() and tipo = 'espera';
select pg_temp.aceita('A: depois de 60 minutos, a lista volta a aceitar', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('5', 64), '00900005115', 2));


select pg_temp.confere('--- MESMO CELULAR NA LISTA (ITEM 7)', true);

select pg_temp.limpar_envios();
select pg_temp.guarde('espera1', (pg_temp.aceita('o celular entra na lista do dia', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005121', 3)))::text);
select pg_temp.na_lista('o mesmo celular no mesmo dia, sem o código, é recusado',
  pg_temp.esperar('salao-a51-exemplo', repeat('7', 64), '00900005121', 3));
select pg_temp.na_lista('... e com outro código também',
  pg_temp.esperar('salao-a51-exemplo', repeat('7', 64), '00900005121', 3, array[pg_temp.chave(), pg_temp.chave()]));
select pg_temp.confere('a recusa não troca a espera e conta como envio da conexão',
  (select e.codigo_hash = extensions.digest(pg_temp.lido('espera1')::jsonb ->> 'codigo', 'sha256')
   from privado.lista_de_espera e where e.salao_id = pg_temp.salao_a() and e.telefone = '00900005121')
  and (select count(*) from privado.envios_da_vitrine where salao_id = pg_temp.salao_a() and tipo = 'espera') = 3
  and (select count(*) from privado.envios_da_vitrine
       where salao_id = pg_temp.salao_a() and tipo = 'espera' and ip_hash = decode(repeat('7', 64), 'hex')) = 2);
select pg_temp.rodar('service_role', null, pg_temp.esperar('salao-a51-exemplo', repeat('7', 64), '00900005121', 3))
from generate_series(1, 8);
select pg_temp.recusa('depois de 10 recusas na hora, a mesma conexão cai no limite', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('7', 64), '00900005121', 3), 'muitos_pedidos');
delete from privado.envios_da_vitrine where salao_id = pg_temp.salao_a() and ip_hash = decode(repeat('7', 64), 'hex');
select pg_temp.guarde('espera2', (pg_temp.aceita('com o código do aparelho, a espera é atualizada', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005121', 3,
    array[pg_temp.chave(), pg_temp.lido('espera1')::jsonb ->> 'codigo'])))::text);
select pg_temp.confere('... com um código novo, e o antigo deixa de valer',
  (select count(*) = 1 and bool_and(e.codigo_hash = extensions.digest(pg_temp.lido('espera2')::jsonb ->> 'codigo', 'sha256'))
   from privado.lista_de_espera e where e.salao_id = pg_temp.salao_a() and e.telefone = '00900005121')
  and pg_temp.lido('espera2')::jsonb ->> 'codigo' <> pg_temp.lido('espera1')::jsonb ->> 'codigo');
select pg_temp.na_lista('o código antigo não atualiza mais',
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005121', 3, array[pg_temp.lido('espera1')::jsonb ->> 'codigo']));
select pg_temp.aceita('o mesmo celular entra em outro dia sem código', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005121', 4));
select pg_temp.aceita('o mesmo celular entra no mesmo dia em outro salão', 'service_role', null,
  pg_temp.esperar('salao-b51-exemplo', repeat('6', 64), '00900005121', 3));
select pg_temp.recusa('mais de 20 códigos é pedido inválido', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005122', 3, array(select pg_temp.chave() from generate_series(1, 21))),
  'pedido_invalido');
select pg_temp.recusa('código fora do formato é pedido inválido', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005122', 3, array['ABC']), 'pedido_invalido');
select pg_temp.recusa('código vazio na lista é pedido inválido', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005122', 3, array[null::text]), 'pedido_invalido');
select pg_temp.aceita('20 códigos que não são de nenhuma espera não atrapalham quem entra pela primeira vez', 'service_role', null,
  pg_temp.esperar('salao-a51-exemplo', repeat('6', 64), '00900005122', 3, array(select pg_temp.chave() from generate_series(1, 20))));
select pg_temp.na_lista('a resposta da recusa não diz nada da espera de outra pessoa',
  pg_temp.esperar('salao-a51-exemplo', repeat('8', 64), '00900005121', 3));


select pg_temp.confere('--- REMOVER DADOS DO CLIENTE (ITEM 8)', true);

with x as (insert into public.clientes (salao_id, nome, telefone, observacoes)
  values (pg_temp.salao_a(), 'Cliente Remover Exemplo', '00900005131', 'Alergia de exemplo') returning id)
select pg_temp.guarde('remover', id::text) from x;
select pg_temp.agendamento_no_passado('remover1', pg_temp.lido('remover')::bigint, pg_temp.dono(), 'concluido', 'Observação do atendimento de exemplo');
select pg_temp.agendamento_no_passado('remover2', pg_temp.lido('remover')::bigint, pg_temp.dono(), 'cancelado', 'Outra observação de exemplo');
update public.agendamentos set observacoes = 'Observação de outro cliente de exemplo' where id = pg_temp.agendamento('av1');
insert into privado.clientes_avisados_do_balcao (salao_id, cliente_id, profissional_id)
values (pg_temp.salao_a(), pg_temp.lido('remover')::bigint, pg_temp.ana());

select pg_temp.aceita('o dono remove os dados do cliente', 'authenticated', 'a5100000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', pg_temp.lido('remover')));
select pg_temp.confere('as observações dos atendimentos dele foram apagadas',
  (select count(*) = 2 and bool_and(a.observacoes is null) from public.agendamentos a where a.cliente_id = pg_temp.lido('remover')::bigint));
select pg_temp.confere('o cadastro ficou como Cliente removido',
  (select c.nome = 'Cliente removido' and c.telefone is null and c.observacoes is null from public.clientes c
   where c.id = pg_temp.lido('remover')::bigint));
select pg_temp.confere('a marca do aviso do balcão foi apagada',
  not exists (select 1 from privado.clientes_avisados_do_balcao where cliente_id = pg_temp.lido('remover')::bigint));
select pg_temp.confere('a observação de outro cliente continua',
  (select observacoes = 'Observação de outro cliente de exemplo' from public.agendamentos where id = pg_temp.agendamento('av1')));


select pg_temp.confere('--- BALCÃO COM CLIENTE DE OUTRO PROFISSIONAL (ITEM 9)', true);

select pg_temp.limpar_avisos();
with x as (insert into public.clientes (salao_id, nome, telefone)
  values (pg_temp.salao_a(), 'Cliente Do Dono Exemplo', '00900005141') returning id)
select pg_temp.guarde('do_dono', id::text) from x;
select pg_temp.agendamento_no_passado('do_dono1', pg_temp.lido('do_dono')::bigint, pg_temp.dono(), 'concluido', 'Observação de exemplo do dono');

select pg_temp.confere('antes, a profissional não vê o cliente',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000002',
    format('select to_jsonb(count(*)) from public.clientes where id = %s', pg_temp.lido('do_dono'))) -> 'resultado') = '0');
select pg_temp.aceita('a profissional marca pelo balcão com o celular do cliente (como antes)', 'authenticated', 'a5100000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, %s, %L, null, 'Nome Digitado Exemplo', '00900005141'))$c$,
    pg_temp.itens_a(), pg_temp.ana(), pg_temp.momento(5, '09:00')));
select pg_temp.confere('o agendamento usou o cadastro que já existia, sem mudar o nome',
  (select count(*) = 1 and bool_and(a.cliente_id = pg_temp.lido('do_dono')::bigint) from public.agendamentos a
   where a.profissional_id = pg_temp.ana() and a.inicio = pg_temp.momento(5, '09:00'))
  and (select nome = 'Cliente Do Dono Exemplo' from public.clientes where id = pg_temp.lido('do_dono')::bigint));
select pg_temp.confere('o dono recebe um aviso, só nos aparelhos dele',
  (select count(*) = 1 and bool_and(a.profissional_id = pg_temp.dono()) from privado.avisos_da_equipe f
   join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
   where f.titulo = 'Cliente de outro profissional' and f.salao_id in (pg_temp.salao_a(), pg_temp.salao_b())));
select pg_temp.confere('o aviso diz quem marcou, sem nome nem celular do cliente',
  (select f.corpo like 'Ana Exemplo marcou pelo balcão, para % 09:00, um cliente que já era do salão e agora vê a ficha dele.'
     and f.corpo not like '%Cliente Do Dono%' and f.corpo not like '%Nome Digitado%' and f.corpo not like '%00900005141%'
     and f.url = '/salao?data=' || to_char(pg_temp.momento(5, '09:00') at time zone 'America/Sao_Paulo', 'YYYY-MM-DD') || '&todos=1'
   from privado.avisos_da_equipe f where f.titulo = 'Cliente de outro profissional' and f.salao_id = pg_temp.salao_a()),
  (select f.corpo from privado.avisos_da_equipe f where f.titulo = 'Cliente de outro profissional' and f.salao_id = pg_temp.salao_a()));
select pg_temp.confere('a marca do aviso ficou guardada',
  exists (select 1 from privado.clientes_avisados_do_balcao
          where cliente_id = pg_temp.lido('do_dono')::bigint and profissional_id = pg_temp.ana()));
select pg_temp.confere('agora a profissional vê o cliente (o limite conhecido continua)',
  (pg_temp.rodar('authenticated', 'a5100000-0000-4000-8000-000000000002',
    format('select to_jsonb(count(*)) from public.clientes where id = %s', pg_temp.lido('do_dono'))) -> 'resultado') = '1');

update public.agendamentos set status = 'cancelado' where profissional_id = pg_temp.ana() and cliente_id = pg_temp.lido('do_dono')::bigint;
delete from public.agendamentos where profissional_id = pg_temp.ana() and cliente_id = pg_temp.lido('do_dono')::bigint;
select pg_temp.aceita('marcar de novo o mesmo cliente com a mesma profissional', 'authenticated', 'a5100000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, %s, %L, null, 'Nome Digitado Exemplo', '00900005141'))$c$,
    pg_temp.itens_a(), pg_temp.ana(), pg_temp.momento(5, '11:00')));
select pg_temp.confere('... não avisa de novo', pg_temp.avisos('Cliente de outro profissional') = 1);

select pg_temp.aceita('o dono marca pelo balcão um cliente que a profissional atendeu', 'authenticated', 'a5100000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, %s, %L, null, 'Nome Exemplo', '00900005141'))$c$,
    pg_temp.itens_a(), pg_temp.dono(), pg_temp.momento(5, '13:00')));
select pg_temp.confere('... sem aviso', pg_temp.avisos('Cliente de outro profissional') = 1);

select pg_temp.aceita('a profissional marca um celular novo', 'authenticated', 'a5100000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, %s, %L, null, 'Cliente Novo Exemplo', '00900005142'))$c$,
    pg_temp.itens_a(), pg_temp.ana(), pg_temp.momento(5, '15:00')));
select pg_temp.aceita('... e depois o mesmo celular, que ela já vê', 'authenticated', 'a5100000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, %s, %L, null, 'Cliente Novo Exemplo', '00900005142'))$c$,
    pg_temp.itens_a(), pg_temp.ana(), pg_temp.momento(5, '16:00')));
select pg_temp.confere('... sem aviso', pg_temp.avisos('Cliente de outro profissional') = 1);

with x as (insert into public.clientes (salao_id, nome, telefone)
  values (pg_temp.salao_a(), 'Cliente Registrar Exemplo', '00900005143') returning id)
select pg_temp.guarde('registrar', id::text) from x;
select pg_temp.agendamento_no_passado('registrar1', pg_temp.lido('registrar')::bigint, pg_temp.dono(), 'concluido');
select pg_temp.aceita('a profissional registra um atendimento que passou com o celular de outro cliente', 'authenticated', 'a5100000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.salao_registrar_atendimento(%L, %s, %L, null, 'Registro Exemplo', '00900005143', null, null, 'concluido', 40, 'pix'))$c$,
    pg_temp.itens_a(), pg_temp.ana(), pg_temp.livre_no_passado(pg_temp.ana())));
select pg_temp.confere('... e o dono também é avisado', pg_temp.avisos('Cliente de outro profissional') = 2);



select pg_temp.confere('--- AVISOS NO MESMO APARELHO (ITEM 12)', true);

select pg_temp.recusa('o dono não pega o aparelho da Ana só sabendo o endpoint', 'authenticated', 'a5100000-0000-4000-8000-000000000001',
  $c$select public.ligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/ana51', repeat('X', 87), repeat('x', 22))$c$, 'inscricao_invalida');
select pg_temp.recusa('... nem com só uma das chaves igual', 'authenticated', 'a5100000-0000-4000-8000-000000000001',
  $c$select public.ligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/ana51', repeat('N', 87), repeat('x', 22))$c$, 'inscricao_invalida');
select pg_temp.confere('o aparelho continua da Ana, com as mesmas chaves',
  (select profissional_id = pg_temp.ana() and p256dh = repeat('N', 87) and auth = repeat('n', 22)
   from privado.aparelhos_da_equipe where endpoint = 'https://fcm.googleapis.com/fcm/send/ana51'));
select pg_temp.aceita('a Ana liga de novo o mesmo aparelho com chaves novas', 'authenticated', 'a5100000-0000-4000-8000-000000000002',
  $c$select public.ligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/ana51', repeat('M', 87), repeat('m', 22))$c$);
select pg_temp.aceita('no mesmo navegador (endpoint e chaves iguais), o dono passa a receber', 'authenticated', 'a5100000-0000-4000-8000-000000000001',
  $c$select public.ligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/ana51', repeat('M', 87), repeat('m', 22))$c$);
select pg_temp.confere('... e o aparelho passa para o dono',
  (select profissional_id = pg_temp.dono() and conta = 'a5100000-0000-4000-8000-000000000001'
   from privado.aparelhos_da_equipe where endpoint = 'https://fcm.googleapis.com/fcm/send/ana51'));
select pg_temp.aceita('um aparelho novo continua ligando normalmente', 'authenticated', 'a5100000-0000-4000-8000-000000000002',
  $c$select public.ligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/ana51-novo', repeat('Q', 87), repeat('q', 22))$c$);


select pg_temp.confere('--- CONVITE PARA CONTA SEM USO (ITEM 11)', true);

insert into public.profissionais (salao_id, user_id, nome, papel)
values (pg_temp.salao_a(), 'a5100000-0000-4000-8000-000000000018', 'Profissional Equipe Exemplo', 'profissional');
insert into privado.codigos_da_conta (conta, salao_id, agendamento_id, codigo)
select 'a5100000-0000-4000-8000-000000000016', a.salao_id, a.id, pg_temp.chave() from public.agendamentos a where a.id = pg_temp.agendamento('av1');
insert into public.clientes (salao_id, user_id, nome, telefone)
values (pg_temp.salao_a(), 'a5100000-0000-4000-8000-000000000017', 'Cliente Ligado Exemplo', '00900005151');
update public.profissionais set user_id = null where id = pg_temp.ana();

create function pg_temp.convidar(p_email text) returns text
language sql as $$
  select format($c$select public.convite_preparar('a5100000-0000-4000-8000-000000000001', %s, %L)$c$, pg_temp.ana(), p_email)
$$;

create function pg_temp.limpar_convites() returns void
language sql as $$
  delete from privado.convites where salao_id = pg_temp.salao_a()
$$;

select pg_temp.guarde('convite', (pg_temp.aceita('a conta que nunca foi usada pode ser convidada', 'service_role', null,
  pg_temp.convidar('Sem.Uso@exemplo.com')))::text);
select pg_temp.confere('... e o preparo devolve a conta para a função apagar antes de convidar',
  pg_temp.lido('convite')::jsonb ->> 'conta_sem_uso' = 'a5100000-0000-4000-8000-000000000011'
  and pg_temp.lido('convite')::jsonb ->> 'email' = 'sem.uso@exemplo.com'
  and pg_temp.lido('convite')::jsonb -> 'conta_antiga' = 'null'::jsonb);
select pg_temp.limpar_convites();
select pg_temp.confere('o convite sem conta nenhuma não traz conta sem uso',
  (pg_temp.aceita('o convite para um e-mail sem conta continua igual', 'service_role', null, pg_temp.convidar('nova@exemplo.com')))
    -> 'conta_sem_uso' = 'null'::jsonb);
select pg_temp.limpar_convites();
select pg_temp.recusa('conta criada há menos de 1 hora continua recusada', 'service_role', null, pg_temp.convidar('recente@exemplo.com'), 'email_com_conta');
select pg_temp.recusa('conta com e-mail confirmado continua recusada', 'service_role', null, pg_temp.convidar('confirmada@exemplo.com'), 'email_com_conta');
select pg_temp.recusa('conta que já entrou continua recusada', 'service_role', null, pg_temp.convidar('entrou@exemplo.com'), 'email_com_conta');
select pg_temp.recusa('conta que veio de um convite continua recusada', 'service_role', null, pg_temp.convidar('convidada@exemplo.com'), 'email_com_conta');
select pg_temp.recusa('conta com códigos guardados continua recusada', 'service_role', null, pg_temp.convidar('com.codigos@exemplo.com'), 'email_com_conta');
select pg_temp.recusa('conta ligada a um cliente continua recusada', 'service_role', null, pg_temp.convidar('ligada.a.cliente@exemplo.com'), 'email_com_conta');
select pg_temp.recusa('conta de alguém da equipe continua recusada como da equipe', 'service_role', null, pg_temp.convidar('da.equipe@exemplo.com'), 'email_da_equipe');
insert into privado.convites (salao_id, profissional_id, email, pedido_por, conta)
values (pg_temp.salao_a(), pg_temp.dono(), 'sem.uso@exemplo.com', pg_temp.dono(), 'a5100000-0000-4000-8000-000000000011');
select pg_temp.recusa('conta que está num convite continua recusada', 'service_role', null, pg_temp.convidar('sem.uso@exemplo.com'), 'email_com_conta');
select pg_temp.limpar_convites();
select pg_temp.confere('nada foi apagado no banco pelo preparo',
  (select count(*) from auth.users where id::text like 'a5100000-0000-4000-8000-0000000000%') = 11);


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
