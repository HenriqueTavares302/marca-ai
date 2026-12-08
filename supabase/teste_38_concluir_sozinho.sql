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

create function pg_temp.as_hora(p_dia date, p_hora time) returns timestamptz
language sql as $$
  select (p_dia + p_hora) at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.criar(p_prof bigint, p_cliente bigint, p_fim timestamptz, p_servicos integer[], p_extra jsonb default '{}',
  p_salao uuid default '00000000-0000-4000-8000-000000000001') returns bigint
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total,
    valor_combinado, valor_a_combinar, forma_pagamento, pago, valor_pix)
  values (p_salao, p_cliente, p_prof, p_fim - interval '30 minutes', p_fim, coalesce(p_extra ->> 'status', 'agendado'),
    (select sum(s.preco) from public.servicos s where s.id = any (p_servicos)),
    (p_extra ->> 'combinado')::numeric, coalesce((p_extra ->> 'a_combinar')::boolean, false),
    case when p_extra ? 'pix' then 'pix' else 'salao' end, false, (p_extra ->> 'pix')::numeric)
  returning id into v_id;
  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
  select p_salao, v_id, s.id, s.preco, s.duracao_min
  from unnest(p_servicos) with ordinality u(id, n)
  join public.servicos s on s.id = u.id
  order by u.n;
  return v_id;
end;
$$;

create function pg_temp.ligar(p_salao uuid, p_opcao text, p_desde timestamptz) returns void
language plpgsql as $$
begin
  alter table public.salao disable trigger marcar_inicio_do_concluir_sozinho;
  update public.salao set concluir_sozinho = p_opcao, concluir_sozinho_desde = p_desde where id = p_salao;
  alter table public.salao enable trigger marcar_inicio_do_concluir_sozinho;
end;
$$;

create function pg_temp.concluir() returns integer
language plpgsql as $$
declare
  v_total integer;
begin
  v_total := privado.concluir_atendimentos_sozinho();
  set constraints public.avisar_equipe immediate;
  set constraints public.avisar_equipe deferred;
  return v_total;
end;
$$;

create function pg_temp.ag(p_chave text) returns public.agendamentos
language sql as $$
  select a.* from public.agendamentos a where a.id = pg_temp.lido(p_chave)::bigint
$$;

create function pg_temp.id(p_chave text) returns bigint
language sql as $$
  select pg_temp.lido(p_chave)::bigint
$$;

create function pg_temp.status(p_chave text) returns text
language sql as $$
  select a.status from public.agendamentos a where a.id = pg_temp.lido(p_chave)::bigint
$$;

create function pg_temp.lista(p_usuario uuid) returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, 'select public.atendimentos_para_concluir()') -> 'resultado'
$$;

create function pg_temp.ids_da_lista(p_usuario uuid) returns bigint[]
language sql as $$
  select coalesce(array_agg((e ->> 'id')::bigint order by n), array[]::bigint[])
  from jsonb_array_elements(pg_temp.lista(p_usuario) -> 'lista') with ordinality x(e, n)
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000381', 'roberto38@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000382', 'ana38@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000383', 'bia38@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000384', 'outra38@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000381', 'a0000000-0000-4000-8000-000000000382');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000381', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000382', papel = 'profissional', ativo = true where id = 2;
update public.salao set avisar_dono_de_todos = true, fuso_horario = 'America/Sao_Paulo'
where id = '00000000-0000-4000-8000-000000000001';
select pg_temp.ligar('00000000-0000-4000-8000-000000000001', null, null);
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.pagamentos_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001';
insert into public.regras_de_comissao (salao_id, profissional_id, servico_id, percentual) values
  ('00000000-0000-4000-8000-000000000001', 1, null, 10),
  ('00000000-0000-4000-8000-000000000001', 2, null, 20);
update public.servicos set retorno_dias = 30 where id = 1;
delete from privado.aparelhos_da_equipe;
delete from privado.avisos_da_equipe;
delete from privado.avisos_do_cliente;
insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
select p.salao_id, p.id, p.user_id, 'https://fcm.googleapis.com/fcm/send/teste38-equipe-' || p.id, 'B' || repeat('A', 86), repeat('a', 22)
from public.profissionais p where p.id in (1, 2);

insert into public.salao (slug, nome) values ('salao-b-teste-trinta-e-oito', 'Salão B Exemplo');
select pg_temp.guarde('salao_b', (select id::text from public.salao where slug = 'salao-b-teste-trinta-e-oito'));
insert into public.profissionais (salao_id, user_id, nome, papel)
values (pg_temp.lido('salao_b')::uuid, 'a0000000-0000-4000-8000-000000000383', 'Bia Exemplo', 'dono');
select pg_temp.guarde('prof_b', (select p.id::text from public.profissionais p where p.user_id = 'a0000000-0000-4000-8000-000000000383'));
insert into public.clientes (salao_id, nome, telefone) values (pg_temp.lido('salao_b')::uuid, 'Cliente B Exemplo', '00900000380');
select pg_temp.guarde('cliente_b', (select c.id::text from public.clientes c where c.telefone = '00900000380' and c.salao_id = pg_temp.lido('salao_b')::uuid));


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('as funções de apoio novas são fechadas para todos da API',
  (select count(*) = 5 from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in ('marcar_inicio_do_concluir_sozinho',
     'limpar_concluido_sozinho', 'prazo_para_concluir', 'valor_para_concluir', 'concluir_atendimentos_sozinho'))
  and (select bool_and(not has_function_privilege(r, p.oid, 'execute'))
   from pg_proc p, unnest(array['anon', 'authenticated', 'service_role']) r
   where p.pronamespace = 'privado'::regnamespace and p.proname in ('marcar_inicio_do_concluir_sozinho',
     'limpar_concluido_sozinho', 'prazo_para_concluir', 'valor_para_concluir', 'concluir_atendimentos_sozinho')));
select pg_temp.confere('as funções com permissão especial têm search_path vazio',
  (select bool_and(p.proconfig @> array['search_path=""']) from pg_proc p
   where p.proname in ('prazo_para_concluir', 'valor_para_concluir', 'concluir_atendimentos_sozinho', 'atendimentos_para_concluir',
     'mudar_status_agendamento', 'marcar_inicio_do_concluir_sozinho', 'limpar_concluido_sozinho')));
select pg_temp.confere('a lista para concluir é só da equipe logada',
  has_function_privilege('authenticated', 'public.atendimentos_para_concluir()', 'execute')
  and not has_function_privilege('anon', 'public.atendimentos_para_concluir()', 'execute')
  and not has_function_privilege('service_role', 'public.atendimentos_para_concluir()', 'execute'));
select pg_temp.confere('mudar o status continua só para a equipe logada',
  has_function_privilege('authenticated', 'public.mudar_status_agendamento(bigint, text, numeric, text)', 'execute')
  and not has_function_privilege('anon', 'public.mudar_status_agendamento(bigint, text, numeric, text)', 'execute'));
select pg_temp.recusa('o visitante não vê a lista para concluir', 'anon', null,
  'select public.atendimentos_para_concluir()', 'permission denied');
select pg_temp.recusa('conta sem salão não vê a lista para concluir', 'authenticated', 'a0000000-0000-4000-8000-000000000384',
  'select public.atendimentos_para_concluir()', 'sem_permissao');
select pg_temp.aceita('a profissional tenta ligar a opção', 'authenticated', 'a0000000-0000-4000-8000-000000000382',
  $c$update public.salao set concluir_sozinho = '1h' where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('e o salão continua sem a opção', (select concluir_sozinho is null from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.recusa('nem o dono grava a data de início direto', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  $c$update public.salao set concluir_sozinho_desde = now() where id = '00000000-0000-4000-8000-000000000001'$c$, 'permission denied');
select pg_temp.recusa('a equipe não marca um atendimento como concluído sozinho', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  'update public.agendamentos set concluido_sozinho_em = now()', 'permission denied');
select pg_temp.confere('a equipe lê a marca do concluído sozinho',
  has_column_privilege('authenticated', 'public.agendamentos', 'concluido_sozinho_em', 'select')
  and not has_column_privilege('anon', 'public.agendamentos', 'concluido_sozinho_em', 'select'));


select pg_temp.confere('--- OPÇÃO', true);

select pg_temp.aceita('o dono liga a opção de 1 hora', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  $c$update public.salao set concluir_sozinho = '1h' where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('ligar grava a data de início',
  (select concluir_sozinho = '1h' and concluir_sozinho_desde = now() from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.ligar('00000000-0000-4000-8000-000000000001', '1h', now() - interval '10 days');
select pg_temp.aceita('o dono troca para 3 horas', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  $c$update public.salao set concluir_sozinho = '3h' where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('trocar o prazo mantém a data de início',
  (select concluir_sozinho = '3h' and concluir_sozinho_desde = now() - interval '10 days' from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.aceita('salvar os dados do salão sem mexer na opção', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  $c$update public.salao set nome = nome where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('não muda a data de início',
  (select concluir_sozinho_desde = now() - interval '10 days' from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.aceita('o dono desliga a opção', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  $c$update public.salao set concluir_sozinho = null where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('desligar apaga a data de início',
  (select concluir_sozinho is null and concluir_sozinho_desde is null from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.recusa('prazo fora da lista é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  $c$update public.salao set concluir_sozinho = '2h' where id = '00000000-0000-4000-8000-000000000001'$c$, 'concluir_sozinho_check');
select pg_temp.recusa('opção ligada sem data de início é recusada', current_user, null,
  $c$select pg_temp.ligar('00000000-0000-4000-8000-000000000001', '1h', null)$c$, 'concluir_sozinho_com_data');
select pg_temp.guarde('x', pg_temp.criar(1, 1, now() + interval '5 days', array[1])::text);
select pg_temp.recusa('concluído sozinho só vale para concluído', current_user, null,
  format($c$update public.agendamentos set concluido_sozinho_em = now() where id = %s$c$, pg_temp.id('x')),
  'concluido_sozinho_so_se_concluido');


select pg_temp.confere('--- PRAZOS', true);

select pg_temp.confere('1 hora depois do fim',
  privado.prazo_para_concluir('2026-12-10 10:00-03', '2026-12-10 10:30-03', '1h', 'America/Sao_Paulo') = '2026-12-10 11:30-03');
select pg_temp.confere('3 horas depois do fim',
  privado.prazo_para_concluir('2026-12-10 10:00-03', '2026-12-10 10:30-03', '3h', 'America/Sao_Paulo') = '2026-12-10 13:30-03');
select pg_temp.confere('fim do dia é 23:59 no fuso do salão',
  privado.prazo_para_concluir('2026-12-10 10:00-03', '2026-12-10 10:30-03', 'fim_do_dia', 'America/Sao_Paulo') = '2026-12-10 23:59-03'
  and privado.prazo_para_concluir('2026-12-10 10:00-04', '2026-12-10 10:30-04', 'fim_do_dia', 'America/Manaus') = '2026-12-10 23:59-04');
select pg_temp.confere('atendimento que passa das 23:59 espera o fim',
  privado.prazo_para_concluir('2026-12-10 23:30-03', '2026-12-11 00:30-03', 'fim_do_dia', 'America/Sao_Paulo') = '2026-12-11 00:30-03');

select pg_temp.ligar('00000000-0000-4000-8000-000000000001', '1h', now() - interval '20 days');
select pg_temp.guarde('p1', pg_temp.criar(1, 1, now() - interval '61 minutes', array[1])::text);
select pg_temp.guarde('p2', pg_temp.criar(2, 2, now() - interval '59 minutes', array[1])::text);
select pg_temp.guarde('p3', pg_temp.criar(1, 1, now() - interval '21 days', array[1])::text);
select pg_temp.guarde('p4', pg_temp.criar(1, 2, now() - interval '3 hours 1 minute', array[1])::text);
select pg_temp.guarde('p5', pg_temp.criar(2, 2, now() - interval '2 hours 59 minutes', array[1])::text);
select pg_temp.guarde('p6', pg_temp.criar(1, 1, now() + interval '2 hours', array[1])::text);
select pg_temp.confere('com 1 hora, conclui só o que passou do prazo', pg_temp.concluir() = 3
  and pg_temp.status('p1') = 'concluido' and pg_temp.status('p2') = 'agendado'
  and pg_temp.status('p4') = 'concluido' and pg_temp.status('p5') = 'concluido' and pg_temp.status('p6') = 'agendado');
select pg_temp.confere('não conclui o que terminou antes de ligar a opção', pg_temp.status('p3') = 'agendado');
select pg_temp.confere('rodar de novo não conclui mais nada', pg_temp.concluir() = 0);

delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.ligar('00000000-0000-4000-8000-000000000001', '3h', now() - interval '20 days');
select pg_temp.guarde('p1', pg_temp.criar(1, 1, now() - interval '3 hours 1 minute', array[1])::text);
select pg_temp.guarde('p2', pg_temp.criar(2, 2, now() - interval '2 hours 59 minutes', array[1])::text);
select pg_temp.guarde('p3', pg_temp.criar(1, 2, now() - interval '61 minutes', array[1])::text);
select pg_temp.confere('com 3 horas, espera as 3 horas', pg_temp.concluir() = 1
  and pg_temp.status('p1') = 'concluido' and pg_temp.status('p2') = 'agendado' and pg_temp.status('p3') = 'agendado');

delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.ligar('00000000-0000-4000-8000-000000000001', 'fim_do_dia', now() - interval '20 days');
select pg_temp.guarde('p1', pg_temp.criar(1, 1, pg_temp.as_hora(pg_temp.hoje() - 1, '10:30'), array[1])::text);
select pg_temp.guarde('p2', pg_temp.criar(1, 1, now() - interval '1 minute', array[1])::text);
select pg_temp.guarde('p2_hoje', (((pg_temp.ag('p2')).inicio at time zone 'America/Sao_Paulo')::date = pg_temp.hoje()
  and (now() at time zone 'America/Sao_Paulo')::time < '23:59')::text);
select pg_temp.confere('no fim do dia, conclui o de ontem e espera o de hoje', pg_temp.concluir() >= 1
  and pg_temp.status('p1') = 'concluido'
  and pg_temp.status('p2') = case when pg_temp.lido('p2_hoje')::boolean then 'agendado' else 'concluido' end);


select pg_temp.confere('--- VALOR', true);

delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.ligar('00000000-0000-4000-8000-000000000001', '1h', now() - interval '20 days');
select pg_temp.guarde('v1', pg_temp.criar(1, 1, now() - interval '2 hours', array[2], '{"combinado": 70}')::text);
select pg_temp.guarde('v2', pg_temp.criar(1, 4, now() - interval '3 hours', array[1, 11])::text);
select pg_temp.guarde('v3', pg_temp.criar(1, 3, now() - interval '4 hours', array[7])::text);
select pg_temp.guarde('v4', pg_temp.criar(1, 5, now() - interval '5 hours', array[1], '{"a_combinar": true}')::text);
select pg_temp.guarde('v5', pg_temp.criar(1, 6, now() - interval '6 hours', array[5])::text);
select pg_temp.guarde('v6', pg_temp.criar(1, 7, now() - interval '7 hours', array[]::integer[])::text);
select pg_temp.guarde('v7', pg_temp.criar(2, 8, now() - interval '2 hours', array[5], '{"combinado": 100}')::text);
select pg_temp.guarde('v8', pg_temp.criar(2, 2, now() - interval '3 hours', array[1], '{"pix": 45}')::text);
select pg_temp.guarde('v9', pg_temp.criar(2, 3, now() - interval '4 hours', array[1, 5])::text);
select pg_temp.guarde('m1', pg_temp.criar(1, 2, now() - interval '9 hours', array[1, 11])::text);
update public.agendamentos set codigo_hash = extensions.digest('teste38', 'sha256') where id = pg_temp.id('v1');
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
values ('00000000-0000-4000-8000-000000000001', pg_temp.id('v1'), 'https://fcm.googleapis.com/fcm/send/teste38-cliente', 'B' || repeat('A', 86), repeat('a', 22), now() - interval '2 days');
select pg_temp.aceita('o dono conclui na mão um atendimento igual ao v2', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'concluido', 80, 'dinheiro')$c$, pg_temp.id('m1')));
select pg_temp.confere('conclui os 5 que têm valor', pg_temp.concluir() = 5);
select pg_temp.confere('valor combinado', (pg_temp.ag('v1')).status = 'concluido' and (pg_temp.ag('v1')).valor_total = 70);
select pg_temp.confere('preço da tabela guardado', (pg_temp.ag('v2')).status = 'concluido' and (pg_temp.ag('v2')).valor_total = 80);
select pg_temp.confere('"a partir de" conclui com o preço guardado', (pg_temp.ag('v3')).status = 'concluido' and (pg_temp.ag('v3')).valor_total = 50);
select pg_temp.confere('a combinar fica pendente', pg_temp.status('v4') = 'agendado');
select pg_temp.confere('sob consulta fica pendente', pg_temp.status('v5') = 'agendado');
select pg_temp.confere('sem serviço fica pendente', pg_temp.status('v6') = 'agendado');
select pg_temp.confere('um serviço com preço e outro sob consulta fica pendente', pg_temp.status('v9') = 'agendado');
select pg_temp.confere('sob consulta com valor combinado conclui com o combinado', (pg_temp.ag('v7')).status = 'concluido' and (pg_temp.ag('v7')).valor_total = 100);
select pg_temp.confere('a forma fica em branco e a marca de concluído sozinho fica gravada',
  (select bool_and(a.forma_recebida is null and a.concluido_sozinho_em = now()) from public.agendamentos a
   where a.id in (pg_temp.id('v1'), pg_temp.id('v2'), pg_temp.id('v3'), pg_temp.id('v7'), pg_temp.id('v8'))));
select pg_temp.confere('o concluído na mão não ganha a marca', (pg_temp.ag('m1')).concluido_sozinho_em is null and (pg_temp.ag('m1')).forma_recebida = 'dinheiro');
select pg_temp.confere('o Pix não pago continua não pago', (pg_temp.ag('v8')).status = 'concluido' and not (pg_temp.ag('v8')).pago
  and (pg_temp.ag('v8')).valor_pix = 45 and (pg_temp.ag('v8')).forma_pagamento = 'pix');


select pg_temp.confere('--- MESMOS EFEITOS', true);

select pg_temp.confere('a comissão é igual à do Concluir na mão, com o percentual do dia',
  (select c.valor = 8 and c.valor_cobrado = 80 and c.pagamento_id is null from public.comissoes c where c.agendamento_id = pg_temp.id('v2'))
  and (select c.itens from public.comissoes c where c.agendamento_id = pg_temp.id('v2'))
    = (select c.itens from public.comissoes c where c.agendamento_id = pg_temp.id('m1')));
select pg_temp.confere('a comissão da profissional usa a regra dela',
  (select c.valor = 20 from public.comissoes c where c.agendamento_id = pg_temp.id('v7')));
select pg_temp.confere('os lembretes do cliente são apagados',
  not exists (select 1 from privado.lembretes l where l.agendamento_id = pg_temp.id('v1')));
select pg_temp.confere('nenhum aviso para a equipe nem para o cliente',
  not exists (select 1 from privado.avisos_da_equipe) and not exists (select 1 from privado.avisos_do_cliente));
select pg_temp.igual('o caixa soma os concluídos sozinho', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select (public.resumo_do_caixa(%L, %L) -> 'entradas')$c$,
    pg_temp.hoje() - 1, pg_temp.hoje()),
  to_jsonb((select sum(a.valor_total) from public.agendamentos a
    where a.salao_id = '00000000-0000-4000-8000-000000000001' and a.status = 'concluido')));
select pg_temp.confere('o caixa inclui os 5 concluídos sozinho e o da mão',
  (select sum(a.valor_total) from public.agendamentos a where a.salao_id = '00000000-0000-4000-8000-000000000001' and a.status = 'concluido') = 70 + 80 + 50 + 100 + 45 + 80);
select pg_temp.igual('a ficha conta o atendimento do cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  $c$select (select e -> 'atendimentos' from jsonb_array_elements(public.resumo_dos_clientes()) e where (e ->> 'cliente_id')::bigint = 4)$c$,
  '1'::jsonb);
select pg_temp.confere('a avaliação continua permitida', privado.erro_da_avaliacao(pg_temp.ag('v2')) is null);
select pg_temp.confere('a hora de voltar conta o atendimento',
  (select r.agendamento_id = pg_temp.id('v2')
   from privado.retornos_do_salao('00000000-0000-4000-8000-000000000001', 4) r));


select pg_temp.confere('--- CORRIGIR', true);

update public.regras_de_comissao set percentual = 25 where profissional_id = 1 and servico_id is null;
select pg_temp.aceita('o dono muda o valor de um concluído sozinho', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select public.editar_agendamento(%s, '{"valor": 100}', false)$c$, pg_temp.id('v2')));
select pg_temp.confere('o valor muda e a comissão fica com o percentual do dia',
  (pg_temp.ag('v2')).valor_total = 100
  and (select c.valor_cobrado = 100 and (select bool_and((e ->> 'percentual')::numeric = 10) from jsonb_array_elements(c.itens) e)
       from public.comissoes c where c.agendamento_id = pg_temp.id('v2')),
  (select row_to_json(c)::text from public.comissoes c where c.agendamento_id = pg_temp.id('v2')));
select pg_temp.confere('e continua marcado como concluído sozinho', (pg_temp.ag('v2')).concluido_sozinho_em is not null);
select pg_temp.guarde('token', (pg_temp.aceita('o dono pede a avaliação', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select to_jsonb(public.pedir_avaliacao(%s))$c$, pg_temp.id('v2'))) #>> '{}'));
select pg_temp.aceita('o link de avaliação vale enquanto está concluído', 'anon', null,
  format($c$select public.atendimento_do_link(%L)$c$, pg_temp.lido('token')));
select pg_temp.recusa('a profissional não mexe no atendimento do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000382',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'faltou')$c$, pg_temp.id('v2')), 'nao_encontrado');
select pg_temp.aceita('o dono troca o concluído sozinho para Faltou', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'faltou')$c$, pg_temp.id('v2')));
select pg_temp.confere('fica Faltou, sem forma, sem a marca e com o valor do agendamento',
  (pg_temp.ag('v2')).status = 'faltou' and (pg_temp.ag('v2')).forma_recebida is null
  and (pg_temp.ag('v2')).concluido_sozinho_em is null and (pg_temp.ag('v2')).valor_total = 80);
select pg_temp.confere('a comissão sai', not exists (select 1 from public.comissoes c where c.agendamento_id = pg_temp.id('v2')));
select pg_temp.confere('a avaliação deixa de valer', privado.erro_da_avaliacao(pg_temp.ag('v2')) = 'nao_atendido');
select pg_temp.recusa('o link de avaliação pedido antes não vale mais', 'anon', null,
  format($c$select public.avaliar_pelo_link(%L, 5, null)$c$, pg_temp.lido('token')), 'link_invalido');
select pg_temp.confere('a ficha não conta mais o atendimento',
  not exists (select 1 from privado.retornos_do_salao('00000000-0000-4000-8000-000000000001', 4) r where r.agendamento_id = pg_temp.id('v2')));
select pg_temp.recusa('Faltou não volta direto para concluído', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'concluido', 80, 'pix')$c$, pg_temp.id('v2')), 'mudanca_invalida');
select pg_temp.aceita('o combinado volta ao combinado', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'faltou')$c$, pg_temp.id('v7')));
select pg_temp.confere('com o valor combinado de antes', (pg_temp.ag('v7')).status = 'faltou' and (pg_temp.ag('v7')).valor_total = 100);
select pg_temp.aceita('Faltou direto de um concluído na mão', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'faltou')$c$, pg_temp.id('m1')));
select pg_temp.confere('também desfaz a comissão', pg_temp.status('m1') = 'faltou'
  and not exists (select 1 from public.comissoes c where c.agendamento_id = pg_temp.id('m1')));
select pg_temp.aceita('voltar para agendado tira a marca', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'agendado')$c$, pg_temp.id('v3')));
select pg_temp.confere('o v3 voltou para agendado sem a marca', pg_temp.status('v3') = 'agendado' and (pg_temp.ag('v3')).concluido_sozinho_em is null);
select pg_temp.confere('e o cron conclui de novo', pg_temp.concluir() = 1 and pg_temp.status('v3') = 'concluido');
select pg_temp.aceita('o dono paga a comissão do dia do v1', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select public.pagar_comissao(1, %L, %L, false, 'pix')$c$, pg_temp.hoje() - 1, pg_temp.hoje()));
select pg_temp.recusa('com a comissão paga, Faltou segue a regra de hoje', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'faltou')$c$, pg_temp.id('v1')), 'comissao_paga');
select pg_temp.confere('e o atendimento continua concluído', pg_temp.status('v1') = 'concluido');


select pg_temp.confere('--- LISTA PARA CONCLUIR', true);

delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.ligar('00000000-0000-4000-8000-000000000001', '1h', now() - interval '20 days');
select pg_temp.guarde('l1', pg_temp.criar(1, 1, now() - interval '2 days', array[1], '{"a_combinar": true}')::text);
select pg_temp.guarde('l2', pg_temp.criar(1, 1, now() - interval '30 minutes', array[1])::text);
select pg_temp.guarde('l3', pg_temp.criar(1, 1, now() - interval '2 hours', array[1])::text);
select pg_temp.guarde('l4', pg_temp.criar(1, 1, now() - interval '21 days', array[1])::text);
select pg_temp.guarde('l5', pg_temp.criar(1, 1, now() - interval '31 days', array[1], '{"a_combinar": true}')::text);
select pg_temp.guarde('l6', pg_temp.criar(1, 1, now() + interval '3 hours', array[1], '{"a_combinar": true}')::text);
select pg_temp.guarde('l7', pg_temp.criar(2, 2, now() - interval '1 day', array[5])::text);
select pg_temp.guarde('l8', pg_temp.criar(1, 1, now() - interval '3 days', array[1], '{"status": "cancelado"}')::text);
select pg_temp.guarde('l9', pg_temp.criar(1, 1, now() - interval '4 days', array[1], '{"status": "faltou"}')::text);
select pg_temp.confere('o dono vê os pendentes do salão, do mais novo para o mais antigo',
  pg_temp.ids_da_lista('a0000000-0000-4000-8000-000000000381') = array[pg_temp.id('l3'), pg_temp.id('l7'), pg_temp.id('l1'), pg_temp.id('l4')]
  and (pg_temp.lista('a0000000-0000-4000-8000-000000000381') ->> 'total')::integer = 4,
  pg_temp.lista('a0000000-0000-4000-8000-000000000381')::text);
select pg_temp.confere('a profissional vê só os dela',
  pg_temp.ids_da_lista('a0000000-0000-4000-8000-000000000382') = array[pg_temp.id('l7')]
  and (pg_temp.lista('a0000000-0000-4000-8000-000000000382') ->> 'total')::integer = 1);
select pg_temp.confere('cada item traz o valor para preencher ou vazio',
  (select (e ->> 'valor')::numeric = 45 and e ->> 'cliente' = (select nome from public.clientes where id = 1)
     and e ->> 'profissional' = (select nome from public.profissionais where id = 1) and e ->> 'servicos' is not null
     and e ? 'pago' and e ? 'valor_pix' and e ->> 'forma_pagamento' = 'salao'
   from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000381') -> 'lista') e where (e ->> 'id')::bigint = pg_temp.id('l3'))
  and (select e -> 'valor' = 'null'::jsonb and (e ->> 'valor_a_combinar')::boolean
   from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000381') -> 'lista') e where (e ->> 'id')::bigint = pg_temp.id('l1')));
select pg_temp.ligar('00000000-0000-4000-8000-000000000001', null, null);
select pg_temp.confere('sem a opção, entra também o que terminou há pouco',
  pg_temp.ids_da_lista('a0000000-0000-4000-8000-000000000381') = array[pg_temp.id('l2'), pg_temp.id('l3'), pg_temp.id('l7'), pg_temp.id('l1'), pg_temp.id('l4')]);
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, valor_a_combinar)
select '00000000-0000-4000-8000-000000000001', 3, 2, now() - interval '3 days' - n * interval '30 minutes',
  now() - interval '3 days' - n * interval '30 minutes' + interval '20 minutes', true
from generate_series(1, 105) n;
select pg_temp.confere('a lista mostra até 100 e o total conta todos',
  jsonb_array_length(pg_temp.lista('a0000000-0000-4000-8000-000000000381') -> 'lista') = 100
  and (pg_temp.lista('a0000000-0000-4000-8000-000000000381') ->> 'total')::integer = 110);
select pg_temp.confere('a lista não muda nada no banco',
  (select count(*) from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and status = 'agendado') = 112);


select pg_temp.confere('--- SALÃO B', true);

select pg_temp.ligar('00000000-0000-4000-8000-000000000001', '1h', now() - interval '20 days');
select pg_temp.guarde('b1', pg_temp.criar(pg_temp.lido('prof_b')::bigint, pg_temp.lido('cliente_b')::bigint, now() - interval '5 hours',
  array[]::integer[], '{"combinado": 60}', pg_temp.lido('salao_b')::uuid)::text);
select pg_temp.confere('o cron não conclui nada do salão sem a opção', pg_temp.concluir() = 1 and pg_temp.status('l3') = 'concluido' and pg_temp.status('b1') = 'agendado');
select pg_temp.confere('a dona do salão B vê só o dela',
  pg_temp.ids_da_lista('a0000000-0000-4000-8000-000000000383') = array[pg_temp.id('b1')]);
select pg_temp.confere('o dono do salão A não vê o do salão B',
  not (pg_temp.id('b1') = any (pg_temp.ids_da_lista('a0000000-0000-4000-8000-000000000381'))));
select pg_temp.recusa('o dono do salão A não muda o status do salão B', 'authenticated', 'a0000000-0000-4000-8000-000000000381',
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'faltou')$c$, pg_temp.id('b1')), 'nao_encontrado');
select pg_temp.aceita('a dona do salão B liga a opção', 'authenticated', 'a0000000-0000-4000-8000-000000000383',
  format($c$update public.salao set concluir_sozinho = 'fim_do_dia' where id = %L$c$, pg_temp.lido('salao_b')));
select pg_temp.confere('e a do salão A não mudou',
  (select concluir_sozinho = '1h' from public.salao where id = '00000000-0000-4000-8000-000000000001')
  and (select concluir_sozinho = 'fim_do_dia' and concluir_sozinho_desde = now() from public.salao where id = pg_temp.lido('salao_b')::uuid));
select pg_temp.confere('o atendimento do salão B de antes de ligar continua pendente', pg_temp.concluir() = 0 and pg_temp.status('b1') = 'agendado');


select pg_temp.confere('--- CRON', true);

select pg_temp.confere('o cron concluir-sozinho roda a cada 10 minutos',
  exists (select 1 from cron.job where jobname = 'concluir-sozinho' and schedule = '*/10 * * * *' and active
    and command = 'select privado.concluir_atendimentos_sozinho()'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
