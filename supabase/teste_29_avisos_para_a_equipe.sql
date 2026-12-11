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

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.dia_util(p_depois integer) returns date
language sql as $$
  select d::date from generate_series(pg_temp.hoje() + p_depois, pg_temp.hoje() + p_depois + 6, interval '1 day') d
  where extract(dow from d)::integer between 2 and 6 order by d limit 1
$$;

create function pg_temp.as_hora(p_dia date, p_hora time) returns timestamptz
language sql as $$
  select (p_dia + p_hora) at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.endpoint(p_nome text) returns text
language sql as $$
  select 'https://fcm.googleapis.com/fcm/send/teste29-' || p_nome
$$;

create function pg_temp.ligar(p_nome text) returns text
language sql as $$
  select format($c$select public.ligar_avisos_da_equipe(%L, %L, %L)$c$,
    pg_temp.endpoint(p_nome), 'B' || repeat('A', 86), repeat('a', 22))
$$;

create function pg_temp.agendar(p_profissional integer, p_telefone text, p_inicio timestamptz) returns text
language sql as $$
  select format($c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', %s, %L, 'Cliente Aviso Exemplo', %L)$c$,
    p_profissional, p_inicio, p_telefone)
$$;

create function pg_temp.avisos(p_profissional bigint) returns jsonb
language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('titulo', f.titulo, 'corpo', f.corpo, 'url', f.url) order by f.id), '[]'::jsonb)
  from privado.avisos_da_equipe f
  join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
  where a.profissional_id = p_profissional
$$;

create function pg_temp.quantos_avisos(p_profissional bigint) returns integer
language sql as $$
  select count(*)::integer from privado.avisos_da_equipe f
  join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
  where a.profissional_id = p_profissional
$$;

create function pg_temp.limpar_avisos() returns void
language sql as $$
  delete from privado.avisos_da_equipe
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000291', 'roberto29@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000292', 'ana29@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000293', 'bia29@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000294', 'outra29@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000291', 'a0000000-0000-4000-8000-000000000292');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000291', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000292', papel = 'profissional', ativo = true where id = 2;
update public.salao set intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 90,
  cancelamento_minimo_minutos = 120, avisar_dono_de_todos = false
where id = '00000000-0000-4000-8000-000000000001';
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and inicio > now() + interval '9 days';
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001' and fim > now() + interval '9 days';
delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001' and data > current_date + 9;
delete from privado.aparelhos_da_equipe where endpoint like 'https://fcm.googleapis.com/fcm/send/teste29-%';

insert into public.salao (slug, nome) values ('salao-b-teste-vinte-e-nove', 'Salão B Exemplo');
insert into public.profissionais (salao_id, user_id, nome, papel)
select s.id, 'a0000000-0000-4000-8000-000000000293', 'Bia Exemplo', 'dono' from public.salao s where s.slug = 'salao-b-teste-vinte-e-nove';
insert into public.clientes (salao_id, nome, telefone)
select s.id, 'Cliente B Exemplo', '00900000291' from public.salao s where s.slug = 'salao-b-teste-vinte-e-nove';
select pg_temp.guarde('prof_b', (select p.id::text from public.profissionais p where p.user_id = 'a0000000-0000-4000-8000-000000000293'));


select pg_temp.confere('o salão começa sem avisar o dono de todos',
  (select not avisar_dono_de_todos from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.confere('as tabelas novas ficam no esquema privado, fora da API',
  to_regclass('public.aparelhos_da_equipe') is null and to_regclass('public.avisos_da_equipe') is null
  and to_regclass('privado.aparelhos_da_equipe') is not null and to_regclass('privado.avisos_da_equipe') is not null);
select pg_temp.confere('ninguém de fora lê as inscrições nem a fila',
  not has_table_privilege('anon', 'privado.aparelhos_da_equipe', 'select')
  and not has_table_privilege('authenticated', 'privado.aparelhos_da_equipe', 'select')
  and not has_table_privilege('authenticated', 'privado.avisos_da_equipe', 'select')
  and not has_table_privilege('authenticated', 'privado.aparelhos_da_equipe', 'insert'));


select pg_temp.recusa('o visitante não liga avisos da equipe', 'anon', null, pg_temp.ligar('anon'));
select pg_temp.recusa('conta sem profissional não liga avisos', 'authenticated', 'a0000000-0000-4000-8000-000000000294',
  pg_temp.ligar('outra'), 'sem_permissao');
select pg_temp.aceita('a profissional liga os avisos no celular', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  pg_temp.ligar('ana-1'));
select pg_temp.confere('a inscrição fica ligada à profissional, à conta e ao salão dela',
  exists (select 1 from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-1') and a.profissional_id = 2
    and a.conta = 'a0000000-0000-4000-8000-000000000292' and a.salao_id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.aceita('ligar de novo no mesmo aparelho', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  pg_temp.ligar('ana-1'));
select pg_temp.confere('ligar de novo não duplica o aparelho',
  (select count(*) from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-1')) = 1);
select pg_temp.recusa('endereço que não é de serviço de push é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  format($c$select public.ligar_avisos_da_equipe('https://exemplo.com/push', %L, %L)$c$, 'B' || repeat('A', 86), repeat('a', 22)),
  'inscricao_invalida');
select pg_temp.recusa('chave da inscrição fora do formato é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  format($c$select public.ligar_avisos_da_equipe(%L, 'curta', %L)$c$, pg_temp.endpoint('ana-x'), repeat('a', 22)),
  'inscricao_invalida');
select pg_temp.aceita('o dono liga os avisos no celular', 'authenticated', 'a0000000-0000-4000-8000-000000000291',
  pg_temp.ligar('roberto-1'));
select pg_temp.aceita('a dona do outro salão liga os avisos', 'authenticated', 'a0000000-0000-4000-8000-000000000293',
  pg_temp.ligar('bia-1'));

select pg_temp.confere('a situação mostra ligado no aparelho da profissional',
  (pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000292',
    format($c$select public.avisos_da_equipe_do_aparelho(%L)$c$, pg_temp.endpoint('ana-1'))) -> 'resultado')
  = '{"ligado": true, "aparelhos": 1, "avisar_dono_de_todos": null}'::jsonb);
select pg_temp.confere('a situação mostra desligado em aparelho de outra pessoa',
  (pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000292',
    format($c$select public.avisos_da_equipe_do_aparelho(%L)$c$, pg_temp.endpoint('roberto-1'))) -> 'resultado' ->> 'ligado')::boolean
  = false);
select pg_temp.confere('o dono vê a opção de avisos de todos',
  (pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000291',
    format($c$select public.avisos_da_equipe_do_aparelho(%L)$c$, pg_temp.endpoint('roberto-1'))) -> 'resultado')
  = '{"ligado": true, "aparelhos": 1, "avisar_dono_de_todos": false}'::jsonb);


select pg_temp.guarde('a1', (pg_temp.aceita('o cliente agenda com a profissional pela vitrine', 'service_role', null,
  pg_temp.agendar(2, '00900000292', pg_temp.as_hora(pg_temp.dia_util(12), '14:00'))))::text);
select pg_temp.confere('a profissional recebe o aviso de novo agendamento',
  pg_temp.avisos(2) = jsonb_build_array(jsonb_build_object(
    'titulo', 'Novo agendamento',
    'corpo', 'Corte masculino · ' || privado.quando_do_aviso(pg_temp.as_hora(pg_temp.dia_util(12), '14:00'), 'America/Sao_Paulo'),
    'url', '/salao?data=' || pg_temp.dia_util(12))), pg_temp.avisos(2)::text);
select pg_temp.confere('o texto tem dia da semana, data e hora',
  pg_temp.avisos(2) -> 0 ->> 'corpo' ~ '^Corte masculino · (dom|seg|ter|qua|qui|sex|sáb) [0-9]{2}/[0-9]{2} 14:00$', pg_temp.avisos(2)::text);
select pg_temp.confere('o dono não recebe aviso de outro profissional com a opção desligada', pg_temp.quantos_avisos(1) = 0);
select pg_temp.confere('a dona do outro salão não recebe nada', pg_temp.quantos_avisos(pg_temp.lido('prof_b')::bigint) = 0);
select pg_temp.confere('o agendamento continua valendo mesmo sem o envio do aviso',
  exists (select 1 from public.agendamentos a where a.id = (pg_temp.lido('a1')::jsonb ->> 'id')::bigint and a.status = 'agendado'));
select pg_temp.limpar_avisos();

select pg_temp.aceita('a profissional marca pelo balcão', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  format($c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 2, %L, null, 'Cliente Balcao Exemplo'))$c$,
    pg_temp.as_hora(pg_temp.dia_util(12), '16:00')));
select pg_temp.confere('o balcão não gera aviso', pg_temp.quantos_avisos(2) = 0 and pg_temp.quantos_avisos(1) = 0);


select pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000292',
  $c$update public.salao set avisar_dono_de_todos = true where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('a opção continua desligada depois da tentativa da profissional',
  (select not avisar_dono_de_todos from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.aceita('o dono liga os avisos de todos os profissionais', 'authenticated', 'a0000000-0000-4000-8000-000000000291',
  $c$update public.salao set avisar_dono_de_todos = true where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('a opção ficou ligada',
  (select avisar_dono_de_todos from public.salao where id = '00000000-0000-4000-8000-000000000001'));

select pg_temp.guarde('a2', (pg_temp.aceita('o cliente agenda de novo com a profissional', 'service_role', null,
  pg_temp.agendar(2, '00900000293', pg_temp.as_hora(pg_temp.dia_util(13), '10:00'))))::text);
select pg_temp.confere('a profissional recebe o aviso dela', pg_temp.quantos_avisos(2) = 1);
select pg_temp.confere('o dono recebe a cópia com o nome da profissional e a agenda de todos',
  pg_temp.avisos(1) = jsonb_build_array(jsonb_build_object(
    'titulo', 'Novo agendamento',
    'corpo', 'Corte masculino · ' || privado.quando_do_aviso(pg_temp.as_hora(pg_temp.dia_util(13), '10:00'), 'America/Sao_Paulo')
      || ' · com Ana Souza',
    'url', '/salao?data=' || pg_temp.dia_util(13) || '&todos=1')), pg_temp.avisos(1)::text);
select pg_temp.limpar_avisos();

select pg_temp.guarde('a3', (pg_temp.aceita('o cliente agenda com o dono', 'service_role', null,
  pg_temp.agendar(1, '00900000294', pg_temp.as_hora(pg_temp.dia_util(13), '15:00'))))::text);
select pg_temp.confere('o dono do atendimento recebe um aviso só, sem a cópia',
  pg_temp.quantos_avisos(1) = 1 and pg_temp.avisos(1) -> 0 ->> 'url' = '/salao?data=' || pg_temp.dia_util(13)
  and pg_temp.avisos(1) -> 0 ->> 'corpo' not like '% · com %', pg_temp.avisos(1)::text);
select pg_temp.confere('a profissional não recebe aviso do atendimento do dono', pg_temp.quantos_avisos(2) = 0);
select pg_temp.limpar_avisos();


select pg_temp.aceita('o cliente remarca pelo link', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, 2)$c$,
    pg_temp.lido('a2')::jsonb ->> 'id', pg_temp.lido('a2')::jsonb ->> 'codigo', pg_temp.as_hora(pg_temp.dia_util(14), '11:00')));
select pg_temp.confere('a profissional recebe o aviso de remarcado com o horário antigo',
  pg_temp.avisos(2) = jsonb_build_array(jsonb_build_object(
    'titulo', 'Remarcado',
    'corpo', 'Corte masculino · ' || privado.quando_do_aviso(pg_temp.as_hora(pg_temp.dia_util(14), '11:00'), 'America/Sao_Paulo')
      || ' (era ' || privado.quando_do_aviso(pg_temp.as_hora(pg_temp.dia_util(13), '10:00'), 'America/Sao_Paulo') || ')',
    'url', '/salao?data=' || pg_temp.dia_util(14))), pg_temp.avisos(2)::text);
select pg_temp.confere('o dono recebe a cópia do remarcado', pg_temp.quantos_avisos(1) = 1);
select pg_temp.limpar_avisos();

select pg_temp.aceita('o cliente remarca para o dono', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$,
    pg_temp.lido('a2')::jsonb ->> 'id', pg_temp.lido('a2')::jsonb ->> 'codigo', pg_temp.as_hora(pg_temp.dia_util(14), '11:00')));
select pg_temp.confere('a profissional antiga recebe que saiu da agenda dela',
  pg_temp.avisos(2) = jsonb_build_array(jsonb_build_object(
    'titulo', 'Saiu da sua agenda',
    'corpo', 'Corte masculino · ' || privado.quando_do_aviso(pg_temp.as_hora(pg_temp.dia_util(14), '11:00'), 'America/Sao_Paulo')
      || ' (remarcado com outro profissional)',
    'url', '/salao?data=' || pg_temp.dia_util(14))), pg_temp.avisos(2)::text);
select pg_temp.confere('o novo profissional recebe o remarcado sem a cópia',
  pg_temp.quantos_avisos(1) = 1 and pg_temp.avisos(1) -> 0 ->> 'titulo' = 'Remarcado'
  and pg_temp.avisos(1) -> 0 ->> 'corpo' not like '% · com %', pg_temp.avisos(1)::text);
select pg_temp.limpar_avisos();

select pg_temp.aceita('o cliente cancela pelo link', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, %L)$c$,
    pg_temp.lido('a1')::jsonb ->> 'id', pg_temp.lido('a1')::jsonb ->> 'codigo'));
select pg_temp.confere('a profissional recebe o aviso de cancelado',
  pg_temp.avisos(2) = jsonb_build_array(jsonb_build_object(
    'titulo', 'Cancelado',
    'corpo', 'Corte masculino · ' || privado.quando_do_aviso(pg_temp.as_hora(pg_temp.dia_util(12), '14:00'), 'America/Sao_Paulo'),
    'url', '/salao?data=' || pg_temp.dia_util(12))), pg_temp.avisos(2)::text);
select pg_temp.confere('o dono recebe a cópia do cancelado', pg_temp.quantos_avisos(1) = 1);
select pg_temp.limpar_avisos();

select pg_temp.aceita('o dono cancela pelo balcão um horário marcado pelo cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000291',
  format($c$with feito as (select public.mudar_status_agendamento(%s, 'cancelado')) select 'true'::jsonb from feito$c$, pg_temp.lido('a3')::jsonb ->> 'id'));
select pg_temp.confere('o cancelamento feito pela equipe não gera aviso',
  pg_temp.quantos_avisos(1) = 0 and pg_temp.quantos_avisos(2) = 0
  and (select status from public.agendamentos where id = (pg_temp.lido('a3')::jsonb ->> 'id')::bigint) = 'cancelado');

select pg_temp.confere('nenhum aviso mostra nome ou celular do cliente',
  not exists (
    select 1 from privado.avisos_da_equipe f
    where f.corpo ~* '(cliente|aviso exemplo|0090000)' or f.titulo ~* '(cliente|0090000)'
  ));


insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, codigo_hash)
select c.salao_id, c.id, pg_temp.lido('prof_b')::bigint,
  pg_temp.as_hora(pg_temp.dia_util(15), '10:00'), pg_temp.as_hora(pg_temp.dia_util(15), '10:30'),
  extensions.digest('codigo-teste-29-b', 'sha256')
from public.clientes c where c.telefone = '00900000291' and c.salao_id = (select id from public.salao where slug = 'salao-b-teste-vinte-e-nove');
set constraints public.avisar_equipe immediate;
set constraints public.avisar_equipe deferred;
select pg_temp.confere('o agendamento do outro salão avisa só a dona de lá',
  pg_temp.quantos_avisos(pg_temp.lido('prof_b')::bigint) = 1 and pg_temp.quantos_avisos(1) = 0 and pg_temp.quantos_avisos(2) = 0);
select pg_temp.confere('o aviso do outro salão fica com o salão certo',
  not exists (
    select 1 from privado.avisos_da_equipe f join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
    where f.salao_id <> a.salao_id
  ));
select pg_temp.limpar_avisos();


select pg_temp.aceita('o cliente agenda para a lista de envio', 'service_role', null,
  pg_temp.agendar(2, '00900000295', pg_temp.as_hora(pg_temp.dia_util(16), '14:00')));
select pg_temp.recusa('o visitante não pega a fila de envio', 'anon', null, 'select public.avisos_da_equipe_para_enviar()');
select pg_temp.recusa('a equipe não pega a fila de envio', 'authenticated', 'a0000000-0000-4000-8000-000000000291',
  'select public.avisos_da_equipe_para_enviar()');
select pg_temp.guarde('fila', (pg_temp.aceita('o servidor pega a fila de envio', 'service_role', null,
  'select public.avisos_da_equipe_para_enviar()'))::text);
select pg_temp.confere('a fila traz as duas pessoas com endereço, chaves, título e link',
  jsonb_array_length(pg_temp.lido('fila')::jsonb) = 2
  and (select bool_and(x ? 'endpoint' and x ? 'p256dh' and x ? 'auth' and x ? 'titulo' and x ? 'corpo' and x ? 'url' and x ? 'aparelho')
       from jsonb_array_elements(pg_temp.lido('fila')::jsonb) x), pg_temp.lido('fila'));
select pg_temp.confere('a fila não traz dado do cliente',
  pg_temp.lido('fila') !~* '(cliente|0090000|telefone|nome)');
select pg_temp.confere('a fila pega não volta na hora para outro envio',
  (pg_temp.rodar('service_role', null, 'select public.avisos_da_equipe_para_enviar()') -> 'resultado') = '[]'::jsonb);
select pg_temp.recusa('o visitante não marca a fila', 'anon', null,
  'select public.marcar_avisos_da_equipe(array[1]::bigint[], null)');
select pg_temp.aceita('o servidor marca um enviado e um aparelho recusado', 'service_role', null,
  format($c$select public.marcar_avisos_da_equipe(array[%s]::bigint[], array[%s]::bigint[])$c$,
    (select x ->> 'id' from jsonb_array_elements(pg_temp.lido('fila')::jsonb) x where x ->> 'url' like '%todos=1'),
    (select x ->> 'aparelho' from jsonb_array_elements(pg_temp.lido('fila')::jsonb) x where x ->> 'url' not like '%todos=1')));
select pg_temp.confere('o aviso enviado sai da fila', pg_temp.quantos_avisos(1) = 0);
select pg_temp.confere('o aparelho recusado (410/404) é apagado com os avisos dele',
  not exists (select 1 from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-1'))
  and not exists (select 1 from privado.avisos_da_equipe));

update privado.avisos_da_equipe set pego_em = now() - interval '3 minutes';
select pg_temp.aceita('a profissional liga dois aparelhos', 'authenticated', 'a0000000-0000-4000-8000-000000000292', pg_temp.ligar('ana-2'));
select pg_temp.aceita('o segundo aparelho', 'authenticated', 'a0000000-0000-4000-8000-000000000292', pg_temp.ligar('ana-3'));
select pg_temp.aceita('o cliente agenda e avisa os dois aparelhos', 'service_role', null,
  pg_temp.agendar(2, '00900000296', pg_temp.as_hora(pg_temp.dia_util(16), '16:00')));
select pg_temp.confere('cada aparelho recebe o seu aviso', pg_temp.quantos_avisos(2) = 2);
update privado.avisos_da_equipe set criado_em = now() - interval '2 days';
select pg_temp.aceita('o servidor pega a fila velha', 'service_role', null, 'select public.avisos_da_equipe_para_enviar()');
select pg_temp.confere('aviso com mais de um dia é descartado sem enviar', not exists (select 1 from privado.avisos_da_equipe));


select pg_temp.aceita('a profissional liga quatro aparelhos a mais', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  pg_temp.ligar('ana-4'));
select pg_temp.aceita('mais um', 'authenticated', 'a0000000-0000-4000-8000-000000000292', pg_temp.ligar('ana-5'));
select pg_temp.aceita('mais um', 'authenticated', 'a0000000-0000-4000-8000-000000000292', pg_temp.ligar('ana-6'));
update privado.aparelhos_da_equipe set criado_em = now() - interval '1 day' where endpoint = pg_temp.endpoint('ana-2');
select pg_temp.aceita('o sexto aparelho', 'authenticated', 'a0000000-0000-4000-8000-000000000292', pg_temp.ligar('ana-7'));
select pg_temp.confere('cada pessoa fica com no máximo 5 aparelhos, saindo o mais antigo',
  (select count(*) from privado.aparelhos_da_equipe a where a.profissional_id = 2) = 5
  and not exists (select 1 from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-2')));

select pg_temp.aceita('o dono tenta desligar o aparelho da profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000291',
  format($c$select public.desligar_avisos_da_equipe(%L)$c$, pg_temp.endpoint('ana-3')));
select pg_temp.confere('ninguém desliga o aparelho de outra pessoa',
  exists (select 1 from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-3')));
select pg_temp.aceita('a profissional desliga o aparelho dela', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  format($c$select public.desligar_avisos_da_equipe(%L)$c$, pg_temp.endpoint('ana-3')));
select pg_temp.confere('o aparelho desligado sai da lista',
  not exists (select 1 from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-3')));

select pg_temp.aceita('o cliente agenda para deixar um aviso na fila', 'service_role', null,
  pg_temp.agendar(2, '00900000297', pg_temp.as_hora(pg_temp.dia_util(19), '14:00')));
select pg_temp.aceita('o dono entra no mesmo aparelho da profissional e liga', 'authenticated', 'a0000000-0000-4000-8000-000000000291',
  pg_temp.ligar('ana-4'));
select pg_temp.confere('o aparelho passa para o dono sem levar os avisos da profissional',
  exists (select 1 from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-4') and a.profissional_id = 1)
  and not exists (
    select 1 from privado.avisos_da_equipe f join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
    where a.endpoint = pg_temp.endpoint('ana-4')));


select pg_temp.aceita('o dono desativa a profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000291',
  'update public.profissionais set ativo = false where id = 2');
select pg_temp.confere('a profissional desativada perde os aparelhos e os avisos',
  not exists (select 1 from privado.aparelhos_da_equipe a where a.profissional_id = 2) and pg_temp.quantos_avisos(2) = 0);
select pg_temp.recusa('a profissional desativada não liga de novo', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  pg_temp.ligar('ana-8'), 'sem_permissao');
update public.profissionais set ativo = true where id = 2;
select pg_temp.aceita('a profissional reativada liga de novo', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  pg_temp.ligar('ana-9'));
update public.profissionais set user_id = null where id = 2;
select pg_temp.confere('a profissional que perdeu o acesso para de receber',
  not exists (select 1 from privado.aparelhos_da_equipe a where a.profissional_id = 2));
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000292' where id = 2;

insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
values ('00000000-0000-4000-8000-000000000001', 2, 'a0000000-0000-4000-8000-000000000294',
  pg_temp.endpoint('conta-velha'), 'B' || repeat('A', 86), repeat('a', 22));
select pg_temp.aceita('o servidor pega a fila com um aparelho de conta antiga', 'service_role', null,
  'select public.avisos_da_equipe_para_enviar()');
select pg_temp.confere('aparelho de conta que não é mais a da profissional é apagado',
  not exists (select 1 from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('conta-velha')));


select pg_temp.aceita('a profissional liga de novo para o teste do limite', 'authenticated', 'a0000000-0000-4000-8000-000000000292',
  pg_temp.ligar('ana-10'));
insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
select '00000000-0000-4000-8000-000000000001', a.id, 'Novo agendamento', 'Teste', '/salao?data=2000-01-01'
from privado.aparelhos_da_equipe a, generate_series(1, 300)
where a.endpoint = pg_temp.endpoint('ana-10');
select pg_temp.aceita('o cliente agenda com a fila cheia', 'service_role', null,
  pg_temp.agendar(2, '00900000298', pg_temp.as_hora(pg_temp.dia_util(19), '16:00')));
select pg_temp.confere('com 300 avisos na última hora o salão para de enfileirar, mas o agendamento vale',
  pg_temp.quantos_avisos(2) = 300
  and exists (select 1 from public.agendamentos a where a.inicio = pg_temp.as_hora(pg_temp.dia_util(19), '16:00') and a.status = 'agendado'));
select pg_temp.limpar_avisos();

select pg_temp.recusa('a fila recusa link fora da agenda',
  'postgres', null,
  format($c$insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url) values ('00000000-0000-4000-8000-000000000001', %s, 'x', 'x', 'https://exemplo.com')$c$,
    (select a.id from privado.aparelhos_da_equipe a where a.endpoint = pg_temp.endpoint('ana-10'))));
select pg_temp.confere('o link da fila só aceita a agenda de um dia',
  (select bool_and(not (u ~ '^/salao\?data=[0-9]{4}-[0-9]{2}-[0-9]{2}(&todos=1)?$'))
   from unnest(array['https://exemplo.com', '/salao?data=1', '/salao/clientes', '/salao?data=2026-01-01&x=1']) u));


select pg_temp.confere('a equipe chama só as funções do próprio aparelho',
  has_function_privilege('authenticated', 'public.ligar_avisos_da_equipe(text, text, text)', 'execute')
  and has_function_privilege('authenticated', 'public.desligar_avisos_da_equipe(text)', 'execute')
  and has_function_privilege('authenticated', 'public.avisos_da_equipe_do_aparelho(text)', 'execute')
  and not has_function_privilege('authenticated', 'public.avisos_da_equipe_para_enviar()', 'execute')
  and not has_function_privilege('authenticated', 'public.marcar_avisos_da_equipe(bigint[], bigint[])', 'execute'));
select pg_temp.confere('o visitante não chama nenhuma função dos avisos',
  not has_function_privilege('anon', 'public.ligar_avisos_da_equipe(text, text, text)', 'execute')
  and not has_function_privilege('anon', 'public.desligar_avisos_da_equipe(text)', 'execute')
  and not has_function_privilege('anon', 'public.avisos_da_equipe_do_aparelho(text)', 'execute')
  and not has_function_privilege('anon', 'public.avisos_da_equipe_para_enviar()', 'execute'));
select pg_temp.confere('só o servidor pega e marca a fila',
  has_function_privilege('service_role', 'public.avisos_da_equipe_para_enviar()', 'execute')
  and has_function_privilege('service_role', 'public.marcar_avisos_da_equipe(bigint[], bigint[])', 'execute')
  and not has_function_privilege('service_role', 'public.ligar_avisos_da_equipe(text, text, text)', 'execute'));
select pg_temp.confere('ninguém de fora executa as funções do privado',
  not has_function_privilege('anon', 'privado.avisar_equipe()', 'execute')
  and not has_function_privilege('authenticated', 'privado.chamar_avisos_da_equipe()', 'execute')
  and not has_function_privilege('service_role', 'privado.quando_do_aviso(timestamptz, text)', 'execute')
  and not has_function_privilege('authenticated', 'privado.parar_avisos_do_profissional()', 'execute'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
