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

create function pg_temp.chave() returns text
language sql as $$
  select encode(extensions.gen_random_bytes(32), 'hex')
$$;

create function pg_temp.pela_vitrine(p_ip text, p_telefone text, p_passos integer, p_hora time) returns text
language sql as $$
  select format(
    $c$select public.agendar_pela_vitrine(%s, %L, 'salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Fusivel Exemplo', %L)$c$,
    coalesce(quote_literal(p_ip), 'null'), pg_temp.chave(), pg_temp.momento(p_passos, p_hora), p_telefone)
$$;

create function pg_temp.semear(p_ip text, p_quantos integer, p_ha interval default interval '5 minutes') returns void
language sql as $$
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone, criado_em)
  select '00000000-0000-4000-8000-000000000001', 'agendamento', decode(p_ip, 'hex'), '00900004699', now() - p_ha
  from generate_series(1, p_quantos)
$$;

create function pg_temp.definicao() returns text
language sql as $$
  select pg_get_functiondef('privado.conferir_limites_da_vitrine(uuid, text, bytea)'::regprocedure)
$$;

create function pg_temp.envios() returns bigint
language sql as $$
  select count(*) from privado.envios_da_vitrine where tipo = 'agendamento'
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000461', 'roberto46@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id = 'a0000000-0000-4000-8000-000000000461';
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000461', papel = 'dono', ativo = true where id = 1;

update public.salao
set fuso_horario = 'America/Sao_Paulo', intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 365,
  limite_de_agendamentos_futuros = null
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


select pg_temp.confere('--- A FUNÇÃO', true);

select pg_temp.confere('o fusível do salão agora para em 100',
  pg_temp.definicao() like '%) >= 100 then%raise exception ''agenda_movimentada''%'
  and pg_temp.definicao() not like '%>= 30 then%');
select pg_temp.confere('o limite por conexão segue o script 47 e continua a trava na linha do salão',
  pg_temp.definicao() like '%) >= (case when p_tipo = ''agendamento'' then 50 else 10 end) then%raise exception ''muitos_pedidos''%'
  and pg_temp.definicao() like '%from public.salao s where s.id = p_salao_id for update%'
  and pg_temp.definicao() like '%interval ''1 hour''%interval ''1 hour''%');
select pg_temp.confere('continua security definer e com search_path vazio',
  (select prosecdef and proconfig @> array['search_path=""'] from pg_proc
   where oid = 'privado.conferir_limites_da_vitrine(uuid, text, bytea)'::regprocedure));
select pg_temp.confere('continua fechada para anon, authenticated e service_role',
  not has_function_privilege('anon', 'privado.conferir_limites_da_vitrine(uuid, text, bytea)', 'execute')
  and not has_function_privilege('authenticated', 'privado.conferir_limites_da_vitrine(uuid, text, bytea)', 'execute')
  and not has_function_privilege('service_role', 'privado.conferir_limites_da_vitrine(uuid, text, bytea)', 'execute'));
select pg_temp.confere('o agendar da vitrine continua chamando a função',
  position('perform privado.conferir_limites_da_vitrine(v_salao_id, ''agendamento'', v_ip)' in pg_get_functiondef(
    'public.agendar_pela_vitrine(text, text, text, jsonb, bigint, timestamptz, text, text, text, text)'::regprocedure)) > 0);


select pg_temp.confere('--- O FUSÍVEL DO SALÃO', true);

select pg_temp.semear(repeat('d', 64), 31);
select pg_temp.aceita('com 31 agendamentos pelo app na última hora, o salão ainda recebe', 'service_role', null,
  pg_temp.pela_vitrine(repeat('b', 64), '00900004601', 0, '09:00'));

delete from privado.envios_da_vitrine;
select pg_temp.semear(repeat('d', 64), 99);
select pg_temp.aceita('o 100º agendamento pelo app na hora passa', 'service_role', null,
  pg_temp.pela_vitrine(repeat('a', 64), '00900004602', 0, '10:00'));
select pg_temp.recusa('o 101º é recusado, de qualquer conexão', 'service_role', null,
  pg_temp.pela_vitrine(repeat('b', 64), '00900004603', 0, '11:00'), 'agenda_movimentada');
select pg_temp.recusa('... e também sem conexão conhecida', 'service_role', null,
  pg_temp.pela_vitrine(null, '00900004603', 0, '11:00'), 'agenda_movimentada');
select pg_temp.confere('a recusa não guarda envio', pg_temp.envios() = 100);
select pg_temp.aceita('o balcão não passa pelo fusível', 'authenticated', 'a0000000-0000-4000-8000-000000000461',
  format($c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Cliente Balcao Exemplo'))$c$, pg_temp.momento(0, '15:00')));

delete from privado.envios_da_vitrine;
select pg_temp.semear(repeat('d', 64), 100, interval '59 minutes');
select pg_temp.recusa('os agendamentos de 59 minutos atrás ainda contam', 'service_role', null,
  pg_temp.pela_vitrine(repeat('c', 64), '00900004604', 0, '12:00'), 'agenda_movimentada');
update privado.envios_da_vitrine set criado_em = now() - interval '61 minutes';
select pg_temp.aceita('depois de 60 minutos, o salão volta a receber pelo app', 'service_role', null,
  pg_temp.pela_vitrine(repeat('c', 64), '00900004604', 0, '12:00'));


select pg_temp.confere('--- O QUE NÃO MUDA', true);

delete from privado.envios_da_vitrine;
select pg_temp.semear(repeat('a', 64), 50);
select pg_temp.recusa('o 51º da mesma conexão na hora é recusado', 'service_role', null,
  pg_temp.pela_vitrine(repeat('a', 64), '00900004605', 1, '09:00'), 'muitos_pedidos');
select pg_temp.aceita('outra conexão passa', 'service_role', null,
  pg_temp.pela_vitrine(repeat('b', 64), '00900004605', 1, '09:00'));

select pg_temp.confere('a lista de espera continua com 3 dias por celular e 30 pessoas por dia',
  (select count(*) = 1
     and bool_and(pg_get_functiondef(p.oid) like '%) >= 3 then%raise exception ''limite_da_lista''%'
       and pg_get_functiondef(p.oid) like '%) >= 30 then%raise exception ''lista_cheia''%')
   from pg_proc p where p.oid = 'public.entrar_na_lista_de_espera'::regproc));

update public.salao set limite_de_agendamentos_futuros = 1 where id = '00000000-0000-4000-8000-000000000001';
delete from privado.envios_da_vitrine;
select pg_temp.aceita('com o limite de futuros em 1, o primeiro pela vitrine passa', 'service_role', null,
  pg_temp.pela_vitrine(repeat('c', 64), '00900004606', 2, '09:00'));
select pg_temp.recusa('... e o segundo do mesmo celular é recusado', 'service_role', null,
  pg_temp.pela_vitrine(repeat('c', 64), '00900004606', 2, '10:00'), 'limite_de_agendamentos_1');


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
