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

create function pg_temp.entrar(p_slug text, p_telefone text, p_data date) returns text
language sql as $$
  select format(
    $c$select public.entrar_na_lista_de_espera(%L, '[{"servico_id": 1}]', null, %L::date, 'qualquer', 'Cliente Espera Exemplo', %L)$c$,
    p_slug, p_data, p_telefone)
$$;

create function pg_temp.na_lista(p_salao uuid) returns bigint
language sql as $$
  select count(*) from privado.lista_de_espera e where e.salao_id = p_salao
$$;

create function pg_temp.lista_ligada(p_salao uuid) returns boolean
language sql as $$
  select s.oferecer_lista_de_espera from public.salao s where s.id = p_salao
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000391', 'roberto39@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000392', 'ana39@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000393', 'bia39@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000391', 'a0000000-0000-4000-8000-000000000392');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000391', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000392', papel = 'profissional', ativo = true where id = 2;
update public.salao set fuso_horario = 'America/Sao_Paulo' where id = '00000000-0000-4000-8000-000000000001';
delete from privado.lista_de_espera;
delete from privado.envios_da_vitrine;
delete from privado.aparelhos_da_equipe;
delete from privado.avisos_da_equipe;
insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
select p.salao_id, p.id, p.user_id, 'https://fcm.googleapis.com/fcm/send/teste39-equipe-' || p.id, 'B' || repeat('A', 86), repeat('a', 22)
from public.profissionais p where p.id in (1, 2);

insert into public.salao (slug, nome) values ('salao-b-teste-trinta-e-nove', 'Salão B Exemplo');
select pg_temp.guarde('salao_b', (select id::text from public.salao where slug = 'salao-b-teste-trinta-e-nove'));
insert into public.profissionais (salao_id, user_id, nome, papel)
values (pg_temp.lido('salao_b')::uuid, 'a0000000-0000-4000-8000-000000000393', 'Bia Exemplo', 'dono');
insert into public.categorias (salao_id, nome) values (pg_temp.lido('salao_b')::uuid, 'Cabelo B Exemplo');
insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
select pg_temp.lido('salao_b')::uuid, c.id, 'Corte B Exemplo', 30, 50 from public.categorias c where c.salao_id = pg_temp.lido('salao_b')::uuid;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
select pg_temp.lido('salao_b')::uuid, p.id, s.id
from public.profissionais p join public.servicos s on s.salao_id = p.salao_id
where p.salao_id = pg_temp.lido('salao_b')::uuid;
select pg_temp.guarde('servico_b', (select s.id::text from public.servicos s where s.salao_id = pg_temp.lido('salao_b')::uuid));
select pg_temp.guarde('dia', pg_temp.dia_util(2)::text);


select pg_temp.confere('--- OPÇÃO', true);

select pg_temp.confere('a opção nasce ligada em todos os salões',
  (select bool_and(s.oferecer_lista_de_espera) from public.salao s)
  and (select c.column_default = 'true' and c.is_nullable = 'NO' from information_schema.columns c
       where c.table_schema = 'public' and c.table_name = 'salao' and c.column_name = 'oferecer_lista_de_espera'));
select pg_temp.confere('a equipe lê a opção e só o login pode tentar mudar',
  has_column_privilege('authenticated', 'public.salao', 'oferecer_lista_de_espera', 'select')
  and has_column_privilege('authenticated', 'public.salao', 'oferecer_lista_de_espera', 'update')
  and not has_column_privilege('anon', 'public.salao', 'oferecer_lista_de_espera', 'update'));
select pg_temp.confere('a função do gatilho é fechada para todos da API e tem search_path vazio',
  (select bool_and(not has_function_privilege(r, 'privado.conferir_lista_de_espera_ligada()', 'execute'))
   from unnest(array['public', 'anon', 'authenticated', 'service_role']) r)
  and (select p.proconfig @> array['search_path=""'] from pg_proc p
       where p.oid = 'privado.conferir_lista_de_espera_ligada()'::regprocedure));
select pg_temp.confere('o gatilho roda antes de gravar na lista',
  exists (select 1 from pg_trigger t where t.tgname = 'conferir_lista_de_espera_ligada'
    and t.tgrelid = 'privado.lista_de_espera'::regclass and t.tgenabled = 'O'));

select pg_temp.aceita('a profissional tenta desligar', 'authenticated', 'a0000000-0000-4000-8000-000000000392',
  $c$update public.salao set oferecer_lista_de_espera = false where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('e a lista continua ligada', pg_temp.lista_ligada('00000000-0000-4000-8000-000000000001'));
select pg_temp.recusa('o visitante não muda a opção', 'anon', null,
  $c$update public.salao set oferecer_lista_de_espera = false where id = '00000000-0000-4000-8000-000000000001'$c$, 'permission denied');
select pg_temp.aceita('o dono B tenta desligar a lista do salão A', 'authenticated', 'a0000000-0000-4000-8000-000000000393',
  $c$update public.salao set oferecer_lista_de_espera = false where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('e a lista do salão A continua ligada', pg_temp.lista_ligada('00000000-0000-4000-8000-000000000001'));
select pg_temp.recusa('o dono não deixa a opção vazia', 'authenticated', 'a0000000-0000-4000-8000-000000000391',
  $c$update public.salao set oferecer_lista_de_espera = null where id = '00000000-0000-4000-8000-000000000001'$c$, 'null');
select pg_temp.igual('a equipe lê a opção', 'authenticated', 'a0000000-0000-4000-8000-000000000392',
  'select to_jsonb(oferecer_lista_de_espera) from public.salao', 'true');


select pg_temp.confere('--- LIGADA (COMO HOJE)', true);

select pg_temp.igual('a vitrine diz que a lista está ligada', 'anon', null,
  $c$select public.vitrine('salao-exemplo') -> 'salao' -> 'lista_de_espera'$c$, 'true');
select pg_temp.guarde('e1', (pg_temp.aceita('o cliente entra na lista', 'service_role', null,
  pg_temp.entrar('salao-exemplo', '00900000391', pg_temp.lido('dia')::date)))::text);
select pg_temp.guarde('e2', (pg_temp.aceita('outro cliente entra na lista', 'service_role', null,
  pg_temp.entrar('salao-exemplo', '00900000392', pg_temp.lido('dia')::date)))::text);
select pg_temp.confere('os dois estão na lista', pg_temp.na_lista('00000000-0000-4000-8000-000000000001') = 2);
select pg_temp.confere('a equipe recebeu o aviso da lista de espera',
  (select count(*) from privado.avisos_da_equipe f where f.salao_id = '00000000-0000-4000-8000-000000000001' and f.titulo = 'Lista de espera') > 0);
select pg_temp.guarde('avisos', (select count(*)::text from privado.avisos_da_equipe));


select pg_temp.confere('--- DESLIGADA', true);

select pg_temp.aceita('o dono desliga a lista de espera', 'authenticated', 'a0000000-0000-4000-8000-000000000391',
  $c$update public.salao set oferecer_lista_de_espera = false where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('a opção ficou desligada', not pg_temp.lista_ligada('00000000-0000-4000-8000-000000000001'));
select pg_temp.igual('a vitrine diz que a lista está desligada', 'anon', null,
  $c$select public.vitrine('salao-exemplo') -> 'salao' -> 'lista_de_espera'$c$, 'false');
select pg_temp.igual('a vitrine continua mostrando o WhatsApp do salão', 'anon', null,
  $c$select to_jsonb((public.vitrine('salao-exemplo') -> 'salao') ? 'whatsapp')$c$, 'true');
select pg_temp.igual('a vitrine do salão B continua com a lista ligada', 'anon', null,
  $c$select public.vitrine('salao-b-teste-trinta-e-nove') -> 'salao' -> 'lista_de_espera'$c$, 'true');

select pg_temp.recusa('um cliente novo não entra na lista', 'service_role', null,
  pg_temp.entrar('salao-exemplo', '00900000393', pg_temp.lido('dia')::date), 'lista_de_espera_desligada');
select pg_temp.recusa('nem em outro dia', 'service_role', null,
  pg_temp.entrar('salao-exemplo', '00900000393', pg_temp.lido('dia')::date + 7), 'lista_de_espera_desligada');
select pg_temp.guarde('hash_e1', (select encode(e.codigo_hash, 'hex') from privado.lista_de_espera e
  where e.id = (pg_temp.lido('e1')::jsonb ->> 'id')::bigint));
select pg_temp.recusa('quem já está na lista não entra de novo no mesmo dia', 'service_role', null,
  pg_temp.entrar('salao-exemplo', '00900000391', pg_temp.lido('dia')::date), 'lista_de_espera_desligada');
select pg_temp.confere('e o pedido antigo dele fica como estava',
  (select encode(e.codigo_hash, 'hex') from privado.lista_de_espera e where e.id = (pg_temp.lido('e1')::jsonb ->> 'id')::bigint)
    = pg_temp.lido('hash_e1'));
select pg_temp.guarde('envios', (select count(*)::text from privado.envios_da_vitrine));
select pg_temp.recusa('pela vitrine protegida também não entra', 'service_role', null,
  format($c$select public.esperar_pela_vitrine(%L, 'salao-exemplo', '[{"servico_id": 1}]', null, %L::date, 'qualquer', 'Cliente Espera Exemplo', '00900000394')$c$,
    repeat('a', 64), pg_temp.lido('dia')), 'lista_de_espera_desligada');
select pg_temp.confere('e a tentativa não conta no limite da vitrine',
  (select count(*) from privado.envios_da_vitrine) = pg_temp.lido('envios')::bigint);
select pg_temp.recusa('nem com a conta de serviço gravando direto', 'service_role', null,
  format($c$select public.entrar_na_lista_de_espera('salao-exemplo', '[{"servico_id": 1}]', 1, %L::date, 'manha', 'Cliente Espera Exemplo', '00900000395', 'https://fcm.googleapis.com/fcm/send/teste39', %L, %L)$c$,
    pg_temp.lido('dia'), repeat('B', 87), repeat('a', 22)), 'lista_de_espera_desligada');
select pg_temp.confere('ninguém novo entrou na lista', pg_temp.na_lista('00000000-0000-4000-8000-000000000001') = 2);
select pg_temp.confere('e a equipe não recebeu aviso de quem foi recusado',
  (select count(*) from privado.avisos_da_equipe) = pg_temp.lido('avisos')::bigint);

select pg_temp.aceita('no salão B, com a lista ligada, o cliente entra', 'service_role', null,
  format($c$select public.entrar_na_lista_de_espera('salao-b-teste-trinta-e-nove', %L::jsonb, null, %L::date, 'qualquer', 'Cliente Espera Exemplo', '00900000396')$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.lido('servico_b')::bigint)), pg_temp.lido('dia')));


select pg_temp.confere('--- QUEM JÁ ESTAVA NA LISTA', true);

select pg_temp.igual('o dono continua vendo os dois na lista do dia', 'authenticated', 'a0000000-0000-4000-8000-000000000391',
  format($c$select to_jsonb(array_agg(e ->> 'telefone' order by e ->> 'telefone')) from jsonb_array_elements(public.lista_de_espera_do_dia(%L::date)) e$c$,
    pg_temp.lido('dia')), '["00900000391", "00900000392"]');
select pg_temp.igual('a profissional também continua vendo', 'authenticated', 'a0000000-0000-4000-8000-000000000392',
  format($c$select to_jsonb(jsonb_array_length(public.lista_de_espera_do_dia(%L::date)))$c$, pg_temp.lido('dia')), '2');
select pg_temp.igual('o cliente continua vendo o pedido dele', 'anon', null,
  format($c$select to_jsonb(jsonb_array_length(public.minhas_esperas(array[%L])))$c$, pg_temp.lido('e1')::jsonb ->> 'codigo'), '1');
select pg_temp.igual('a equipe continua marcando quem avisou pelo WhatsApp', 'authenticated', 'a0000000-0000-4000-8000-000000000391',
  format($c$select to_jsonb(public.marcar_avisado_na_espera(%s))$c$, pg_temp.lido('e1')::jsonb ->> 'id'), 'true');
select pg_temp.igual('o cliente continua podendo sair da lista', 'anon', null,
  format($c$select to_jsonb(public.sair_da_lista_de_espera(%s, %L))$c$, pg_temp.lido('e2')::jsonb ->> 'id', pg_temp.lido('e2')::jsonb ->> 'codigo'), 'true');
select pg_temp.confere('e sai mesmo', pg_temp.na_lista('00000000-0000-4000-8000-000000000001') = 1);
select pg_temp.aceita('a busca dos avisos de vaga continua funcionando', 'service_role', null, 'select public.esperas_para_avisar()');


select pg_temp.confere('--- LIGADA DE NOVO', true);

select pg_temp.aceita('o dono liga a lista de novo', 'authenticated', 'a0000000-0000-4000-8000-000000000391',
  $c$update public.salao set oferecer_lista_de_espera = true where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.igual('a vitrine volta a oferecer a lista', 'anon', null,
  $c$select public.vitrine('salao-exemplo') -> 'salao' -> 'lista_de_espera'$c$, 'true');
select pg_temp.aceita('o cliente recusado antes agora entra', 'service_role', null,
  pg_temp.entrar('salao-exemplo', '00900000393', pg_temp.lido('dia')::date));
select pg_temp.aceita('e quem já estava pode atualizar o pedido', 'service_role', null,
  pg_temp.entrar('salao-exemplo', '00900000391', pg_temp.lido('dia')::date));
select pg_temp.confere('a lista do dia tem os dois', pg_temp.na_lista('00000000-0000-4000-8000-000000000001') = 2);


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
