begin;

create temp table resultados (n serial, resultado text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.claims(p_conta uuid) returns jsonb
language sql as $$
  select case when p_conta is null then null else jsonb_build_object('sub', p_conta, 'role', 'authenticated') end
$$;

create function pg_temp.rodar(p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  v_resultado jsonb;
begin
  begin
    perform set_config('request.jwt.claims', coalesce(p_claims::text, ''), true);
    execute format('set local role %I', p_papel);
    execute p_comando into v_resultado;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.igual(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_esperado jsonb) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r -> 'resultado' = p_esperado,
    coalesce(r ->> 'erro', (r -> 'resultado')::text));
end;
$$;

create function pg_temp.recusa(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_erro text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, not (r ->> 'ok')::boolean and r ->> 'erro' like '%' || p_erro || '%',
    coalesce(r ->> 'erro', 'foi aceito: ' || (r -> 'resultado')::text));
end;
$$;

create function pg_temp.salao(p_slug text) returns uuid
language sql as $$
  select id from public.salao where slug = p_slug
$$;

create function pg_temp.nome_curto(p_slug text) returns text
language sql as $$
  select nome_curto from public.salao where slug = p_slug
$$;

create function pg_temp.app(p_slug text) returns text
language sql as $$
  select format('select public.app_do_salao(%L)', p_slug)
$$;

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a5500000-0000-4000-8000-000000000001', 'dono.a55@exemplo.com', now(), now(), now(), now()),
  ('a5500000-0000-4000-8000-000000000002', 'ana.a55@exemplo.com', now(), now(), now(), now()),
  ('a5500000-0000-4000-8000-000000000003', 'dono.b55@exemplo.com', now(), now(), now(), now());


select pg_temp.confere('--- NOME CURTO', true);

select pg_temp.confere('criar_salao cria os salões de exemplo',
  (privado.criar_salao('Salão Exemplo 55', 'exemplo-a55-teste', 'Dono Exemplo 55', 'dono.a55@exemplo.com') ->> 'slug') = 'exemplo-a55-teste'
  and (privado.criar_salao('Exemplo B 55', 'exemplo-b55-teste', 'Dono B Exemplo 55', 'dono.b55@exemplo.com') ->> 'slug') = 'exemplo-b55-teste');

insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.salao('exemplo-a55-teste'), 'a5500000-0000-4000-8000-000000000002', 'Ana Exemplo 55', 'profissional', true);

select pg_temp.confere('a coluna nome_curto existe e não aceita vazio',
  exists (select 1 from information_schema.columns
          where table_schema = 'public' and table_name = 'salao' and column_name = 'nome_curto' and is_nullable = 'NO'));
select pg_temp.confere('todos os salões têm um nome curto válido',
  not exists (select 1 from public.salao s
              where char_length(s.nome_curto) not between 1 and 15 or s.nome_curto <> btrim(s.nome_curto) or s.nome_curto ~ '[[:cntrl:]]'));
select pg_temp.confere('nome até 15 letras vira o nome curto inteiro',
  pg_temp.nome_curto('exemplo-b55-teste') = 'Exemplo B 55', pg_temp.nome_curto('exemplo-b55-teste'));
select pg_temp.confere('nome com mais de 15 letras vira a primeira palavra',
  pg_temp.nome_curto('exemplo-a55-teste') = 'Salão', pg_temp.nome_curto('exemplo-a55-teste'));
select pg_temp.confere('primeira palavra longa é cortada em 15 letras',
  privado.nome_curto_padrao('Barbeariaexemplomuitolonga Centro') = 'Barbeariaexempl');
select pg_temp.confere('espaços, tabulação e quebra de linha viram um espaço só, sem sobra nas pontas',
  privado.nome_curto_padrao(E'  Salão\t\tB \n 55  ') = 'Salão B 55', privado.nome_curto_padrao(E'  Salão\t\tB \n 55  '));
select pg_temp.confere('15 letras exatas ficam inteiras',
  privado.nome_curto_padrao('Exemplo Quinze!') = 'Exemplo Quinze!');

insert into public.salao (slug, nome) values ('exemplo-c55-teste', 'Exemplo C 55');
select pg_temp.confere('salão inserido sem nome curto ganha o nome curto pelo gatilho',
  pg_temp.nome_curto('exemplo-c55-teste') = 'Exemplo C 55');
insert into public.salao (slug, nome, nome_curto) values ('exemplo-d55-teste', 'Exemplo D 55', 'Dê');
select pg_temp.confere('salão inserido com nome curto fica com o que veio',
  pg_temp.nome_curto('exemplo-d55-teste') = 'Dê');

select pg_temp.recusa('nome curto vazio é recusado', 'postgres', null,
  $c$update public.salao set nome_curto = '' where slug = 'exemplo-c55-teste' returning '1'::jsonb$c$, 'salao_nome_curto_valido');
select pg_temp.recusa('nome curto com 16 letras é recusado', 'postgres', null,
  $c$update public.salao set nome_curto = repeat('a', 16) where slug = 'exemplo-c55-teste' returning '1'::jsonb$c$, 'salao_nome_curto_valido');
select pg_temp.recusa('nome curto com espaço na ponta é recusado', 'postgres', null,
  $c$update public.salao set nome_curto = ' Exemplo' where slug = 'exemplo-c55-teste' returning '1'::jsonb$c$, 'salao_nome_curto_valido');
select pg_temp.recusa('nome curto com caractere de controle é recusado', 'postgres', null,
  $c$update public.salao set nome_curto = E'Exem\nplo' where slug = 'exemplo-c55-teste' returning '1'::jsonb$c$, 'salao_nome_curto_valido');
select pg_temp.recusa('nome curto nulo é recusado', 'postgres', null,
  $c$update public.salao set nome_curto = null where slug = 'exemplo-c55-teste' returning '1'::jsonb$c$, 'nome_curto');
select pg_temp.igual('nome curto com 1 e com 15 letras é aceito', 'postgres', null,
  $c$with a as (update public.salao set nome_curto = 'E' where slug = 'exemplo-c55-teste' returning 1),
          b as (update public.salao set nome_curto = repeat('b', 15) where slug = 'exemplo-d55-teste' returning 1)
     select to_jsonb((select count(*) from a) + (select count(*) from b))$c$,
  '2');


select pg_temp.confere('--- QUEM GRAVA O NOME CURTO', true);

select pg_temp.igual('o dono grava o nome curto do próprio salão', 'authenticated', pg_temp.claims('a5500000-0000-4000-8000-000000000001'),
  $c$with m as (update public.salao set nome_curto = 'Exemplo Novo' where slug = 'exemplo-a55-teste' returning nome_curto) select to_jsonb(nome_curto) from m$c$,
  '"Exemplo Novo"');
select pg_temp.recusa('o dono não grava nome curto fora do limite', 'authenticated', pg_temp.claims('a5500000-0000-4000-8000-000000000001'),
  $c$update public.salao set nome_curto = repeat('a', 16) where slug = 'exemplo-a55-teste' returning '1'::jsonb$c$, 'salao_nome_curto_valido');
select pg_temp.igual('o dono não grava o nome curto de outro salão', 'authenticated', pg_temp.claims('a5500000-0000-4000-8000-000000000001'),
  $c$with m as (update public.salao set nome_curto = 'Invadido' where slug = 'exemplo-b55-teste' returning 1) select to_jsonb(count(*)) from m$c$,
  '0');
select pg_temp.igual('o profissional não grava o nome curto', 'authenticated', pg_temp.claims('a5500000-0000-4000-8000-000000000002'),
  $c$with m as (update public.salao set nome_curto = 'Invadido' where slug = 'exemplo-a55-teste' returning 1) select to_jsonb(count(*)) from m$c$,
  '0');
select pg_temp.igual('o profissional lê o nome curto do salão', 'authenticated', pg_temp.claims('a5500000-0000-4000-8000-000000000002'),
  $c$select to_jsonb(nome_curto) from public.salao where slug = 'exemplo-a55-teste'$c$,
  '"Exemplo Novo"');
select pg_temp.recusa('o visitante não grava o nome curto', 'anon', null,
  $c$update public.salao set nome_curto = 'Invadido' where slug = 'exemplo-a55-teste' returning '1'::jsonb$c$, 'permission denied');
select pg_temp.confere('os salões de outro dono ficaram como estavam',
  pg_temp.nome_curto('exemplo-b55-teste') = 'Exemplo B 55');


select pg_temp.confere('--- APP DO SALÃO', true);

select pg_temp.igual('o visitante recebe só o nome e o nome curto do salão', 'anon', null,
  pg_temp.app('exemplo-a55-teste'), '{"nome": "Salão Exemplo 55", "nome_curto": "Exemplo Novo"}');
select pg_temp.igual('quem está logado também recebe', 'authenticated', pg_temp.claims('a5500000-0000-4000-8000-000000000003'),
  pg_temp.app('exemplo-a55-teste'), '{"nome": "Salão Exemplo 55", "nome_curto": "Exemplo Novo"}');
select pg_temp.igual('link que não existe dá vazio', 'anon', null, pg_temp.app('exemplo-z55-teste'), 'null');
select pg_temp.igual('link vazio dá vazio', 'anon', null, 'select public.app_do_salao(null)', 'null');
select pg_temp.igual('link com maiúscula dá vazio', 'anon', null, pg_temp.app('Exemplo-a55-teste'), 'null');
select pg_temp.igual('link com espaço dá vazio', 'anon', null, pg_temp.app('exemplo-a55-teste '), 'null');
select pg_temp.igual('link com barra dá vazio', 'anon', null, pg_temp.app('../exemplo-a55-teste'), 'null');
select pg_temp.igual('link com coringa dá vazio', 'anon', null, pg_temp.app('exemplo-a55-%'), 'null');
select pg_temp.igual('link reservado dá vazio', 'anon', null, pg_temp.app('admin'), 'null');
select pg_temp.igual('link longo demais dá vazio', 'anon', null, pg_temp.app(repeat('a', 61)), 'null');
select pg_temp.igual('começo de um link não acha o salão', 'anon', null, pg_temp.app('exemplo-a55'), 'null');

insert into public.salao (slug, nome) values ('salao-a55-teste', 'Exemplo Salao 55');
select pg_temp.igual('link que começa com salao dá vazio, mesmo existindo', 'anon', null, pg_temp.app('salao-a55-teste'), 'null');
delete from public.salao where slug = 'salao-a55-teste';

update privado.assinaturas set status = 'ativa', vencimento = current_date - 40, dia_do_vencimento = extract(day from current_date - 40)
where salao_id = pg_temp.salao('exemplo-a55-teste');
update privado.bloqueio_das_assinaturas set bloqueio_ligado = true;
select pg_temp.confere('o salão de exemplo está com a vitrine na fase de fechada pela assinatura',
  privado.situacao_do_salao(pg_temp.salao('exemplo-a55-teste'), now()) ->> 'fase' = 'vitrine_fechada',
  privado.situacao_do_salao(pg_temp.salao('exemplo-a55-teste'), now())::text);
select pg_temp.igual('salão com assinatura atrasada e bloqueio ligado continua com o app', 'anon', null,
  pg_temp.app('exemplo-a55-teste'), '{"nome": "Salão Exemplo 55", "nome_curto": "Exemplo Novo"}');
update privado.assinaturas set status = 'isenta' where salao_id = pg_temp.salao('exemplo-a55-teste');
select pg_temp.igual('salão isento continua com o app', 'anon', null,
  pg_temp.app('exemplo-a55-teste'), '{"nome": "Salão Exemplo 55", "nome_curto": "Exemplo Novo"}');
update privado.bloqueio_das_assinaturas set bloqueio_ligado = false;

select pg_temp.confere('salão apagado deixa de ter app',
  (privado.apagar_salao_novo('exemplo-b55-teste') ->> 'apagado') = 'exemplo-b55-teste');
select pg_temp.igual('o link do salão apagado dá vazio', 'anon', null, pg_temp.app('exemplo-b55-teste'), 'null');


select pg_temp.confere('--- PERMISSÕES', true);

select pg_temp.confere('app_do_salao: só anon e authenticated executam, nunca public nem service_role',
  has_function_privilege('anon', 'public.app_do_salao(text)', 'execute')
  and has_function_privilege('authenticated', 'public.app_do_salao(text)', 'execute')
  and not has_function_privilege('service_role', 'public.app_do_salao(text)', 'execute')
  and not exists (select 1 from aclexplode((select proacl from pg_proc where oid = 'public.app_do_salao(text)'::regprocedure)) a where a.grantee = 0));
select pg_temp.confere('app_do_salao é security definer, stable e com search_path vazio',
  (select p.prosecdef and p.provolatile = 's' and p.proconfig = array['search_path=""']
   from pg_proc p where p.oid = 'public.app_do_salao(text)'::regprocedure));
select pg_temp.confere('as funções de apoio não são executadas por ninguém da API',
  not exists (
    select 1 from unnest(array['privado.nome_curto_padrao(text)', 'privado.preencher_nome_curto()']) f,
      unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, f::regprocedure, 'execute')));
select pg_temp.confere('authenticated grava o nome curto e anon não',
  has_column_privilege('authenticated', 'public.salao', 'nome_curto', 'update')
  and not has_column_privilege('anon', 'public.salao', 'nome_curto', 'update')
  and not has_column_privilege('anon', 'public.salao', 'nome_curto', 'select'));
select pg_temp.confere('o gatilho do nome curto está no salão, antes do insert',
  exists (select 1 from pg_trigger t where t.tgrelid = 'public.salao'::regclass and t.tgname = 'preencher_nome_curto' and not t.tgisinternal));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
