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

create function pg_temp.mudar_prazo(p_minutos integer) returns void
language sql as $$
  update public.salao set cancelamento_minimo_minutos = p_minutos where id = '00000000-0000-4000-8000-000000000001'
$$;

create function pg_temp.marcar(p_codigo text, p_minutos integer) returns void
language sql as $$
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, codigo_hash)
  select '00000000-0000-4000-8000-000000000001', c.id, 1,
    now() + make_interval(mins => p_minutos), now() + make_interval(mins => p_minutos + 5),
    extensions.digest(p_codigo, 'sha256')
  from public.clientes c
  where c.salao_id = '00000000-0000-4000-8000-000000000001' and c.telefone = '00900004501';
  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
  select '00000000-0000-4000-8000-000000000001', a.id, 1, 45, 30
  from public.agendamentos a where a.codigo_hash = extensions.digest(p_codigo, 'sha256');
$$;

create function pg_temp.id_do(p_codigo text) returns bigint
language sql as $$
  select id from public.agendamentos where codigo_hash = extensions.digest(p_codigo, 'sha256')
$$;

create function pg_temp.pode_alterar(p_codigo text) returns boolean
language sql as $$
  select (public.meus_agendamentos(array[p_codigo]) -> 0 ->> 'pode_alterar')::boolean
$$;

delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1 and fim > now();
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1 and fim > now();
insert into public.clientes (salao_id, nome, telefone)
values ('00000000-0000-4000-8000-000000000001', 'Cliente Prazo Exemplo', '00900004501');

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-000000000451', 'roberto45@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id = 'a0000000-0000-4000-8000-000000000451';
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000451' where id = 1;


select pg_temp.confere('--- A OPÇÃO NO SALÃO', true);

select pg_temp.aceita('o dono escolhe 30 minutos', 'authenticated', 'a0000000-0000-4000-8000-000000000451',
  $c$update public.salao set cancelamento_minimo_minutos = 30 where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('ficou 30', (select cancelamento_minimo_minutos = 30 from public.salao where id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.aceita('o dono escolhe 1 hora', 'authenticated', 'a0000000-0000-4000-8000-000000000451',
  $c$update public.salao set cancelamento_minimo_minutos = 60 where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.recusa('número negativo continua recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000451',
  $c$update public.salao set cancelamento_minimo_minutos = -5 where id = '00000000-0000-4000-8000-000000000001'$c$, 'check');


select pg_temp.confere('--- CANCELAR COM 30 MINUTOS', true);

select pg_temp.mudar_prazo(30);
select pg_temp.marcar('codigo-prazo-40', 40);
select pg_temp.marcar('codigo-prazo-20', 20);
select pg_temp.marcar('codigo-prazo-50', 50);

select pg_temp.confere('a 40 min, pode alterar', pg_temp.pode_alterar('codigo-prazo-40'));
select pg_temp.confere('a 20 min, não pode alterar', not pg_temp.pode_alterar('codigo-prazo-20'));
select pg_temp.recusa('a 20 min, cancelar é recusado', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, 'codigo-prazo-20')$c$, pg_temp.id_do('codigo-prazo-20')), 'fora_do_prazo');
select pg_temp.aceita('a 40 min, cancelar passa', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, 'codigo-prazo-40')$c$, pg_temp.id_do('codigo-prazo-40')));
select pg_temp.confere('ficou cancelado', (select status = 'cancelado' from public.agendamentos where id = pg_temp.id_do('codigo-prazo-40')));


select pg_temp.confere('--- REMARCAR COM 30 MINUTOS', true);

select pg_temp.recusa('a 20 min, remarcar é recusado', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, 'codigo-prazo-20', %L, 1)$c$,
    pg_temp.id_do('codigo-prazo-20'), pg_temp.momento(3, '10:00')), 'fora_do_prazo');
select pg_temp.aceita('a 50 min, remarcar passa', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, 'codigo-prazo-50', %L, 1)$c$,
    pg_temp.id_do('codigo-prazo-50'), pg_temp.momento(3, '10:00')));
select pg_temp.confere('mudou de horário', (select inicio = pg_temp.momento(3, '10:00') from public.agendamentos where id = pg_temp.id_do('codigo-prazo-50')));


select pg_temp.confere('--- OUTROS PRAZOS CONTINUAM IGUAIS', true);

select pg_temp.marcar('codigo-prazo-90', 90);
select pg_temp.mudar_prazo(120);
select pg_temp.confere('com 2 horas, a 90 min não pode alterar', not pg_temp.pode_alterar('codigo-prazo-90'));
select pg_temp.recusa('com 2 horas, cancelar a 90 min é recusado', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, 'codigo-prazo-90')$c$, pg_temp.id_do('codigo-prazo-90')), 'fora_do_prazo');
select pg_temp.mudar_prazo(0);
select pg_temp.confere('até a hora do horário, a 20 min pode alterar', pg_temp.pode_alterar('codigo-prazo-20'));
select pg_temp.aceita('até a hora do horário, cancelar a 20 min passa', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, 'codigo-prazo-20')$c$, pg_temp.id_do('codigo-prazo-20')));

select resultado from pg_temp.resultados order by n;
select 'TOTAL: ' || count(*) filter (where resultado like 'OK%') || ' OK, '
  || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU' from pg_temp.resultados;

rollback;
