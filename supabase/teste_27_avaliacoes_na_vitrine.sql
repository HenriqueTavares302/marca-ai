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



insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000002', 'ana@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002' where id = 2;
insert into public.profissionais (salao_id, nome, papel, ativo)
values ('00000000-0000-4000-8000-000000000001', 'Profissional Inativo Exemplo', 'profissional', false);
update public.salao set mostrar_avaliacoes = false where id = '00000000-0000-4000-8000-000000000001';
delete from public.avaliacoes where salao_id = '00000000-0000-4000-8000-000000000001';
update public.agendamentos set status = 'concluido', concluido_sozinho_em = null where id between 1 and 7;

create function pg_temp.avaliar(p_agendamento bigint, p_profissional bigint, p_nota integer, p_dias integer, p_comentario text default null) returns void
language sql as $$
  insert into public.avaliacoes (salao_id, agendamento_id, profissional_id, atendimento_em, nota, comentario)
  values ('00000000-0000-4000-8000-000000000001', p_agendamento, p_profissional, now() - make_interval(days => p_dias), p_nota, p_comentario)
$$;

create function pg_temp.inativo() returns bigint
language sql as $$
  select id from public.profissionais where salao_id = '00000000-0000-4000-8000-000000000001' and nome = 'Profissional Inativo Exemplo'
$$;

create function pg_temp.na_vitrine() returns text
language sql as $$
  select 'select public.vitrine(''salao-exemplo'') -> ''avaliacoes'''
$$;

create function pg_temp.ligada() returns boolean
language sql as $$
  select mostrar_avaliacoes from public.salao where id = '00000000-0000-4000-8000-000000000001'
$$;


select pg_temp.confere('a opção começa desligada', pg_temp.ligada() = false);
select pg_temp.igual('desligada e sem avaliações, a vitrine não mostra nada', 'anon', null, pg_temp.na_vitrine(), 'null'::jsonb);

select pg_temp.rodar('anon', null, $c$update public.salao set mostrar_avaliacoes = true$c$);
select pg_temp.confere('o visitante não liga a opção', pg_temp.ligada() = false);
select pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000002', $c$update public.salao set mostrar_avaliacoes = true$c$);
select pg_temp.confere('a profissional que não é dona não liga a opção', pg_temp.ligada() = false);

select pg_temp.avaliar(1, 1, 5, 3, 'Comentário de exemplo que não pode sair na vitrine.');
select pg_temp.avaliar(2, 2, 4, 10);
select pg_temp.avaliar(3, 1, 5, 40);
select pg_temp.avaliar(4, 2, 3, 100);
select pg_temp.avaliar(5, pg_temp.inativo(), 1, 5);
select pg_temp.avaliar(6, 1, 1, 400);

select pg_temp.igual('desligada, a vitrine não mostra mesmo com avaliações', 'anon', null, pg_temp.na_vitrine(), 'null'::jsonb);
select pg_temp.igual('o dono vê a prévia mesmo desligada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select public.avaliacoes_para_a_vitrine()', '{"total": 4, "soma": 17, "minimo": 5}'::jsonb);

select pg_temp.aceita('o dono liga a opção', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.salao set mostrar_avaliacoes = true where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('a opção ficou ligada', pg_temp.ligada() = true);

select pg_temp.igual('ligada com 4 avaliações, a vitrine não mostra nada', 'anon', null, pg_temp.na_vitrine(), 'null'::jsonb);

select pg_temp.avaliar(7, 2, 4, 200);

select pg_temp.igual('ligada com 5 avaliações, a vitrine mostra só o total e a soma', 'anon', null, pg_temp.na_vitrine(), '{"total": 5, "soma": 21}'::jsonb);
select pg_temp.igual('quem está logado vê o mesmo na vitrine', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.na_vitrine(), '{"total": 5, "soma": 21}'::jsonb);
select pg_temp.confere('a vitrine não manda comentário, nota por nota, nome nem data',
  (select public.vitrine('salao-exemplo')::text) not like '%Comentário de exemplo%'
  and (select count(*) from jsonb_object_keys(public.vitrine('salao-exemplo') -> 'avaliacoes')) = 2);

update public.profissionais set ativo = false where id = 2;
select pg_temp.igual('quando a profissional sai da equipe, as avaliações dela deixam de contar', 'anon', null, pg_temp.na_vitrine(), 'null'::jsonb);
update public.profissionais set ativo = true where id = 2;

update public.avaliacoes set atendimento_em = now() - interval '12 months' + interval '1 day' where agendamento_id = 6;
select pg_temp.igual('uma avaliação de 11 meses e pouco ainda conta', 'anon', null, pg_temp.na_vitrine(), '{"total": 6, "soma": 22}'::jsonb);
update public.avaliacoes set atendimento_em = now() - interval '12 months' - interval '1 day' where agendamento_id = 6;
select pg_temp.igual('passando de 12 meses, deixa de contar', 'anon', null, pg_temp.na_vitrine(), '{"total": 5, "soma": 21}'::jsonb);

select pg_temp.recusa('a profissional não vê a prévia do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  'select public.avaliacoes_para_a_vitrine()', 'sem_permissao');
select pg_temp.recusa('o visitante não vê a prévia do dono', 'anon', null, 'select public.avaliacoes_para_a_vitrine()', 'permission denied');

select pg_temp.aceita('o dono desliga a opção', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.salao set mostrar_avaliacoes = false where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.igual('desligada de novo, a vitrine não mostra nada', 'anon', null, pg_temp.na_vitrine(), 'null'::jsonb);

select pg_temp.confere('as funções internas não podem ser chamadas de fora',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute'))
   from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in ('minimo_de_avaliacoes', 'contar_avaliacoes_da_vitrine')));
select pg_temp.confere('a prévia do dono só pode ser chamada por quem está logado',
  not has_function_privilege('anon', 'public.avaliacoes_para_a_vitrine()', 'execute')
  and has_function_privilege('authenticated', 'public.avaliacoes_para_a_vitrine()', 'execute'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
