begin;

create temp table resultados (n serial, resultado text);
create temp table guardados (nome text primary key, valor text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.claims(p_conta uuid) returns jsonb
language sql as $$
  select case when p_conta is null then null
    else jsonb_build_object('sub', p_conta, 'role', 'authenticated', 'aal', 'aal1') end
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

create function pg_temp.ip(p_letra text) returns text
language sql as $$
  select repeat(p_letra, 64)
$$;

do $g$
begin
  if exists (select 1 from public.salao where slug in ('exemplo-a59-teste', 'exemplo-b59-teste'))
     or exists (select 1 from auth.users where id::text like 'a5900000-0000-4000-8000-%'
                or email like '%.a59@exemplo.com' or email like '%.b59@exemplo.com') then
    raise exception 'O teste_59 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
end;
$g$;

create function pg_temp.marca_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = any (p_saloes)
    union all select 'agendamento' || to_jsonb(x)::text from public.agendamentos x where x.salao_id = any (p_saloes)
    union all select 'cliente' || to_jsonb(x)::text from public.clientes x where x.salao_id = any (p_saloes)
    union all select 'lembrete' || to_jsonb(x)::text from privado.lembretes x where x.salao_id = any (p_saloes)
    union all select 'conta' || to_jsonb(x)::text from privado.codigos_da_conta x where x.salao_id = any (p_saloes)
    union all select 'link' || to_jsonb(x)::text from privado.links_do_horario x where x.salao_id = any (p_saloes)
    union all select 'item' || to_jsonb(x)::text from privado.itens_do_link x where x.salao_id = any (p_saloes)
  ) y
$$;

create function pg_temp.vezes_no_banco(p_texto text) returns bigint
language plpgsql as $$
declare
  v_tabela record;
  v_total bigint := 0;
  v_parcial bigint;
begin
  for v_tabela in
    select n.nspname, c.relname
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where c.relkind = 'r' and n.nspname in ('public', 'privado')
  loop
    execute format('select count(*) from %I.%I t where t::text like %L', v_tabela.nspname, v_tabela.relname, '%' || p_texto || '%')
    into v_parcial;
    v_total := v_total + v_parcial;
  end loop;
  return v_total;
end;
$$;

select pg_temp.guarde('saloes_de_fora', (select coalesce(array_agg(id), '{}')::text from public.salao));
select pg_temp.guarde('marca_de_fora', pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]));

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a5900000-0000-4000-8000-000000000001', 'dono.a59@exemplo.com', now(), now(), now(), now()),
  ('a5900000-0000-4000-8000-000000000002', 'ana.a59@exemplo.com', now(), now(), now(), now()),
  ('a5900000-0000-4000-8000-000000000003', 'dono.b59@exemplo.com', now(), now(), now(), now()),
  ('a5900000-0000-4000-8000-000000000004', 'cliente.a59@exemplo.com', now(), now(), now(), null);

create function pg_temp.montar_salao(p_letra text, p_nome text, p_slug text, p_dono text, p_email text) returns void
language plpgsql as $$
declare
  v_criado jsonb := privado.criar_salao(p_nome, p_slug, p_dono, p_email);
  v_salao uuid := (v_criado ->> 'salao_id')::uuid;
  v_categoria bigint;
  v_servico bigint;
  v_cliente bigint;
  v_outro bigint;
begin
  update public.salao set fuso_horario = 'America/Sao_Paulo' where id = v_salao;
  insert into public.categorias (salao_id, nome) values (v_salao, 'Cabelo ' || upper(p_letra) || '59exemplo')
  returning id into v_categoria;
  insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values (v_salao, v_categoria, 'Corte ' || upper(p_letra) || '59exemplo', 30, 50)
  returning id into v_servico;
  insert into public.clientes (salao_id, nome, telefone)
  values (v_salao, 'Cliente Exemplo ' || upper(p_letra) || '59', '0091234' || case when p_letra = 'a' then '5901' else '5902' end)
  returning id into v_cliente;
  insert into public.clientes (salao_id, nome, telefone)
  values (v_salao, 'Outro Cliente ' || upper(p_letra) || '59', '0091234' || case when p_letra = 'a' then '5903' else '5904' end)
  returning id into v_outro;
  perform pg_temp.guarde(p_letra || '_salao', v_salao::text);
  perform pg_temp.guarde(p_letra || '_dono', v_criado ->> 'dono_id');
  perform pg_temp.guarde(p_letra || '_servico', v_servico::text);
  perform pg_temp.guarde(p_letra || '_cliente', v_cliente::text);
  perform pg_temp.guarde(p_letra || '_outro', v_outro::text);
end;
$$;

select pg_temp.montar_salao('a', 'Salão Exemplo A 59', 'exemplo-a59-teste', 'Dono Exemplo A 59', 'dono.a59@exemplo.com');
select pg_temp.montar_salao('b', 'Salão Exemplo B 59', 'exemplo-b59-teste', 'Dono Exemplo B 59', 'dono.b59@exemplo.com');

with x as (
  insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
  values (pg_temp.g('a_salao')::uuid, 'a5900000-0000-4000-8000-000000000002', 'Ana Exemplo 59', 'profissional', true)
  returning id
)
select pg_temp.guarde('a_ana', id::text) from x;

insert into public.series (salao_id, frequencia) values (pg_temp.g('a_salao')::uuid, 'semanal');
select pg_temp.guarde('serie', (select max(id) from public.series where salao_id = pg_temp.g('a_salao')::uuid)::text);

create function pg_temp.criar(p_chave text, p_letra text, p_profissional text, p_dias integer, p_hora time,
  p_cliente text default 'cliente', p_codigo text default null, p_serie boolean default false) returns void
language plpgsql as $$
declare
  v_salao uuid := pg_temp.g(p_letra || '_salao')::uuid;
  v_inicio timestamptz := (((now() at time zone 'America/Sao_Paulo')::date + p_dias) + p_hora) at time zone 'America/Sao_Paulo';
  v_id bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento,
    valor_total, observacoes, codigo_hash, serie_id)
  values (v_salao, pg_temp.g(p_letra || '_' || p_cliente)::bigint, pg_temp.g(p_profissional)::bigint,
    v_inicio, v_inicio + interval '30 minutes', 'agendado', 'salao', 50, 'Observação secreta 59',
    case when p_codigo is null then null else extensions.digest(p_codigo, 'sha256') end,
    case when p_serie then pg_temp.g('serie')::bigint end)
  returning id into v_id;
  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
  values (v_salao, v_id, pg_temp.g(p_letra || '_servico')::bigint, 50, 30);
  perform pg_temp.guarde(p_chave, v_id::text);
end;
$$;

select pg_temp.criar('da_ana', 'a', 'a_ana', 2, time '09:00');
select pg_temp.criar('do_dono', 'a', 'a_dono', 2, time '09:00');
select pg_temp.criar('app', 'a', 'a_dono', 2, time '10:00', 'cliente', repeat('c', 64));
select pg_temp.criar('app_trocado', 'a', 'a_dono', 2, time '11:00', 'cliente', repeat('d', 64));
select pg_temp.criar('retomar', 'a', 'a_dono', 2, time '12:00');
select pg_temp.criar('reuso', 'a', 'a_dono', 2, time '13:00');
select pg_temp.criar('quinze', 'a', 'a_dono', 2, time '14:00');
select pg_temp.criar('cancelado', 'a', 'a_dono', 2, time '15:00');
select pg_temp.criar('comecado', 'a', 'a_dono', 2, time '16:00');
select pg_temp.criar('trocado', 'a', 'a_dono', 2, time '17:00');
select pg_temp.criar('vencido', 'a', 'a_dono', 2, time '18:00');
select pg_temp.criar('passado', 'a', 'a_dono', -2, time '10:00');
select pg_temp.criar('serie1', 'a', 'a_dono', 3, time '09:00', 'cliente', null, true);
select pg_temp.criar('serie2', 'a', 'a_dono', 10, time '09:00', 'cliente', null, true);
select pg_temp.criar('serie3', 'a', 'a_dono', 17, time '09:00', 'cliente', null, true);
select pg_temp.criar('serie_outro', 'a', 'a_dono', 24, time '09:00', 'outro', null, true);
select pg_temp.criar('do_b', 'b', 'b_dono', 2, time '09:00');

update public.agendamentos set codigo_hash = null where id = pg_temp.g('app_trocado')::bigint;

create temp table contas (nome text primary key, claims jsonb);
insert into contas values
  ('dono_a', pg_temp.claims('a5900000-0000-4000-8000-000000000001')),
  ('ana_a', pg_temp.claims('a5900000-0000-4000-8000-000000000002')),
  ('dono_b', pg_temp.claims('a5900000-0000-4000-8000-000000000003')),
  ('cliente', pg_temp.claims('a5900000-0000-4000-8000-000000000004'));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

create function pg_temp.gerar(p_chave text) returns text
language sql as $$
  select format('select to_jsonb(public.gerar_link_do_horario(%s))', pg_temp.g(p_chave))
$$;

create function pg_temp.situacao(p_chave text) returns text
language sql as $$
  select format('select public.situacao_do_link(%s)', pg_temp.g(p_chave))
$$;

create function pg_temp.usar(p_ip text, p_slug text, p_token text) returns text
language sql as $$
  select format('select public.usar_link_do_horario(%L, %L, %L)', p_ip, p_slug, p_token)
$$;

create function pg_temp.gerar_como(p_nome text, p_conta text, p_chave text, p_guardar text) returns void
language plpgsql as $$
declare
  v_resultado jsonb := pg_temp.aceita(p_nome, 'authenticated', pg_temp.conta(p_conta), pg_temp.gerar(p_chave));
begin
  perform pg_temp.guarde(p_guardar, v_resultado #>> '{}');
end;
$$;

create function pg_temp.usar_como(p_nome text, p_ip text, p_slug text, p_token text, p_guardar text) returns void
language plpgsql as $$
declare
  v_resultado jsonb := pg_temp.aceita(p_nome, 'service_role', null, pg_temp.usar(p_ip, p_slug, p_token));
begin
  if p_guardar is not null then
    perform pg_temp.guarde(p_guardar, coalesce(v_resultado, 'null'::jsonb)::text);
  end if;
end;
$$;

create function pg_temp.erro_do_uso(p_nome text, p_ip text, p_slug text, p_token text, p_erro text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar('service_role', null, pg_temp.usar(p_ip, p_slug, p_token));
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r -> 'resultado' = jsonb_build_object('erro', p_erro),
    coalesce(r ->> 'erro', (r -> 'resultado')::text));
end;
$$;

create function pg_temp.codigo(p_guardado text, p_posicao integer default 0) returns text
language sql as $$
  select pg_temp.g(p_guardado)::jsonb -> 'agendamentos' -> p_posicao ->> 'codigo'
$$;

create function pg_temp.codigo_vale(p_chave text, p_codigo text) returns boolean
language sql as $$
  select exists (
    select 1 from public.agendamentos a
    where a.id = pg_temp.g(p_chave)::bigint and a.codigo_hash = extensions.digest(coalesce(p_codigo, ''), 'sha256')
  )
$$;

create function pg_temp.envios(p_ip text) returns bigint
language sql as $$
  select count(*) from privado.envios_da_vitrine e where e.tipo = 'link' and e.ip_hash = decode(p_ip, 'hex')
$$;

select pg_temp.confere('o 59 rodou: as três funções são security definer com search_path vazio',
  (select count(*) from pg_proc p
   where p.oid in (to_regprocedure('public.gerar_link_do_horario(bigint)'), to_regprocedure('public.situacao_do_link(bigint)'),
     to_regprocedure('public.usar_link_do_horario(text, text, text)'))
     and p.prosecdef and p.proconfig = array['search_path=""']) = 3);
select pg_temp.confere('usar_link_do_horario só para a chave do servidor',
  has_function_privilege('service_role', 'public.usar_link_do_horario(text, text, text)', 'execute')
  and not has_function_privilege('anon', 'public.usar_link_do_horario(text, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.usar_link_do_horario(text, text, text)', 'execute'));
select pg_temp.confere('gerar_link_do_horario e situacao_do_link só para authenticated',
  has_function_privilege('authenticated', 'public.gerar_link_do_horario(bigint)', 'execute')
  and has_function_privilege('authenticated', 'public.situacao_do_link(bigint)', 'execute')
  and not has_function_privilege('anon', 'public.gerar_link_do_horario(bigint)', 'execute')
  and not has_function_privilege('anon', 'public.situacao_do_link(bigint)', 'execute')
  and not has_function_privilege('service_role', 'public.gerar_link_do_horario(bigint)', 'execute')
  and not has_function_privilege('service_role', 'public.situacao_do_link(bigint)', 'execute'));
select pg_temp.confere('o gatilho de trocar o cliente não pode ser chamado por ninguém da API',
  not has_function_privilege('anon', 'privado.soltar_link_ao_trocar_cliente()', 'execute')
  and not has_function_privilege('authenticated', 'privado.soltar_link_ao_trocar_cliente()', 'execute')
  and not has_function_privilege('service_role', 'privado.soltar_link_ao_trocar_cliente()', 'execute'));
select pg_temp.confere('as tabelas dos links ficam fora da API, com RLS ligado',
  not has_table_privilege('anon', 'privado.links_do_horario', 'select')
  and not has_table_privilege('authenticated', 'privado.links_do_horario', 'select')
  and not has_table_privilege('anon', 'privado.itens_do_link', 'select')
  and not has_table_privilege('authenticated', 'privado.itens_do_link', 'select')
  and (select bool_and(c.relrowsecurity) from pg_class c
       where c.oid in ('privado.links_do_horario'::regclass, 'privado.itens_do_link'::regclass)));

select pg_temp.recusa('visitante não chama usar_link_do_horario', 'anon', null,
  pg_temp.usar(pg_temp.ip('a'), 'exemplo-a59-teste', repeat('0', 64)), 'permission denied');
select pg_temp.recusa('conta logada não chama usar_link_do_horario', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.usar(pg_temp.ip('a'), 'exemplo-a59-teste', repeat('0', 64)), 'permission denied');
select pg_temp.recusa('visitante não chama gerar_link_do_horario', 'anon', null, pg_temp.gerar('do_dono'), 'permission denied');
select pg_temp.recusa('visitante não chama situacao_do_link', 'anon', null, pg_temp.situacao('do_dono'), 'permission denied');
select pg_temp.recusa('a chave do servidor não chama gerar_link_do_horario', 'service_role', null,
  pg_temp.gerar('do_dono'), 'permission denied');
select pg_temp.recusa('conta de cliente não gera link', 'authenticated', pg_temp.conta('cliente'),
  pg_temp.gerar('do_dono'), 'nao_encontrado');
select pg_temp.recusa('a Ana não gera link de horário do dono', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.gerar('do_dono'), 'nao_encontrado');
select pg_temp.recusa('o dono B não gera link de horário do salão A', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.gerar('do_dono'), 'nao_encontrado');
select pg_temp.recusa('horário marcado pelo app, com o código de quem agendou, é recusado', 'authenticated',
  pg_temp.conta('dono_a'), pg_temp.gerar('app'), 'horario_do_app');
select pg_temp.recusa('horário que já passou não gera link', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.gerar('passado'), 'mudanca_invalida');
select pg_temp.recusa('horário de outro salão com id que não existe dá nao_encontrado', 'authenticated', pg_temp.conta('dono_a'),
  'select to_jsonb(public.gerar_link_do_horario(-1))', 'nao_encontrado');

select pg_temp.gerar_como('a Ana gera o link do próprio horário', 'ana_a', 'da_ana', 'link_ana');
select pg_temp.gerar_como('horário do app em que o salão trocou o cliente (sem código) aceita link', 'dono_a', 'app_trocado', 'link_app_trocado');
select pg_temp.confere('o horário do app continua com o código de quem agendou',
  pg_temp.codigo_vale('app', repeat('c', 64)));

select pg_temp.gerar_como('o dono A gera o link do horário do balcão', 'dono_a', 'retomar', 'link_1');
select pg_temp.confere('o token tem 64 letras hexadecimais', pg_temp.g('link_1') ~ '^[0-9a-f]{64}$', pg_temp.g('link_1'));
select pg_temp.confere('o banco guarda o hash SHA-256 do token',
  exists (select 1 from privado.links_do_horario l where l.token_hash = extensions.digest(pg_temp.g('link_1'), 'sha256')));
select pg_temp.confere('o token não aparece em texto em nenhuma tabela do public e do privado',
  pg_temp.vezes_no_banco(pg_temp.g('link_1')) = 0);
select pg_temp.confere('o link vence 7 dias depois de gerado',
  (select l.vence_em = now() + interval '7 days' from privado.links_do_horario l
   where l.token_hash = extensions.digest(pg_temp.g('link_1'), 'sha256')));

select pg_temp.confere('conta de cliente não lê a situação do link (nada volta)',
  pg_temp.aceita('conta de cliente chama situacao_do_link', 'authenticated', pg_temp.conta('cliente'), pg_temp.situacao('retomar')) = 'null'::jsonb);
select pg_temp.confere('a Ana não lê a situação do link de horário do dono',
  pg_temp.aceita('a Ana chama situacao_do_link de horário do dono', 'authenticated', pg_temp.conta('ana_a'), pg_temp.situacao('retomar')) = 'null'::jsonb);
select pg_temp.confere('o dono A vê o link ainda não usado',
  (pg_temp.aceita('o dono A chama situacao_do_link', 'authenticated', pg_temp.conta('dono_a'), pg_temp.situacao('retomar'))
   ->> 'usado_em') is null);

update public.clientes set telefone = '00912345959' where id = pg_temp.g('a_cliente')::bigint;
select pg_temp.usar_como('outra pessoa usa o link primeiro (conexão C)', pg_temp.ip('c'), 'exemplo-a59-teste', pg_temp.g('link_1'), 'uso_intruso');
select pg_temp.confere('o primeiro uso devolve um horário com código e reuso falso',
  jsonb_array_length(pg_temp.g('uso_intruso')::jsonb -> 'agendamentos') = 1
  and pg_temp.codigo('uso_intruso') ~ '^[0-9a-f]{64}$'
  and (pg_temp.g('uso_intruso')::jsonb ->> 'reuso')::boolean = false, pg_temp.g('uso_intruso'));
select pg_temp.confere('a resposta do uso não traz celular, observação nem cliente',
  pg_temp.g('uso_intruso') not like '%00912345959%'
  and pg_temp.g('uso_intruso') not like '%Observação secreta 59%'
  and pg_temp.g('uso_intruso') not like '%Cliente Exemplo%'
  and pg_temp.g('uso_intruso') not like '%"telefone"%'
  and pg_temp.g('uso_intruso') not like '%"observacoes"%'
  and pg_temp.g('uso_intruso') not like '%"cliente"%', pg_temp.g('uso_intruso'));
select pg_temp.confere('o horário ganhou o código entregue, só como hash',
  pg_temp.codigo_vale('retomar', pg_temp.codigo('uso_intruso'))
  and pg_temp.vezes_no_banco(pg_temp.codigo('uso_intruso')) = 0);
select pg_temp.confere('o horário continua com a origem balcão',
  (select origem from public.agendamentos where id = pg_temp.g('retomar')::bigint) = 'balcao');
select pg_temp.confere('Meus agendamentos mostra o horário com o código entregue',
  jsonb_array_length(pg_temp.aceita('o visitante lê Meus agendamentos com o código', 'anon', null,
    format('select public.meus_agendamentos(array[%L])', pg_temp.codigo('uso_intruso')))) = 1);
insert into privado.codigos_da_conta (conta, salao_id, agendamento_id, codigo)
values ('a5900000-0000-4000-8000-000000000004', pg_temp.g('a_salao')::uuid, pg_temp.g('retomar')::bigint, pg_temp.codigo('uso_intruso'));
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
values (pg_temp.g('a_salao')::uuid, pg_temp.g('retomar')::bigint, 'https://fcm.googleapis.com/fcm/send/exemplo59intruso',
  repeat('B', 87), repeat('a', 22), now());
select pg_temp.confere('o dono A vê que o link foi usado',
  (pg_temp.aceita('o dono A chama situacao_do_link depois do uso', 'authenticated', pg_temp.conta('dono_a'), pg_temp.situacao('retomar'))
   ->> 'usos')::integer = 1);

select pg_temp.gerar_como('o horário do balcão aceita link novo mesmo depois de um link usado', 'dono_a', 'retomar', 'link_2');
select pg_temp.erro_do_uso('o link anterior deixa de valer (link_invalido), mesmo na conexão de quem usou',
  pg_temp.ip('c'), 'exemplo-a59-teste', pg_temp.g('link_1'), 'link_invalido');
select pg_temp.usar_como('o cliente usa o link novo (conexão D)', pg_temp.ip('d'), 'exemplo-a59-teste', pg_temp.g('link_2'), 'uso_cliente');
select pg_temp.confere('o código de quem usou o link anterior parou de valer',
  not pg_temp.codigo_vale('retomar', pg_temp.codigo('uso_intruso'))
  and pg_temp.codigo_vale('retomar', pg_temp.codigo('uso_cliente')));
select pg_temp.confere('Meus agendamentos com o código antigo não mostra mais o horário',
  jsonb_array_length(pg_temp.aceita('o visitante lê Meus agendamentos com o código antigo', 'anon', null,
    format('select public.meus_agendamentos(array[%L])', pg_temp.codigo('uso_intruso')))) = 0);
select pg_temp.confere('o primeiro uso do link novo apaga o lembrete e o código guardado na conta de quem tinha o horário',
  not exists (select 1 from privado.lembretes where agendamento_id = pg_temp.g('retomar')::bigint)
  and not exists (select 1 from privado.codigos_da_conta where agendamento_id = pg_temp.g('retomar')::bigint));

select pg_temp.gerar_como('o dono A gera o link do horário da reutilização', 'dono_a', 'reuso', 'link_reuso');
select pg_temp.usar_como('primeiro uso na conexão E', pg_temp.ip('e'), 'exemplo-a59-teste', pg_temp.g('link_reuso'), 'reuso_1');
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
values (pg_temp.g('a_salao')::uuid, pg_temp.g('reuso')::bigint, 'https://fcm.googleapis.com/fcm/send/exemplo59reuso',
  repeat('B', 87), repeat('a', 22), now());
select pg_temp.erro_do_uso('de outra conexão (F), o link já usado dá link_usado',
  pg_temp.ip('f'), 'exemplo-a59-teste', pg_temp.g('link_reuso'), 'link_usado');
select pg_temp.confere('a tentativa de outra conexão não mudou o código',
  pg_temp.codigo_vale('reuso', pg_temp.codigo('reuso_1')));
select pg_temp.usar_como('segundo uso na mesma conexão E', pg_temp.ip('e'), 'exemplo-a59-teste', pg_temp.g('link_reuso'), 'reuso_2');
select pg_temp.confere('o segundo uso vem com reuso verdadeiro e um código novo; o do primeiro parou de valer',
  (pg_temp.g('reuso_2')::jsonb ->> 'reuso')::boolean
  and pg_temp.codigo('reuso_2') <> pg_temp.codigo('reuso_1')
  and pg_temp.codigo_vale('reuso', pg_temp.codigo('reuso_2'))
  and not pg_temp.codigo_vale('reuso', pg_temp.codigo('reuso_1')));
select pg_temp.confere('a reutilização mantém o lembrete',
  exists (select 1 from privado.lembretes where agendamento_id = pg_temp.g('reuso')::bigint));
select pg_temp.usar_como('terceiro uso na mesma conexão E', pg_temp.ip('e'), 'exemplo-a59-teste', pg_temp.g('link_reuso'), 'reuso_3');
select pg_temp.confere('o terceiro uso troca o código de novo; o do segundo parou de valer',
  pg_temp.codigo_vale('reuso', pg_temp.codigo('reuso_3'))
  and not pg_temp.codigo_vale('reuso', pg_temp.codigo('reuso_2')));
select pg_temp.erro_do_uso('o quarto uso, na mesma conexão, dá link_usado',
  pg_temp.ip('e'), 'exemplo-a59-teste', pg_temp.g('link_reuso'), 'link_usado');
select pg_temp.confere('o quarto uso não mudou o código do terceiro',
  pg_temp.codigo_vale('reuso', pg_temp.codigo('reuso_3')));
select pg_temp.confere('o link registra 3 usos',
  (select l.usos from privado.links_do_horario l where l.token_hash = extensions.digest(pg_temp.g('link_reuso'), 'sha256')) = 3);

select pg_temp.gerar_como('o dono A gera o link dos 15 minutos', 'dono_a', 'quinze', 'link_quinze');
select pg_temp.usar_como('primeiro uso na conexão G', pg_temp.ip('1'), 'exemplo-a59-teste', pg_temp.g('link_quinze'), 'quinze_1');
update privado.links_do_horario set usado_em = now() - interval '16 minutes'
where token_hash = extensions.digest(pg_temp.g('link_quinze'), 'sha256');
select pg_temp.erro_do_uso('a mesma conexão, 16 minutos depois do primeiro uso, dá link_usado',
  pg_temp.ip('1'), 'exemplo-a59-teste', pg_temp.g('link_quinze'), 'link_usado');
select pg_temp.confere('o código do primeiro uso continua valendo',
  pg_temp.codigo_vale('quinze', pg_temp.codigo('quinze_1')));

select pg_temp.gerar_como('o dono A gera o link do horário que será cancelado', 'dono_a', 'cancelado', 'link_cancelado');
select pg_temp.gerar_como('o dono A gera o link do horário que vai começar', 'dono_a', 'comecado', 'link_comecado');
select pg_temp.gerar_como('o dono A gera o link do horário que vai trocar de cliente', 'dono_a', 'trocado', 'link_trocado');
select pg_temp.gerar_como('o dono A gera o link que vai vencer', 'dono_a', 'vencido', 'link_vencido');
select pg_temp.gerar_como('o dono B gera o link do próprio salão', 'dono_b', 'do_b', 'link_b');

select pg_temp.erro_do_uso('o link do salão A usado no endereço do salão B dá link_invalido',
  pg_temp.ip('2'), 'exemplo-b59-teste', pg_temp.g('link_vencido'), 'link_invalido');
update public.agendamentos set status = 'cancelado' where id = pg_temp.g('cancelado')::bigint;
select pg_temp.erro_do_uso('horário cancelado dá link_invalido',
  pg_temp.ip('2'), 'exemplo-a59-teste', pg_temp.g('link_cancelado'), 'link_invalido');
update public.agendamentos set inicio = now() - interval '10 minutes', fim = now() + interval '20 minutes'
where id = pg_temp.g('comecado')::bigint;
select pg_temp.erro_do_uso('horário que já começou dá link_invalido',
  pg_temp.ip('2'), 'exemplo-a59-teste', pg_temp.g('link_comecado'), 'link_invalido');
update public.agendamentos set cliente_id = pg_temp.g('a_outro')::bigint where id = pg_temp.g('trocado')::bigint;
select pg_temp.confere('trocar o cliente apaga o horário do link',
  not exists (select 1 from privado.itens_do_link where agendamento_id = pg_temp.g('trocado')::bigint));
select pg_temp.erro_do_uso('horário com o cliente trocado dá link_invalido',
  pg_temp.ip('2'), 'exemplo-a59-teste', pg_temp.g('link_trocado'), 'link_invalido');
update privado.links_do_horario set vence_em = now() - interval '1 second'
where token_hash = extensions.digest(pg_temp.g('link_vencido'), 'sha256');
select pg_temp.erro_do_uso('link com os 7 dias vencidos dá link_invalido',
  pg_temp.ip('2'), 'exemplo-a59-teste', pg_temp.g('link_vencido'), 'link_invalido');
select pg_temp.erro_do_uso('token que não existe dá link_invalido',
  pg_temp.ip('2'), 'exemplo-a59-teste', repeat('0', 64), 'link_invalido');
select pg_temp.erro_do_uso('token fora do formato dá link_invalido',
  pg_temp.ip('2'), 'exemplo-a59-teste', 'abc', 'link_invalido');
select pg_temp.confere('nenhuma dessas tentativas deu código aos horários',
  (select bool_and(codigo_hash is null) from public.agendamentos
   where id in (pg_temp.g('cancelado')::bigint, pg_temp.g('comecado')::bigint, pg_temp.g('trocado')::bigint, pg_temp.g('vencido')::bigint)));
select pg_temp.recusa('conexão fora do formato é recusada', 'service_role', null,
  pg_temp.usar('xyz', 'exemplo-a59-teste', pg_temp.g('link_b')), 'pedido_invalido');
select pg_temp.recusa('sem conexão conhecida é recusado', 'service_role', null,
  format('select public.usar_link_do_horario(null, %L, %L)', 'exemplo-b59-teste', pg_temp.g('link_b')), 'pedido_invalido');
select pg_temp.recusa('salão que não existe é recusado', 'service_role', null,
  pg_temp.usar(pg_temp.ip('2'), 'exemplo-x59-teste', pg_temp.g('link_b')), 'salao_nao_encontrado');

select pg_temp.gerar_como('o dono A gera o link da série', 'dono_a', 'serie1', 'link_serie');
select pg_temp.confere('o link da série leva os próximos do mesmo cliente e deixa de fora o de outro cliente',
  (select array_agg(i.agendamento_id order by i.agendamento_id) from privado.itens_do_link i
   join privado.links_do_horario l on l.id = i.link_id
   where l.token_hash = extensions.digest(pg_temp.g('link_serie'), 'sha256'))
  = array[pg_temp.g('serie1')::bigint, pg_temp.g('serie2')::bigint, pg_temp.g('serie3')::bigint]);
select pg_temp.usar_como('o cliente usa o link da série', pg_temp.ip('3'), 'exemplo-a59-teste', pg_temp.g('link_serie'), 'uso_serie');
select pg_temp.confere('cada horário da série recebe o próprio código',
  jsonb_array_length(pg_temp.g('uso_serie')::jsonb -> 'agendamentos') = 3
  and pg_temp.codigo_vale('serie1', pg_temp.codigo('uso_serie', 0))
  and pg_temp.codigo_vale('serie2', pg_temp.codigo('uso_serie', 1))
  and pg_temp.codigo_vale('serie3', pg_temp.codigo('uso_serie', 2))
  and (select codigo_hash is null from public.agendamentos where id = pg_temp.g('serie_outro')::bigint));

select pg_temp.guarde('envios_antes', pg_temp.envios(pg_temp.ip('9'))::text);
select pg_temp.erro_do_uso('tentativa 1 da conexão H (token fora do formato)', pg_temp.ip('9'), 'exemplo-a59-teste', 'abc', 'link_invalido');
select pg_temp.confere('a tentativa foi contada antes de conferir o token',
  pg_temp.envios(pg_temp.ip('9')) = pg_temp.g('envios_antes')::bigint + 1);
select pg_temp.erro_do_uso('tentativa 2 da conexão H', pg_temp.ip('9'), 'exemplo-b59-teste', repeat('1', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 3 da conexão H', pg_temp.ip('9'), 'exemplo-a59-teste', repeat('2', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 4 da conexão H', pg_temp.ip('9'), 'exemplo-b59-teste', repeat('3', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 5 da conexão H', pg_temp.ip('9'), 'exemplo-a59-teste', repeat('4', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 6 da conexão H', pg_temp.ip('9'), 'exemplo-b59-teste', repeat('5', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 7 da conexão H', pg_temp.ip('9'), 'exemplo-a59-teste', repeat('6', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 8 da conexão H', pg_temp.ip('9'), 'exemplo-b59-teste', repeat('7', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 9 da conexão H', pg_temp.ip('9'), 'exemplo-a59-teste', repeat('8', 64), 'link_invalido');
select pg_temp.erro_do_uso('tentativa 10 da conexão H', pg_temp.ip('9'), 'exemplo-b59-teste', repeat('9', 64), 'link_invalido');
select pg_temp.recusa('a 11ª tentativa da conexão H na hora, somando os dois salões, dá muitos_pedidos', 'service_role', null,
  pg_temp.usar(pg_temp.ip('9'), 'exemplo-b59-teste', pg_temp.g('link_b')), 'muitos_pedidos');
select pg_temp.confere('a recusa por muitos_pedidos não deu código ao horário do salão B',
  (select codigo_hash is null from public.agendamentos where id = pg_temp.g('do_b')::bigint));
select pg_temp.usar_como('outra conexão (I) continua usando o link do salão B', pg_temp.ip('8'), 'exemplo-b59-teste', pg_temp.g('link_b'), 'uso_b');
select pg_temp.confere('o horário do salão B recebeu o código', pg_temp.codigo_vale('do_b', pg_temp.codigo('uso_b')));

update public.profissionais set ativo = false where id = pg_temp.g('a_ana')::bigint;
select pg_temp.recusa('profissional desativada não gera link', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.gerar('da_ana'), 'nao_encontrado');

select pg_temp.confere('os salões que já existiam antes do teste ficaram iguais (salão, agendamentos, clientes, lembretes, contas e links)',
  pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]) = pg_temp.g('marca_de_fora'));
select pg_temp.confere('além dos salões que já existiam, só entraram o A e o B do teste',
  (select count(*) from public.salao) = cardinality(pg_temp.g('saloes_de_fora')::uuid[]) + 2);

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
