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
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.recusa(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_erro text default null) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(
    p_nome,
    not (r ->> 'ok')::boolean and (p_erro is null or r ->> 'erro' like '%' || p_erro || '%'),
    coalesce(r ->> 'erro', 'foi aceito')
  );
end;
$$;

create function pg_temp.igual(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_esperado jsonb) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(
    p_nome,
    (r ->> 'ok')::boolean and r -> 'resultado' = p_esperado,
    coalesce(r ->> 'erro', 'veio ' || coalesce(r -> 'resultado', 'null'::jsonb)::text || ', esperado ' || p_esperado::text)
  );
end;
$$;

create function pg_temp.codigo(p_semente text) returns text
language sql as $$
  select encode(extensions.digest('codigo-de-teste-' || p_semente, 'sha256'), 'hex')
$$;

create function pg_temp.ids_da_conta(p_usuario uuid) returns jsonb
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar('authenticated', p_usuario, 'select public.codigos_da_conta()');
begin
  if not (r ->> 'ok')::boolean then
    return jsonb_build_object('erro', r ->> 'erro');
  end if;
  return coalesce((select jsonb_agg((e.value ->> 'id')::bigint order by (e.value ->> 'id')::bigint)
                   from jsonb_array_elements(r -> 'resultado') e), '[]'::jsonb);
end;
$$;

create temp table marcados (nome text primary key, id bigint);

create function pg_temp.marcar(p_nome text, p_cliente bigint, p_inicio timestamptz, p_semente text) returns bigint
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, codigo_hash)
  values ('00000000-0000-4000-8000-000000000001', p_cliente, 1, p_inicio, p_inicio + interval '30 minutes', 'cancelado', 'salao',
          extensions.digest(pg_temp.codigo(p_semente), 'sha256'))
  returning id into v_id;
  insert into pg_temp.marcados values (p_nome, v_id);
  return v_id;
end;
$$;

create function pg_temp.id(p_nome text) returns bigint
language sql as $$
  select id from pg_temp.marcados where nome = p_nome
$$;


insert into auth.users (id, email, last_sign_in_at) values
  ('c5000000-0000-4000-8000-000000000001', 'cliente.um@exemplo.com', now()),
  ('c5000000-0000-4000-8000-000000000002', 'cliente.dois@exemplo.com', now()),
  ('c5000000-0000-4000-8000-000000000003', 'cliente.sozinho@exemplo.com', now()),
  ('c5000000-0000-4000-8000-000000000004', 'convidado.agora@exemplo.com', null),
  ('c5000000-0000-4000-8000-000000000005', 'convidado.antes@exemplo.com', now()),
  ('c5000000-0000-4000-8000-000000000009', 'dono.conta@exemplo.com', now()),
  ('c5000000-0000-4000-8000-000000000010', 'profissional.conta@exemplo.com', now());

update public.profissionais set user_id = null
where user_id in ('c5000000-0000-4000-8000-000000000009', 'c5000000-0000-4000-8000-000000000010');
update public.profissionais set user_id = 'c5000000-0000-4000-8000-000000000009', ativo = true where id = 1;
update public.profissionais set user_id = 'c5000000-0000-4000-8000-000000000010', ativo = false where id = 2;

insert into privado.convites (salao_id, profissional_id, email, pedido_por, criado_em) values
  ('00000000-0000-4000-8000-000000000001', 2, 'convidado.agora@exemplo.com', 1, now()),
  ('00000000-0000-4000-8000-000000000001', 2, 'convidado.antes@exemplo.com', 1, now() - interval '1 day');

insert into public.clientes (salao_id, nome, telefone)
values ('00000000-0000-4000-8000-000000000001', 'Cliente da Conta Exemplo', '00900000951');

select pg_temp.marcar('futuro', (select id from public.clientes where telefone = '00900000951'), now() + interval '5 days', 'futuro');
select pg_temp.marcar('recente', (select id from public.clientes where telefone = '00900000951'), now() - interval '10 days', 'recente');
select pg_temp.marcar('antigo', 1, now() - interval '40 days', 'antigo');
select pg_temp.marcar('outro', 1, now() + interval '6 days', 'outro');
select pg_temp.marcar('lote' || n, 1, now() - interval '20 days' + make_interval(hours => n), 'lote' || n)
from generate_series(1, 55) n;


select pg_temp.confere('a tabela dos códigos da conta fica fora da API, com RLS',
  (select relrowsecurity from pg_class where oid = 'privado.codigos_da_conta'::regclass)
  and not has_table_privilege('anon', 'privado.codigos_da_conta', 'select')
  and not has_table_privilege('authenticated', 'privado.codigos_da_conta', 'select')
  and not has_table_privilege('authenticated', 'privado.codigos_da_conta', 'insert'));

select pg_temp.confere('as três funções da conta só para quem está logado',
  has_function_privilege('authenticated', 'public.guardar_codigos_na_conta(text[])', 'execute')
  and has_function_privilege('authenticated', 'public.codigos_da_conta()', 'execute')
  and has_function_privilege('authenticated', 'public.esquecer_codigos_da_conta(text[])', 'execute')
  and not has_function_privilege('anon', 'public.guardar_codigos_na_conta(text[])', 'execute')
  and not has_function_privilege('anon', 'public.codigos_da_conta()', 'execute')
  and not has_function_privilege('anon', 'public.esquecer_codigos_da_conta(text[])', 'execute'));

select pg_temp.confere('conta_pode_ser_apagada só para o servidor',
  has_function_privilege('service_role', 'public.conta_pode_ser_apagada(uuid)', 'execute')
  and not has_function_privilege('anon', 'public.conta_pode_ser_apagada(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.conta_pode_ser_apagada(uuid)', 'execute'));

select pg_temp.confere('as funções de apoio não ficam liberadas para ninguém',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('service_role', p.oid, 'execute'))
   from pg_proc p where p.pronamespace = 'privado'::regnamespace
     and p.proname in ('conta_do_salao', 'cliente_logado', 'arrumar_codigos_da_conta')));

select pg_temp.confere('as funções novas são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig @> array['search_path=""'])
   from pg_proc p
   where (p.pronamespace = 'public'::regnamespace
          and p.proname in ('guardar_codigos_na_conta', 'codigos_da_conta', 'esquecer_codigos_da_conta', 'conta_pode_ser_apagada'))
      or (p.pronamespace = 'privado'::regnamespace
          and p.proname in ('conta_do_salao', 'cliente_logado', 'arrumar_codigos_da_conta'))));


select pg_temp.recusa('o visitante não lê códigos de conta', 'anon', null, 'select public.codigos_da_conta()', 'permission denied');
select pg_temp.recusa('o visitante não guarda códigos', 'anon', null,
  format('select to_jsonb(public.guardar_codigos_na_conta(array[%L]))', pg_temp.codigo('futuro')), 'permission denied');
select pg_temp.recusa('sem login não há conta', 'authenticated', null, 'select public.codigos_da_conta()', 'sem_conta');

select pg_temp.recusa('o dono não usa a conta de cliente', 'authenticated', 'c5000000-0000-4000-8000-000000000009',
  'select public.codigos_da_conta()', 'conta_da_equipe');
select pg_temp.recusa('o profissional desativado também é da equipe', 'authenticated', 'c5000000-0000-4000-8000-000000000010',
  format('select to_jsonb(public.guardar_codigos_na_conta(array[%L]))', pg_temp.codigo('futuro')), 'conta_da_equipe');
select pg_temp.recusa('o e-mail com convite em andamento é da equipe', 'authenticated', 'c5000000-0000-4000-8000-000000000004',
  'select public.codigos_da_conta()', 'conta_da_equipe');
select pg_temp.igual('o e-mail de um convite antigo, sem profissional ligado, entra como cliente', 'authenticated',
  'c5000000-0000-4000-8000-000000000005', 'select public.codigos_da_conta()', '[]');


select pg_temp.igual('guarda só os códigos que batem com um agendamento dos últimos 30 dias', 'authenticated',
  'c5000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.guardar_codigos_na_conta(array[%L, %L, %L, %L, %L, %L]))',
    pg_temp.codigo('futuro'), pg_temp.codigo('recente'), pg_temp.codigo('antigo'), pg_temp.codigo('nao-existe'),
    'nao-e-codigo', upper(pg_temp.codigo('futuro'))),
  '2');
select pg_temp.confere('a conta devolve os agendamentos dos códigos guardados',
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000001') = jsonb_build_array(pg_temp.id('futuro'), pg_temp.id('recente')),
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000001')::text);
select pg_temp.confere('a conta devolve o código junto do id',
  (pg_temp.rodar('authenticated', 'c5000000-0000-4000-8000-000000000001', 'select public.codigos_da_conta()') -> 'resultado')
    @> jsonb_build_array(jsonb_build_object('id', pg_temp.id('futuro'), 'codigo', pg_temp.codigo('futuro'))));
select pg_temp.igual('guardar de novo o mesmo código não repete', 'authenticated', 'c5000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.guardar_codigos_na_conta(array[%L, %L]))', pg_temp.codigo('futuro'), pg_temp.codigo('futuro')), '1');
select pg_temp.confere('continua com dois agendamentos na conta',
  (select count(*) from privado.codigos_da_conta where conta = 'c5000000-0000-4000-8000-000000000001') = 2);
select pg_temp.igual('lista vazia não guarda nada', 'authenticated', 'c5000000-0000-4000-8000-000000000001',
  'select to_jsonb(public.guardar_codigos_na_conta(array[]::text[]))', '0');

select pg_temp.confere('outra conta não vê os códigos da primeira',
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000002') = '[]'::jsonb,
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000002')::text);
select pg_temp.igual('outra conta com o código guarda o mesmo agendamento', 'authenticated', 'c5000000-0000-4000-8000-000000000002',
  format('select to_jsonb(public.guardar_codigos_na_conta(array[%L, %L]))', pg_temp.codigo('futuro'), pg_temp.codigo('outro')), '2');
select pg_temp.confere('cada conta vê só os seus',
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000002') = jsonb_build_array(pg_temp.id('futuro'), pg_temp.id('outro'))
  and pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000001') = jsonb_build_array(pg_temp.id('futuro'), pg_temp.id('recente')));

update public.agendamentos set codigo_hash = extensions.digest(pg_temp.codigo('futuro-novo'), 'sha256') where id = pg_temp.id('futuro');
select pg_temp.confere('código trocado (chave de envio) some da conta',
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000001') = jsonb_build_array(pg_temp.id('recente')),
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000001')::text);
select pg_temp.igual('o código novo volta para a conta', 'authenticated', 'c5000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.guardar_codigos_na_conta(array[%L]))', pg_temp.codigo('futuro-novo')), '1');
select pg_temp.confere('a conta fica com o código novo',
  (select codigo from privado.codigos_da_conta where conta = 'c5000000-0000-4000-8000-000000000001' and agendamento_id = pg_temp.id('futuro'))
    = pg_temp.codigo('futuro-novo'));

select pg_temp.igual('esquecer tira só o código pedido', 'authenticated', 'c5000000-0000-4000-8000-000000000001',
  format('select to_jsonb(1) from public.esquecer_codigos_da_conta(array[%L])', pg_temp.codigo('recente')), '1');
select pg_temp.confere('depois de esquecer, fica só o outro',
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000001') = jsonb_build_array(pg_temp.id('futuro')));
select pg_temp.igual('esquecer o código de outra conta não muda nada', 'authenticated', 'c5000000-0000-4000-8000-000000000001',
  format('select to_jsonb(1) from public.esquecer_codigos_da_conta(array[%L])', pg_temp.codigo('outro')), '1');
select pg_temp.confere('a outra conta continua com o código dela',
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000002') @> jsonb_build_array(pg_temp.id('outro')));

select pg_temp.recusa('mais de 50 códigos de uma vez é recusado', 'authenticated', 'c5000000-0000-4000-8000-000000000003',
  format('select to_jsonb(public.guardar_codigos_na_conta(%L::text[]))',
    (select array_agg(pg_temp.codigo('lote' || n)) from generate_series(1, 51) n)), 'pedido_invalido');
select pg_temp.recusa('esquecer mais de 100 de uma vez é recusado', 'authenticated', 'c5000000-0000-4000-8000-000000000003',
  format('select to_jsonb(public.esquecer_codigos_da_conta(%L::text[]))',
    (select array_agg(pg_temp.codigo('x' || n)) from generate_series(1, 101) n)), 'pedido_invalido');
select pg_temp.rodar('authenticated', 'c5000000-0000-4000-8000-000000000003',
  format('select to_jsonb(public.guardar_codigos_na_conta(%L::text[]))', (select array_agg(pg_temp.codigo('lote' || n)) from generate_series(1, 30) n)));
select pg_temp.rodar('authenticated', 'c5000000-0000-4000-8000-000000000003',
  format('select to_jsonb(public.guardar_codigos_na_conta(%L::text[]))', (select array_agg(pg_temp.codigo('lote' || n)) from generate_series(31, 55) n)));
select pg_temp.confere('a conta guarda no máximo 50, os mais recentes',
  pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000003')
    = (select jsonb_agg(pg_temp.id('lote' || n) order by pg_temp.id('lote' || n)) from generate_series(6, 55) n),
  jsonb_array_length(pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000003'))::text);

select pg_temp.igual('o dono remove os dados do cliente', 'authenticated', 'c5000000-0000-4000-8000-000000000009',
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', (select id from public.clientes where telefone = '00900000951')),
  '"anonimizado"');
select pg_temp.confere('remover os dados do cliente apaga os códigos dele de todas as contas',
  not exists (select 1 from privado.codigos_da_conta where agendamento_id in (pg_temp.id('futuro'), pg_temp.id('recente')))
  and pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000001') = '[]'::jsonb
  and pg_temp.ids_da_conta('c5000000-0000-4000-8000-000000000002') = jsonb_build_array(pg_temp.id('outro')));

select pg_temp.igual('o servidor pode apagar a conta de cliente', 'service_role', null,
  'select to_jsonb(public.conta_pode_ser_apagada(''c5000000-0000-4000-8000-000000000002''))', 'true');
select pg_temp.igual('o servidor não apaga conta da equipe', 'service_role', null,
  'select to_jsonb(public.conta_pode_ser_apagada(''c5000000-0000-4000-8000-000000000009''))', 'false');
select pg_temp.igual('o servidor não apaga conta de convite em andamento', 'service_role', null,
  'select to_jsonb(public.conta_pode_ser_apagada(''c5000000-0000-4000-8000-000000000004''))', 'false');
select pg_temp.igual('conta que não existe não pode ser apagada', 'service_role', null,
  'select to_jsonb(public.conta_pode_ser_apagada(''c5000000-0000-4000-8000-0000000000ff''))', 'false');
delete from auth.users where id = 'c5000000-0000-4000-8000-000000000002';
select pg_temp.confere('apagar a conta apaga os códigos dela',
  not exists (select 1 from privado.codigos_da_conta where conta = 'c5000000-0000-4000-8000-000000000002'));


create temp table antes_da_invasao as
select id, status, pago, removido_da_agenda_em from public.agendamentos where id in (7, 9, 12);

select pg_temp.igual('conta criada sozinha, ' || t || ': nenhuma linha', 'authenticated', u::uuid,
  format('select to_jsonb((select count(*) from public.%I))', t), '0')
from unnest(array['salao', 'profissionais', 'categorias', 'servicos', 'servico_variacoes', 'profissional_servicos',
  'profissional_variacoes', 'horarios_trabalho', 'bloqueios', 'clientes', 'agendamento_servicos', 'horarios_especiais',
  'fichas_do_atendimento', 'fotos_da_galeria', 'avaliacoes']) t,
  unnest(array['c5000000-0000-4000-8000-000000000003', 'c5000000-0000-4000-8000-000000000005']) u;
select pg_temp.igual('conta criada sozinha, agendamentos: nenhuma linha', 'authenticated', u::uuid,
  'select to_jsonb((select count(id) from public.agendamentos))', '0')
from unnest(array['c5000000-0000-4000-8000-000000000003', 'c5000000-0000-4000-8000-000000000005']) u;
select pg_temp.rodar('authenticated', 'c5000000-0000-4000-8000-000000000003', 'update public.salao set nome = ''Invadido''');
select pg_temp.confere('conta criada sozinha não altera o salão', not exists (select 1 from public.salao where nome = 'Invadido'));
select pg_temp.recusa('conta criada sozinha não cadastra profissional', 'authenticated', 'c5000000-0000-4000-8000-000000000003',
  'insert into public.profissionais (salao_id, nome, papel) values (''00000000-0000-4000-8000-000000000001'', ''Invasor'', ''dono'')');
select pg_temp.recusa('conta criada sozinha não grava user_id em profissional', 'authenticated', 'c5000000-0000-4000-8000-000000000003',
  'update public.profissionais set user_id = ''c5000000-0000-4000-8000-000000000003'' where id = 2', 'permission denied');
select pg_temp.recusa('conta criada sozinha não cadastra cliente', 'authenticated', 'c5000000-0000-4000-8000-000000000003',
  'insert into public.clientes (salao_id, nome, telefone) values (''00000000-0000-4000-8000-000000000001'', ''Cliente Invasor'', ''00900000952'')');
select pg_temp.recusa('conta criada sozinha: ' || f, 'authenticated', u::uuid, 'select to_jsonb(' || f || ')', 'sem_permissao')
from unnest(array['public.equipe_do_salao()', 'public.marcar_pix_pago(9, true)', 'public.remover_dados_do_cliente(1)',
  'public.retornos_para_avisar()', 'public.pedir_avaliacao(1)']) f,
  unnest(array['c5000000-0000-4000-8000-000000000003', 'c5000000-0000-4000-8000-000000000005']) u;
select pg_temp.recusa('conta criada sozinha: ' || f, 'authenticated', 'c5000000-0000-4000-8000-000000000003', 'select to_jsonb(' || f || ')')
from unnest(array['public.lista_de_espera_do_dia(current_date)', 'public.remover_da_agenda(array[7]::bigint[])',
  'public.mudar_status_agendamento(12, ''cancelado'', null, null)',
  'public.salao_horarios_livres(''[{"servico_id": 1}]'', 1, current_date + 1)']) f;
select pg_temp.confere('nada mudou nos agendamentos do salão',
  not exists (
    select 1 from pg_temp.antes_da_invasao v
    join public.agendamentos a on a.id = v.id
    where a.status is distinct from v.status or a.pago is distinct from v.pago
      or a.removido_da_agenda_em is distinct from v.removido_da_agenda_em
  ));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
