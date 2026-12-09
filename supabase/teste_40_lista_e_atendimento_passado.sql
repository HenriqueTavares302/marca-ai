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

create temp table valores (chave text primary key, valor text);

create function pg_temp.guarde(p_chave text, p_valor text) returns void
language sql as $$
  insert into pg_temp.valores values (p_chave, p_valor) on conflict (chave) do update set valor = excluded.valor
$$;

create function pg_temp.lido(p_chave text) returns text
language sql as $$
  select valor from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.id(p_chave text) returns bigint
language sql as $$
  select pg_temp.lido(p_chave)::bigint
$$;

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.dia_passado(p_antes integer) returns date
language sql as $$
  select d::date from generate_series(pg_temp.hoje() - p_antes, pg_temp.hoje() - p_antes - 6, interval '-1 day') d
  where extract(dow from d)::integer between 2 and 6 order by d desc limit 1
$$;

create function pg_temp.as_hora(p_dia date, p_hora time) returns timestamptz
language sql as $$
  select (p_dia + p_hora) at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.ag(p_chave text) returns public.agendamentos
language sql as $$
  select a.* from public.agendamentos a where a.id = pg_temp.lido(p_chave)::bigint
$$;

create function pg_temp.criar(p_prof bigint, p_cliente bigint, p_inicio timestamptz, p_status text default 'agendado',
  p_salao uuid default '00000000-0000-4000-8000-000000000001') returns bigint
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_pagamento)
  values (p_salao, p_cliente, p_prof, p_inicio, p_inicio + interval '30 minutes', p_status,
    case when p_salao = '00000000-0000-4000-8000-000000000001' then 45 end, 'salao')
  returning id into v_id;
  if p_salao = '00000000-0000-4000-8000-000000000001' then
    insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
    values (p_salao, v_id, 1, 45, 30);
  end if;
  return v_id;
end;
$$;

create function pg_temp.registrar(p_usuario uuid, p_prof bigint, p_inicio timestamptz, p_cliente bigint, p_status text,
  p_valor numeric, p_forma text, p_itens text default '[{"servico_id": 1}]') returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, format(
    $c$select to_jsonb(public.salao_registrar_atendimento(%L::jsonb, %s, %L, %s, null, null, null, null, %L, %s, %L))$c$,
    p_itens, p_prof, p_inicio, coalesce(p_cliente::text, 'null'), p_status, coalesce(p_valor::text, 'null'), p_forma))
$$;

create function pg_temp.lista(p_usuario uuid, p_filtro text, p_busca text default null, p_prof bigint default null,
  p_depois jsonb default null, p_limite integer default 30) returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, format(
    $c$select public.agenda_em_lista(%L, %L, %s, %L, %s, %s)$c$,
    p_filtro, p_busca, coalesce(p_prof::text, 'null'), p_depois ->> 'inicio', coalesce(p_depois ->> 'id', 'null'), p_limite))
$$;

create function pg_temp.ids(p_resposta jsonb) returns bigint[]
language sql as $$
  select coalesce(array_agg((e ->> 'id')::bigint order by n), array[]::bigint[])
  from jsonb_array_elements(p_resposta -> 'resultado' -> 'itens') with ordinality x(e, n)
$$;

create function pg_temp.chaves(variadic p_chaves text[]) returns bigint[]
language sql as $$
  select array_agg(pg_temp.id(c) order by n) from unnest(p_chaves) with ordinality x(c, n)
$$;

create function pg_temp.percorrer(p_usuario uuid, p_filtro text, p_limite integer) returns bigint[]
language plpgsql as $$
declare
  r jsonb;
  v_ids bigint[] := array[]::bigint[];
  v_depois jsonb;
  v_vezes integer := 0;
begin
  loop
    r := pg_temp.lista(p_usuario, p_filtro, null, null, v_depois, p_limite);
    v_ids := v_ids || pg_temp.ids(r);
    v_vezes := v_vezes + 1;
    exit when not coalesce((r -> 'resultado' ->> 'tem_mais')::boolean, false) or v_vezes > 200;
    v_depois := r -> 'resultado' -> 'itens' -> -1;
  end loop;
  return v_ids;
end;
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000401', 'roberto40@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000402', 'ana40@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000403', 'bia40@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000404', 'outra40@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000401', 'a0000000-0000-4000-8000-000000000402');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000401', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000402', papel = 'profissional', ativo = true where id = 2;
update public.salao set avisar_dono_de_todos = true, fuso_horario = 'America/Sao_Paulo', concluir_sozinho = null,
  oferecer_lista_de_espera = true
where id = '00000000-0000-4000-8000-000000000001';
update public.clientes set removido_em = null where id between 1 and 8;
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.pagamentos_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001';
delete from privado.lista_de_espera where salao_id = '00000000-0000-4000-8000-000000000001';
insert into public.regras_de_comissao (salao_id, profissional_id, servico_id, percentual) values
  ('00000000-0000-4000-8000-000000000001', 1, null, 10),
  ('00000000-0000-4000-8000-000000000001', 2, null, 20);
delete from privado.aparelhos_da_equipe;
delete from privado.avisos_da_equipe;
delete from privado.avisos_do_cliente;
insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
select p.salao_id, p.id, p.user_id, 'https://fcm.googleapis.com/fcm/send/teste40-equipe-' || p.id, 'B' || repeat('A', 86), repeat('a', 22)
from public.profissionais p where p.id in (1, 2);

insert into public.salao (slug, nome) values ('salao-b-teste-quarenta', 'Salão B Exemplo');
select pg_temp.guarde('salao_b', (select id::text from public.salao where slug = 'salao-b-teste-quarenta'));
insert into public.profissionais (salao_id, user_id, nome, papel)
values (pg_temp.lido('salao_b')::uuid, 'a0000000-0000-4000-8000-000000000403', 'Bia Exemplo', 'dono');
select pg_temp.guarde('prof_b', (select p.id::text from public.profissionais p where p.user_id = 'a0000000-0000-4000-8000-000000000403'));
insert into public.clientes (salao_id, nome, telefone) values (pg_temp.lido('salao_b')::uuid, 'Patrícia B Exemplo', '00900000400');
select pg_temp.guarde('cliente_b', (select c.id::text from public.clientes c where c.telefone = '00900000400'));

select pg_temp.guarde('ontem', pg_temp.dia_passado(1)::text);


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('as funções novas da equipe são só para quem está logado',
  (select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')
     and not has_function_privilege('service_role', f, 'execute'))
   from unnest(array[
     'public.salao_registrar_atendimento(jsonb, bigint, timestamptz, bigint, text, text, text, integer, text, numeric, text)',
     'public.salao_horarios_passados(jsonb, bigint, date)',
     'public.agenda_em_lista(text, text, bigint, timestamptz, bigint, integer)']) f));
select pg_temp.confere('as funções de apoio novas são fechadas para todos da API',
  (select bool_and(not has_function_privilege(r, f, 'execute'))
   from unnest(array['privado.texto_para_busca(text)', 'privado.sair_da_espera_ao_agendar()',
     'privado.criar_pelo_balcao(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, boolean)']) f,
     unnest(array['anon', 'authenticated', 'service_role']) r));
select pg_temp.confere('as funções novas e as recriadas têm search_path vazio',
  (select bool_and(p.proconfig @> array['search_path=""']) from pg_proc p
   where p.proname in ('texto_para_busca', 'sair_da_espera_ao_agendar', 'criar_pelo_balcao', 'salao_criar_agendamento',
     'salao_registrar_atendimento', 'salao_horarios_passados', 'conferir_encaixe', 'agenda_em_lista')));
select pg_temp.confere('o balcão continua com a mesma assinatura e a mesma permissão',
  has_function_privilege('authenticated', 'public.salao_criar_agendamento(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer)', 'execute')
  and not has_function_privilege('anon', 'public.salao_criar_agendamento(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer)', 'execute'));
select pg_temp.recusa('o visitante não registra atendimento', 'anon', null,
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 1, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00')), 'permission denied');
select pg_temp.recusa('o visitante não vê a lista', 'anon', null,
  $c$select public.agenda_em_lista('todos')$c$, 'permission denied');
select pg_temp.recusa('conta sem salão não registra', 'authenticated', 'a0000000-0000-4000-8000-000000000404',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 1, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00')), 'sem_permissao');
select pg_temp.recusa('conta sem salão não vê a lista', 'authenticated', 'a0000000-0000-4000-8000-000000000404',
  $c$select public.agenda_em_lista('todos')$c$, 'sem_permissao');


select pg_temp.confere('--- VITRINE NO PASSADO', true);

select pg_temp.recusa('a vitrine não agenda ontem', 'service_role', null,
  format($c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Exemplo', '00900000099')$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00')), 'antecedencia_minima');
select pg_temp.recusa('nem uma hora atrás', 'service_role', null,
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, now() - interval '1 hour', 'Cliente Exemplo', '00900000099')$c$,
  'antecedencia_minima');
select pg_temp.recusa('nem pela função da Edge Function', 'service_role', null,
  format($c$select public.agendar_pela_vitrine(null, repeat('ab', 32), 'salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Exemplo', '00900000099')$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00')), 'antecedencia_minima');
select pg_temp.confere('a vitrine não mostra horários de ontem',
  jsonb_array_length(public.horarios_livres('salao-exemplo', '[{"servico_id": 1}]', 1, pg_temp.lido('ontem')::date) -> 'horarios') = 0);
select pg_temp.confere('e nada foi gravado',
  not exists (select 1 from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001'));


select pg_temp.confere('--- BALCÃO COMUM', true);

select pg_temp.recusa('o balcão comum recusa horário com serviço que já terminou', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, %L, 1))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00')), 'ja_passou');
select pg_temp.recusa('e sem serviço, como antes', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, now() - interval '2 hours', 4))$c$, 'ja_passou');
select pg_temp.guarde('em_andamento', (pg_temp.aceita('o balcão comum aceita o que começou há pouco e ainda não terminou', 'authenticated',
  'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, now() - interval '10 minutes', 1))$c$))::text);
select pg_temp.confere('e ele fica agendado', (pg_temp.ag('em_andamento')).status = 'agendado');
delete from public.agendamentos where id = pg_temp.id('em_andamento');
select pg_temp.guarde('agora', (pg_temp.aceita('o encaixe de agora, sem serviço, continua valendo', 'authenticated',
  'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, now(), 4, null, null, null, 'salao', 30))$c$))::text);
delete from public.agendamentos where id = pg_temp.id('agora');
select pg_temp.guarde('agora', (pg_temp.aceita('o encaixe de agora, com serviço, continua valendo', 'authenticated',
  'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, now(), 1))$c$))::text);
delete from public.agendamentos where id = pg_temp.id('agora');
select pg_temp.guarde('agora', (pg_temp.aceita('começou há 25 minutos e o serviço de 30 ainda não terminou: aceita', 'authenticated',
  'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, now() - interval '25 minutes', 1))$c$))::text);
delete from public.agendamentos where id = pg_temp.id('agora');
select pg_temp.recusa('começou há 31 minutos e o serviço de 30 já terminou: ja_passou', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, now() - interval '31 minutes', 1))$c$, 'ja_passou');
select pg_temp.recusa('a função interna que libera o passado não é chamada pela API', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(privado.criar_pelo_balcao('[{"servico_id": 1}]', 1, %L, 1, null, null, null, 'salao', null, true))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00')), 'permission denied');
select pg_temp.confere('o balcão comum não deixou nada no passado',
  not exists (select 1 from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001'));


select pg_temp.confere('--- REGISTRAR CONCLUÍDO', true);

select pg_temp.guarde('r1', (pg_temp.registrar('a0000000-0000-4000-8000-000000000401', 1,
  pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00'), 1, 'concluido', 40, 'pix') -> 'resultado')::text);
select pg_temp.confere('o dono registra um atendimento de ontem', pg_temp.lido('r1') is not null);
select pg_temp.confere('fica concluído com o valor e a forma',
  (pg_temp.ag('r1')).status = 'concluido' and (pg_temp.ag('r1')).valor_total = 40 and (pg_temp.ag('r1')).forma_recebida = 'pix'
  and (pg_temp.ag('r1')).forma_pagamento = 'salao' and (pg_temp.ag('r1')).concluido_sozinho_em is null);
select pg_temp.confere('com o serviço e o preço da tabela guardados',
  (select count(*) = 1 and min(preco) = 45 from public.agendamento_servicos where agendamento_id = pg_temp.id('r1'))
  and (pg_temp.ag('r1')).fim = pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:30'));
select pg_temp.confere('a comissão sai com o percentual de hoje do profissional',
  (select valor = 4.00 and valor_cobrado = 40 and pagamento_id is null and atendimento_em = (pg_temp.ag('r1')).inicio
     and (itens -> 0 ->> 'percentual')::numeric = 10
   from public.comissoes where agendamento_id = pg_temp.id('r1')));
update public.regras_de_comissao set percentual = 50 where profissional_id = 1 and servico_id is null;
select pg_temp.confere('mudar a regra depois não muda a comissão registrada',
  (select valor = 4.00 from public.comissoes where agendamento_id = pg_temp.id('r1')));
update public.regras_de_comissao set percentual = 10 where profissional_id = 1 and servico_id is null;
select pg_temp.confere('entra nas entradas do caixa do dia',
  ((pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
    format($c$select public.resumo_do_caixa(%L, %L)$c$, pg_temp.lido('ontem'), pg_temp.lido('ontem'))) -> 'resultado' ->> 'entradas')::numeric = 40));
select pg_temp.confere('não aparece em atendimentos para concluir',
  not exists (select 1 from jsonb_array_elements(pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
    'select public.atendimentos_para_concluir()') -> 'resultado' -> 'lista') e where (e ->> 'id')::bigint = pg_temp.id('r1')));
select pg_temp.confere('não gera aviso para a equipe nem para o cliente',
  not exists (select 1 from privado.avisos_da_equipe) and not exists (select 1 from privado.avisos_do_cliente));
select pg_temp.confere('não tem código, então não gera lembrete',
  (pg_temp.ag('r1')).codigo_hash is null and not exists (select 1 from privado.lembretes where agendamento_id = pg_temp.id('r1')));

select pg_temp.recusa('o registro sem cliente recusa sem nome', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 2, %L, null, null, null, null, null, 'concluido', 0, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '15:00')), 'nome_invalido');
select pg_temp.guarde('r2', (pg_temp.aceita('a profissional registra com cliente novo só com o nome', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}, {"servico_id": 11}]', 2, %L, null, 'Cliente Novo Exemplo', null, null, null, 'concluido', 0, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '15:00'))))::text);
select pg_temp.confere('a cortesia fica com R$ 0,00 e comissão zero, dividida pelos dois serviços',
  (pg_temp.ag('r2')).valor_total = 0
  and (select valor = 0 and jsonb_array_length(itens) = 2 and (itens -> 0 ->> 'percentual')::numeric = 20
       from public.comissoes where agendamento_id = pg_temp.id('r2')));
select pg_temp.confere('o cliente novo foi criado pela profissional',
  (select c.nome = 'Cliente Novo Exemplo' and c.criado_por_profissional_id = 2 and c.telefone is null
   from public.clientes c where c.id = (pg_temp.ag('r2')).cliente_id));

select pg_temp.guarde('r3', (pg_temp.aceita('registrar sem serviço, com a duração', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[]', 1, %L, 4, null, null, null, 60, 'concluido', 70, 'debito'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '13:00'))))::text);
select pg_temp.confere('sem serviço: concluído, 1 hora, comissão pelo padrão',
  (pg_temp.ag('r3')).status = 'concluido' and (pg_temp.ag('r3')).fim - (pg_temp.ag('r3')).inicio = interval '1 hour'
  and (select valor = 7.00 from public.comissoes where agendamento_id = pg_temp.id('r3')));


select pg_temp.confere('--- REGISTRAR FALTOU', true);

select pg_temp.guarde('f1', (pg_temp.registrar('a0000000-0000-4000-8000-000000000401', 1,
  pg_temp.as_hora(pg_temp.lido('ontem')::date, '11:00'), 5, 'faltou', null, null) -> 'resultado')::text);
select pg_temp.confere('o dono registra uma falta de ontem',
  (pg_temp.ag('f1')).status = 'faltou' and (pg_temp.ag('f1')).forma_recebida is null);
select pg_temp.confere('falta não gera comissão', not exists (select 1 from public.comissoes where agendamento_id = pg_temp.id('f1')));
select pg_temp.confere('nem entra no caixa',
  ((pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
    format($c$select public.resumo_do_caixa(%L, %L)$c$, pg_temp.lido('ontem'), pg_temp.lido('ontem'))) -> 'resultado' ->> 'entradas')::numeric = 110));


select pg_temp.confere('--- RECUSAS', true);

select pg_temp.guarde('antes', (select count(*)::text from public.agendamentos));
select pg_temp.recusa('horário de ontem ocupado', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:15')), 'horario_ocupado');
insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values ('00000000-0000-4000-8000-000000000001', 1, pg_temp.as_hora(pg_temp.lido('ontem')::date, '16:00'),
  pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00'), 'Curso de corte');
select pg_temp.recusa('horário de ontem bloqueado', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '16:00')), 'horario_bloqueado');
select pg_temp.recusa('mais de 30 dias atrás', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.hoje() - 31, '10:00')), 'muito_antigo');
select pg_temp.recusa('31 dias atrás às 23:55 de Brasília (já 30 dias atrás em UTC) continua antigo demais', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.hoje() - 31, '23:55')), 'muito_antigo');
select pg_temp.aceita('30 dias atrás às 00:05 de Brasília ainda vale', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.hoje() - 30, '00:05')));
select pg_temp.guarde('antes', (select count(*)::text from public.agendamentos));
select pg_temp.recusa('horário que ainda não chegou', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, now() + interval '1 hour', 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
  'nao_passou');
select pg_temp.recusa('status que não é concluído nem faltou', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'agendado', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'status_invalido');
select pg_temp.recusa('concluído sem a forma', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, null))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'recebimento_invalido');
select pg_temp.recusa('concluído sem o valor', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', null, 'pix'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'recebimento_invalido');
select pg_temp.recusa('valor acima do limite', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 100001, 'pix'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'recebimento_invalido');
select pg_temp.recusa('a profissional não registra na agenda do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'sem_permissao');
select pg_temp.recusa('o dono do salão B não registra para o profissional do salão A', 'authenticated', 'a0000000-0000-4000-8000-000000000403',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, null, 'Cliente Exemplo', null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'profissional_invalido');
select pg_temp.recusa('nem com o cliente do salão A', 'authenticated', 'a0000000-0000-4000-8000-000000000403',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[]', %s, %L, 2, null, null, null, 30, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.lido('prof_b'), pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'cliente_nao_encontrado');
select pg_temp.confere('nenhuma recusa gravou nada', (select count(*)::text from public.agendamentos) = pg_temp.lido('antes'));
select pg_temp.recusa('a profissional não vê os horários passados do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.lido('ontem')), 'sem_permissao');
select pg_temp.aceita('a profissional vê os próprios horários passados', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 2, %L)$c$, pg_temp.lido('ontem')));
select pg_temp.recusa('conta de cliente (sem salão) não vê horários passados', 'authenticated', 'a0000000-0000-4000-8000-000000000404',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.lido('ontem')), 'sem_permissao');
select pg_temp.recusa('o visitante não vê horários passados', 'anon', null,
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.lido('ontem')), 'permission denied');
select pg_temp.confere('o salão vem sempre de quem está logado: nenhuma função nova recebe o salão',
  not exists (select 1 from pg_proc p
    where p.proname in ('salao_registrar_atendimento', 'salao_horarios_passados', 'agenda_em_lista')
      and 'uuid'::regtype = any (p.proargtypes::oid[])));


select pg_temp.confere('--- TUDO NUMA TRANSAÇÃO', true);

create function public.falhar_ao_concluir_teste40() returns trigger
language plpgsql as $$
begin
  if new.status = 'concluido' then
    raise exception 'falha_de_proposito';
  end if;
  return new;
end;
$$;
create trigger falhar_ao_concluir_teste40 before update of status on public.agendamentos
for each row execute function public.falhar_ao_concluir_teste40();
select pg_temp.guarde('antes', (select count(*)::text from public.agendamentos));
select pg_temp.recusa('se a conclusão falha depois de criar, o registro inteiro falha', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'falha_de_proposito');
select pg_temp.recusa('o mesmo com cliente novo', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, null, 'Cliente Falha Exemplo', null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'falha_de_proposito');
drop trigger falhar_ao_concluir_teste40 on public.agendamentos;
drop function public.falhar_ao_concluir_teste40();
select pg_temp.recusa('forma inválida também não grava nada', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, null, 'Cliente Falha Exemplo', null, null, null, 'concluido', 45, 'cheque'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')), 'recebimento_invalido');
select pg_temp.confere('nenhum agendamento e nenhum cliente sobraram',
  (select count(*)::text from public.agendamentos) = pg_temp.lido('antes')
  and not exists (select 1 from public.clientes where nome = 'Cliente Falha Exemplo'));
select pg_temp.confere('nenhum agendado no passado ficou para o concluir sozinho',
  not exists (select 1 from public.agendamentos
    where salao_id = '00000000-0000-4000-8000-000000000001' and status = 'agendado' and fim <= now()));
select pg_temp.aceita('o horário continua livre para registrar de verdade', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, 2, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.as_hora(pg_temp.lido('ontem')::date, '17:00')));


select pg_temp.confere('--- FALTOU SEM AVISOS', true);

insert into privado.lista_de_espera (salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash, endpoint, p256dh, auth)
values ('00000000-0000-4000-8000-000000000001', pg_temp.hoje(), null, '[{"servico_id": 1, "variacao_id": null}]', 'qualquer',
  'Fernanda Rocha', '00900000006', extensions.digest('espera-40-faltou', 'sha256'),
  'https://fcm.googleapis.com/fcm/send/teste40-espera', 'B' || repeat('A', 86), repeat('a', 22));
select pg_temp.guarde('espera_aviso', (select id::text from privado.lista_de_espera where telefone = '00900000006'));
select public.esperas_para_avisar();
select pg_temp.guarde('vaga_antes', (select tinha_vaga::text from privado.lista_de_espera where id = pg_temp.id('espera_aviso')));
select pg_temp.guarde('avisos_equipe', (select count(*)::text from privado.avisos_da_equipe));
select pg_temp.guarde('avisos_cliente', (select count(*)::text from privado.avisos_do_cliente));
select pg_temp.guarde('f2', (pg_temp.aceita('a profissional registra uma falta de hoje', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  $c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 2, now() - interval '40 minutes', null, 'Cliente Falta Exemplo', '00900000406', null, null, 'faltou'))$c$))::text);
select pg_temp.confere('a profissional registra uma falta de hoje que já passou', (pg_temp.ag('f2')).status = 'faltou');
select pg_temp.confere('a falta não gera aviso para a equipe',
  (select count(*)::text from privado.avisos_da_equipe) = pg_temp.lido('avisos_equipe'));
select pg_temp.confere('nem aviso para o cliente',
  (select count(*)::text from privado.avisos_do_cliente) = pg_temp.lido('avisos_cliente'));
select pg_temp.confere('nem aviso de vaga para a lista de espera',
  not exists (select 1 from jsonb_array_elements(public.esperas_para_avisar()) e where (e ->> 'id')::bigint = pg_temp.id('espera_aviso'))
  and (select tinha_vaga::text from privado.lista_de_espera where id = pg_temp.id('espera_aviso')) = pg_temp.lido('vaga_antes'));
select pg_temp.confere('e quem espera continua na lista',
  exists (select 1 from privado.lista_de_espera where id = pg_temp.id('espera_aviso')));
delete from privado.lista_de_espera where id = pg_temp.id('espera_aviso');


select pg_temp.confere('--- DEPOIS DE REGISTRAR', true);

select pg_temp.aceita('o registro volta para agendado pelo caminho de sempre', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'agendado')$c$, pg_temp.id('r1')));
select pg_temp.confere('e a comissão sai junto', not exists (select 1 from public.comissoes where agendamento_id = pg_temp.id('r1')));
select pg_temp.aceita('e conclui de novo', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'concluido', 45, 'dinheiro')$c$, pg_temp.id('r1')));
select pg_temp.confere('com a comissão de volta', (select valor = 4.50 from public.comissoes where agendamento_id = pg_temp.id('r1')));


select pg_temp.confere('--- LISTA DE ESPERA', true);

insert into privado.lista_de_espera (salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash)
values ('00000000-0000-4000-8000-000000000001', pg_temp.hoje(), null, '[{"servico_id": 1, "variacao_id": null}]', 'qualquer',
  'Lucas Almeida', '00900000005', extensions.digest('espera-40-hoje', 'sha256'));
select pg_temp.aceita('registrar um atendimento de hoje que já passou', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, now() - interval '3 hours', 5, null, null, null, null, 'concluido', 45, 'dinheiro'))$c$);
select pg_temp.confere('não tira o cliente da lista de espera de hoje',
  exists (select 1 from privado.lista_de_espera where telefone = '00900000005' and data = pg_temp.hoje()));
insert into privado.lista_de_espera (salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash)
values ('00000000-0000-4000-8000-000000000001', ((now() + interval '2 hours') at time zone 'America/Sao_Paulo')::date, null,
  '[{"servico_id": 1, "variacao_id": null}]', 'qualquer', 'Lucas Almeida', '00900000005', extensions.digest('espera-40-depois', 'sha256'))
on conflict do nothing;
select pg_temp.aceita('agendar daqui a 2 horas pelo balcão', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, now() + interval '2 hours', 5, null, null, null, 'salao', 30))$c$);
select pg_temp.confere('continua tirando da lista do dia, como antes',
  not exists (select 1 from privado.lista_de_espera where telefone = '00900000005'
    and data = ((now() + interval '2 hours') at time zone 'America/Sao_Paulo')::date));


select pg_temp.confere('--- HORÁRIOS QUE JÁ PASSARAM', true);

select pg_temp.guarde('passados', (pg_temp.aceita('o dono vê os horários de ontem', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.lido('ontem'))))::text);
select pg_temp.confere('sem o ocupado, o bloqueado e com a hora',
  (select bool_and(h ->> 'hora' not in ('10:00', '11:00', '13:00', '13:30', '16:00', '16:30')) and count(*) > 0
     and bool_or(h ->> 'hora' = '09:00') and bool_or(h ->> 'hora' = '09:30')
   from jsonb_array_elements(pg_temp.lido('passados')::jsonb -> 'horarios') h));
select pg_temp.confere('hoje só até agora',
  (select coalesce(bool_and((h ->> 'inicio')::timestamptz <= now()), true)
   from jsonb_array_elements((pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
     format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.hoje())) -> 'resultado') -> 'horarios') h));
select pg_temp.recusa('amanhã não', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.hoje() + 1), 'data_invalida');
select pg_temp.recusa('31 dias atrás não', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.hoje() - 31), 'data_invalida');
select pg_temp.recusa('a profissional não vê os do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.lido('ontem')), 'sem_permissao');
select pg_temp.recusa('o salão B não vê os do salão A', 'authenticated', 'a0000000-0000-4000-8000-000000000403',
  format($c$select public.salao_horarios_passados('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.lido('ontem')), 'profissional_invalido');


select pg_temp.confere('--- ENCAIXE', true);

select pg_temp.confere('encaixe livre ontem avisa que passou',
  pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
    format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.lido('ontem')::date, '09:00'))) -> 'resultado'
  = '{"livre": true, "passou": true, "fora_do_expediente": false}');
select pg_temp.confere('encaixe ocupado ontem mostra o conflito',
  pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
    format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.lido('ontem')::date, '10:00'))) -> 'resultado' ->> 'erro'
  = 'conflito');
select pg_temp.confere('encaixe de 31 dias atrás é antigo demais',
  pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
    format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.hoje() - 31, '10:00'))) -> 'resultado'
  = '{"erro": "muito_antigo"}');
select pg_temp.confere('encaixe no futuro responde como antes, sem passou',
  pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000401',
    format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.hoje() + 7, '03:00'))) -> 'resultado'
  = '{"livre": true, "fora_do_expediente": true}');
select pg_temp.recusa('conta de cliente (sem salão) não confere encaixe no passado', 'authenticated', 'a0000000-0000-4000-8000-000000000404',
  format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.lido('ontem')::date, '09:00')), 'sem_permissao');
select pg_temp.recusa('o visitante não chega no encaixe', 'anon', null,
  format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.lido('ontem')::date, '09:00')), 'permission denied');
select pg_temp.recusa('a profissional não confere encaixe no passado da agenda do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.lido('ontem')::date, '09:00')), 'sem_permissao');
select pg_temp.recusa('o salão B não confere encaixe no salão A', 'authenticated', 'a0000000-0000-4000-8000-000000000403',
  format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as_hora(pg_temp.lido('ontem')::date, '09:00')), 'profissional_invalido');


select pg_temp.confere('--- LISTA', true);

delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.guarde('l_f1', pg_temp.criar(1, 1, now() + interval '1 day')::text);
select pg_temp.guarde('l_f2', pg_temp.criar(1, 3, now() + interval '2 days')::text);
select pg_temp.guarde('l_f3', pg_temp.criar(2, 2, now() + interval '3 days')::text);
select pg_temp.guarde('l_p1', pg_temp.criar(1, 3, now() - interval '1 day', 'concluido')::text);
select pg_temp.guarde('l_p2', pg_temp.criar(2, 4, now() - interval '10 days', 'cancelado')::text);
select pg_temp.guarde('l_p3', pg_temp.criar(1, 6, now() - interval '40 days', 'faltou')::text);
select pg_temp.guarde('l_p4', pg_temp.criar(1, 7, now() - interval '2 days', 'cancelado')::text);
update public.agendamentos set removido_da_agenda_em = now() where id = pg_temp.id('l_p4');
select pg_temp.guarde('l_b', pg_temp.criar(pg_temp.lido('prof_b')::bigint, pg_temp.lido('cliente_b')::bigint, now() + interval '1 day',
  'agendado', pg_temp.lido('salao_b')::uuid)::text);

select pg_temp.confere('Próximos: do mais perto para o mais longe',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'proximos')) = pg_temp.chaves('l_f1', 'l_f2', 'l_f3'));
select pg_temp.confere('Recentes: últimos 30 dias, do mais novo para o mais antigo, sem os tirados da Agenda',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'recentes')) = pg_temp.chaves('l_p1', 'l_p2'));
select pg_temp.confere('Todos: do mais novo para o mais antigo',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos')) = pg_temp.chaves('l_f3', 'l_f2', 'l_f1', 'l_p1', 'l_p2', 'l_p3'));
select pg_temp.confere('cada item traz o que a lista mostra',
  (select e ->> 'cliente' = 'Patrícia Lima' and e ->> 'profissional' = 'Roberto Silva' and e ->> 'servicos' = 'Corte masculino'
     and e ->> 'status' = 'concluido' and (e ->> 'valor_total')::numeric = 45 and (e ->> 'cliente_removido')::boolean = false
     and (e ->> 'tem_sob_consulta')::boolean = false and e ? 'inicio' and e ? 'fim' and not e ? 'telefone'
   from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'recentes') -> 'resultado' -> 'itens') e
   where (e ->> 'id')::bigint = pg_temp.id('l_p1')));

select pg_temp.guarde('pagina', pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, null, null, 2)::text);
select pg_temp.confere('a primeira página de 2 avisa que tem mais',
  pg_temp.ids(pg_temp.lido('pagina')::jsonb) = pg_temp.chaves('l_f3', 'l_f2') and (pg_temp.lido('pagina')::jsonb -> 'resultado' ->> 'tem_mais')::boolean);
select pg_temp.guarde('pagina', pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, null,
  pg_temp.lido('pagina')::jsonb -> 'resultado' -> 'itens' -> 1, 2)::text);
select pg_temp.confere('Ver mais continua de onde parou',
  pg_temp.ids(pg_temp.lido('pagina')::jsonb) = pg_temp.chaves('l_f1', 'l_p1') and (pg_temp.lido('pagina')::jsonb -> 'resultado' ->> 'tem_mais')::boolean);
select pg_temp.guarde('pagina', pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, null,
  pg_temp.lido('pagina')::jsonb -> 'resultado' -> 'itens' -> 1, 2)::text);
select pg_temp.confere('e a última página diz que acabou',
  pg_temp.ids(pg_temp.lido('pagina')::jsonb) = pg_temp.chaves('l_p2', 'l_p3') and not (pg_temp.lido('pagina')::jsonb -> 'resultado' ->> 'tem_mais')::boolean);
select pg_temp.guarde('pagina', pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'proximos', null, null, null, 2)::text);
select pg_temp.confere('Ver mais nos Próximos segue para a frente',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'proximos', null, null,
    pg_temp.lido('pagina')::jsonb -> 'resultado' -> 'itens' -> 1, 2)) = pg_temp.chaves('l_f3'));

select pg_temp.confere('busca pelo nome sem acento e sem maiúscula',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', '  PATRICIA  ')) = pg_temp.chaves('l_f2', 'l_p1'));
select pg_temp.confere('busca com acento',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', 'patrícia lima')) = pg_temp.chaves('l_f2', 'l_p1'));
select pg_temp.confere('busca pelo celular, com ou sem máscara',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', '(00) 90000-0003')) = pg_temp.chaves('l_f2', 'l_p1'));
select pg_temp.confere('a busca vale junto com o filtro',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'proximos', 'patricia')) = pg_temp.chaves('l_f2'));
select pg_temp.confere('busca com % não vira coringa',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', '%')) = array[]::bigint[]);
select pg_temp.confere('busca sem ninguém',
  (pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', 'ninguém exemplo') -> 'resultado')
  = '{"itens": [], "tem_mais": false}');

select pg_temp.confere('o dono filtra por profissional',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, 2)) = pg_temp.chaves('l_f3', 'l_p2'));
select pg_temp.confere('a profissional vê só os dela',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000402', 'todos', null, 2)) = pg_temp.chaves('l_f3', 'l_p2'));
select pg_temp.recusa('a profissional não pede todos', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  $c$select public.agenda_em_lista('todos')$c$, 'sem_permissao');
select pg_temp.recusa('nem os do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000402',
  $c$select public.agenda_em_lista('todos', null, 1)$c$, 'sem_permissao');
select pg_temp.confere('o dono do salão A não vê o do salão B',
  not (pg_temp.id('l_b') = any (pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos')))));
select pg_temp.confere('a dona do salão B vê só o dela, e a busca não acha a cliente do salão A',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000403', 'todos')) = pg_temp.chaves('l_b')
  and pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000403', 'todos', 'patricia lima')) = array[]::bigint[]);
select pg_temp.recusa('o salão B não filtra pelo profissional do salão A', 'authenticated', 'a0000000-0000-4000-8000-000000000403',
  $c$select public.agenda_em_lista('todos', null, 1)$c$, 'profissional_invalido');

select pg_temp.recusa('filtro desconhecido', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select public.agenda_em_lista('amanha')$c$, 'filtro_invalido');
select pg_temp.recusa('busca longa demais', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  format($c$select public.agenda_em_lista('todos', %L)$c$, repeat('a', 81)), 'busca_invalida');
select pg_temp.recusa('página grande demais', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select public.agenda_em_lista('todos', null, null, null, null, 51)$c$, 'pedido_invalido');
select pg_temp.recusa('Ver mais pela metade', 'authenticated', 'a0000000-0000-4000-8000-000000000401',
  $c$select public.agenda_em_lista('todos', null, null, now(), null)$c$, 'pedido_invalido');

update public.clientes set nome = 'Cliente removido', telefone = null, removido_em = now() where id = 6;
select pg_temp.confere('cliente removido aparece como removido',
  (select (e ->> 'cliente_removido')::boolean and e ->> 'cliente' = 'Cliente removido'
   from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos') -> 'resultado' -> 'itens') e
   where (e ->> 'id')::bigint = pg_temp.id('l_p3')));

select pg_temp.confere('busca com _ não vira coringa',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', 'patr_cia')) = array[]::bigint[]
  and pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', '_')) = array[]::bigint[]);
select pg_temp.confere('busca com barra invertida e aspas não quebra',
  pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', $b$\' %_$b$)) = array[]::bigint[]);
select pg_temp.confere('a busca sem acento roda com search_path vazio',
  (select p.proconfig @> array['search_path=""'] from pg_proc p where p.proname = 'texto_para_busca')
  and privado.texto_para_busca('ÁÉÍÓÚ àêõ Ç ñ') = 'aeiou aeo c n');

select pg_temp.guarde('l_t1', pg_temp.criar(1, 1, now() + interval '5 days')::text);
select pg_temp.guarde('l_t2', pg_temp.criar(2, 2, now() + interval '5 days')::text);
select pg_temp.guarde('l_t3', pg_temp.criar(1, 1, now() - interval '5 days')::text);
select pg_temp.guarde('l_t4', pg_temp.criar(2, 2, now() - interval '5 days')::text);
select pg_temp.guarde('l_dentro', pg_temp.criar(2, 8, pg_temp.as_hora(pg_temp.hoje() - 30, '00:05'))::text);
select pg_temp.guarde('l_fora', pg_temp.criar(1, 8, pg_temp.as_hora(pg_temp.hoje() - 31, '23:55'))::text);

select pg_temp.confere('Próximos: no mesmo horário, o menor id primeiro',
  (select array_position(x, pg_temp.id('l_t1')) + 1 = array_position(x, pg_temp.id('l_t2'))
   from (select pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'proximos')) x) y));
select pg_temp.confere('Recentes: no mesmo horário, o maior id primeiro',
  (select array_position(x, pg_temp.id('l_t4')) + 1 = array_position(x, pg_temp.id('l_t3'))
   from (select pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'recentes')) x) y));
select pg_temp.confere('Próximos de 1 em 1 com Ver mais: nada repete nem some, mesmo com empate',
  pg_temp.percorrer('a0000000-0000-4000-8000-000000000401', 'proximos', 1)
  = pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'proximos', null, null, null, 50)),
  pg_temp.percorrer('a0000000-0000-4000-8000-000000000401', 'proximos', 1)::text);
select pg_temp.confere('Recentes de 1 em 1 com Ver mais: nada repete nem some, mesmo com empate',
  pg_temp.percorrer('a0000000-0000-4000-8000-000000000401', 'recentes', 1)
  = pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'recentes', null, null, null, 50)),
  pg_temp.percorrer('a0000000-0000-4000-8000-000000000401', 'recentes', 1)::text);
select pg_temp.confere('Todos de 1 em 1 e de 2 em 2 com Ver mais: nada repete nem some, mesmo com empate',
  pg_temp.percorrer('a0000000-0000-4000-8000-000000000401', 'todos', 1)
    = pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, null, null, 50))
  and pg_temp.percorrer('a0000000-0000-4000-8000-000000000401', 'todos', 2)
    = pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, null, null, 50))
  and cardinality(pg_temp.percorrer('a0000000-0000-4000-8000-000000000401', 'todos', 1)) = 12);
select pg_temp.confere('Recentes contam 30 dias pelo dia de Brasília: 30 dias atrás às 00:05 entra, 31 dias atrás às 23:55 não',
  pg_temp.id('l_dentro') = any (pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'recentes', null, null, null, 50)))
  and not pg_temp.id('l_fora') = any (pg_temp.ids(pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'recentes', null, null, null, 50))));


select pg_temp.confere('--- MUITOS AGENDAMENTOS', true);

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_pagamento)
select '00000000-0000-4000-8000-000000000001', 1 + (n % 5), 1 + (n % 2),
  now() - interval '50 days' - make_interval(mins => n * 30), now() - interval '50 days' - make_interval(mins => n * 30 - 30),
  'faltou', 45, 'salao'
from generate_series(1, 1500) n;
select pg_temp.guarde('relogio', clock_timestamp()::text);
select pg_temp.guarde('pagina', pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', 'a')::text);
select pg_temp.confere('com 1500 agendamentos a página de 30 sai rápido (menos de 1 s)',
  clock_timestamp() - pg_temp.lido('relogio')::timestamptz < interval '1 second'
  and jsonb_array_length(pg_temp.lido('pagina')::jsonb -> 'resultado' -> 'itens') = 30
  and (pg_temp.lido('pagina')::jsonb -> 'resultado' ->> 'tem_mais')::boolean,
  (clock_timestamp() - pg_temp.lido('relogio')::timestamptz)::text);
select pg_temp.confere('e percorrer tudo com Ver mais traz cada um uma vez só',
  (with recursive paginas(n, resposta) as (
     select 1, pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, null, null, 50)
     union all
     select n + 1, pg_temp.lista('a0000000-0000-4000-8000-000000000401', 'todos', null, null,
       resposta -> 'resultado' -> 'itens' -> -1, 50)
     from paginas where (resposta -> 'resultado' ->> 'tem_mais')::boolean and n < 100
   )
   select count(*) = 1512 and count(distinct (e ->> 'id')) = 1512
   from paginas, jsonb_array_elements(resposta -> 'resultado' -> 'itens') e));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
