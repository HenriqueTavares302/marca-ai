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
    execute p_comando into v_resultado;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.igual(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_esperado jsonb) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r -> 'resultado' = p_esperado,
    coalesce(r ->> 'erro', (r -> 'resultado')::text));
end;
$$;

create function pg_temp.recusa(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_erro text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(p_nome, not (r ->> 'ok')::boolean and r ->> 'erro' like '%' || p_erro || '%',
    coalesce(r ->> 'erro', 'foi aceito: ' || (r -> 'resultado')::text));
end;
$$;

create function pg_temp.erro_ao_criar(p_slug text, p_email text) returns text
language plpgsql as $$
begin
  perform privado.criar_salao('Salão Exemplo 53', p_slug, 'Dono Exemplo 53', p_email);
  return null;
exception when others then
  return sqlerrm;
end;
$$;

create function pg_temp.salao(p_slug text) returns uuid
language sql as $$
  select id from public.salao where slug = p_slug
$$;

create function pg_temp.aceites(p_slug text) returns bigint
language sql as $$
  select count(*) from privado.aceites where salao_id = pg_temp.salao(p_slug)
$$;

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a5300000-0000-4000-8000-000000000001', 'dono.a53@exemplo.com', now(), now(), now(), now()),
  ('a5300000-0000-4000-8000-000000000002', 'ana.a53@exemplo.com', now(), now(), now(), now()),
  ('a5300000-0000-4000-8000-000000000003', 'dono.b53@exemplo.com', now(), now(), now(), now()),
  ('a5300000-0000-4000-8000-000000000004', 'cliente.a53@exemplo.com', now(), now(), now(), null),
  ('a5300000-0000-4000-8000-000000000005', 'dono.c53@exemplo.com', now(), now(), now(), now()),
  ('a5300000-0000-4000-8000-000000000006', 'dono.d53@exemplo.com', now(), now(), now(), now());


select pg_temp.confere('--- LINK DO SALÃO', true);

select pg_temp.confere('a lista de links reservados é a mesma da restrição salao_slug_permitido',
  (select array_agg(m[1] order by m[1]) from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z-]+)''::text', 'g') m
   where c.conname = 'salao_slug_permitido')
  = (select array_agg(r order by r) from unnest(privado.links_reservados()) r));

select pg_temp.confere('link com formato errado é inválido',
  privado.link_livre('Exemplo-53') = 'link_invalido' and privado.link_livre('ab') = 'link_invalido'
  and privado.link_livre('exemplo--53') = 'link_invalido' and privado.link_livre('-exemplo53') = 'link_invalido'
  and privado.link_livre(repeat('a', 61)) = 'link_invalido' and privado.link_livre(null) = 'link_invalido');
select pg_temp.confere('link reservado é inválido',
  privado.link_livre('termos') = 'link_invalido' and privado.link_livre('privacidade') = 'link_invalido'
  and privado.link_livre('admin') = 'link_invalido' and privado.link_livre('cadastro') = 'link_invalido');
select pg_temp.confere('link que começa com salao é inválido (é o endereço da equipe)',
  privado.link_livre('salao') = 'link_invalido' and privado.link_livre('salao-exemplo-53') = 'link_invalido'
  and privado.link_livre('saloes-exemplo-53') is distinct from 'link_invalido');

select pg_temp.confere('criar_salao cria com link livre',
  pg_temp.erro_ao_criar('exemplo-a53-teste', 'dono.a53@exemplo.com') is null and pg_temp.salao('exemplo-a53-teste') is not null);
select pg_temp.confere('link igual ao de outro salão está em uso',
  privado.link_livre('exemplo-a53-teste') = 'link_em_uso');
select pg_temp.confere('link que é o começo do link de outro salão está em conflito',
  privado.link_livre('exemplo-a53') = 'link_em_conflito');
select pg_temp.confere('link que começa com o link de outro salão está em conflito',
  privado.link_livre('exemplo-a53-teste-dois') = 'link_em_conflito');
select pg_temp.confere('o começo vale até no meio de uma palavra, e com outro número o link está livre',
  privado.link_livre('exemplo-a53-test') = 'link_em_conflito' and privado.link_livre('exemplo-a530-teste') is null);
select pg_temp.confere('criar_salao recusa link em conflito sem criar nada',
  pg_temp.erro_ao_criar('exemplo-a53', 'dono.b53@exemplo.com') = 'link_em_conflito'
  and pg_temp.salao('exemplo-a53') is null);
select pg_temp.confere('criar_salao recusa link que começa com salao',
  pg_temp.erro_ao_criar('salao-b53-teste', 'dono.b53@exemplo.com') = 'link_invalido');
select pg_temp.confere('criar_salao recusa link reservado',
  pg_temp.erro_ao_criar('termos', 'dono.b53@exemplo.com') = 'link_invalido');
select pg_temp.confere('criar_salao recusa link em uso',
  pg_temp.erro_ao_criar('exemplo-a53-teste', 'dono.b53@exemplo.com') = 'link_em_uso');
select pg_temp.confere('criar_salao confere o link antes da conta',
  pg_temp.erro_ao_criar('exemplo-a53', 'ninguem.a53@exemplo.com') = 'link_em_conflito');
select pg_temp.confere('criar_salao cria o segundo salão com outro link',
  pg_temp.erro_ao_criar('exemplo-b53-teste', 'dono.b53@exemplo.com') is null);
select pg_temp.confere('criar_salao continua recusando conta que não existe',
  pg_temp.erro_ao_criar('exemplo-c53-teste', 'ninguem.a53@exemplo.com') = 'conta_nao_encontrada');

insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.salao('exemplo-a53-teste'), 'a5300000-0000-4000-8000-000000000002', 'Ana Exemplo 53', 'profissional', true);


select pg_temp.confere('--- PERMISSÕES', true);

select pg_temp.confere('ninguém da API executa links_reservados, link_livre nem termos_pendentes_do_salao',
  not exists (
    select 1 from unnest(array['privado.links_reservados()', 'privado.link_livre(text)', 'privado.termos_pendentes_do_salao(uuid)']) f,
      unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, f::regprocedure, 'execute')));
select pg_temp.confere('termos_pendentes e aceitar_termos só para quem está logado',
  has_function_privilege('authenticated', 'public.termos_pendentes()', 'execute')
  and has_function_privilege('authenticated', 'public.aceitar_termos(text, text)', 'execute')
  and not has_function_privilege('anon', 'public.termos_pendentes()', 'execute')
  and not has_function_privilege('anon', 'public.aceitar_termos(text, text)', 'execute')
  and not has_function_privilege('service_role', 'public.aceitar_termos(text, text)', 'execute'));
select pg_temp.confere('ninguém da API lê ou grava aceites e termos_em_vigor',
  not exists (
    select 1 from unnest(array['privado.aceites', 'privado.termos_em_vigor']) t,
      unnest(array['anon', 'authenticated', 'service_role']) r,
      unnest(array['select', 'insert', 'update', 'delete']) p
    where has_table_privilege(r, t, p)));
select pg_temp.confere('as funções novas são security definer com search_path vazio, menos as duas do link',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) from pg_proc p
   where p.oid in ('public.termos_pendentes()'::regprocedure, 'public.aceitar_termos(text, text)'::regprocedure,
     'privado.termos_pendentes_do_salao(uuid)'::regprocedure, 'privado.criar_salao(text, text, text, text)'::regprocedure))
  and (select bool_and(not p.prosecdef and p.proconfig = array['search_path=""']) from pg_proc p
   where p.oid in ('privado.links_reservados()'::regprocedure, 'privado.link_livre(text)'::regprocedure)));
select pg_temp.recusa('visitante não chama termos_pendentes', 'anon', null,
  $c$select public.termos_pendentes()$c$, 'permission denied');
select pg_temp.recusa('visitante não chama aceitar_termos', 'anon', null,
  $c$select public.aceitar_termos('2026-12-16', '2026-12-16')$c$, 'permission denied');
select pg_temp.recusa('quem está logado não lê os aceites', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(*)) from privado.aceites$c$, 'permission denied');


select pg_temp.confere('--- CHAVE DESLIGADA', true);

update privado.termos_em_vigor set versao_dos_termos = '2026-12-16', versao_da_privacidade = '2026-12-16', pedir_aceite = false;

select pg_temp.igual('com a chave desligada, o dono não tem nada pendente', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.termos_pendentes()$c$,
  '{"pendentes": [], "versao_dos_termos": "2026-12-16", "versao_da_privacidade": "2026-12-16"}');
select pg_temp.recusa('com a chave desligada, o dono não consegue aceitar', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.aceitar_termos('2026-12-16', '2026-12-16')$c$, 'aceite_desligado');
select pg_temp.confere('com a chave desligada, nenhum aceite foi gravado', pg_temp.aceites('exemplo-a53-teste') = 0);


select pg_temp.confere('--- CHAVE LIGADA', true);

update privado.termos_em_vigor set pedir_aceite = true;

select pg_temp.igual('o dono de A tem os dois documentos pendentes', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.termos_pendentes()$c$,
  '{"pendentes": ["privacidade", "termos"], "versao_dos_termos": "2026-12-16", "versao_da_privacidade": "2026-12-16"}');
select pg_temp.igual('a profissional de A não tem nada pendente', 'authenticated', 'a5300000-0000-4000-8000-000000000002',
  $c$select public.termos_pendentes()$c$, '{"pendentes": []}');
select pg_temp.igual('uma conta de cliente não tem nada pendente', 'authenticated', 'a5300000-0000-4000-8000-000000000004',
  $c$select public.termos_pendentes()$c$, '{"pendentes": []}');
select pg_temp.recusa('a profissional não aceita pelo salão', 'authenticated', 'a5300000-0000-4000-8000-000000000002',
  $c$select public.aceitar_termos('2026-12-16', '2026-12-16')$c$, 'sem_permissao');
select pg_temp.recusa('uma conta de cliente não aceita', 'authenticated', 'a5300000-0000-4000-8000-000000000004',
  $c$select public.aceitar_termos('2026-12-16', '2026-12-16')$c$, 'sem_permissao');
select pg_temp.recusa('versão dos termos diferente da que está em vigor é recusada', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.aceitar_termos('2026-01-01', '2026-12-16')$c$, 'versao_desatualizada');
select pg_temp.recusa('versão da privacidade diferente da que está em vigor é recusada', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.aceitar_termos('2026-12-16', null)$c$, 'versao_desatualizada');
select pg_temp.confere('nada foi gravado nas recusas', (select count(*) from privado.aceites a
  where a.salao_id in (pg_temp.salao('exemplo-a53-teste'), pg_temp.salao('exemplo-b53-teste'))) = 0);

select pg_temp.igual('o dono de A aceita e fica sem pendência', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.aceitar_termos('2026-12-16', '2026-12-16')$c$,
  '{"pendentes": [], "versao_dos_termos": "2026-12-16", "versao_da_privacidade": "2026-12-16"}');
select pg_temp.confere('o aceite gravou o salão, a conta, os dois documentos e a versão',
  (select count(*) = 2 and bool_and(a.conta = 'a5300000-0000-4000-8000-000000000001' and a.versao = '2026-12-16'
     and a.aceito_em = now()) and array_agg(a.documento order by a.documento) = array['privacidade', 'termos']
   from privado.aceites a where a.salao_id = pg_temp.salao('exemplo-a53-teste')));
select pg_temp.igual('aceitar de novo não repete', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.aceitar_termos('2026-12-16', '2026-12-16') -> 'pendentes'$c$, '[]');
select pg_temp.confere('continuam só dois aceites em A', pg_temp.aceites('exemplo-a53-teste') = 2);
select pg_temp.igual('o aceite de A não vale para B', 'authenticated', 'a5300000-0000-4000-8000-000000000003',
  $c$select public.termos_pendentes() -> 'pendentes'$c$, '["privacidade", "termos"]');
select pg_temp.confere('nada foi gravado em B', pg_temp.aceites('exemplo-b53-teste') = 0);

update privado.termos_em_vigor set versao_dos_termos = '2027-01-10';
select pg_temp.igual('com termos novos, A só tem os termos pendentes', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.termos_pendentes()$c$,
  '{"pendentes": ["termos"], "versao_dos_termos": "2027-01-10", "versao_da_privacidade": "2026-12-16"}');
select pg_temp.recusa('aceitar a versão antiga dos termos é recusado', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.aceitar_termos('2026-12-16', '2026-12-16')$c$, 'versao_desatualizada');
select pg_temp.igual('A aceita a versão nova', 'authenticated', 'a5300000-0000-4000-8000-000000000001',
  $c$select public.aceitar_termos('2027-01-10', '2026-12-16') -> 'pendentes'$c$, '[]');
select pg_temp.confere('A guarda os dois aceites dos termos e um da privacidade', pg_temp.aceites('exemplo-a53-teste') = 3);

insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.salao('exemplo-b53-teste'), 'a5300000-0000-4000-8000-000000000006', 'Dona D Exemplo 53', 'dono', true);
update public.profissionais set ativo = false where user_id = 'a5300000-0000-4000-8000-000000000003';
select pg_temp.recusa('dono desativado não aceita', 'authenticated', 'a5300000-0000-4000-8000-000000000003',
  $c$select public.aceitar_termos('2027-01-10', '2026-12-16')$c$, 'sem_permissao');
select pg_temp.igual('dono desativado não tem nada pendente', 'authenticated', 'a5300000-0000-4000-8000-000000000003',
  $c$select public.termos_pendentes()$c$, '{"pendentes": []}');
update public.profissionais set ativo = true where user_id = 'a5300000-0000-4000-8000-000000000003';

select pg_temp.igual('o dono de B aceita', 'authenticated', 'a5300000-0000-4000-8000-000000000003',
  $c$select public.aceitar_termos('2027-01-10', '2026-12-16') -> 'pendentes'$c$, '[]');
delete from auth.users where id = 'a5300000-0000-4000-8000-000000000003';
select pg_temp.confere('apagar a conta do dono mantém o aceite do salão, sem a conta',
  (select count(*) = 2 and bool_and(a.conta is null) from privado.aceites a where a.salao_id = pg_temp.salao('exemplo-b53-teste')));
select pg_temp.confere('apagar o salão apaga os aceites dele',
  (select (privado.apagar_salao_novo('exemplo-b53-teste') ->> 'apagado') = 'exemplo-b53-teste')
  and not exists (select 1 from privado.aceites a left join public.salao s on s.id = a.salao_id where s.id is null));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
