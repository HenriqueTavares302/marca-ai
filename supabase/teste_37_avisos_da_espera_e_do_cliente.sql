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

create function pg_temp.endpoint(p_nome text) returns text
language sql as $$
  select 'https://fcm.googleapis.com/fcm/send/teste37-' || p_nome
$$;

create function pg_temp.quando(p_inicio timestamptz) returns text
language sql as $$
  select (array['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'])[extract(dow from p_inicio at time zone 'America/Sao_Paulo')::integer + 1]
    || ' ' || to_char(p_inicio at time zone 'America/Sao_Paulo', 'DD/MM') || ' às ' || to_char(p_inicio at time zone 'America/Sao_Paulo', 'HH24:MI')
$$;

create function pg_temp.dia_curto(p_dia date) returns text
language sql as $$
  select (array['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'])[extract(dow from p_dia)::integer + 1] || ' ' || to_char(p_dia, 'DD/MM')
$$;

create function pg_temp.esperar(p_itens text, p_profissional text, p_data date, p_telefone text) returns text
language sql as $$
  select format($c$select public.entrar_na_lista_de_espera('salao-exemplo', %L::jsonb, %s, %L::date, 'qualquer', 'Cliente Espera Exemplo', %L, null, null, null)$c$,
    p_itens, p_profissional, p_data, p_telefone)
$$;

create function pg_temp.avisos_da_equipe(p_profissional bigint) returns jsonb
language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('titulo', f.titulo, 'corpo', f.corpo, 'url', f.url) order by f.id), '[]'::jsonb)
  from privado.avisos_da_equipe f
  join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
  where a.profissional_id = p_profissional
$$;

create function pg_temp.agendar(p_profissional integer, p_telefone text, p_inicio timestamptz) returns jsonb
language sql as $$
  select pg_temp.rodar('service_role', null,
    format($c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', %s, %L, 'Cliente Aviso Exemplo', %L)$c$,
      p_profissional, p_inicio, p_telefone)) -> 'resultado'
$$;

create function pg_temp.ligar_lembrete(p_agendamento jsonb, p_nome text) returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null,
    format($c$select public.ligar_lembrete(%s, %L, %L, %L, %L)$c$,
      p_agendamento ->> 'id', p_agendamento ->> 'codigo', pg_temp.endpoint(p_nome), 'B' || repeat('A', 86), repeat('a', 22)))
$$;

create function pg_temp.fila_do_cliente() returns jsonb
language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('tipo', f.tipo, 'endpoint', replace(f.endpoint, 'https://fcm.googleapis.com/fcm/send/teste37-', ''),
    'quantos', cardinality(f.agendamentos)) order by f.endpoint, f.tipo), '[]'::jsonb)
  from privado.avisos_do_cliente f
$$;

create function pg_temp.limpar() returns void
language sql as $$
  delete from privado.avisos_da_equipe;
  delete from privado.avisos_do_cliente;
$$;

create function pg_temp.enviar_do_cliente() returns jsonb
language sql as $$
  select pg_temp.rodar('service_role', null, 'select public.avisos_do_cliente_para_enviar()') -> 'resultado'
$$;

create function pg_temp.id_de(p_chave text) returns text
language sql as $$
  select pg_temp.lido(p_chave)::jsonb ->> 'id'
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000371', 'roberto37@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000372', 'ana37@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000373', 'bia37@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000374', 'outra37@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000371', 'a0000000-0000-4000-8000-000000000372');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000371', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000372', papel = 'profissional', ativo = true where id = 2;
update public.salao set intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 90,
  cancelamento_minimo_minutos = 120, avisar_dono_de_todos = false
where id = '00000000-0000-4000-8000-000000000001';
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and inicio > now() + interval '2 days';
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001' and fim > now() + interval '2 days';
delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001' and data > current_date + 2;
delete from privado.lista_de_espera where salao_id = '00000000-0000-4000-8000-000000000001';
delete from privado.aparelhos_da_equipe;
select pg_temp.limpar();

insert into public.salao (slug, nome) values ('salao-b-teste-trinta-e-sete', 'Salão B Exemplo');
insert into public.profissionais (salao_id, user_id, nome, papel)
select s.id, 'a0000000-0000-4000-8000-000000000373', 'Bia Exemplo', 'dono' from public.salao s where s.slug = 'salao-b-teste-trinta-e-sete';
select pg_temp.guarde('prof_b', (select p.id::text from public.profissionais p where p.user_id = 'a0000000-0000-4000-8000-000000000373'));
select pg_temp.guarde('salao_nome', (select nome from public.salao where id = '00000000-0000-4000-8000-000000000001'));

insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
select p.salao_id, p.id, p.user_id, pg_temp.endpoint('equipe-' || p.id), 'B' || repeat('A', 86), repeat('a', 22)
from public.profissionais p where p.id in (1, 2, pg_temp.lido('prof_b')::bigint);
insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
values ('00000000-0000-4000-8000-000000000001', 2, 'a0000000-0000-4000-8000-000000000374', pg_temp.endpoint('equipe-outra-conta'), 'B' || repeat('A', 86), repeat('a', 22));

with c as (select categoria_id from public.servicos where id = 1),
  s as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
    select '00000000-0000-4000-8000-000000000001', c.categoria_id, 'Só da Ana Exemplo', 30, 50 from c returning id)
select pg_temp.guarde('so_da_ana', id::text) from s;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
values ('00000000-0000-4000-8000-000000000001', 2, pg_temp.lido('so_da_ana')::bigint);
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
select '00000000-0000-4000-8000-000000000001', p, 1 from unnest(array[1, 2]) p
on conflict do nothing;

select pg_temp.guarde('d', pg_temp.dia_util(3)::text);
select pg_temp.guarde('dc', pg_temp.dia_util(10)::text);
select pg_temp.guarde('servico_1', (select nome from public.servicos where id = 1));


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('a fila nova fica no esquema privado, sem permissão para ninguém da API',
  to_regclass('public.avisos_do_cliente') is null and to_regclass('privado.avisos_do_cliente') is not null
  and not has_table_privilege('anon', 'privado.avisos_do_cliente', 'select')
  and not has_table_privilege('authenticated', 'privado.avisos_do_cliente', 'select')
  and not has_table_privilege('authenticated', 'privado.avisos_do_cliente', 'insert')
  and not has_table_privilege('service_role', 'privado.avisos_do_cliente', 'select'));
select pg_temp.confere('as funções novas são security definer com search_path vazio',
  (select count(*) = 6 and bool_and(p.prosecdef and p.proconfig @> array['search_path=""']) from pg_proc p
   where (p.pronamespace = 'privado'::regnamespace and p.proname in ('avisar_equipe_da_espera',
       'avisar_cliente_da_mudanca', 'quando_para_o_cliente', 'texto_do_aviso_do_cliente'))
      or (p.pronamespace = 'public'::regnamespace and p.proname in ('avisos_do_cliente_para_enviar', 'marcar_avisos_do_cliente'))));
select pg_temp.confere('só o servidor envia e marca os avisos do cliente',
  has_function_privilege('service_role', 'public.avisos_do_cliente_para_enviar()', 'execute')
  and has_function_privilege('service_role', 'public.marcar_avisos_do_cliente(bigint[], text[])', 'execute')
  and not has_function_privilege('anon', 'public.avisos_do_cliente_para_enviar()', 'execute')
  and not has_function_privilege('authenticated', 'public.avisos_do_cliente_para_enviar()', 'execute')
  and not has_function_privilege('anon', 'public.marcar_avisos_do_cliente(bigint[], text[])', 'execute')
  and not has_function_privilege('authenticated', 'public.marcar_avisos_do_cliente(bigint[], text[])', 'execute'));
select pg_temp.confere('nenhuma função de apoio nova fica liberada para ninguém',
  (select bool_and(not has_function_privilege(r, p.oid, 'execute')) from pg_proc p, unnest(array['anon', 'authenticated', 'service_role']) r
   where p.pronamespace = 'privado'::regnamespace and p.proname in ('servicos_da_espera', 'avisar_equipe_da_espera',
     'avisar_cliente_da_mudanca', 'quando_para_o_cliente', 'texto_do_aviso_do_cliente')));
select pg_temp.confere('o 37 não cria outra função de serviços da espera',
  (select count(*) from pg_proc where proname = 'servicos_da_espera') = 1);
select pg_temp.recusa('quem está logado não pega os avisos do cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  'select public.avisos_do_cliente_para_enviar()', 'permission denied');
select pg_temp.recusa('o visitante não marca avisos do cliente', 'anon', null,
  'select public.marcar_avisos_do_cliente(array[1]::bigint[], array[]::text[])', 'permission denied');
select pg_temp.confere('o gatilho do cliente roda antes do zerar_lembretes',
  (select array_agg(tgname order by tgname) from pg_trigger
   where tgrelid = 'public.agendamentos'::regclass and tgname in ('avisar_cliente_da_mudanca', 'zerar_lembretes'))
  = array['avisar_cliente_da_mudanca', 'zerar_lembretes']::name[]);

select pg_temp.recusa('a fila da equipe recusa endereço fora do formato', current_user, null,
  $c$insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url) select a.salao_id, a.id, 'T', 'C', '/salao?data=2026-12-10&espera=2' from privado.aparelhos_da_equipe a limit 1$c$,
  'avisos_da_equipe_url_check');
select pg_temp.recusa('a fila da equipe recusa espera antes de todos', current_user, null,
  $c$insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url) select a.salao_id, a.id, 'T', 'C', '/salao?data=2026-12-10&espera=1&todos=1' from privado.aparelhos_da_equipe a limit 1$c$,
  'avisos_da_equipe_url_check');
select pg_temp.aceita('a fila da equipe aceita os endereços de antes e os novos', current_user, null,
  $c$insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url) select a.salao_id, a.id, 'T', 'C', u from privado.aparelhos_da_equipe a, unnest(array['/salao?data=2026-12-10', '/salao?data=2026-12-10&todos=1', '/salao?data=2026-12-10&espera=1', '/salao?data=2026-12-10&todos=1&espera=1']) u where a.profissional_id = 1$c$);
select pg_temp.limpar();


select pg_temp.confere('--- LISTA DE ESPERA', true);

select pg_temp.aceita('o cliente entra na lista com a Ana', 'service_role', null,
  pg_temp.esperar('[{"servico_id": 1}]', '2', pg_temp.lido('d')::date, '00900000371'));
select pg_temp.confere('a Ana recebe "Lista de espera" com o dia, o serviço e o nome dela',
  pg_temp.avisos_da_equipe(2) = jsonb_build_array(jsonb_build_object('titulo', 'Lista de espera',
    'corpo', pg_temp.dia_curto(pg_temp.lido('d')::date) || ' · ' || pg_temp.lido('servico_1') || ' · com Ana Souza',
    'url', '/salao?data=' || pg_temp.lido('d') || '&espera=1')),
  pg_temp.avisos_da_equipe(2)::text);
select pg_temp.confere('o aviso não leva o nome nem o celular do cliente',
  not exists (select 1 from privado.avisos_da_equipe where corpo ~* 'Cliente Espera|00900000371|0090'));
select pg_temp.confere('com "todos" desligado, o dono não recebe a espera da Ana',
  pg_temp.avisos_da_equipe(1) = '[]'::jsonb);
select pg_temp.confere('o aparelho de outra conta da Ana não recebe',
  not exists (select 1 from privado.avisos_da_equipe f join privado.aparelhos_da_equipe a on a.id = f.aparelho_id
    where a.endpoint = pg_temp.endpoint('equipe-outra-conta')));
select pg_temp.confere('o salão B não recebe nada', pg_temp.avisos_da_equipe(pg_temp.lido('prof_b')::bigint) = '[]'::jsonb);
select pg_temp.limpar();

select pg_temp.aceita('o mesmo celular entra de novo no mesmo dia (atualiza a espera)', 'service_role', null,
  pg_temp.esperar('[{"servico_id": 1}]', 'null', pg_temp.lido('d')::date, '00900000371'));
select pg_temp.confere('entrar de novo no mesmo dia não avisa', (select count(*) from privado.avisos_da_equipe) = 0);
delete from privado.lista_de_espera where telefone = '00900000371';
select pg_temp.confere('sair da lista não avisa', (select count(*) from privado.avisos_da_equipe) = 0);

select pg_temp.aceita('sem preferência, num serviço que os dois fazem', 'service_role', null,
  pg_temp.esperar('[{"servico_id": 1}]', 'null', pg_temp.lido('d')::date, '00900000372'));
select pg_temp.confere('sem preferência, os dois que fazem o serviço recebem, sem "com"',
  pg_temp.avisos_da_equipe(1) = jsonb_build_array(jsonb_build_object('titulo', 'Lista de espera',
    'corpo', pg_temp.dia_curto(pg_temp.lido('d')::date) || ' · ' || pg_temp.lido('servico_1'),
    'url', '/salao?data=' || pg_temp.lido('d') || '&espera=1'))
  and pg_temp.avisos_da_equipe(2) = pg_temp.avisos_da_equipe(1),
  pg_temp.avisos_da_equipe(1)::text || ' / ' || pg_temp.avisos_da_equipe(2)::text);
select pg_temp.limpar();

select pg_temp.aceita('sem preferência, num serviço que só a Ana faz', 'service_role', null,
  pg_temp.esperar('[{"servico_id": ' || pg_temp.lido('so_da_ana') || '}]', 'null', pg_temp.lido('d')::date, '00900000373'));
select pg_temp.confere('só a Ana recebe; o dono, que não faz o serviço, não',
  jsonb_array_length(pg_temp.avisos_da_equipe(2)) = 1 and pg_temp.avisos_da_equipe(1) = '[]'::jsonb
  and pg_temp.avisos_da_equipe(2) -> 0 ->> 'corpo' = pg_temp.dia_curto(pg_temp.lido('d')::date) || ' · Só da Ana Exemplo',
  pg_temp.avisos_da_equipe(1)::text || ' / ' || pg_temp.avisos_da_equipe(2)::text);
select pg_temp.limpar();

update public.salao set avisar_dono_de_todos = true where id = '00000000-0000-4000-8000-000000000001';
select pg_temp.aceita('com "todos" ligado, o cliente entra na lista com a Ana', 'service_role', null,
  pg_temp.esperar('[{"servico_id": 1}]', '2', pg_temp.lido('d')::date + 1, '00900000374'));
select pg_temp.confere('com "todos" ligado, o dono recebe a cópia com todos=1',
  pg_temp.avisos_da_equipe(1) = jsonb_build_array(jsonb_build_object('titulo', 'Lista de espera',
    'corpo', pg_temp.dia_curto(pg_temp.lido('d')::date + 1) || ' · ' || pg_temp.lido('servico_1') || ' · com Ana Souza',
    'url', '/salao?data=' || to_char(pg_temp.lido('d')::date + 1, 'YYYY-MM-DD') || '&todos=1&espera=1'))
  and jsonb_array_length(pg_temp.avisos_da_equipe(2)) = 1,
  pg_temp.avisos_da_equipe(1)::text);
select pg_temp.limpar();
select pg_temp.aceita('com "todos" ligado, o cliente entra na lista com o dono', 'service_role', null,
  pg_temp.esperar('[{"servico_id": 1}]', '1', pg_temp.lido('d')::date + 1, '00900000375'));
select pg_temp.confere('o dono escolhido recebe um aviso só, o da agenda dele',
  pg_temp.avisos_da_equipe(1) = jsonb_build_array(jsonb_build_object('titulo', 'Lista de espera',
    'corpo', pg_temp.dia_curto(pg_temp.lido('d')::date + 1) || ' · ' || pg_temp.lido('servico_1') || ' · com Roberto Silva',
    'url', '/salao?data=' || to_char(pg_temp.lido('d')::date + 1, 'YYYY-MM-DD') || '&espera=1'))
  and pg_temp.avisos_da_equipe(2) = '[]'::jsonb,
  pg_temp.avisos_da_equipe(1)::text);
select pg_temp.limpar();
update public.salao set avisar_dono_de_todos = false where id = '00000000-0000-4000-8000-000000000001';

update public.profissionais set ativo = false where id = 2;
insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
values ('00000000-0000-4000-8000-000000000001', 2, 'a0000000-0000-4000-8000-000000000372', pg_temp.endpoint('equipe-desativada'), 'B' || repeat('A', 86), repeat('a', 22));
insert into privado.lista_de_espera (salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash)
values ('00000000-0000-4000-8000-000000000001', pg_temp.lido('d')::date, 2, '[{"servico_id": 1}]', 'qualquer', 'Cliente Espera Exemplo', '00900000376', extensions.digest('espera-desativada', 'sha256'));
select pg_temp.confere('profissional desativado não recebe', (select count(*) from privado.avisos_da_equipe) = 0);
update public.profissionais set ativo = true where id = 2;
delete from privado.aparelhos_da_equipe where endpoint = pg_temp.endpoint('equipe-desativada');
insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
values ('00000000-0000-4000-8000-000000000001', 2, 'a0000000-0000-4000-8000-000000000372', pg_temp.endpoint('equipe-2'), 'B' || repeat('A', 86), repeat('a', 22))
on conflict (endpoint) do nothing;

insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
select '00000000-0000-4000-8000-000000000001', a.id, 'Teste', 'Teste', '/salao?data=2026-12-10'
from privado.aparelhos_da_equipe a, generate_series(1, 300) where a.endpoint = pg_temp.endpoint('equipe-1');
select pg_temp.aceita('com 300 avisos na última hora, o cliente ainda entra na lista', 'service_role', null,
  pg_temp.esperar('[{"servico_id": 1}]', '2', pg_temp.lido('d')::date, '00900000377'));
select pg_temp.confere('com 300 avisos na última hora, a espera não gera aviso novo', (select count(*) from privado.avisos_da_equipe) = 300);
select pg_temp.limpar();


select pg_temp.confere('--- CLIENTE: REMARCAR E CANCELAR', true);

select pg_temp.guarde('a1', pg_temp.agendar(1, '00900000381', pg_temp.as_hora(pg_temp.lido('dc')::date, '09:00'))::text);
select pg_temp.confere('--- preparo: agendou pela vitrine', pg_temp.lido('a1')::jsonb ->> 'codigo' is not null, pg_temp.lido('a1'));
select pg_temp.confere('--- preparo: liga o lembrete em dois aparelhos',
  (pg_temp.ligar_lembrete(pg_temp.lido('a1')::jsonb, 'cliente-1') ->> 'ok')::boolean
  and (pg_temp.ligar_lembrete(pg_temp.lido('a1')::jsonb, 'cliente-2') ->> 'ok')::boolean);
select pg_temp.confere('agendar pela vitrine não avisa o cliente', pg_temp.fila_do_cliente() = '[]'::jsonb);

select pg_temp.aceita('o dono remarca para as 11:00', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select public.salao_remarcar_agendamento(%s, %L, 1, false, true)$c$, pg_temp.id_de('a1'),
    pg_temp.as_hora(pg_temp.lido('dc')::date, '11:00')));
select pg_temp.confere('remarcar pela equipe põe um aviso por aparelho do cliente',
  pg_temp.fila_do_cliente() = '[{"tipo": "remarcado", "endpoint": "cliente-1", "quantos": 1}, {"tipo": "remarcado", "endpoint": "cliente-2", "quantos": 1}]'::jsonb,
  pg_temp.fila_do_cliente()::text);
select pg_temp.guarde('enviar', pg_temp.enviar_do_cliente()::text);
select pg_temp.confere('o envio traz título, texto com o novo horário e o link do salão',
  (pg_temp.lido('enviar')::jsonb -> 0) - 'id' = jsonb_build_object(
    'endpoint', pg_temp.endpoint('cliente-1'), 'p256dh', 'B' || repeat('A', 86), 'auth', repeat('a', 22), 'slug', 'salao-exemplo',
    'titulo', 'Horário remarcado',
    'corpo', 'Seu horário no ' || pg_temp.lido('salao_nome') || ' mudou para ' || pg_temp.quando(pg_temp.as_hora(pg_temp.lido('dc')::date, '11:00')) || '.'),
  pg_temp.lido('enviar'));
select pg_temp.confere('o envio não leva nome nem celular do cliente',
  pg_temp.lido('enviar') !~* 'Cliente Aviso|00900000381' and jsonb_array_length(pg_temp.lido('enviar')::jsonb) = 2);
select pg_temp.confere('logo depois, os mesmos avisos não são pegos de novo', pg_temp.enviar_do_cliente() = '[]'::jsonb);
update privado.avisos_do_cliente set pego_em = now() - interval '3 minutes';
select pg_temp.confere('depois de 2 minutos sem confirmação, voltam para a fila', jsonb_array_length(pg_temp.enviar_do_cliente()) = 2);
select pg_temp.confere('o lembrete continua ligado depois de remarcar',
  (select count(*) from privado.lembretes where agendamento_id = pg_temp.id_de('a1')::bigint) = 2);
select pg_temp.igual('marcar o enviado apaga o aviso dele', 'service_role', null,
  format($c$select public.marcar_avisos_do_cliente(array[%s]::bigint[], array[]::text[])$c$,
    (select id from privado.avisos_do_cliente where endpoint = pg_temp.endpoint('cliente-1'))),
  '{"enviados": 1, "lembretes_apagados": 0}');
select pg_temp.igual('aparelho recusado (404/410) apaga o aviso e os lembretes dele', 'service_role', null,
  format($c$select public.marcar_avisos_do_cliente(array[]::bigint[], array[%L])$c$, pg_temp.endpoint('cliente-2')),
  '{"enviados": 0, "lembretes_apagados": 1}');
select pg_temp.confere('sobrou só o lembrete do aparelho que funciona',
  (select array_agg(endpoint) from privado.lembretes where agendamento_id = pg_temp.id_de('a1')::bigint) = array[pg_temp.endpoint('cliente-1')]
  and pg_temp.fila_do_cliente() = '[]'::jsonb);

select pg_temp.aceita('o dono troca só o profissional, na mesma hora', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select public.salao_remarcar_agendamento(%s, %L, 2, false, true)$c$, pg_temp.id_de('a1'),
    pg_temp.as_hora(pg_temp.lido('dc')::date, '11:00')));
select pg_temp.confere('trocar só o profissional não avisa o cliente', pg_temp.fila_do_cliente() = '[]'::jsonb, pg_temp.fila_do_cliente()::text);

select pg_temp.aceita('o próprio cliente remarca pelo código', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, 2)$c$, pg_temp.id_de('a1'), pg_temp.lido('a1')::jsonb ->> 'codigo',
    pg_temp.as_hora(pg_temp.lido('dc')::date, '11:30')));
select pg_temp.confere('o cliente remarcando sozinho não recebe aviso', pg_temp.fila_do_cliente() = '[]'::jsonb, pg_temp.fila_do_cliente()::text);

select pg_temp.aceita('a Ana cancela o atendimento dela', 'authenticated', 'a0000000-0000-4000-8000-000000000372',
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'cancelado', null, null)::text)$c$, pg_temp.id_de('a1')));
select pg_temp.confere('o cancelamento avisa mesmo com o lembrete apagado na mesma hora',
  pg_temp.fila_do_cliente() = '[{"tipo": "cancelado", "endpoint": "cliente-1", "quantos": 1}]'::jsonb
  and not exists (select 1 from privado.lembretes where agendamento_id = pg_temp.id_de('a1')::bigint),
  pg_temp.fila_do_cliente()::text);
select pg_temp.confere('o texto do cancelamento traz o horário que foi cancelado',
  pg_temp.enviar_do_cliente() -> 0 ->> 'corpo'
    = 'Seu horário no ' || pg_temp.lido('salao_nome') || ' de ' || pg_temp.quando(pg_temp.as_hora(pg_temp.lido('dc')::date, '11:30')) || ' foi cancelado.');
select pg_temp.limpar();

select pg_temp.guarde('a2', pg_temp.agendar(1, '00900000382', pg_temp.as_hora(pg_temp.lido('dc')::date, '10:00'))::text);
select pg_temp.aceita('o dono cancela um agendamento sem lembrete', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'cancelado', null, null)::text)$c$, pg_temp.id_de('a2')));
select pg_temp.confere('sem lembrete ligado, nada vai para a fila', pg_temp.fila_do_cliente() = '[]'::jsonb);

select pg_temp.guarde('a3', pg_temp.agendar(1, '00900000383', pg_temp.as_hora(pg_temp.lido('dc')::date, '10:00'))::text);
select pg_temp.confere('--- preparo: lembrete do terceiro agendamento', (pg_temp.ligar_lembrete(pg_temp.lido('a3')::jsonb, 'cliente-3') ->> 'ok')::boolean);
select pg_temp.aceita('o próprio cliente cancela pelo código', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, %L)$c$, pg_temp.id_de('a3'), pg_temp.lido('a3')::jsonb ->> 'codigo'));
select pg_temp.confere('o cliente cancelando sozinho não recebe aviso', pg_temp.fila_do_cliente() = '[]'::jsonb);

select pg_temp.guarde('a4', pg_temp.agendar(1, '00900000384', pg_temp.as_hora(pg_temp.lido('dc')::date, '10:00'))::text);
select pg_temp.confere('--- preparo: lembrete do quarto agendamento', (pg_temp.ligar_lembrete(pg_temp.lido('a4')::jsonb, 'cliente-4') ->> 'ok')::boolean);
update public.agendamentos set status = 'cancelado' where id = pg_temp.id_de('a4')::bigint;
select pg_temp.confere('mudar pelo SQL Editor, sem ninguém da equipe logado, não avisa', pg_temp.fila_do_cliente() = '[]'::jsonb);

with a as (
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento)
  values ('00000000-0000-4000-8000-000000000001', 1, 1, (current_date - 1 + time '05:00') at time zone 'America/Sao_Paulo', (current_date - 1 + time '05:30') at time zone 'America/Sao_Paulo', 'agendado', 'salao')
  returning id, salao_id
)
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
select a.salao_id, a.id, pg_temp.endpoint('cliente-passado'), 'B' || repeat('A', 86), repeat('a', 22), now() - interval '2 days' from a;
select pg_temp.aceita('o dono cancela um horário que já passou', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'cancelado', null, null)::text)$c$,
    (select l.agendamento_id from privado.lembretes l where l.endpoint = pg_temp.endpoint('cliente-passado'))));
select pg_temp.confere('horário que já passou não avisa', pg_temp.fila_do_cliente() = '[]'::jsonb, pg_temp.fila_do_cliente()::text);


select pg_temp.confere('--- CLIENTE: ESTE E OS PRÓXIMOS', true);

select pg_temp.guarde('s1', pg_temp.agendar(1, '00900000385', pg_temp.as_hora(pg_temp.lido('dc')::date, '14:00'))::text);
select pg_temp.confere('--- preparo: lembrete do primeiro da série', (pg_temp.ligar_lembrete(pg_temp.lido('s1')::jsonb, 'cliente-serie') ->> 'ok')::boolean);
select pg_temp.aceita('o dono repete o agendamento 3 vezes', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select public.repetir_agendamento(%s, '{"frequencia": "semanal", "vezes": 3}', true)$c$, pg_temp.id_de('s1')));
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
select a.salao_id, a.id, pg_temp.endpoint('cliente-serie'), 'B' || repeat('A', 86), repeat('a', 22), now()
from public.agendamentos a
where a.serie_id = (select serie_id from public.agendamentos where id = pg_temp.id_de('s1')::bigint)
  and a.id <> pg_temp.id_de('s1')::bigint;
select pg_temp.confere('--- preparo: a série tem 3 agendamentos com lembrete no mesmo aparelho',
  (select count(*) from privado.lembretes where endpoint = pg_temp.endpoint('cliente-serie')) = 3);
select pg_temp.confere('repetir não avisa o cliente', pg_temp.fila_do_cliente() = '[]'::jsonb);

select pg_temp.aceita('o dono remarca este e os próximos uma hora depois', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select public.salao_remarcar_agendamento(%s, %L, 1, true, true)$c$, pg_temp.id_de('s1'),
    pg_temp.as_hora(pg_temp.lido('dc')::date, '15:00')));
select pg_temp.confere('remarcar a série gera um aviso só, com os 3',
  pg_temp.fila_do_cliente() = '[{"tipo": "remarcado", "endpoint": "cliente-serie", "quantos": 3}]'::jsonb, pg_temp.fila_do_cliente()::text);
select pg_temp.confere('o texto diz quantos mudaram e o primeiro horário novo',
  pg_temp.enviar_do_cliente() -> 0 ->> 'corpo'
    = 'Seus 3 horários no ' || pg_temp.lido('salao_nome') || ' mudaram. O primeiro agora é ' || pg_temp.quando(pg_temp.as_hora(pg_temp.lido('dc')::date, '15:00')) || '.');
select pg_temp.limpar();

select pg_temp.aceita('o dono cancela este e os próximos', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select to_jsonb(public.cancelar_este_e_os_proximos(%s))$c$, pg_temp.id_de('s1')));
select pg_temp.confere('cancelar a série gera um aviso só, com os 3',
  pg_temp.fila_do_cliente() = '[{"tipo": "cancelado", "endpoint": "cliente-serie", "quantos": 3}]'::jsonb, pg_temp.fila_do_cliente()::text);
select pg_temp.confere('o texto diz quantos foram cancelados a partir de quando',
  pg_temp.enviar_do_cliente() -> 0 ->> 'corpo'
    = 'Seus 3 horários no ' || pg_temp.lido('salao_nome') || ' a partir de ' || pg_temp.quando(pg_temp.as_hora(pg_temp.lido('dc')::date, '15:00')) || ' foram cancelados.');
select pg_temp.limpar();


select pg_temp.confere('--- CLIENTE: LIMITES', true);

select pg_temp.guarde('a5', pg_temp.agendar(1, '00900000386', pg_temp.as_hora(pg_temp.lido('dc')::date, '16:00'))::text);
select pg_temp.confere('--- preparo: lembrete do quinto agendamento', (pg_temp.ligar_lembrete(pg_temp.lido('a5')::jsonb, 'cliente-5') ->> 'ok')::boolean);
insert into privado.avisos_do_cliente (salao_id, lote, tipo, endpoint, p256dh, auth, agendamentos, primeiro_inicio)
select '00000000-0000-4000-8000-000000000001', 'lote-' || i, 'cancelado', pg_temp.endpoint('limite'), 'B' || repeat('A', 86), repeat('a', 22), array[1]::bigint[], now() + interval '1 day'
from generate_series(1, 300) i;
select pg_temp.aceita('com 300 avisos na última hora, o dono ainda remarca', 'authenticated', 'a0000000-0000-4000-8000-000000000371',
  format($c$select public.salao_remarcar_agendamento(%s, %L, 1, false, true)$c$, pg_temp.id_de('a5'),
    pg_temp.as_hora(pg_temp.lido('dc')::date, '16:30')));
select pg_temp.confere('com 300 avisos na última hora, não entra aviso novo',
  (select count(*) from privado.avisos_do_cliente) = 300 and not exists (select 1 from privado.avisos_do_cliente where endpoint = pg_temp.endpoint('cliente-5')));
select pg_temp.limpar();

insert into privado.avisos_do_cliente (salao_id, lote, tipo, endpoint, p256dh, auth, agendamentos, primeiro_inicio, criado_em, tentativas)
values
  ('00000000-0000-4000-8000-000000000001', 'velho', 'cancelado', pg_temp.endpoint('velho'), 'B' || repeat('A', 86), repeat('a', 22), array[1]::bigint[], now() + interval '1 day', now() - interval '25 hours', 0),
  ('00000000-0000-4000-8000-000000000001', 'tentou', 'cancelado', pg_temp.endpoint('tentou'), 'B' || repeat('A', 86), repeat('a', 22), array[1]::bigint[], now() + interval '1 day', now(), 3);
select pg_temp.confere('aviso de mais de 1 dia ou com 3 tentativas é descartado',
  pg_temp.enviar_do_cliente() = '[]'::jsonb and pg_temp.fila_do_cliente() = '[]'::jsonb);
select pg_temp.recusa('a fila do cliente recusa endereço que não é de serviço de push', current_user, null,
  $c$insert into privado.avisos_do_cliente (salao_id, lote, tipo, endpoint, p256dh, auth, agendamentos, primeiro_inicio) values ('00000000-0000-4000-8000-000000000001', 'x', 'cancelado', 'https://exemplo.com/push', 'B' || repeat('A', 86), repeat('a', 22), array[1]::bigint[], now())$c$,
  'endpoint_de_servico_de_push');


select pg_temp.confere('--- SALÃO B', true);
select pg_temp.confere('nenhum aviso foi para aparelho de outro salão',
  not exists (select 1 from privado.avisos_da_equipe f join privado.aparelhos_da_equipe a on a.id = f.aparelho_id where a.salao_id <> '00000000-0000-4000-8000-000000000001'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
