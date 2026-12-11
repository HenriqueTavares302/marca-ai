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

create function pg_temp.passado(p_hora time) returns timestamptz
language sql as $$
  select (d::date + p_hora) at time zone 'America/Sao_Paulo'
  from generate_series((now() at time zone 'America/Sao_Paulo')::date - 1,
    (now() at time zone 'America/Sao_Paulo')::date - 10, interval '-1 day') d
  where extract(dow from d)::integer between 1 and 5
  order by d desc limit 1
$$;

create function pg_temp.chave() returns text
language sql as $$
  select encode(extensions.gen_random_bytes(32), 'hex')
$$;

create function pg_temp.pela_vitrine(p_telefone text, p_passos integer, p_hora time) returns text
language sql as $$
  select format(
    $c$select public.agendar_pela_vitrine(null, %L, 'salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Marcado Exemplo', %L)$c$,
    pg_temp.chave(), pg_temp.momento(p_passos, p_hora), p_telefone)
$$;

create function pg_temp.agendamento(p_id text) returns public.agendamentos
language sql as $$
  select a from public.agendamentos a where a.id = p_id::bigint
$$;

create function pg_temp.chaves(p_objeto jsonb) returns text
language sql as $$
  select string_agg(k, ',' order by k) from jsonb_object_keys(p_objeto) k
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000481', 'roberto48@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id = 'a0000000-0000-4000-8000-000000000481';
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000481', papel = 'dono', ativo = true where id = 1;

update public.salao
set fuso_horario = 'America/Sao_Paulo', intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 365,
  limite_de_agendamentos_futuros = null, cancelamento_minimo_minutos = 0
where id = '00000000-0000-4000-8000-000000000001';
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1
  and fim > now() - interval '15 days';
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1;
delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1;
delete from public.horarios_trabalho where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1;
insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
select '00000000-0000-4000-8000-000000000001', 1, d, time '08:00', time '20:00' from generate_series(1, 5) d;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
select '00000000-0000-4000-8000-000000000001', 1, 1
where not exists (select 1 from public.profissional_servicos where profissional_id = 1 and servico_id = 1);
update public.servicos set ativo = true where id = 1;
delete from privado.lista_de_espera where salao_id = '00000000-0000-4000-8000-000000000001';
delete from privado.envios_da_vitrine;


select pg_temp.confere('--- AS COLUNAS', true);

select pg_temp.confere('origem e remarcado_em existem, com origem só app ou balcao',
  (select count(*) = 2 from information_schema.columns
   where table_schema = 'public' and table_name = 'agendamentos' and column_name in ('origem', 'remarcado_em')
     and is_nullable = 'YES')
  and pg_get_constraintdef((select oid from pg_constraint where conrelid = 'public.agendamentos'::regclass
    and contype = 'c' and pg_get_constraintdef(oid) like '%origem%')) like '%''app''%''balcao''%');
select pg_temp.confere('a equipe lê origem, remarcado_em e criado_em',
  has_column_privilege('authenticated', 'public.agendamentos', 'origem', 'select')
  and has_column_privilege('authenticated', 'public.agendamentos', 'remarcado_em', 'select')
  and has_column_privilege('authenticated', 'public.agendamentos', 'criado_em', 'select'));
select pg_temp.confere('a equipe não grava as colunas novas e o visitante não lê nada',
  not has_column_privilege('authenticated', 'public.agendamentos', 'origem', 'update')
  and not has_column_privilege('authenticated', 'public.agendamentos', 'remarcado_em', 'update')
  and not has_column_privilege('authenticated', 'public.agendamentos', 'origem', 'insert')
  and not has_column_privilege('anon', 'public.agendamentos', 'origem', 'select')
  and not has_column_privilege('anon', 'public.agendamentos', 'remarcado_em', 'select'));
select pg_temp.confere('as funções dos gatilhos ficam fechadas para todos',
  (select bool_and(not has_function_privilege(r, f, 'execute'))
   from unnest(array['anon', 'authenticated', 'service_role']) r,
     unnest(array['privado.marcar_origem()', 'privado.marcar_remarcacao()']) f)
  and not exists (select 1 from pg_proc p, aclexplode(p.proacl) a
    where p.oid in ('privado.marcar_origem()'::regprocedure, 'privado.marcar_remarcacao()'::regprocedure) and a.grantee = 0));
select pg_temp.confere('as funções dos gatilhos não são security definer e têm search_path vazio',
  (select bool_and(not prosecdef and proconfig @> array['search_path=""']) from pg_proc
   where oid in ('privado.marcar_origem()'::regprocedure, 'privado.marcar_remarcacao()'::regprocedure)));
select pg_temp.confere('os dois gatilhos estão na tabela',
  (select count(*) = 2 from pg_trigger where tgrelid = 'public.agendamentos'::regclass
   and tgname in ('marcar_origem', 'marcar_remarcacao') and tgenabled = 'O'));
select pg_temp.confere('nenhum agendamento com código ficou sem origem app',
  not exists (select 1 from public.agendamentos where codigo_hash is not null and origem is distinct from 'app'));


select pg_temp.confere('--- ORIGEM AO CRIAR', true);

select pg_temp.guarde('vitrine', (pg_temp.aceita('agendar pela vitrine passa', 'service_role', null,
  pg_temp.pela_vitrine('00900004801', 0, '09:00')) ->> 'id'));
select pg_temp.confere('pela vitrine a origem é app, sem remarcação',
  (pg_temp.agendamento(pg_temp.lido('vitrine'))).origem = 'app'
  and (pg_temp.agendamento(pg_temp.lido('vitrine'))).remarcado_em is null);
select pg_temp.confere('o criado_em é o momento em que foi feito',
  (pg_temp.agendamento(pg_temp.lido('vitrine'))).criado_em = now());

select pg_temp.guarde('vitrine_resposta', pg_temp.aceita('a resposta da vitrine traz criado_em', 'service_role', null,
  pg_temp.pela_vitrine('00900004802', 0, '10:00'))::text);
select pg_temp.confere('a resposta para o cliente traz criado_em, sem origem nem remarcado_em',
  (pg_temp.lido('vitrine_resposta')::jsonb ->> 'criado_em')::timestamptz = now()
  and not (pg_temp.lido('vitrine_resposta')::jsonb ? 'origem')
  and not (pg_temp.lido('vitrine_resposta')::jsonb ? 'remarcado_em'));
select pg_temp.guarde('codigo', pg_temp.lido('vitrine_resposta')::jsonb ->> 'codigo');
select pg_temp.guarde('vitrine2', pg_temp.lido('vitrine_resposta')::jsonb ->> 'id');

select pg_temp.guarde('criar', (pg_temp.aceita('criar_agendamento direto passa', 'service_role', null,
  format($c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Direto Exemplo', '00900004803')$c$,
    pg_temp.momento(0, '11:00'))) ->> 'id'));
select pg_temp.confere('criar_agendamento também grava app',
  (pg_temp.agendamento(pg_temp.lido('criar'))).origem = 'app');

select pg_temp.guarde('balcao', pg_temp.aceita('agendar pelo balcão passa', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, %L, null, 'Cliente Balcao Exemplo', '00900004804'))$c$,
    pg_temp.momento(0, '13:00')))::text);
select pg_temp.confere('pelo balcão a origem é balcao',
  (pg_temp.agendamento(pg_temp.lido('balcao'))).origem = 'balcao'
  and (pg_temp.agendamento(pg_temp.lido('balcao'))).remarcado_em is null);

select pg_temp.guarde('sem_servico', pg_temp.aceita('balcão sem serviço passa', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Cliente So Nome Exemplo'))$c$,
    pg_temp.momento(0, '14:00')))::text);
select pg_temp.confere('balcão sem serviço também é balcao',
  (pg_temp.agendamento(pg_temp.lido('sem_servico'))).origem = 'balcao');

select pg_temp.guarde('registro', pg_temp.aceita('registrar um atendimento que passou', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select to_jsonb(public.salao_registrar_atendimento('[{"servico_id": 1}]', 1, %L, null, 'Cliente Passado Exemplo', null, null, null, 'concluido', 45, 'dinheiro'))$c$,
    pg_temp.passado('10:00')))::text);
select pg_temp.confere('o registro do passado é balcao e o concluir não conta como remarcação',
  (pg_temp.agendamento(pg_temp.lido('registro'))).origem = 'balcao'
  and (pg_temp.agendamento(pg_temp.lido('registro'))).remarcado_em is null);

select pg_temp.aceita('agendar com repetição pelo balcão', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select public.salao_criar_agendamento_repetido('[{"servico_id": 1}]', 1, %L, null, 'Cliente Serie Exemplo', '00900004805', null, 'salao', null, '{"frequencia": "semanal", "vezes": 3}', false)$c$,
    pg_temp.momento(0, '15:00')));
select pg_temp.guarde('serie', (select serie_id::text from public.agendamentos where inicio = pg_temp.momento(0, '15:00') and profissional_id = 1));
select pg_temp.confere('os 3 da série são balcao',
  (select count(*) = 3 and bool_and(origem = 'balcao' and remarcado_em is null)
   from public.agendamentos where serie_id = pg_temp.lido('serie')::bigint));

select pg_temp.aceita('repetir um agendamento da vitrine pelo balcão', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select public.repetir_agendamento(%s, '{"frequencia": "semanal", "vezes": 2}', false)$c$, pg_temp.lido('criar')));
select pg_temp.confere('a cópia feita pela equipe é balcao e o original continua app',
  (select count(*) = 1 and bool_and(a.origem = 'balcao') from public.agendamentos a
   where a.serie_id = (pg_temp.agendamento(pg_temp.lido('criar'))).serie_id and a.id <> pg_temp.lido('criar')::bigint)
  and (pg_temp.agendamento(pg_temp.lido('criar'))).origem = 'app');

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, origem, remarcado_em)
values ('00000000-0000-4000-8000-000000000001', 1, 1, pg_temp.momento(5, '09:00'), pg_temp.momento(5, '09:30'), 'app', now() - interval '1 day');
select pg_temp.confere('gravar direto não força a origem nem a remarcação',
  (select origem = 'balcao' and remarcado_em is null from public.agendamentos
   where profissional_id = 1 and inicio = pg_temp.momento(5, '09:00')));


select pg_temp.confere('--- REMARCADO EM', true);

update public.agendamentos set criado_em = now() - interval '4 days' where id = pg_temp.lido('vitrine2')::bigint;
select pg_temp.aceita('o cliente remarca pelo app', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$, pg_temp.lido('vitrine2'), pg_temp.lido('codigo'),
    pg_temp.momento(1, '16:00')));
select pg_temp.confere('remarcar pelo cliente grava remarcado_em e mantém criado_em e a origem',
  (pg_temp.agendamento(pg_temp.lido('vitrine2'))).remarcado_em = now()
  and (pg_temp.agendamento(pg_temp.lido('vitrine2'))).criado_em = now() - interval '4 days'
  and (pg_temp.agendamento(pg_temp.lido('vitrine2'))).origem = 'app');
select pg_temp.guarde('meus', pg_temp.aceita('Meus agendamentos responde', 'anon', null,
  format($c$select public.meus_agendamentos(array[%L])$c$, pg_temp.lido('codigo')))::text);
select pg_temp.confere('Meus agendamentos traz o criado_em antigo e nada de origem ou remarcado_em',
  (pg_temp.lido('meus')::jsonb -> 0 ->> 'criado_em')::timestamptz = now() - interval '4 days'
  and not (pg_temp.lido('meus')::jsonb -> 0 ? 'origem')
  and not (pg_temp.lido('meus')::jsonb -> 0 ? 'remarcado_em'));
select pg_temp.confere('a resposta do cliente tem só as chaves de antes e criado_em',
  pg_temp.chaves(pg_temp.lido('meus')::jsonb -> 0) =
  'criado_em,fim,forma_pagamento,id,inicio,pago,pix,pode_alterar,profissional,salao_slug,servicos,status,valor_a_combinar,valor_combinado,valor_pix,valor_total');

select pg_temp.aceita('a equipe remarca pelo balcão', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select public.salao_remarcar_agendamento(%s, %L, 1)$c$, pg_temp.lido('balcao'), pg_temp.momento(2, '09:00')));
select pg_temp.confere('remarcar pela equipe grava remarcado_em',
  (pg_temp.agendamento(pg_temp.lido('balcao'))).remarcado_em = now()
  and (pg_temp.agendamento(pg_temp.lido('balcao'))).origem = 'balcao');

select pg_temp.guarde('primeiro_da_serie', (select min(id)::text from public.agendamentos where serie_id = pg_temp.lido('serie')::bigint));
select pg_temp.aceita('a equipe remarca este e os próximos', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select public.salao_remarcar_agendamento(%s, %L, 1, true)$c$, pg_temp.lido('primeiro_da_serie'),
    pg_temp.momento(0, '15:00') + interval '1 hour'));
select pg_temp.confere('os 3 da série ficam com remarcado_em',
  (select count(*) = 3 and bool_and(remarcado_em = now()) from public.agendamentos where serie_id = pg_temp.lido('serie')::bigint));

select pg_temp.aceita('editar só a observação', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select public.editar_agendamento(%s, '{"observacoes": "Trazer foto de exemplo"}', false)$c$, pg_temp.lido('sem_servico')));
select pg_temp.aceita('editar o valor', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select public.editar_agendamento(%s, '{"valor": 30}', false)$c$, pg_temp.lido('sem_servico')));
select pg_temp.aceita('editar os serviços', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select public.editar_agendamento(%s, '{"itens": [{"servico_id": 1}]}', false)$c$, pg_temp.lido('sem_servico')));
select pg_temp.confere('editar sem trocar o horário não grava remarcado_em',
  (pg_temp.agendamento(pg_temp.lido('sem_servico'))).remarcado_em is null);

select pg_temp.aceita('a equipe cancela um agendado','authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'cancelado', null, null))$c$, pg_temp.lido('criar')));
select pg_temp.confere('mudar o status não grava remarcado_em',
  (pg_temp.agendamento(pg_temp.lido('criar'))).remarcado_em is null);

alter table public.agendamentos disable trigger marcar_remarcacao;
update public.agendamentos set remarcado_em = now() - interval '2 days' where id = pg_temp.lido('vitrine2')::bigint;
alter table public.agendamentos enable trigger marcar_remarcacao;
update public.agendamentos set pago = pago, origem = 'balcao' where id = pg_temp.lido('vitrine2')::bigint;
select pg_temp.confere('mudar outra coluna mantém a remarcação e a origem',
  (pg_temp.agendamento(pg_temp.lido('vitrine2'))).remarcado_em = now() - interval '2 days'
  and (pg_temp.agendamento(pg_temp.lido('vitrine2'))).origem = 'app');
select pg_temp.aceita('o cliente cancela', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, %L)$c$, pg_temp.lido('vitrine2'), pg_temp.lido('codigo')));
select pg_temp.confere('cancelar mantém a remarcação anterior',
  (pg_temp.agendamento(pg_temp.lido('vitrine2'))).remarcado_em = now() - interval '2 days');


select pg_temp.confere('--- O QUE A EQUIPE LÊ', true);

select pg_temp.guarde('lido', pg_temp.aceita('o dono lê as três datas e a origem', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$select to_jsonb(a) from (select origem, criado_em, remarcado_em from public.agendamentos where id = %s) a$c$,
    pg_temp.lido('balcao')))::text);
select pg_temp.confere('a leitura da equipe traz origem balcao e remarcado_em',
  pg_temp.lido('lido')::jsonb ->> 'origem' = 'balcao' and pg_temp.lido('lido')::jsonb ->> 'remarcado_em' is not null);
select pg_temp.recusa('o visitante não lê a tabela', 'anon', null,
  'select to_jsonb(count(*)) from (select origem from public.agendamentos) a', 'permission denied');
select pg_temp.recusa('a equipe não grava a origem', 'authenticated', 'a0000000-0000-4000-8000-000000000481',
  format($c$update public.agendamentos set origem = 'app' where id = %s$c$, pg_temp.lido('balcao')), 'permission denied');


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
