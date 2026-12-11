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

create function pg_temp.agendar(p_telefone text, p_passos integer, p_hora time) returns text
language sql as $$
  select format(
    $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Limite Exemplo', %L)$c$,
    pg_temp.momento(p_passos, p_hora), p_telefone)
$$;

create function pg_temp.pela_vitrine(p_ip text, p_chave text, p_telefone text, p_passos integer, p_hora time) returns text
language sql as $$
  select format(
    $c$select public.agendar_pela_vitrine(%s, %L, 'salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Limite Exemplo', %L)$c$,
    coalesce(quote_literal(p_ip), 'null'), p_chave, pg_temp.momento(p_passos, p_hora), p_telefone)
$$;

create function pg_temp.mudar_limite(p_limite integer) returns void
language sql as $$
  update public.salao set limite_de_agendamentos_futuros = p_limite where id = '00000000-0000-4000-8000-000000000001'
$$;

create function pg_temp.limite() returns integer
language sql as $$
  select limite_de_agendamentos_futuros from public.salao where id = '00000000-0000-4000-8000-000000000001'
$$;

create function pg_temp.futuros(p_telefone text) returns bigint
language sql as $$
  select count(*) from public.agendamentos a join public.clientes c on c.id = a.cliente_id
  where c.salao_id = '00000000-0000-4000-8000-000000000001' and c.telefone = p_telefone
    and a.status = 'agendado' and a.inicio > now()
$$;

create function pg_temp.limite_vale(p_limite integer, p_telefone text, p_hora time) returns boolean
language plpgsql as $$
declare
  v_ok boolean := true;
  r jsonb;
begin
  perform pg_temp.mudar_limite(p_limite);
  for i in 0 .. p_limite - 1 loop
    r := pg_temp.rodar('service_role', null, pg_temp.agendar(p_telefone, i, p_hora));
    v_ok := v_ok and (r ->> 'ok')::boolean;
  end loop;
  r := pg_temp.rodar('service_role', null, pg_temp.agendar(p_telefone, p_limite, p_hora));
  return v_ok and not (r ->> 'ok')::boolean and r ->> 'erro' = 'limite_de_agendamentos_' || p_limite;
end;
$$;


select pg_temp.confere('--- A OPÇÃO NO SALÃO', true);

select pg_temp.confere('todos os salões começam sem limite',
  not exists (select 1 from public.salao where limite_de_agendamentos_futuros is not null));

select pg_temp.confere('a coluna aceita vazio e não tem valor padrão',
  (select is_nullable = 'YES' and column_default is null from information_schema.columns
   where table_schema = 'public' and table_name = 'salao' and column_name = 'limite_de_agendamentos_futuros'));

insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000441', 'roberto44@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000442', 'ana44@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000441', 'a0000000-0000-4000-8000-000000000442');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000441', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000442', papel = 'profissional', ativo = true where id = 2;

update public.salao
set fuso_horario = 'America/Sao_Paulo', intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 365
where id = '00000000-0000-4000-8000-000000000001';
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1 and fim > now();
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1;
delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1;
delete from public.horarios_trabalho where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1;
insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
select '00000000-0000-4000-8000-000000000001', 1, d, time '08:00', time '20:00' from generate_series(1, 5) d;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
select '00000000-0000-4000-8000-000000000001', 1, 1
where not exists (select 1 from public.profissional_servicos where profissional_id = 1 and servico_id = 1);
update public.servicos set ativo = true where id = 1;
delete from privado.envios_da_vitrine;

select pg_temp.confere('recusa 4 agendamentos',
  (pg_temp.rodar(current_user, null, $c$update public.salao set limite_de_agendamentos_futuros = 4 where id = '00000000-0000-4000-8000-000000000001'$c$)
   ->> 'erro') like '%salao_limite_de_agendamentos_futuros%');
select pg_temp.confere('recusa 0 agendamentos',
  (pg_temp.rodar(current_user, null, $c$update public.salao set limite_de_agendamentos_futuros = 0 where id = '00000000-0000-4000-8000-000000000001'$c$)
   ->> 'erro') like '%salao_limite_de_agendamentos_futuros%');
select pg_temp.confere('recusa 11 agendamentos',
  (pg_temp.rodar(current_user, null, $c$update public.salao set limite_de_agendamentos_futuros = 11 where id = '00000000-0000-4000-8000-000000000001'$c$)
   ->> 'erro') like '%salao_limite_de_agendamentos_futuros%');
select pg_temp.confere('aceita sem limite, 1, 2, 3, 5 e 10',
  (select bool_and((pg_temp.rodar(current_user, null, format(
     $c$update public.salao set limite_de_agendamentos_futuros = %s where id = '00000000-0000-4000-8000-000000000001'$c$,
     coalesce(v::text, 'null'))) ->> 'ok')::boolean)
   from unnest(array[null, 1, 2, 3, 5, 10]) v));

select pg_temp.mudar_limite(null);
select pg_temp.aceita('o dono escolhe 5', 'authenticated', 'a0000000-0000-4000-8000-000000000441',
  $c$update public.salao set limite_de_agendamentos_futuros = 5 where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('... e fica 5', pg_temp.limite() = 5);
select pg_temp.aceita('o funcionário tenta mudar para 2', 'authenticated', 'a0000000-0000-4000-8000-000000000442',
  $c$update public.salao set limite_de_agendamentos_futuros = 2 where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('... e nada muda', pg_temp.limite() = 5);
select pg_temp.recusa('o visitante não muda', 'anon', null,
  $c$update public.salao set limite_de_agendamentos_futuros = 1 where id = '00000000-0000-4000-8000-000000000001'$c$,
  'permission denied');
select pg_temp.aceita('o dono volta para sem limite', 'authenticated', 'a0000000-0000-4000-8000-000000000441',
  $c$update public.salao set limite_de_agendamentos_futuros = null where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('... e fica sem limite', pg_temp.limite() is null);

select pg_temp.mudar_limite(5);
select pg_temp.confere('a vitrine não traz o limite',
  not (public.vitrine('salao-exemplo') -> 'salao' ? 'limite_de_agendamentos_futuros')
  and public.vitrine('salao-exemplo')::text not like '%limite%');


select pg_temp.confere('--- SEM LIMITE', true);

select pg_temp.mudar_limite(null);
select pg_temp.confere('o mesmo celular marca 12 horários futuros',
  (select bool_and((pg_temp.rodar('service_role', null, pg_temp.agendar('00900004401', i, '09:00')) ->> 'ok')::boolean)
   from generate_series(0, 11) i));
select pg_temp.confere('... e os 12 ficam agendados', pg_temp.futuros('00900004401') = 12);


select pg_temp.confere('--- COM LIMITE', true);

select pg_temp.confere('com 1: o 1º passa e o 2º é recusado com limite_de_agendamentos_1', pg_temp.limite_vale(1, '00900004402', '10:00'));
select pg_temp.confere('com 2: o 3º é recusado com limite_de_agendamentos_2', pg_temp.limite_vale(2, '00900004403', '11:00'));
select pg_temp.confere('com 3: o 4º é recusado com limite_de_agendamentos_3', pg_temp.limite_vale(3, '00900004404', '13:00'));
select pg_temp.confere('com 5: o 6º é recusado com limite_de_agendamentos_5', pg_temp.limite_vale(5, '00900004405', '14:00'));
select pg_temp.confere('com 10: o 11º é recusado com limite_de_agendamentos_10', pg_temp.limite_vale(10, '00900004406', '15:00'));

select pg_temp.mudar_limite(10);
select pg_temp.recusa('quem já tinha 12 não marca mais com o limite de 10', 'service_role', null,
  pg_temp.agendar('00900004401', 12, '09:00'), 'limite_de_agendamentos_10');
select pg_temp.confere('... e os 12 continuam agendados', pg_temp.futuros('00900004401') = 12);

select pg_temp.mudar_limite(1);
select pg_temp.aceita('outro celular não pesa no limite', 'service_role', null, pg_temp.agendar('00900004407', 0, '16:00'));

update public.agendamentos a set status = 'cancelado'
from public.clientes c where c.id = a.cliente_id and c.telefone = '00900004402';
select pg_temp.aceita('cancelado não conta', 'service_role', null, pg_temp.agendar('00900004402', 3, '10:00'));

update public.agendamentos a set inicio = now() - interval '2 days', fim = now() - interval '2 days' + interval '30 minutes'
from public.clientes c where c.id = a.cliente_id and c.telefone = '00900004407';
select pg_temp.aceita('o que já passou não conta', 'service_role', null, pg_temp.agendar('00900004407', 1, '16:00'));


select pg_temp.confere('--- REMARCAÇÃO E CHAVE DE ENVIO', true);

select pg_temp.mudar_limite(1);
select pg_temp.guarde('d', pg_temp.aceita('com 1, o cliente marca um horário', 'service_role', null,
  pg_temp.agendar('00900004408', 0, '17:00'))::text);
select pg_temp.aceita('... e remarca pelo app sem ser barrado', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$,
    pg_temp.lido('d')::jsonb ->> 'id', pg_temp.lido('d')::jsonb ->> 'codigo', pg_temp.momento(1, '17:00')));
select pg_temp.confere('... e continua com 1 agendamento', pg_temp.futuros('00900004408') = 1);

select pg_temp.guarde('k', encode(extensions.gen_random_bytes(32), 'hex'));
select pg_temp.guarde('e1', pg_temp.aceita('com 1, agenda pela vitrine', 'service_role', null,
  pg_temp.pela_vitrine(repeat('e', 64), pg_temp.lido('k'), '00900004409', 0, '18:00'))::text);
select pg_temp.guarde('e2', pg_temp.aceita('a mesma chave de envio de novo não é barrada pelo limite', 'service_role', null,
  pg_temp.pela_vitrine(repeat('e', 64), pg_temp.lido('k'), '00900004409', 0, '18:00'))::text);
select pg_temp.confere('... e devolve o mesmo agendamento',
  pg_temp.lido('e1')::jsonb ->> 'id' = pg_temp.lido('e2')::jsonb ->> 'id' and pg_temp.futuros('00900004409') = 1);
select pg_temp.recusa('uma chave nova do mesmo celular é barrada pela vitrine', 'service_role', null,
  pg_temp.pela_vitrine(repeat('e', 64), encode(extensions.gen_random_bytes(32), 'hex'), '00900004409', 1, '18:00'),
  'limite_de_agendamentos_1');


select pg_temp.confere('--- AS PROTEÇÕES CONTINUAM SEM LIMITE', true);

select pg_temp.mudar_limite(null);
delete from privado.envios_da_vitrine;
insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone, criado_em)
select '00000000-0000-4000-8000-000000000001', 'agendamento', decode(repeat('a', 64), 'hex'), '00900004499', now() - interval '5 minutes'
from generate_series(1, 50);
select pg_temp.recusa('o 51º da mesma conexão na hora é recusado', 'service_role', null,
  pg_temp.pela_vitrine(repeat('a', 64), encode(extensions.gen_random_bytes(32), 'hex'), '00900004410', 0, '19:00'), 'muitos_pedidos');

delete from privado.envios_da_vitrine;
insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone, criado_em)
select '00000000-0000-4000-8000-000000000001', 'agendamento', decode(repeat('d', 64), 'hex'), '00900004499', now() - interval '5 minutes'
from generate_series(1, 100);
select pg_temp.recusa('o 101º pelo app na hora é recusado', 'service_role', null,
  pg_temp.pela_vitrine(repeat('b', 64), encode(extensions.gen_random_bytes(32), 'hex'), '00900004410', 0, '19:00'), 'agenda_movimentada');

select pg_temp.confere('criar_agendamento continua só com o service_role',
  has_function_privilege('service_role', 'public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute')
  and not has_function_privilege('anon', 'public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute'));
select pg_temp.confere('o visitante não lê a coluna', not has_column_privilege('anon', 'public.salao', 'limite_de_agendamentos_futuros', 'select'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
