begin;

create temp table resultados (n serial, resultado text);
create temp table guardados (nome text primary key, valor text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.claims(p_conta uuid, p_aal text default 'aal1', p_sessao uuid default null) returns jsonb
language sql as $$
  select case when p_conta is null then null
    else jsonb_build_object('sub', p_conta, 'role', 'authenticated', 'aal', p_aal, 'session_id', p_sessao) end
$$;

create function pg_temp.rodar(p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  v_resultado jsonb;
begin
  begin
    perform set_config('request.jwt.claims', coalesce(p_claims::text,
      case when p_papel in ('anon', 'service_role') then jsonb_build_object('role', p_papel)::text else '' end), true);
    execute format('set local role %I', p_papel);
    execute p_comando into v_resultado;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.igual(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_esperado jsonb) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r -> 'resultado' = p_esperado,
    coalesce(r ->> 'erro', (r -> 'resultado')::text));
end;
$$;

create function pg_temp.aceita(p_nome text, p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean, r ->> 'erro');
  return r -> 'resultado';
end;
$$;

create function pg_temp.recusa(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_erro text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, not (r ->> 'ok')::boolean and r ->> 'erro' like '%' || p_erro || '%',
    coalesce(r ->> 'erro', 'foi aceito: ' || (r -> 'resultado')::text));
end;
$$;

create function pg_temp.guarde(p_nome text, p_valor text) returns void
language sql as $$
  insert into pg_temp.guardados values (p_nome, p_valor) on conflict (nome) do update set valor = excluded.valor
$$;

create function pg_temp.g(p_nome text) returns text
language sql as $$
  select valor from pg_temp.guardados where nome = p_nome
$$;

create function pg_temp.salao(p_slug text) returns uuid
language sql as $$
  select id from public.salao where slug = p_slug
$$;

create function pg_temp.hoje(p_slug text) returns date
language sql as $$
  select (now() at time zone s.fuso_horario)::date from public.salao s where s.slug = p_slug
$$;

create function pg_temp.atrasar(p_slug text, p_dias integer, p_status text default 'ativa') returns void
language sql as $$
  update privado.assinaturas
  set status = p_status, vencimento = pg_temp.hoje(p_slug) - p_dias,
    dia_do_vencimento = extract(day from pg_temp.hoje(p_slug) - p_dias)::smallint,
    teste_inicio = coalesce(teste_inicio, pg_temp.hoje(p_slug) - 60)
  where salao_id = pg_temp.salao(p_slug)
$$;

create function pg_temp.ligar(p_ligado boolean) returns void
language sql as $$
  update privado.bloqueio_das_assinaturas set bloqueio_ligado = p_ligado
$$;

create function pg_temp.momento(p_passos integer) returns timestamptz
language sql as $$
  select (d::date + time '10:00') at time zone 'America/Sao_Paulo'
  from generate_series(current_date + 3, current_date + 40, interval '1 day') d
  where extract(dow from d) between 1 and 5
  order by d offset p_passos limit 1
$$;

create function pg_temp.montar_salao(p_letra text, p_nome text, p_slug text, p_dono text, p_email text) returns void
language plpgsql as $$
declare
  v_criado jsonb := privado.criar_salao(p_nome, p_slug, p_dono, p_email);
  v_salao uuid := (v_criado ->> 'salao_id')::uuid;
  v_dono bigint := (v_criado ->> 'dono_id')::bigint;
  v_categoria bigint;
  v_servico bigint;
begin
  update public.salao
  set fuso_horario = 'America/Sao_Paulo', intervalo_minutos = 30, antecedencia_minima_minutos = 0,
    cancelamento_minimo_minutos = 0, prazo_para_agendar_dias = 365, limite_de_agendamentos_futuros = null,
    oferecer_lista_de_espera = true, avisar_dono_de_todos = false
  where id = v_salao;
  insert into public.categorias (salao_id, nome) values (v_salao, 'Cabelo ' || upper(p_letra) || '56exemplo')
  returning id into v_categoria;
  insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values (v_salao, v_categoria, 'Corte ' || upper(p_letra) || '56exemplo', 30, 50)
  returning id into v_servico;
  insert into public.profissional_servicos (salao_id, profissional_id, servico_id) values (v_salao, v_dono, v_servico);
  insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
  select v_salao, v_dono, d, time '08:00', time '20:00' from generate_series(1, 5) d;
  perform pg_temp.guarde(p_letra || '_dono', v_dono::text);
  perform pg_temp.guarde(p_letra || '_servico', v_servico::text);
end;
$$;

create function pg_temp.agendar(p_slug text, p_letra text, p_passos integer, p_telefone text) returns text
language sql as $$
  select format($c$select public.criar_agendamento(%L, %L, %s, %L, 'Cliente Exemplo 56', %L)$c$,
    p_slug, jsonb_build_array(jsonb_build_object('servico_id', pg_temp.g(p_letra || '_servico')::bigint)),
    pg_temp.g(p_letra || '_dono'), pg_temp.momento(p_passos), p_telefone)
$$;

create function pg_temp.esperar(p_slug text, p_letra text, p_passos integer, p_telefone text) returns text
language sql as $$
  select format($c$select public.entrar_na_lista_de_espera(%L, %L, null, %L::date, 'qualquer', 'Cliente Espera Exemplo 56', %L)$c$,
    p_slug, jsonb_build_array(jsonb_build_object('servico_id', pg_temp.g(p_letra || '_servico')::bigint)),
    (pg_temp.momento(p_passos) at time zone 'America/Sao_Paulo')::date, p_telefone)
$$;

create function pg_temp.balcao(p_letra text, p_passos integer) returns text
language sql as $$
  select format($c$select to_jsonb(public.salao_criar_agendamento(%L, %s, %L, null, 'Balcao Exemplo 56', '00900005699'))$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.g(p_letra || '_servico')::bigint)),
    pg_temp.g(p_letra || '_dono'), pg_temp.momento(p_passos))
$$;

do $g$
begin
  if exists (select 1 from public.salao where slug in ('exemplo-a56-teste', 'exemplo-b56-teste', 'exemplo-c56-teste'))
     or exists (select 1 from auth.users where id::text like 'a5600000-0000-4000-8000-%' or email like '%.a56@exemplo.com'
                or email like '%.b56@exemplo.com' or email like '%.c56@exemplo.com') then
    raise exception 'O teste_56 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
end;
$g$;

create function pg_temp.contagem_do_salao(p_salao uuid) returns jsonb
language plpgsql as $f$
declare
  r record;
  v_n bigint;
  v jsonb := '{}'::jsonb;
begin
  for r in
    select c.table_schema, c.table_name from information_schema.columns c
    join information_schema.tables t on t.table_schema = c.table_schema and t.table_name = c.table_name and t.table_type = 'BASE TABLE'
    where c.column_name = 'salao_id' and c.table_schema in ('public', 'privado')
      and c.table_name not in ('registro_do_admin', 'saloes_excluidos')
    order by 1, 2
  loop
    execute format('select count(*) from %I.%I where salao_id = $1', r.table_schema, r.table_name) into v_n using p_salao;
    v := v || jsonb_build_object(r.table_schema || '.' || r.table_name, v_n);
  end loop;
  return v;
end;
$f$;

create function pg_temp.marca_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = any (p_saloes)
    union all select 'assinatura' || to_jsonb(x)::text from privado.assinaturas x where x.salao_id = any (p_saloes)
    union all select 'contagem' || s.id || pg_temp.contagem_do_salao(s.id)::text from public.salao s where s.id = any (p_saloes)
    union all select 'excluido' || to_jsonb(x)::text from privado.saloes_excluidos x
  ) y
$$;

select pg_temp.guarde('saloes_de_fora', (select coalesce(array_agg(id), '{}')::text from public.salao));
select pg_temp.guarde('marca_de_fora', pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]));

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a5600000-0000-4000-8000-000000000001', 'dono.a56@exemplo.com', now(), now(), now(), now()),
  ('a5600000-0000-4000-8000-000000000002', 'ana.a56@exemplo.com', now(), now(), now(), now()),
  ('a5600000-0000-4000-8000-000000000003', 'dono.b56@exemplo.com', now(), now(), now(), now()),
  ('a5600000-0000-4000-8000-000000000004', 'dono.c56@exemplo.com', now(), now(), now(), now()),
  ('a5600000-0000-4000-8000-000000000005', 'admin.a56@exemplo.com', now(), now(), now(), null);

insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at) values
  ('a5600000-0000-4000-8000-000000000101', 'a5600000-0000-4000-8000-000000000005', 'totp', 'verified', now(), now());
insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal) values
  ('a5600000-0000-4000-8000-000000000201', 'a5600000-0000-4000-8000-000000000005', now(), now(), 'a5600000-0000-4000-8000-000000000101', 'aal2');
insert into auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method) values
  (gen_random_uuid(), 'a5600000-0000-4000-8000-000000000201', now(), now(), 'totp');
insert into privado.administradores (conta, factor_id) values
  ('a5600000-0000-4000-8000-000000000005', 'a5600000-0000-4000-8000-000000000101');

create temp table contas (nome text primary key, claims jsonb);
insert into contas values
  ('dono_a', pg_temp.claims('a5600000-0000-4000-8000-000000000001')),
  ('ana_a', pg_temp.claims('a5600000-0000-4000-8000-000000000002')),
  ('dono_b', pg_temp.claims('a5600000-0000-4000-8000-000000000003')),
  ('dono_c', pg_temp.claims('a5600000-0000-4000-8000-000000000004')),
  ('admin', pg_temp.claims('a5600000-0000-4000-8000-000000000005', 'aal2', 'a5600000-0000-4000-8000-000000000201'));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

select pg_temp.montar_salao('a', 'Salão Exemplo A 56', 'exemplo-a56-teste', 'Dono Exemplo A 56', 'dono.a56@exemplo.com');
select pg_temp.montar_salao('b', 'Salão Exemplo B 56', 'exemplo-b56-teste', 'Dono Exemplo B 56', 'dono.b56@exemplo.com');
select pg_temp.montar_salao('c', 'Salão Exemplo C 56', 'exemplo-c56-teste', 'Dono Exemplo C 56', 'dono.c56@exemplo.com');
insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.salao('exemplo-a56-teste'), 'a5600000-0000-4000-8000-000000000002', 'Ana Exemplo 56', 'profissional', true);
update privado.assinaturas set status = 'isenta' where salao_id = pg_temp.salao('exemplo-c56-teste');
select pg_temp.guarde('meus_saloes', array[pg_temp.salao('exemplo-a56-teste'), pg_temp.salao('exemplo-b56-teste'),
  pg_temp.salao('exemplo-c56-teste')]::text);

create function pg_temp.cron(p_quando text) returns text
language sql as $$
  select format($c$select to_jsonb(privado.excluir_saloes_vencidos(%s, %L::uuid[]))$c$, p_quando, pg_temp.g('meus_saloes'))
$$;

select pg_temp.confere('--- ESTRUTURA E INTERRUPTOR', true);

select pg_temp.confere('a marca tem uma linha só, com os nomes de hoje',
  (select count(*) from privado.marca) = 1
  and (select nome = 'Marca Aí' and nome_da_equipe = 'Marca Aí Equipe' from privado.marca));
select pg_temp.confere('marca com RLS e sem permissão para a API',
  (select relrowsecurity from pg_class where oid = 'privado.marca'::regclass)
  and not exists (select 1 from information_schema.role_table_grants
                  where table_schema = 'privado' and table_name = 'marca' and grantee in ('anon', 'authenticated', 'service_role', 'PUBLIC')));
select pg_temp.recusa('quem está logado não lê a marca', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(count(*)) from privado.marca$c$, 'permission denied');
select pg_temp.recusa('a linha do interruptor não pode ser apagada', 'postgres', null,
  $c$delete from privado.bloqueio_das_assinaturas returning '1'::jsonb$c$, 'bloqueio_unico');
select pg_temp.recusa('não entra segunda linha no interruptor', 'postgres', null,
  $c$insert into privado.bloqueio_das_assinaturas (id, bloqueio_ligado) values (true, true) returning '1'::jsonb$c$, 'bloqueio_unico');

select pg_temp.guarde('registros_antes', (select count(*)::text from privado.registro_do_admin));
select pg_temp.guarde('ligado_antes', (select bloqueio_ligado::text from privado.bloqueio_das_assinaturas));
select pg_temp.ligar(not pg_temp.g('ligado_antes')::boolean);
select pg_temp.ligar(pg_temp.g('ligado_antes')::boolean);
select pg_temp.confere('ligar e desligar pelo SQL Editor ficam no registro, com origem sql_editor',
  (select count(*) from privado.registro_do_admin r
   where r.id > 0 and r.acao in ('ligar_bloqueio', 'desligar_bloqueio') and r.origem = 'sql_editor' and r.conta is null
     and r.feito_em >= now()) = 2);
select pg_temp.ligar(false);
select pg_temp.confere('gravar o mesmo valor no interruptor não vira registro',
  (select count(*) from privado.registro_do_admin) = pg_temp.g('registros_antes')::bigint + 2
    + case when pg_temp.g('ligado_antes')::boolean then 1 else 0 end);

select pg_temp.igual('o admin liga o bloqueio pelo painel', 'authenticated', pg_temp.conta('admin'),
  $c$select public.admin_ligar_bloqueio(true)$c$, '{"bloqueio_ligado": true}');
select pg_temp.confere('ligar pelo painel fica no registro com a conta do admin',
  exists (select 1 from privado.registro_do_admin r
          where r.acao = 'ligar_bloqueio' and r.origem = 'api' and r.conta = 'a5600000-0000-4000-8000-000000000005'));
select pg_temp.recusa('ligar de novo dá sem_mudanca', 'authenticated', pg_temp.conta('admin'),
  $c$select public.admin_ligar_bloqueio(true)$c$, 'sem_mudanca');
select pg_temp.igual('o dono não liga nem desliga o bloqueio', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.admin_ligar_bloqueio(false)$c$, '{"erro": "acesso_negado"}');
select pg_temp.recusa('visitante não chama admin_ligar_bloqueio', 'anon', null,
  $c$select public.admin_ligar_bloqueio(false)$c$, 'permission denied');
select pg_temp.igual('admin_saloes mostra o interruptor', 'authenticated', pg_temp.conta('admin'),
  $c$select public.admin_saloes() -> 'bloqueio_ligado'$c$, 'true');

select pg_temp.confere('--- FASES IGUAIS ÀS DO 54', true);

select pg_temp.confere('painel e vitrine travam nos mesmos dias que o calcular_situacao, ligado e desligado',
  not exists (
    select 1
    from generate_series(-10, 45) d, unnest(array['teste', 'ativa']) st, unnest(array[true, false]) lig
    where (privado.calcular_situacao(st, current_date - d, current_date, lig) ->> 'bloqueia_painel')::boolean
            is distinct from (lig and d >= 8)
       or (privado.calcular_situacao(st, current_date - d, current_date, lig) ->> 'fecha_vitrine')::boolean
            is distinct from (lig and d >= 31)));

select pg_temp.ligar(true);
select pg_temp.atrasar('exemplo-a56-teste', 7);
select pg_temp.confere('7º dia de atraso: painel e vitrine abertos',
  not privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.atrasar('exemplo-a56-teste', 8);
select pg_temp.confere('8º dia: painel bloqueado, vitrine aberta',
  privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.atrasar('exemplo-a56-teste', 30);
select pg_temp.confere('30º dia: vitrine ainda aberta',
  not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.atrasar('exemplo-a56-teste', 31);
select pg_temp.confere('31º dia: painel bloqueado e vitrine fechada',
  privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.atrasar('exemplo-a56-teste', 31, 'teste');
select pg_temp.confere('o teste grátis vencido trava igual',
  privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.ligar(false);
select pg_temp.confere('com o interruptor desligado nada trava, nem com 400 dias',
  not privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now() + interval '400 days')
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now() + interval '400 days'));

select pg_temp.confere('--- INTERRUPTOR DESLIGADO NÃO MUDA NADA', true);

select pg_temp.ligar(false);
select pg_temp.atrasar('exemplo-b56-teste', 45);
select pg_temp.confere('desligado, 45 dias de atraso: o dono continua com o salão',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_b'), $c$select to_jsonb(privado.meu_salao())$c$) ->> 'resultado')
    = to_jsonb(pg_temp.salao('exemplo-b56-teste')) ->> 0);
select pg_temp.igual('desligado, 45 dias de atraso: o painel não mostra bloqueio', 'authenticated', pg_temp.conta('dono_b'),
  $c$select public.situacao_do_painel()$c$, '{"bloqueado": false}');
select pg_temp.aceita('desligado, 45 dias de atraso: o balcão agenda', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.balcao('b', 8));
select pg_temp.igual('desligado, 45 dias de atraso: a equipe lê os agendamentos', 'authenticated', pg_temp.conta('dono_b'),
  $c$select to_jsonb(count(*) > 0) from public.agendamentos$c$, 'true');
select pg_temp.aceita('desligado, 45 dias de atraso: a vitrine aceita agendamento', 'service_role', null,
  pg_temp.agendar('exemplo-b56-teste', 'b', 9, '00900005611'));
select pg_temp.aceita('desligado, 45 dias de atraso: a vitrine aceita a lista de espera', 'service_role', null,
  pg_temp.esperar('exemplo-b56-teste', 'b', 10, '00900005612'));
select pg_temp.igual('desligado, 45 dias de atraso: a vitrine diz que aceita agendamentos', 'anon', null,
  $c$select public.vitrine('exemplo-b56-teste') -> 'salao' -> 'aceita_agendamentos'$c$, 'true');
select pg_temp.atrasar('exemplo-b56-teste', -20);

select pg_temp.confere('--- ISENTO NUNCA BLOQUEIA', true);

select pg_temp.ligar(true);
update privado.assinaturas set vencimento = pg_temp.hoje('exemplo-c56-teste') - 500, dia_do_vencimento = 1
where salao_id = pg_temp.salao('exemplo-c56-teste');
select pg_temp.confere('isento com vencimento antigo não trava em nenhuma data de 2 anos para trás a 2 anos para frente',
  not exists (
    select 1 from generate_series(-730, 730) d
    where privado.painel_bloqueado(pg_temp.salao('exemplo-c56-teste'), now() + make_interval(days => d))
       or privado.vitrine_fechada(pg_temp.salao('exemplo-c56-teste'), now() + make_interval(days => d))));
select pg_temp.confere('o calcular_situacao do isento nunca bloqueia, com qualquer vencimento',
  not exists (
    select 1 from generate_series(-60, 400) d, unnest(array[true, false]) lig
    where (privado.calcular_situacao('isenta', current_date - d, current_date, lig) ->> 'bloqueia_painel')::boolean
       or (privado.calcular_situacao('isenta', current_date - d, current_date, lig) ->> 'fecha_vitrine')::boolean));
select pg_temp.confere('o dono do isento continua com o painel',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_c'), $c$select to_jsonb(privado.meu_salao())$c$) ->> 'resultado')
    = to_jsonb(pg_temp.salao('exemplo-c56-teste')) ->> 0);
select pg_temp.aceita('a vitrine do isento aceita agendamento', 'service_role', null,
  pg_temp.agendar('exemplo-c56-teste', 'c', 0, '00900005601'));
select pg_temp.igual('a assinatura do dono traz os contatos do suporte', 'authenticated', pg_temp.conta('dono_b'),
  $c$select to_jsonb(array[public.minha_assinatura() ? 'whatsapp_do_suporte', public.minha_assinatura() ? 'email_do_suporte'])$c$,
  '[true, true]');
select pg_temp.igual('a vitrine do isento diz que aceita agendamentos', 'anon', null,
  $c$select public.vitrine('exemplo-c56-teste') -> 'salao' -> 'aceita_agendamentos'$c$, 'true');
select pg_temp.recusa('o isento não cancela a assinatura', 'authenticated', pg_temp.conta('dono_c'),
  $c$select public.cancelar_assinatura()$c$, 'salao_isento');

select pg_temp.confere('--- PAINEL BLOQUEADO (8º DIA)', true);

select pg_temp.atrasar('exemplo-a56-teste', 0);
select pg_temp.guarde('a1', (pg_temp.aceita('agendamento de antes do bloqueio', 'service_role', null,
  pg_temp.agendar('exemplo-a56-teste', 'a', 1, '00900005602')))::text);
select pg_temp.atrasar('exemplo-a56-teste', 8);

select pg_temp.igual('o dono bloqueado não tem salão', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(privado.meu_salao())$c$, 'null');
select pg_temp.igual('o dono bloqueado não lê agendamentos', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(count(*)) from public.agendamentos$c$, '0');
select pg_temp.igual('o dono bloqueado não lê clientes', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(count(*)) from public.clientes$c$, '0');
select pg_temp.igual('o dono bloqueado não muda o salão', 'authenticated', pg_temp.conta('dono_a'),
  $c$with m as (update public.salao set descricao = 'Mudou' returning 1) select to_jsonb(count(*)) from m$c$, '0');
select pg_temp.recusa('o dono bloqueado não agenda pelo balcão', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.balcao('a', 2), 'sem_permissao');
select pg_temp.igual('o dono bloqueado não vê o resumo dos clientes', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.resumo_dos_clientes()$c$, '[]');
select pg_temp.igual('a profissional bloqueada não lê agendamentos', 'authenticated', pg_temp.conta('ana_a'),
  $c$select to_jsonb(count(*)) from public.agendamentos$c$, '0');
select pg_temp.recusa('a profissional bloqueada não liga avisos num aparelho novo', 'authenticated', pg_temp.conta('ana_a'),
  $c$select public.ligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/exemplo56',
     repeat('A', 87), repeat('B', 22))$c$, 'sem_permissao');
select pg_temp.confere('o convite da equipe recusa o dono bloqueado',
  (privado.dono_que_pede('a5600000-0000-4000-8000-000000000001')).id is null);
select pg_temp.confere('nada foi apagado do salão bloqueado',
  (select count(*) from public.agendamentos where salao_id = pg_temp.salao('exemplo-a56-teste')) = 1
  and (select count(*) from public.clientes where salao_id = pg_temp.salao('exemplo-a56-teste')) = 1);

select pg_temp.igual('o dono bloqueado vê o motivo, o valor e o vencimento', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(array[s ->> 'bloqueado', s ->> 'motivo', s ->> 'dono', s ->> 'dias_de_atraso',
     (s ? 'valor_da_proxima_cobranca')::text, (s ? 'vencimento')::text, s ->> 'vitrine_fechada'])
     from public.situacao_do_painel() s$c$,
  '["true", "atraso", "true", "8", "true", "true", "false"]');
select pg_temp.igual('a profissional bloqueada vê o bloqueio sem valores', 'authenticated', pg_temp.conta('ana_a'),
  $c$select to_jsonb(array[s ->> 'bloqueado', s ->> 'dono', (s ? 'valor_da_proxima_cobranca')::text,
     (s ? 'vencimento')::text, (s ? 'dias_de_atraso')::text]) from public.situacao_do_painel() s$c$,
  '["true", "false", "false", "false", "false"]');
select pg_temp.igual('quem está bloqueado recebe o próprio id, nome e link, para o app mostrar a tela certa', 'authenticated', pg_temp.conta('ana_a'),
  format($c$select to_jsonb(array[s ->> 'profissional_id' = %L,
     s ->> 'nome' = 'Ana Exemplo 56', s ->> 'slug' = 'exemplo-a56-teste']) from public.situacao_do_painel() s$c$,
    (select p.id::text from public.profissionais p where p.user_id = 'a5600000-0000-4000-8000-000000000002')),
  '[true, true, true]');
select pg_temp.igual('o salão em dia vê o painel liberado', 'authenticated', pg_temp.conta('dono_b'),
  $c$select public.situacao_do_painel()$c$, '{"bloqueado": false}');
select pg_temp.igual('visitante não tem situação do painel', 'authenticated', pg_temp.claims('a5600000-0000-4000-8000-000000000005'),
  $c$select to_jsonb(public.situacao_do_painel())$c$, 'null');

select pg_temp.confere('o outro salão continua normal',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_b'), $c$select to_jsonb(privado.meu_salao())$c$) ->> 'resultado')
    = to_jsonb(pg_temp.salao('exemplo-b56-teste')) ->> 0);
select pg_temp.aceita('o outro salão agenda pelo balcão', 'authenticated', pg_temp.conta('dono_b'), pg_temp.balcao('b', 2));

select pg_temp.aceita('no 8º dia a vitrine ainda aceita agendamento', 'service_role', null,
  pg_temp.agendar('exemplo-a56-teste', 'a', 3, '00900005603'));
select pg_temp.igual('no 8º dia a vitrine diz que aceita agendamentos', 'anon', null,
  $c$select public.vitrine('exemplo-a56-teste') -> 'salao' -> 'aceita_agendamentos'$c$, 'true');

select pg_temp.confere('--- AGENDA DO PAINEL BLOQUEADO', true);

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status)
select s.id, c.id, p.id, x.inicio, x.inicio + interval '30 minutes', x.status
from public.salao s
join public.clientes c on c.id = (select min(c2.id) from public.clientes c2 where c2.salao_id = s.id)
join public.profissionais p on p.salao_id = s.id and p.user_id = 'a5600000-0000-4000-8000-000000000002'
cross join (values
  (pg_temp.momento(7), 'agendado'),
  (((pg_temp.hoje('exemplo-a56-teste') + 35) + time '10:00') at time zone 'America/Sao_Paulo', 'agendado'),
  (pg_temp.momento(8), 'cancelado')
) as x (inicio, status)
where s.slug = 'exemplo-a56-teste';
select pg_temp.guarde('contagem_antes_da_agenda', pg_temp.contagem_do_salao(pg_temp.salao('exemplo-a56-teste'))::text);

select pg_temp.igual('o dono bloqueado vê os 3 horários marcados dos próximos 30 dias, sem o de 35 dias e sem o cancelado', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(jsonb_array_length(public.agenda_do_painel_bloqueado() -> 'agendamentos'))$c$, '3');
select pg_temp.igual('cada horário traz só início, fim, cliente, serviços e profissional', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(array_agg(distinct k order by k)) from jsonb_array_elements(public.agenda_do_painel_bloqueado() -> 'agendamentos') e,
     jsonb_object_keys(e) k$c$,
  '["cliente", "fim", "inicio", "profissional", "servicos"]');
select pg_temp.igual('a lista vem em ordem de horário, com o serviço e o profissional', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(array[
     (select bool_and(a.v <= b.v) from (select (e ->> 'inicio')::timestamptz v, row_number() over () n
       from jsonb_array_elements(public.agenda_do_painel_bloqueado() -> 'agendamentos') e) a
       join (select (e ->> 'inicio')::timestamptz v, row_number() over () n
       from jsonb_array_elements(public.agenda_do_painel_bloqueado() -> 'agendamentos') e) b on b.n = a.n + 1),
     (select bool_and(e ->> 'servicos' = 'Corte A56exemplo' or e ->> 'servicos' is null)
       from jsonb_array_elements(public.agenda_do_painel_bloqueado() -> 'agendamentos') e),
     (select bool_and(e ->> 'profissional' in ('Dono Exemplo A 56', 'Ana Exemplo 56'))
       from jsonb_array_elements(public.agenda_do_painel_bloqueado() -> 'agendamentos') e)])$c$,
  '[true, true, true]');
select pg_temp.igual('a profissional bloqueada vê só o horário dela', 'authenticated', pg_temp.conta('ana_a'),
  $c$select jsonb_build_array(jsonb_array_length(a -> 'agendamentos'), a -> 'agendamentos' -> 0 ->> 'profissional')
     from public.agenda_do_painel_bloqueado() a$c$,
  '[1, "Ana Exemplo 56"]');
select pg_temp.igual('nada de outro salão aparece na lista do salão bloqueado', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(count(*)) from jsonb_array_elements(public.agenda_do_painel_bloqueado() -> 'agendamentos') e
     where e::text ~ 'B 56|B56|C 56|C56'$c$, '0');
select pg_temp.guarde('b_assinatura', (select to_jsonb(a) from privado.assinaturas a where a.salao_id = pg_temp.salao('exemplo-b56-teste'))::text);
select pg_temp.atrasar('exemplo-b56-teste', 8);
select pg_temp.igual('com os dois salões bloqueados, o dono de B vê só os horários de B', 'authenticated', pg_temp.conta('dono_b'),
  $c$select to_jsonb(array[jsonb_array_length(a -> 'agendamentos') > 0,
     not (a::text ~ 'A 56|A56exemplo|Ana Exemplo')]) from public.agenda_do_painel_bloqueado() a$c$,
  '[true, true]');
select pg_temp.igual('com os dois salões bloqueados, o dono de A não vê nada de B', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(public.agenda_do_painel_bloqueado()::text ~ 'B 56|B56exemplo')$c$, 'false');
update privado.assinaturas a set status = b.status, vencimento = b.vencimento, dia_do_vencimento = b.dia_do_vencimento, teste_inicio = b.teste_inicio
from jsonb_populate_record(null::privado.assinaturas, pg_temp.g('b_assinatura')::jsonb) b
where a.salao_id = b.salao_id;
select pg_temp.confere('o salão B voltou como estava', (select to_jsonb(a) from privado.assinaturas a where a.salao_id = pg_temp.salao('exemplo-b56-teste'))::text = pg_temp.g('b_assinatura'));
select pg_temp.igual('o salão em dia não recebe nada por essa função', 'authenticated', pg_temp.conta('dono_b'),
  $c$select public.agenda_do_painel_bloqueado()$c$, '{"agendamentos": []}');
select pg_temp.recusa('conta sem salão não usa a agenda do painel bloqueado', 'authenticated', pg_temp.claims('a5600000-0000-4000-8000-000000000005'),
  $c$select public.agenda_do_painel_bloqueado()$c$, 'sem_permissao');
select pg_temp.recusa('visitante não usa a agenda do painel bloqueado', 'anon', null,
  $c$select public.agenda_do_painel_bloqueado()$c$, 'permission denied');
select pg_temp.recusa('a chave do servidor não usa a agenda do painel bloqueado', 'service_role', null,
  $c$select public.agenda_do_painel_bloqueado()$c$, 'permission denied');
select pg_temp.confere('a agenda do painel bloqueado não recebe nada e não pode gravar (stable, security definer, search_path vazio)',
  (select p.pronargs = 0 and p.provolatile = 's' and p.prosecdef and p.proconfig = array['search_path=""']
   from pg_proc p where p.oid = 'public.agenda_do_painel_bloqueado()'::regprocedure));
select pg_temp.confere('a agenda do painel bloqueado só é liberada para a equipe logada',
  has_function_privilege('authenticated', 'public.agenda_do_painel_bloqueado()', 'execute')
  and not has_function_privilege('anon', 'public.agenda_do_painel_bloqueado()', 'execute')
  and not has_function_privilege('service_role', 'public.agenda_do_painel_bloqueado()', 'execute'));
select pg_temp.confere('ler a agenda do painel bloqueado não mudou nada no salão',
  pg_temp.contagem_do_salao(pg_temp.salao('exemplo-a56-teste'))::text = pg_temp.g('contagem_antes_da_agenda'));
select pg_temp.igual('mesmo vendo a lista, o dono bloqueado continua sem ler agendamentos', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(count(*)) from public.agendamentos$c$, '0');
select pg_temp.recusa('mesmo vendo a lista, a profissional bloqueada continua sem mudar status', 'authenticated', pg_temp.conta('ana_a'),
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'concluido', 0, 'dinheiro'))$c$,
    (select a.id from public.agendamentos a join public.profissionais p on p.id = a.profissional_id
     where p.user_id = 'a5600000-0000-4000-8000-000000000002' and a.status = 'agendado' order by a.inicio limit 1)),
  'nao_encontrado');

delete from public.agendamentos a using public.profissionais p
where p.id = a.profissional_id and p.user_id = 'a5600000-0000-4000-8000-000000000002';

select pg_temp.confere('--- VITRINE FECHADA (31º DIA)', true);

select pg_temp.atrasar('exemplo-a56-teste', 31);
select pg_temp.igual('a vitrine diz que não aceita agendamentos, sem falar de pagamento', 'anon', null,
  $c$select to_jsonb(array[(v -> 'salao' ->> 'aceita_agendamentos'), (v::text ~* 'pag|atras|assinat|bloq')::text])
     from public.vitrine('exemplo-a56-teste') v$c$,
  '["false", "false"]');
select pg_temp.recusa('a vitrine fechada recusa agendamento novo', 'service_role', null,
  pg_temp.agendar('exemplo-a56-teste', 'a', 4, '00900005604'), 'agendamentos_pausados');
select pg_temp.recusa('a vitrine fechada recusa a lista de espera', 'service_role', null,
  pg_temp.esperar('exemplo-a56-teste', 'a', 4, '00900005605'), 'agendamentos_pausados');
select pg_temp.recusa('a vitrine fechada recusa remarcar', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, null)$c$,
    pg_temp.g('a1')::jsonb ->> 'id', pg_temp.g('a1')::jsonb ->> 'codigo', pg_temp.momento(5)), 'agendamentos_pausados');
select pg_temp.confere('o lembrete do agendamento que já existia continua na lista para enviar',
  exists (select 1 from public.agendamentos a
          where a.id = (pg_temp.g('a1')::jsonb ->> 'id')::bigint and a.status = 'agendado'));
select pg_temp.igual('o cliente ainda cancela o que já marcou', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, %L) -> 'status'$c$,
    pg_temp.g('a1')::jsonb ->> 'id', pg_temp.g('a1')::jsonb ->> 'codigo'), '"cancelado"');
select pg_temp.aceita('o SQL Editor ainda grava (correção à mão)', 'postgres', null,
  format($c$with m as (update public.agendamentos set observacoes = 'ajuste' where id = %s returning 1) select to_jsonb(count(*)) from m$c$,
    pg_temp.g('a1')::jsonb ->> 'id'));
select pg_temp.aceita('o outro salão continua aceitando pela vitrine', 'service_role', null,
  pg_temp.agendar('exemplo-b56-teste', 'b', 4, '00900005606'));

select pg_temp.confere('--- VOLTA DEPOIS DO PAGAMENTO', true);

select pg_temp.aceita('o admin registra o pagamento', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 29.90, %L, 'pix')$c$,
    pg_temp.salao('exemplo-a56-teste'), pg_temp.hoje('exemplo-a56-teste')));
update privado.assinaturas set vencimento = pg_temp.hoje('exemplo-a56-teste') + 20
where salao_id = pg_temp.salao('exemplo-a56-teste');
select pg_temp.confere('com o vencimento em dia, painel e vitrine voltam na hora',
  not privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.igual('o dono volta a ver os agendamentos', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(count(*) > 0) from public.agendamentos$c$, 'true');
select pg_temp.aceita('a vitrine volta a aceitar', 'service_role', null,
  pg_temp.agendar('exemplo-a56-teste', 'a', 6, '00900005607'));

select pg_temp.confere('--- CANCELAMENTO', true);

select pg_temp.recusa('a profissional não cancela a assinatura', 'authenticated', pg_temp.conta('ana_a'),
  $c$select public.cancelar_assinatura()$c$, 'sem_permissao');
select pg_temp.recusa('visitante não cancela a assinatura', 'anon', null,
  $c$select public.cancelar_assinatura()$c$, 'permission denied');
select pg_temp.igual('o dono cancela e o salão funciona até o vencimento', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.cancelar_assinatura() -> 'funciona_ate'$c$, to_jsonb(pg_temp.hoje('exemplo-a56-teste') + 20));
select pg_temp.confere('o cancelamento fica no registro com a conta do dono',
  exists (select 1 from privado.registro_do_admin r
          where r.acao = 'dono_cancelou_assinatura' and r.salao_id = pg_temp.salao('exemplo-a56-teste')
            and r.conta = 'a5600000-0000-4000-8000-000000000001'));
select pg_temp.recusa('cancelar de novo dá ja_cancelada', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.cancelar_assinatura()$c$, 'ja_cancelada');
select pg_temp.confere('até o vencimento nada trava',
  not privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now() + interval '20 days'));
select pg_temp.confere('no dia seguinte ao vencimento a vitrine fecha e o painel bloqueia, mesmo com o interruptor desligado',
  (select privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now() + interval '21 days')
          and privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now() + interval '21 days')
   from (select pg_temp.ligar(false)) x));
select pg_temp.igual('o dono reativa antes do vencimento', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.reativar_assinatura() -> 'cancelada_em'$c$, 'null');
select pg_temp.confere('reativar fica no registro',
  exists (select 1 from privado.registro_do_admin r
          where r.acao = 'dono_reativou_assinatura' and r.salao_id = pg_temp.salao('exemplo-a56-teste')));
select pg_temp.recusa('reativar sem cancelamento dá nao_cancelada', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.reativar_assinatura()$c$, 'nao_cancelada');
select pg_temp.recusa('a profissional não reativa', 'authenticated', pg_temp.conta('ana_a'),
  $c$select public.reativar_assinatura()$c$, 'sem_permissao');
select pg_temp.aceita('o dono cancela de novo', 'authenticated', pg_temp.conta('dono_a'), $c$select public.cancelar_assinatura()$c$);
select pg_temp.atrasar('exemplo-a56-teste', 1);
select pg_temp.confere('encerrado o período, nada foi apagado',
  (select count(*) from public.agendamentos where salao_id = pg_temp.salao('exemplo-a56-teste')) >= 3);
select pg_temp.igual('encerrado o período, o painel mostra o motivo cancelada', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.situacao_do_painel() -> 'motivo'$c$, '"cancelada"');
select pg_temp.recusa('encerrado o período, a vitrine recusa', 'service_role', null,
  pg_temp.agendar('exemplo-a56-teste', 'a', 7, '00900005608'), 'agendamentos_pausados');
select pg_temp.igual('encerrado o período, o dono reativa', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.reativar_assinatura() -> 'cancelada_em'$c$, 'null');
select pg_temp.confere('reativado e com o interruptor desligado, nada trava',
  not privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.ligar(true);
select pg_temp.confere('reativado com o interruptor ligado, vale a regra do atraso (1 dia: nada trava)',
  not privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.ligar(false);
select pg_temp.aceita('o dono cancela outra vez', 'authenticated', pg_temp.conta('dono_a'), $c$select public.cancelar_assinatura()$c$);
update privado.pagamentos_da_assinatura set registrado_em = registrado_em - interval '10 minutes'
where salao_id = pg_temp.salao('exemplo-a56-teste');
select pg_temp.aceita('o pagamento registrado pelo admin reativa o salão', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 29.90, %L, 'pix')$c$,
    pg_temp.salao('exemplo-a56-teste'), pg_temp.hoje('exemplo-a56-teste')));
select pg_temp.confere('depois do pagamento o cancelamento sai e nada trava',
  (select cancelada_em is null from privado.assinaturas where salao_id = pg_temp.salao('exemplo-a56-teste'))
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));

select pg_temp.confere('--- EXPORTAÇÃO', true);

select pg_temp.recusa('a profissional não exporta', 'authenticated', pg_temp.conta('ana_a'),
  $c$select public.exportar_dados_do_salao()$c$, 'sem_permissao');
select pg_temp.igual('o dono exporta só o próprio salão', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(array[
     jsonb_array_length(e -> 'clientes') = (select count(*) from public.clientes where salao_id = (select privado.meu_salao())),
     not ((e -> 'agendamentos')::text ~ 'B 56exemplo|Balcao Exemplo 56')])
     from public.exportar_dados_do_salao() e$c$,
  '[true, true]');
select pg_temp.ligar(true);
select pg_temp.atrasar('exemplo-a56-teste', 40);
select pg_temp.aceita('o dono bloqueado ainda exporta', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(jsonb_array_length(public.exportar_dados_do_salao() -> 'agendamentos'))$c$);
select pg_temp.confere('cada exportação fica no registro',
  (select count(*) from privado.registro_do_admin r
   where r.acao = 'dono_exportou_dados' and r.salao_id = pg_temp.salao('exemplo-a56-teste')) = 2);

select pg_temp.confere('--- EXCLUSÃO DO SALÃO', true);

insert into auth.sessions (id, user_id, created_at, updated_at, aal) values
  ('a5600000-0000-4000-8000-000000000202', 'a5600000-0000-4000-8000-000000000001', now(), now(), 'aal1'),
  ('a5600000-0000-4000-8000-000000000203', 'a5600000-0000-4000-8000-000000000001', now() - interval '1 hour', now() - interval '1 hour', 'aal1'),
  ('a5600000-0000-4000-8000-000000000204', 'a5600000-0000-4000-8000-000000000004', now(), now(), 'aal1');
insert into auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method) values
  (gen_random_uuid(), 'a5600000-0000-4000-8000-000000000202', now(), now(), 'password'),
  (gen_random_uuid(), 'a5600000-0000-4000-8000-000000000203', now() - interval '1 hour', now() - interval '1 hour', 'password'),
  (gen_random_uuid(), 'a5600000-0000-4000-8000-000000000204', now(), now(), 'password');
insert into contas values
  ('dono_a_senha', pg_temp.claims('a5600000-0000-4000-8000-000000000001', 'aal1', 'a5600000-0000-4000-8000-000000000202')),
  ('dono_a_velha', pg_temp.claims('a5600000-0000-4000-8000-000000000001', 'aal1', 'a5600000-0000-4000-8000-000000000203')),
  ('dono_c_senha', pg_temp.claims('a5600000-0000-4000-8000-000000000004', 'aal1', 'a5600000-0000-4000-8000-000000000204'));

select pg_temp.ligar(false);
select pg_temp.atrasar('exemplo-a56-teste', -20);

select pg_temp.recusa('a profissional não pede a exclusão', 'authenticated', pg_temp.conta('ana_a'),
  $c$select public.pedir_exclusao_do_salao('exemplo-a56-teste')$c$, 'sem_permissao');
select pg_temp.recusa('visitante não pede a exclusão', 'anon', null,
  $c$select public.pedir_exclusao_do_salao('exemplo-a56-teste')$c$, 'permission denied');
select pg_temp.recusa('link errado dá confirmacao_invalida', 'authenticated', pg_temp.conta('dono_a_senha'),
  $c$select public.pedir_exclusao_do_salao('exemplo-b56-teste')$c$, 'confirmacao_invalida');
select pg_temp.recusa('sem a senha conferida na sessão dá senha_necessaria', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.pedir_exclusao_do_salao('exemplo-a56-teste')$c$, 'senha_necessaria');
select pg_temp.recusa('senha conferida há 1 hora dá senha_necessaria', 'authenticated', pg_temp.conta('dono_a_velha'),
  $c$select public.pedir_exclusao_do_salao('exemplo-a56-teste')$c$, 'senha_necessaria');
select pg_temp.recusa('sessão de outra conta dá senha_necessaria', 'authenticated',
  pg_temp.claims('a5600000-0000-4000-8000-000000000001', 'aal1', 'a5600000-0000-4000-8000-000000000204'),
  $c$select public.pedir_exclusao_do_salao('exemplo-a56-teste')$c$, 'senha_necessaria');
select pg_temp.recusa('o isento não pede exclusão pelo app', 'authenticated', pg_temp.conta('dono_c_senha'),
  $c$select public.pedir_exclusao_do_salao('exemplo-c56-teste')$c$, 'salao_isento');
select pg_temp.recusa('o banco recusa isento com pedido de exclusão', 'postgres', null,
  format($c$with m as (update privado.assinaturas set exclusao_pedida_em = now(), exclusao_pedida_por = %L,
     exclusao_em = now() + interval '30 days' where salao_id = %L returning 1) select to_jsonb(count(*)) from m$c$,
    'a5600000-0000-4000-8000-000000000004', pg_temp.salao('exemplo-c56-teste')), 'isenta_sem_exclusao');
select pg_temp.confere('nenhuma recusa gravou pedido', not exists (
  select 1 from privado.assinaturas where exclusao_pedida_em is not null and salao_id = any (pg_temp.g('meus_saloes')::uuid[])));

select pg_temp.igual('o dono pede a exclusão com o link e a senha conferida', 'authenticated', pg_temp.conta('dono_a_senha'),
  $c$select to_jsonb(e between now() + interval '30 days' - interval '1 minute' and now() + interval '30 days' + interval '1 minute')
     from (select (public.pedir_exclusao_do_salao(' Exemplo-A56-Teste ') ->> 'exclusao_em')::timestamptz e offset 0) x$c$, 'true');
select pg_temp.confere('o pedido fica no registro com a conta do dono',
  exists (select 1 from privado.registro_do_admin r
          where r.acao = 'dono_pediu_exclusao' and r.salao_id = pg_temp.salao('exemplo-a56-teste')
            and r.conta = 'a5600000-0000-4000-8000-000000000001'));
select pg_temp.recusa('pedir de novo dá ja_pedida', 'authenticated', pg_temp.conta('dono_a_senha'),
  $c$select public.pedir_exclusao_do_salao('exemplo-a56-teste')$c$, 'ja_pedida');
select pg_temp.confere('com o pedido, painel e vitrine travam na hora, mesmo com o interruptor desligado',
  privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.igual('o dono vê o motivo exclusao e a data', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(array[s ->> 'motivo', (s ? 'exclusao_em')::text]) from public.situacao_do_painel() s$c$,
  '["exclusao", "true"]');
select pg_temp.igual('a profissional vê o bloqueio sem a data', 'authenticated', pg_temp.conta('ana_a'),
  $c$select to_jsonb(array[s ->> 'bloqueado', s ->> 'motivo', (s ? 'exclusao_em')::text]) from public.situacao_do_painel() s$c$,
  '["true", "exclusao", "false"]');
select pg_temp.recusa('com o pedido, a vitrine recusa', 'service_role', null,
  pg_temp.agendar('exemplo-a56-teste', 'a', 11, '00900005613'), 'agendamentos_pausados');
select pg_temp.aceita('com o pedido, o dono ainda exporta', 'authenticated', pg_temp.conta('dono_a'),
  $c$select to_jsonb(jsonb_array_length(public.exportar_dados_do_salao() -> 'clientes'))$c$);

select pg_temp.igual('o cron 29 dias depois não apaga nada', 'postgres', null,
  pg_temp.cron($q$now() + interval '29 days'$q$), '0');
select pg_temp.confere('o salão continua lá', pg_temp.salao('exemplo-a56-teste') is not null);

select pg_temp.igual('o dono desiste da exclusão', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.desistir_da_exclusao() -> 'exclusao_em'$c$, 'null');
select pg_temp.confere('desistir fica no registro',
  exists (select 1 from privado.registro_do_admin r
          where r.acao = 'dono_desistiu_da_exclusao' and r.salao_id = pg_temp.salao('exemplo-a56-teste')));
select pg_temp.confere('depois de desistir nada trava',
  not privado.painel_bloqueado(pg_temp.salao('exemplo-a56-teste'), now())
  and not privado.vitrine_fechada(pg_temp.salao('exemplo-a56-teste'), now()));
select pg_temp.recusa('desistir sem pedido dá nao_pedida', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.desistir_da_exclusao()$c$, 'nao_pedida');
select pg_temp.recusa('a profissional não desiste pelo dono', 'authenticated', pg_temp.conta('ana_a'),
  $c$select public.desistir_da_exclusao()$c$, 'sem_permissao');
select pg_temp.igual('depois de desistir, o cron 31 dias depois não apaga nada', 'postgres', null,
  pg_temp.cron($q$now() + interval '31 days'$q$), '0');

select pg_temp.aceita('o dono pede de novo', 'authenticated', pg_temp.conta('dono_a_senha'),
  $c$select public.pedir_exclusao_do_salao('exemplo-a56-teste')$c$);
update privado.assinaturas
set exclusao_pedida_em = now() - interval '31 days', exclusao_em = now() - interval '1 day'
where salao_id = pg_temp.salao('exemplo-a56-teste');
select pg_temp.recusa('depois do prazo não dá para desistir', 'authenticated', pg_temp.conta('dono_a'),
  $c$select public.desistir_da_exclusao()$c$, 'prazo_encerrado');

select pg_temp.guarde('id_a', pg_temp.salao('exemplo-a56-teste')::text);
select pg_temp.guarde('capa_a', pg_temp.g('id_a') || '/capa-' || gen_random_uuid() || '.webp');
update public.salao set foto_capa_url = pg_temp.g('capa_a') where id = pg_temp.g('id_a')::uuid;
select pg_temp.guarde('b_antes', pg_temp.contagem_do_salao(pg_temp.salao('exemplo-b56-teste'))::text);
select pg_temp.guarde('c_antes', pg_temp.contagem_do_salao(pg_temp.salao('exemplo-c56-teste'))::text);
select pg_temp.guarde('registro_a_antes', (select count(*)::text from privado.registro_do_admin where salao_id = pg_temp.g('id_a')::uuid));
select pg_temp.confere('antes do cron, o salão A tem dados em várias tabelas',
  (select count(*) from jsonb_each_text(pg_temp.contagem_do_salao(pg_temp.g('id_a')::uuid)) where value::bigint > 0) >= 8);

select pg_temp.igual('o cron apaga só o salão com o prazo vencido', 'postgres', null,
  pg_temp.cron('now()'), '1');
select pg_temp.confere('o salão A sumiu de todas as tabelas',
  pg_temp.salao('exemplo-a56-teste') is null
  and not exists (select 1 from jsonb_each_text(pg_temp.contagem_do_salao(pg_temp.g('id_a')::uuid)) where value::bigint > 0));
select pg_temp.confere('o salão B ficou igual em todas as tabelas',
  pg_temp.contagem_do_salao(pg_temp.salao('exemplo-b56-teste')) = pg_temp.g('b_antes')::jsonb,
  pg_temp.contagem_do_salao(pg_temp.salao('exemplo-b56-teste'))::text);
select pg_temp.confere('o salão C (isento) ficou igual em todas as tabelas',
  pg_temp.contagem_do_salao(pg_temp.salao('exemplo-c56-teste')) = pg_temp.g('c_antes')::jsonb);
select pg_temp.confere('o registro do admin do salão A continua (só cresce)',
  (select count(*) from privado.registro_do_admin where salao_id = pg_temp.g('id_a')::uuid) = pg_temp.g('registro_a_antes')::bigint + 1);
select pg_temp.confere('os logins do salão A continuam no Auth, para apagar no painel',
  (select count(*) from auth.users where id in ('a5600000-0000-4000-8000-000000000001', 'a5600000-0000-4000-8000-000000000002')) = 2);

select pg_temp.confere('saloes_excluidos guarda só o mínimo',
  (select count(*) = 1
     and bool_and(e.slug = 'exemplo-a56-teste' and e.nome = 'Salão Exemplo A 56' and e.email_do_dono = 'dono.a56@exemplo.com'
       and jsonb_array_length(e.pagamentos) >= 1 and jsonb_typeof(e.aceites) = 'array'
       and e.guardar_ate = (now() + interval '5 years')::date)
   from privado.saloes_excluidos e where e.salao_id = pg_temp.g('id_a')::uuid));
select pg_temp.confere('saloes_excluidos não tem nada dos clientes',
  not exists (select 1 from privado.saloes_excluidos e
              where to_jsonb(e)::text ~* 'Cliente|0090000|Balcao|observ|telefone'));
select pg_temp.confere('saloes_excluidos com RLS e sem permissão para a API',
  (select relrowsecurity from pg_class where oid = 'privado.saloes_excluidos'::regclass)
  and not exists (select 1 from information_schema.role_table_grants
                  where table_schema = 'privado' and table_name = 'saloes_excluidos'
                    and grantee in ('anon', 'authenticated', 'service_role', 'PUBLIC')));
select pg_temp.confere('o registro da exclusão tem as contagens e os logins, sem dados de clientes',
  exists (select 1 from privado.registro_do_admin r
          where r.acao = 'excluir_salao' and r.origem = 'sistema' and r.conta is null
            and r.salao_id = pg_temp.g('id_a')::uuid
            and (r.depois ->> 'clientes')::int >= 1 and (r.depois ->> 'agendamentos')::int >= 1
            and r.depois -> 'logins_para_apagar_no_painel' @> '["ana.a56@exemplo.com", "dono.a56@exemplo.com"]'
            and r.depois::text !~* 'Cliente Exemplo|0090000|Balcao'));
select pg_temp.confere('o registro da exclusão traz o caminho da foto da capa para apagar à mão',
  exists (select 1 from privado.registro_do_admin r
          where r.acao = 'excluir_salao' and r.salao_id = pg_temp.g('id_a')::uuid
            and r.depois ->> 'foto_da_capa_para_apagar_no_storage' = pg_temp.g('capa_a')));
select pg_temp.confere('o cron não apaga nada do Storage',
  (select prosrc !~* 'storage\.' from pg_proc where oid = 'privado.excluir_saloes_vencidos(timestamptz, uuid[])'::regprocedure));
select pg_temp.igual('rodar o cron de novo não apaga mais nada', 'postgres', null,
  pg_temp.cron('now()'), '0');

select pg_temp.igual('antes de 5 anos a guarda continua', 'postgres', null,
  pg_temp.cron($q$now() + interval '5 years' - interval '2 days'$q$), '0');
select pg_temp.confere('a linha continua guardada', exists (select 1 from privado.saloes_excluidos where salao_id = pg_temp.g('id_a')::uuid));
select pg_temp.aceita('depois de 5 anos o cron apaga a guarda', 'postgres', null,
  pg_temp.cron($q$now() + interval '5 years' + interval '2 days'$q$));
select pg_temp.confere('a guarda vencida sumiu e ficou no registro',
  not exists (select 1 from privado.saloes_excluidos where salao_id = pg_temp.g('id_a')::uuid)
  and exists (select 1 from privado.registro_do_admin r where r.acao = 'apagar_guarda_vencida' and r.origem = 'sistema'));
select pg_temp.confere('B e C continuam depois de tudo',
  pg_temp.salao('exemplo-b56-teste') is not null and pg_temp.salao('exemplo-c56-teste') is not null);

select pg_temp.confere('só apagar_salao_novo e excluir_saloes_vencidos apagam um salão inteiro',
  (select array_agg(n.nspname || '.' || p.proname order by p.proname)
   from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'privado') and p.prosrc ~* 'delete\s+from\s+public\.salao(\s|;|$)')
  = array['privado.apagar_salao_novo', 'privado.excluir_saloes_vencidos']);
select pg_temp.confere('o cron só age com pedido registrado',
  (select prosrc ~ 'exclusao_pedida_em is not null and a\.exclusao_em <= p_agora and a\.status <> ''isenta'''
   from pg_proc where oid = 'privado.excluir_saloes_vencidos(timestamptz, uuid[])'::regprocedure));

select pg_temp.confere('--- PERMISSÕES', true);

select pg_temp.confere('as funções novas são só de authenticated',
  not exists (
    select 1 from unnest(array['public.situacao_do_painel()', 'public.cancelar_assinatura()', 'public.reativar_assinatura()',
      'public.exportar_dados_do_salao()', 'public.admin_ligar_bloqueio(boolean)',
      'public.pedir_exclusao_do_salao(text)', 'public.desistir_da_exclusao()']) f,
      unnest(array['anon', 'service_role', 'public']) r
    where has_function_privilege(case when r = 'public' then 'anon' else r end, f::regprocedure, 'execute'))
  and not exists (
    select 1 from unnest(array['public.situacao_do_painel()', 'public.cancelar_assinatura()', 'public.reativar_assinatura()',
      'public.exportar_dados_do_salao()', 'public.admin_ligar_bloqueio(boolean)',
      'public.pedir_exclusao_do_salao(text)', 'public.desistir_da_exclusao()']) f
    where not has_function_privilege('authenticated', f::regprocedure, 'execute')));
select pg_temp.confere('as funções novas do privado não são de ninguém da API',
  not exists (
    select 1 from unnest(array['privado.trava_do_salao(uuid, timestamptz, integer)', 'privado.painel_bloqueado(uuid, timestamptz)',
      'privado.vitrine_fechada(uuid, timestamptz)', 'privado.dono_da_conta()', 'privado.chamada_pela_api()',
      'privado.excluir_saloes_vencidos(timestamptz, uuid[])']) f,
      unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, f::regprocedure, 'execute')));
select pg_temp.confere('as funções recriadas mantêm a segurança',
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname || '.' || p.proname in ('privado.meu_profissional', 'privado.meu_salao', 'privado.sou_dono',
      'privado.clientes_que_vejo', 'privado.dono_que_pede', 'public.minha_assinatura', 'public.vitrine',
      'public.admin_saloes', 'public.admin_registrar_pagamento')
      and (not p.prosecdef or not coalesce(p.proconfig @> array['search_path=""'], false))));

select pg_temp.confere('os salões que já existiam antes do teste ficaram iguais (salão, assinatura, contagens e excluídos)',
  pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]) = pg_temp.g('marca_de_fora'));
select pg_temp.confere('além dos salões que já existiam, só sobraram o B e o C do teste',
  (select count(*) from public.salao) = cardinality(pg_temp.g('saloes_de_fora')::uuid[]) + 2);

do $j$
declare
  v_jobs integer;
begin
  if to_regclass('cron.job') is null then
    insert into pg_temp.resultados (resultado) values ('PULADO   o job excluir-saloes (sem pg_cron neste banco)');
  else
    execute $q$select count(*) from cron.job where jobname = 'excluir-saloes' and schedule = '20 3 * * *'
      and command = 'select privado.excluir_saloes_vencidos(now())'$q$ into v_jobs;
    perform pg_temp.confere('o job excluir-saloes existe uma vez só, sem salões fixos', v_jobs = 1
      and (select count(*) from cron.job where jobname = 'excluir-saloes') = 1);
  end if;
end;
$j$;

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
    || case when count(*) filter (where resultado like 'PULADO%') > 0
       then ', ' || count(*) filter (where resultado like 'PULADO%') || ' PULADO' else '' end
  from pg_temp.resultados
) x order by n;

rollback;
