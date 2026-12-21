begin;

create temp table resultados (n serial, resultado text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.claims(p_conta uuid, p_aal text, p_sessao uuid) returns jsonb
language sql as $$
  select case when p_conta is null then null
    else jsonb_build_object('sub', p_conta, 'role', 'authenticated', 'aal', p_aal, 'session_id', p_sessao) end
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

create function pg_temp.assinatura(p_slug text) returns privado.assinaturas
language sql as $$
  select a.* from privado.assinaturas a where a.salao_id = pg_temp.salao(p_slug)
$$;

create function pg_temp.hoje(p_slug text) returns date
language sql as $$
  select (now() at time zone s.fuso_horario)::date from public.salao s where s.slug = p_slug
$$;

create function pg_temp.comandos_de_admin() returns table (funcao text, comando text)
language sql as $$
  select * from (values
    ('admin_saloes', $c$select public.admin_saloes()$c$),
    ('admin_registrar_pagamento', format($c$select public.admin_registrar_pagamento(%L, 29.90, %L, 'pix')$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste'))),
    ('admin_mudar_preco', format($c$select public.admin_mudar_preco(%L, 10)$c$, pg_temp.salao('exemplo-a54-teste'))),
    ('admin_isentar', format($c$select public.admin_isentar(%L, true)$c$, pg_temp.salao('exemplo-a54-teste'))),
    ('admin_estender_teste', format($c$select public.admin_estender_teste(%L, 10)$c$, pg_temp.salao('exemplo-a54-teste'))),
    ('admin_mudar_periodo', format($c$select public.admin_mudar_periodo(%L, 'anual')$c$, pg_temp.salao('exemplo-a54-teste'))),
    ('admin_pagamentos', format($c$select public.admin_pagamentos(%L)$c$, pg_temp.salao('exemplo-a54-teste'))),
    ('admin_cancelar_pagamento', $c$select public.admin_cancelar_pagamento(1)$c$)
  ) c (funcao, comando)
$$;

create function pg_temp.todas_recusadas(p_nome text, p_papel text, p_claims jsonb, p_erro text) returns void
language plpgsql as $$
declare
  c record;
  r jsonb;
  v_falhas text := '';
begin
  for c in select * from pg_temp.comandos_de_admin() loop
    r := pg_temp.rodar(p_papel, p_claims, c.comando);
    if p_erro is null then
      if not ((r ->> 'ok')::boolean and r -> 'resultado' = '{"erro": "acesso_negado"}'::jsonb) then
        v_falhas := v_falhas || c.funcao || ': ' || coalesce(r ->> 'erro', (r -> 'resultado')::text) || '; ';
      end if;
    elsif (r ->> 'ok')::boolean or r ->> 'erro' not like '%' || p_erro || '%' then
      v_falhas := v_falhas || c.funcao || ': ' || coalesce(r ->> 'erro', (r -> 'resultado')::text) || '; ';
    end if;
  end loop;
  perform pg_temp.confere(p_nome, v_falhas = '', v_falhas);
end;
$$;

create function pg_temp.recusas_no_registro(p_conta uuid, p_motivo text) returns bigint
language sql as $$
  select count(*) from privado.registro_do_admin r
  where r.conta = p_conta and r.recusado and r.motivo = p_motivo and r.feito_em is not null
    and r.acao in (select funcao from pg_temp.comandos_de_admin())
$$;

create function pg_temp.fase(p_status text, p_dias integer) returns text
language sql as $$
  select privado.calcular_situacao(p_status, date '2027-03-10', date '2027-03-10' + p_dias, true) ->> 'fase'
$$;

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a5400000-0000-4000-8000-000000000001', 'dono.a54@exemplo.com', now(), now(), now(), now()),
  ('a5400000-0000-4000-8000-000000000002', 'ana.a54@exemplo.com', now(), now(), now(), now()),
  ('a5400000-0000-4000-8000-000000000003', 'cliente.a54@exemplo.com', now(), now(), now(), null),
  ('a5400000-0000-4000-8000-000000000004', 'admin.a54@exemplo.com', now(), now(), now(), null),
  ('a5400000-0000-4000-8000-000000000005', 'admin.vinculo.a54@exemplo.com', now(), now(), now(), null),
  ('a5400000-0000-4000-8000-000000000006', 'dono.b54@exemplo.com', now(), now(), now(), now());

insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at) values
  ('a5400000-0000-4000-8000-000000000101', 'a5400000-0000-4000-8000-000000000004', 'totp', 'verified', now(), now()),
  ('a5400000-0000-4000-8000-000000000102', 'a5400000-0000-4000-8000-000000000004', 'totp', 'verified', now(), now()),
  ('a5400000-0000-4000-8000-000000000105', 'a5400000-0000-4000-8000-000000000005', 'totp', 'verified', now(), now());

insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal) values
  ('a5400000-0000-4000-8000-000000000201', 'a5400000-0000-4000-8000-000000000004', now(), now(), 'a5400000-0000-4000-8000-000000000101', 'aal2'),
  ('a5400000-0000-4000-8000-000000000202', 'a5400000-0000-4000-8000-000000000004', now(), now(), 'a5400000-0000-4000-8000-000000000102', 'aal2'),
  ('a5400000-0000-4000-8000-000000000203', 'a5400000-0000-4000-8000-000000000004', now(), now(), null, 'aal1'),
  ('a5400000-0000-4000-8000-000000000205', 'a5400000-0000-4000-8000-000000000005', now(), now(), 'a5400000-0000-4000-8000-000000000105', 'aal2');

insert into auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method) values
  (gen_random_uuid(), 'a5400000-0000-4000-8000-000000000201', now(), now(), 'totp'),
  (gen_random_uuid(), 'a5400000-0000-4000-8000-000000000202', now(), now(), 'totp'),
  (gen_random_uuid(), 'a5400000-0000-4000-8000-000000000203', now(), now(), 'password'),
  (gen_random_uuid(), 'a5400000-0000-4000-8000-000000000205', now(), now(), 'totp');

insert into privado.administradores (conta, factor_id) values
  ('a5400000-0000-4000-8000-000000000004', 'a5400000-0000-4000-8000-000000000101'),
  ('a5400000-0000-4000-8000-000000000005', 'a5400000-0000-4000-8000-000000000105');

create temp table contas (nome text primary key, claims jsonb);
insert into contas values
  ('dono', pg_temp.claims('a5400000-0000-4000-8000-000000000001', 'aal1', null)),
  ('profissional', pg_temp.claims('a5400000-0000-4000-8000-000000000002', 'aal1', null)),
  ('cliente', pg_temp.claims('a5400000-0000-4000-8000-000000000003', 'aal1', null)),
  ('admin', pg_temp.claims('a5400000-0000-4000-8000-000000000004', 'aal2', 'a5400000-0000-4000-8000-000000000201')),
  ('admin_aal1', pg_temp.claims('a5400000-0000-4000-8000-000000000004', 'aal1', 'a5400000-0000-4000-8000-000000000203')),
  ('admin_jwt_aal2_sessao_aal1', pg_temp.claims('a5400000-0000-4000-8000-000000000004', 'aal2', 'a5400000-0000-4000-8000-000000000203')),
  ('admin_outro_fator', pg_temp.claims('a5400000-0000-4000-8000-000000000004', 'aal2', 'a5400000-0000-4000-8000-000000000202')),
  ('admin_sem_sessao', pg_temp.claims('a5400000-0000-4000-8000-000000000004', 'aal2', null)),
  ('admin_vinculo', pg_temp.claims('a5400000-0000-4000-8000-000000000005', 'aal2', 'a5400000-0000-4000-8000-000000000205')),
  ('dono_b', pg_temp.claims('a5400000-0000-4000-8000-000000000006', 'aal1', null));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;


select pg_temp.confere('--- SALÃO NOVO COMEÇA EM TESTE', true);

select pg_temp.confere('criar_salao cria os salões de exemplo',
  (privado.criar_salao('Salão Exemplo 54', 'exemplo-a54-teste', 'Dono Exemplo 54', 'dono.a54@exemplo.com') ->> 'slug') = 'exemplo-a54-teste'
  and (privado.criar_salao('Salão Exemplo B 54', 'exemplo-b54-teste', 'Dono B Exemplo 54', 'dono.b54@exemplo.com') ->> 'slug') = 'exemplo-b54-teste');
select pg_temp.confere('o salão novo tem assinatura em teste de 30 dias, plano Individual mensal',
  (select a.status = 'teste' and a.plano = 'individual' and a.periodo = 'mensal' and a.preco = 29.90
     and a.preco_personalizado is null and a.teste_inicio = pg_temp.hoje('exemplo-a54-teste')
     and a.vencimento = pg_temp.hoje('exemplo-a54-teste') + 30
     and a.dia_do_vencimento = extract(day from pg_temp.hoje('exemplo-a54-teste') + 30)
   from pg_temp.assinatura('exemplo-a54-teste') a));
select pg_temp.confere('criar_salao continua devolvendo os mesmos campos',
  (select array_agg(k order by k) from jsonb_object_keys(
     privado.criar_salao('Salão Exemplo C 54', 'exemplo-c54-teste', 'Ana Exemplo 54', 'ana.a54@exemplo.com')) k)
  = array['dono_id', 'link', 'salao_id', 'slug']);
delete from public.salao where slug = 'exemplo-c54-teste';

insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.salao('exemplo-a54-teste'), 'a5400000-0000-4000-8000-000000000002', 'Ana Exemplo 54', 'profissional', true);


select pg_temp.confere('--- PERMISSÕES', true);

select pg_temp.confere('ninguém da API lê ou grava as tabelas novas',
  not exists (
    select 1 from unnest(array['privado.planos', 'privado.bloqueio_das_assinaturas', 'privado.assinaturas',
        'privado.pagamentos_da_assinatura', 'privado.administradores', 'privado.registro_do_admin']) t,
      unnest(array['anon', 'authenticated', 'service_role']) r,
      unnest(array['select', 'insert', 'update', 'delete', 'truncate']) p
    where has_table_privilege(r, t, p)));
select pg_temp.confere('as tabelas novas têm RLS ligado e nenhuma política',
  (select bool_and(c.relrowsecurity) from pg_class c
   where c.oid in ('privado.planos'::regclass, 'privado.bloqueio_das_assinaturas'::regclass, 'privado.assinaturas'::regclass,
     'privado.pagamentos_da_assinatura'::regclass, 'privado.administradores'::regclass, 'privado.registro_do_admin'::regclass))
  and not exists (select 1 from pg_policies p where p.schemaname = 'privado'
    and p.tablename in ('planos', 'bloqueio_das_assinaturas', 'assinaturas', 'pagamentos_da_assinatura', 'administradores', 'registro_do_admin')));
select pg_temp.confere('as funções da API são security definer, com search_path vazio, só para authenticated',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('service_role', p.oid, 'execute')
     and not exists (select 1 from aclexplode(p.proacl) x where x.grantee = 0))
   from pg_proc p
   where p.oid in ('public.admin_saloes()'::regprocedure, 'public.admin_registrar_pagamento(uuid, numeric, date, text)'::regprocedure,
     'public.admin_mudar_preco(uuid, numeric)'::regprocedure, 'public.admin_isentar(uuid, boolean, date)'::regprocedure,
     'public.admin_estender_teste(uuid, integer)'::regprocedure, 'public.admin_mudar_periodo(uuid, text, numeric)'::regprocedure,
     'public.admin_pagamentos(uuid)'::regprocedure, 'public.admin_cancelar_pagamento(bigint)'::regprocedure,
     'public.minha_assinatura()'::regprocedure)));
select pg_temp.confere('nenhuma função interna nova pode ser chamada pela API',
  not exists (
    select 1 from unnest(array['privado.registro_so_aceita_insercao()', 'privado.profissionais_que_contam(uuid)',
        'privado.plano_para(integer)', 'privado.preco_do_plano(text, text)', 'privado.proximo_vencimento(date, text, integer)',
        'privado.calcular_situacao(text, date, date, boolean)', 'privado.situacao_do_salao(uuid, timestamptz)',
        'privado.criar_assinatura_de_teste(uuid, timestamptz)', 'privado.definir_planos(timestamptz)',
        'privado.admin_liberado(text, uuid)', 'privado.assinatura_no_registro(uuid)',
        'privado.erro_ao_cancelar_pagamento(bigint)']) f,
      unnest(array['public', 'anon', 'authenticated', 'service_role']) r
    where r <> 'public' and has_function_privilege(r, f::regprocedure, 'execute')
      or r = 'public' and exists (select 1 from aclexplode((select proacl from pg_proc where oid = f::regprocedure)) x where x.grantee = 0)));
select pg_temp.confere('nenhuma função cadastra ou tira admin',
  not exists (select 1 from pg_proc p where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace)
    and pg_get_functiondef(p.oid) ~* '(insert\s+into|update|delete\s+from)\s+privado\.administradores'));

select pg_temp.recusa('quem está logado não lê administradores', 'authenticated', pg_temp.conta('admin'),
  $c$select to_jsonb(count(*)) from privado.administradores$c$, 'permission denied');
select pg_temp.recusa('o admin não se cadastra pela API', 'authenticated', pg_temp.conta('admin'),
  $c$insert into privado.administradores (conta, factor_id) values ('a5400000-0000-4000-8000-000000000003', gen_random_uuid()) returning to_jsonb(conta)$c$, 'permission denied');
select pg_temp.recusa('o admin não troca o próprio fator pela API', 'authenticated', pg_temp.conta('admin'),
  $c$update privado.administradores set factor_id = gen_random_uuid() returning to_jsonb(conta)$c$, 'permission denied');
select pg_temp.recusa('o admin não se apaga pela API', 'authenticated', pg_temp.conta('admin'),
  $c$delete from privado.administradores returning to_jsonb(conta)$c$, 'permission denied');
select pg_temp.recusa('a service_role não cadastra admin', 'service_role', null,
  $c$insert into privado.administradores (conta, factor_id) values ('a5400000-0000-4000-8000-000000000003', gen_random_uuid()) returning to_jsonb(conta)$c$, 'permission denied');
select pg_temp.recusa('o visitante não lê o registro', 'anon', null,
  $c$select to_jsonb(count(*)) from privado.registro_do_admin$c$, 'permission denied');
select pg_temp.recusa('o admin não grava no registro pela API', 'authenticated', pg_temp.conta('admin'),
  $c$insert into privado.registro_do_admin (acao) values ('falso') returning to_jsonb(id)$c$, 'permission denied');
select pg_temp.recusa('o admin não edita o registro pela API', 'authenticated', pg_temp.conta('admin'),
  $c$update privado.registro_do_admin set acao = 'falso' returning to_jsonb(id)$c$, 'permission denied');
select pg_temp.recusa('o admin não apaga o registro pela API', 'authenticated', pg_temp.conta('admin'),
  $c$delete from privado.registro_do_admin returning to_jsonb(id)$c$, 'permission denied');
select pg_temp.recusa('a service_role não apaga o registro', 'service_role', null,
  $c$delete from privado.registro_do_admin returning to_jsonb(id)$c$, 'permission denied');
insert into privado.registro_do_admin (acao, origem) values ('teste_54', 'sistema');
select pg_temp.recusa('nem o dono do banco edita o registro', 'postgres', null,
  $c$update privado.registro_do_admin set acao = 'falso' where acao = 'teste_54' returning to_jsonb(id)$c$, 'registro_imutavel');
select pg_temp.recusa('nem o dono do banco apaga o registro', 'postgres', null,
  $c$delete from privado.registro_do_admin where acao = 'teste_54' returning to_jsonb(id)$c$, 'registro_imutavel');
select pg_temp.recusa('nem o dono do banco esvazia o registro', 'postgres', null,
  $c$truncate privado.registro_do_admin$c$, 'registro_imutavel');


select pg_temp.confere('--- QUEM NÃO É ADMIN É RECUSADO', true);

select pg_temp.todas_recusadas('o visitante é recusado em todas as funções de admin', 'anon', null, 'permission denied');
select pg_temp.todas_recusadas('o dono é recusado em todas as funções de admin', 'authenticated', pg_temp.conta('dono'), null);
select pg_temp.todas_recusadas('o profissional é recusado em todas as funções de admin', 'authenticated', pg_temp.conta('profissional'), null);
select pg_temp.todas_recusadas('a conta de cliente é recusada em todas as funções de admin', 'authenticated', pg_temp.conta('cliente'), null);
select pg_temp.todas_recusadas('o admin sem aal2 é recusado em todas as funções de admin', 'authenticated', pg_temp.conta('admin_aal1'), null);
select pg_temp.todas_recusadas('o admin com aal2 no token e sessão aal1 é recusado', 'authenticated', pg_temp.conta('admin_jwt_aal2_sessao_aal1'), null);
select pg_temp.todas_recusadas('o admin sem sessão no token é recusado', 'authenticated', pg_temp.conta('admin_sem_sessao'), null);

select pg_temp.todas_recusadas('o admin entrando com um segundo TOTP verificado, não registrado, é recusado', 'authenticated', pg_temp.conta('admin_outro_fator'), null);

insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.salao('exemplo-b54-teste'), 'a5400000-0000-4000-8000-000000000005', 'Vínculo Exemplo 54', 'profissional', false);
select pg_temp.todas_recusadas('o admin com vínculo a salão (mesmo desativado) é recusado', 'authenticated', pg_temp.conta('admin_vinculo'), null);

select pg_temp.confere('as recusas ficam no registro com a conta, a hora e o motivo',
  pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000001', 'nao_e_admin') = 8
  and pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000002', 'nao_e_admin') = 8
  and pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000003', 'nao_e_admin') = 8
  and pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000004', 'sem_aal2') = 8
  and pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000004', 'sessao_invalida') = 24
  and pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000005', 'conta_com_vinculo') = 8,
  (select string_agg(conta || ' ' || motivo || ' ' || n, '; ') from (
     select conta, motivo, count(*) n from privado.registro_do_admin where recusado group by 1, 2) x));
select pg_temp.confere('as recusas não mudaram nada na assinatura nem nos pagamentos',
  (select a.status = 'teste' and a.preco_personalizado is null and a.periodo = 'mensal'
     and a.vencimento = pg_temp.hoje('exemplo-a54-teste') + 30 from pg_temp.assinatura('exemplo-a54-teste') a)
  and not exists (select 1 from privado.pagamentos_da_assinatura g where g.salao_id = pg_temp.salao('exemplo-a54-teste')));

update public.profissionais set user_id = null where user_id = 'a5400000-0000-4000-8000-000000000005';
select pg_temp.igual('sem o vínculo, a mesma conta admin entra', 'authenticated', pg_temp.conta('admin_vinculo'),
  $c$select to_jsonb(public.admin_saloes() ? 'saloes')$c$, 'true');

update auth.mfa_amr_claims set created_at = now() - interval '8 hours 1 minute', updated_at = now() - interval '8 hours 1 minute'
where session_id = 'a5400000-0000-4000-8000-000000000201';
select pg_temp.todas_recusadas('o admin com o último TOTP digitado há mais de 8 horas é recusado', 'authenticated', pg_temp.conta('admin'), null);
update auth.mfa_amr_claims set created_at = now() - interval '7 hours 59 minutes', updated_at = now() - interval '7 hours 59 minutes'
where session_id = 'a5400000-0000-4000-8000-000000000201';
select pg_temp.igual('com o TOTP digitado há menos de 8 horas, o admin entra', 'authenticated', pg_temp.conta('admin'),
  $c$select to_jsonb(public.admin_saloes() ? 'saloes')$c$, 'true');
update auth.mfa_amr_claims set created_at = now(), updated_at = now() where session_id = 'a5400000-0000-4000-8000-000000000201';

update auth.sessions set not_after = now() - interval '1 minute' where id = 'a5400000-0000-4000-8000-000000000201';
select pg_temp.igual('com a sessão vencida, o admin é recusado', 'authenticated', pg_temp.conta('admin'),
  $c$select public.admin_saloes()$c$, '{"erro": "acesso_negado"}');
update auth.sessions set not_after = null where id = 'a5400000-0000-4000-8000-000000000201';

update auth.mfa_factors set status = 'unverified' where id = 'a5400000-0000-4000-8000-000000000101';
select pg_temp.igual('com o fator registrado não verificado, o admin é recusado', 'authenticated', pg_temp.conta('admin'),
  $c$select public.admin_saloes()$c$, '{"erro": "acesso_negado"}');
update auth.mfa_factors set status = 'verified' where id = 'a5400000-0000-4000-8000-000000000101';
select pg_temp.confere('as outras recusas também ficam no registro',
  pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000004', 'totp_vencido') = 8
  and pg_temp.recusas_no_registro('a5400000-0000-4000-8000-000000000004', 'fator_invalido') = 1);

select pg_temp.igual('o admin válido lista os salões', 'authenticated', pg_temp.conta('admin'),
  $c$select to_jsonb(exists (select 1 from jsonb_array_elements(public.admin_saloes() -> 'saloes') s
    where s ->> 'slug' = 'exemplo-a54-teste' and s ->> 'status' = 'teste' and s ->> 'nome_do_plano' = 'Individual'
      and (s ->> 'dias_para_vencer')::int = 30 and s -> 'ultimo_pagamento' = 'null'))$c$, 'true');
select pg_temp.confere('ver a lista também entra no registro',
  exists (select 1 from privado.registro_do_admin r where r.conta = 'a5400000-0000-4000-8000-000000000004'
    and r.acao = 'admin_saloes' and not r.recusado));


select pg_temp.confere('--- DONO, PROFISSIONAL E CLIENTE', true);

select pg_temp.igual('o dono vê o plano, o status e o vencimento', 'authenticated', pg_temp.conta('dono'),
  $c$select public.minha_assinatura() - 'vencimento' - 'dias_para_vencer' - 'bloqueio_ligado' - 'cancelada_em' - 'exclusao_em'
    - 'whatsapp_do_suporte' - 'email_do_suporte'$c$,
  '{"fase": "em_dia", "status": "teste", "periodo": "mensal", "nome_do_plano": "Individual", "dias_de_atraso": 0,
    "profissionais_agora": 1, "valor_da_proxima_cobranca": 29.90}');
select pg_temp.igual('o vencimento do dono é o do salão', 'authenticated', pg_temp.conta('dono'),
  $c$select public.minha_assinatura() -> 'vencimento'$c$, to_jsonb(pg_temp.hoje('exemplo-a54-teste') + 30));
select pg_temp.igual('o profissional não vê nada', 'authenticated', pg_temp.conta('profissional'),
  $c$select public.minha_assinatura()$c$, 'null');
select pg_temp.igual('a conta de cliente não vê nada', 'authenticated', pg_temp.conta('cliente'),
  $c$select public.minha_assinatura()$c$, 'null');
select pg_temp.recusa('o visitante não chama minha_assinatura', 'anon', null,
  $c$select public.minha_assinatura()$c$, 'permission denied');
select pg_temp.recusa('o dono não lê as assinaturas', 'authenticated', pg_temp.conta('dono'),
  $c$select to_jsonb(count(*)) from privado.assinaturas$c$, 'permission denied');


select pg_temp.confere('--- QUEM CONTA NO PLANO', true);

select pg_temp.confere('plano por quantidade: 0 e 1 Individual, 2 a 4 Salão, 5 ou mais Salão Plus',
  (select string_agg(privado.plano_para(n), ',' order by n) from generate_series(0, 7) n)
  = 'individual,individual,salao,salao,salao,salao_plus,salao_plus,salao_plus');
select pg_temp.confere('os preços dos planos', (select string_agg(codigo || ':' || preco_mensal || '/' || preco_anual, ' ' order by minimo_de_profissionais) from privado.planos)
  = 'individual:29.90/299.00 salao:49.90/499.00 salao_plus:69.90/699.00');
select pg_temp.confere('dono sem horário nem serviço não conta; profissional ativo conta',
  privado.profissionais_que_contam(pg_temp.salao('exemplo-a54-teste')) = 1);
insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
select p.salao_id, p.id, 2, '09:00', '18:00' from public.profissionais p
where p.user_id = 'a5400000-0000-4000-8000-000000000001';
select pg_temp.confere('dono com horário de trabalho conta', privado.profissionais_que_contam(pg_temp.salao('exemplo-a54-teste')) = 2);
delete from public.horarios_trabalho h using public.profissionais p
where h.profissional_id = p.id and p.user_id = 'a5400000-0000-4000-8000-000000000001';
insert into public.categorias (salao_id, nome) values (pg_temp.salao('exemplo-a54-teste'), 'Cortes 54');
insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
select c.salao_id, c.id, 'Corte Exemplo 54', 30, 40 from public.categorias c where c.nome = 'Cortes 54';
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
select p.salao_id, p.id, s.id from public.profissionais p, public.servicos s
where p.user_id = 'a5400000-0000-4000-8000-000000000001' and s.nome = 'Corte Exemplo 54';
select pg_temp.confere('dono que faz serviço conta', privado.profissionais_que_contam(pg_temp.salao('exemplo-a54-teste')) = 2);
insert into public.profissionais (salao_id, nome, papel, ativo)
select pg_temp.salao('exemplo-a54-teste'), 'Profissional ' || n || ' Exemplo 54', 'profissional', n <> 4
from generate_series(1, 4) n;
select pg_temp.confere('profissional desativado não conta', privado.profissionais_que_contam(pg_temp.salao('exemplo-a54-teste')) = 5);


select pg_temp.confere('--- PLANO DEFINIDO 10 DIAS ANTES', true);

update privado.assinaturas set vencimento = pg_temp.hoje('exemplo-a54-teste') + 11
where salao_id = pg_temp.salao('exemplo-a54-teste');
select privado.definir_planos(now());
select pg_temp.confere('11 dias antes do vencimento o plano ainda não é definido',
  (select a.contado_para is null and a.plano_da_proxima_cobranca is null from pg_temp.assinatura('exemplo-a54-teste') a));
select pg_temp.confere('antes de definir, o plano previsto vem da contagem do momento',
  (select s ->> 'plano_da_proxima_cobranca' = 'salao_plus' and not (s ->> 'plano_definido')::boolean
     and (s ->> 'valor_da_proxima_cobranca')::numeric = 69.90
   from privado.situacao_do_salao(pg_temp.salao('exemplo-a54-teste'), now()) s));

update privado.assinaturas set vencimento = pg_temp.hoje('exemplo-a54-teste') + 10
where salao_id = pg_temp.salao('exemplo-a54-teste');
update privado.assinaturas set vencimento = pg_temp.hoje('exemplo-b54-teste'), status = 'isenta'
where salao_id = pg_temp.salao('exemplo-b54-teste');
select privado.definir_planos(now());
select pg_temp.confere('10 dias antes do vencimento o plano é definido pela contagem do dia',
  (select a.contado_para = pg_temp.hoje('exemplo-a54-teste') + 10 and a.plano_da_proxima_cobranca = 'salao_plus'
     and a.profissionais_contados = 5 and a.contado_em = now() and a.plano = 'individual'
   from pg_temp.assinatura('exemplo-a54-teste') a));
select pg_temp.confere('o job grava no registro como sistema',
  exists (select 1 from privado.registro_do_admin r where r.salao_id = pg_temp.salao('exemplo-a54-teste')
    and r.acao = 'definir_plano' and r.origem = 'sistema' and r.conta is null
    and r.depois ->> 'plano_da_proxima_cobranca' = 'salao_plus'));
select pg_temp.confere('o job ignora salão isento',
  (select a.contado_para is null from pg_temp.assinatura('exemplo-b54-teste') a)
  and not exists (select 1 from privado.registro_do_admin r where r.salao_id = pg_temp.salao('exemplo-b54-teste') and r.acao = 'definir_plano'));

create temp table depois_do_primeiro as
select to_jsonb(a) as assinatura,
  (select count(*) from privado.registro_do_admin r where r.salao_id = a.salao_id) as registros
from pg_temp.assinatura('exemplo-a54-teste') a;
update public.profissionais set ativo = false where nome = 'Profissional 1 Exemplo 54';
select privado.definir_planos(now());
select pg_temp.confere('rodar o job de novo no mesmo dia não muda nada, mesmo com a equipe mudando',
  (select to_jsonb(a) from pg_temp.assinatura('exemplo-a54-teste') a) = (select assinatura from depois_do_primeiro)
  and (select count(*) from privado.registro_do_admin r where r.salao_id = pg_temp.salao('exemplo-a54-teste'))
    = (select registros from depois_do_primeiro));
update public.profissionais set ativo = true where nome = 'Profissional 1 Exemplo 54';


select pg_temp.confere('--- FASES E DIAS DE ATRASO', true);

select pg_temp.confere('8 dias antes: em dia', pg_temp.fase('ativa', -8) = 'em_dia');
select pg_temp.confere('7 dias antes: aviso', pg_temp.fase('ativa', -7) = 'aviso');
select pg_temp.confere('no dia do vencimento: aviso, sem atraso',
  pg_temp.fase('ativa', 0) = 'aviso'
  and (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-03-10', true) ->> 'dias_de_atraso')::int = 0);
select pg_temp.confere('1 dia de atraso: tolerância, status atrasada',
  pg_temp.fase('ativa', 1) = 'tolerancia'
  and privado.calcular_situacao('ativa', date '2027-03-10', date '2027-03-11', true) ->> 'status' = 'atrasada');
select pg_temp.confere('7 dias de atraso: ainda tolerância, painel não bloqueável',
  pg_temp.fase('ativa', 7) = 'tolerancia'
  and not (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-03-17', true) ->> 'painel_bloqueavel')::boolean);
select pg_temp.confere('8 dias de atraso: painel bloqueável',
  pg_temp.fase('ativa', 8) = 'painel_bloqueado'
  and (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-03-18', true) ->> 'painel_bloqueavel')::boolean
  and not (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-03-18', true) ->> 'vitrine_fechavel')::boolean);
select pg_temp.confere('30 dias de atraso: painel bloqueável, vitrine ainda não',
  pg_temp.fase('ativa', 30) = 'painel_bloqueado'
  and not (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-04-09', true) ->> 'vitrine_fechavel')::boolean);
select pg_temp.confere('31 dias de atraso: vitrine fechável',
  pg_temp.fase('ativa', 31) = 'vitrine_fechada'
  and (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-04-10', true) ->> 'vitrine_fechavel')::boolean
  and (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-04-10', true) ->> 'dias_de_atraso')::int = 31);
select pg_temp.confere('teste vencido também fica atrasado', pg_temp.fase('teste', 1) = 'tolerancia'
  and privado.calcular_situacao('teste', date '2027-03-10', date '2027-03-11', false) ->> 'status' = 'atrasada');
select pg_temp.confere('com o bloqueio desligado nada é bloqueado, mesmo com 31 dias',
  not (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-04-10', false) ->> 'bloqueia_painel')::boolean
  and not (privado.calcular_situacao('ativa', date '2027-03-10', date '2027-04-10', false) ->> 'fecha_vitrine')::boolean);
select pg_temp.confere('o bloqueio começa desligado', not (select bloqueio_ligado from privado.bloqueio_das_assinaturas));
select pg_temp.confere('isento nunca fica atrasado nem bloqueável, de 400 dias antes a 4000 depois, com o bloqueio ligado',
  (select bool_and(s ->> 'status' = 'isenta' and s ->> 'fase' = 'isenta' and (s ->> 'dias_de_atraso')::int = 0
     and not (s ->> 'painel_bloqueavel')::boolean and not (s ->> 'vitrine_fechavel')::boolean
     and not (s ->> 'bloqueia_painel')::boolean and not (s ->> 'fecha_vitrine')::boolean)
   from generate_series(-400, 4000) d,
     privado.calcular_situacao('isenta', date '2027-03-10', date '2027-03-10' + d, true) s));
update privado.bloqueio_das_assinaturas set bloqueio_ligado = true;
select pg_temp.confere('o salão isento de exemplo, com o bloqueio ligado, nunca é bloqueável em nenhuma data',
  (select bool_and(s ->> 'status' = 'isenta' and not (s ->> 'painel_bloqueavel')::boolean
     and not (s ->> 'bloqueia_painel')::boolean and not (s ->> 'fecha_vitrine')::boolean)
   from generate_series(-400, 4000) d,
     privado.situacao_do_salao(pg_temp.salao('exemplo-b54-teste'), now() + make_interval(days => d)) s));
update privado.bloqueio_das_assinaturas set bloqueio_ligado = false;
select pg_temp.igual('o dono do salão isento vê só que é isento', 'authenticated', pg_temp.conta('dono_b'),
  $c$select public.minha_assinatura()$c$, '{"fase": "isenta", "status": "isenta"}');


select pg_temp.confere('--- VENCIMENTO', true);

select pg_temp.confere('mensal no dia 15 vai para o dia 15 do mês seguinte',
  privado.proximo_vencimento('2027-01-15', 'mensal', 15) = '2027-02-15');
select pg_temp.confere('dia 31 cai no último dia dos meses curtos e volta ao 31',
  privado.proximo_vencimento('2027-01-31', 'mensal', 31) = '2027-02-28'
  and privado.proximo_vencimento('2027-02-28', 'mensal', 31) = '2027-03-31'
  and privado.proximo_vencimento('2027-03-31', 'mensal', 31) = '2027-04-30');
select pg_temp.confere('dezembro vai para janeiro do ano seguinte', privado.proximo_vencimento('2027-12-10', 'mensal', 10) = '2028-01-10');
select pg_temp.confere('anual soma 12 meses, e 29/02 vira 28/02', privado.proximo_vencimento('2027-03-10', 'anual', 10) = '2028-03-10'
  and privado.proximo_vencimento('2028-02-29', 'anual', 29) = '2029-02-28');


select pg_temp.confere('--- PAGAMENTO', true);

select pg_temp.recusa('valor inválido é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 0, %L, 'pix')$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste')), 'valor_invalido');
select pg_temp.recusa('data no futuro é recusada', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 69.90, %L, 'pix')$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste') + 2), 'data_invalida');
select pg_temp.recusa('forma desconhecida é recusada', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 69.90, %L, 'cheque')$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste')), 'forma_invalida');
select pg_temp.recusa('salão isento não recebe pagamento', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 10, %L, 'pix')$c$, pg_temp.salao('exemplo-b54-teste'), pg_temp.hoje('exemplo-b54-teste')), 'salao_isento');

create temp table antes_do_pagamento as select to_jsonb(a) as assinatura from pg_temp.assinatura('exemplo-a54-teste') a;
select pg_temp.igual('o pagamento avança o vencimento um mês e deixa a assinatura ativa', 'authenticated', pg_temp.conta('admin'),
  format($c$select jsonb_build_object('status', s -> 'status', 'vencimento', s -> 'vencimento', 'plano', s -> 'plano', 'preco', s -> 'preco')
    from public.admin_registrar_pagamento(%L, 69.90, %L, 'pix') s$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste')),
  jsonb_build_object('status', 'ativa', 'plano', 'salao_plus', 'preco', 69.90,
    'vencimento', privado.proximo_vencimento(pg_temp.hoje('exemplo-a54-teste') + 10, 'mensal',
      (select dia_do_vencimento from pg_temp.assinatura('exemplo-a54-teste')))));
select pg_temp.confere('o pagamento guarda o valor, a forma, quem registrou e como era antes',
  (select g.valor = 69.90 and g.forma = 'pix' and g.registrado_por = 'a5400000-0000-4000-8000-000000000004'
     and g.vencimento_anterior = pg_temp.hoje('exemplo-a54-teste') + 10 and g.status_anterior = 'teste'
     and g.plano_anterior = 'individual' and g.preco_anterior = 29.90 and g.cancelado_em is null
   from privado.pagamentos_da_assinatura g where g.salao_id = pg_temp.salao('exemplo-a54-teste')));
select pg_temp.confere('o pagamento entra no registro com antes e depois',
  exists (select 1 from privado.registro_do_admin r where r.acao = 'registrar_pagamento'
    and r.conta = 'a5400000-0000-4000-8000-000000000004' and r.salao_id = pg_temp.salao('exemplo-a54-teste')
    and r.antes ->> 'status' = 'teste' and r.depois ->> 'status' = 'ativa' and (r.depois -> 'pagamento' ->> 'valor')::numeric = 69.90));
select pg_temp.recusa('outro pagamento logo em seguida é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 69.90, %L, 'pix')$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste')), 'pagamento_repetido');
select pg_temp.recusa('estender o teste de quem já pagou é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_estender_teste(%L, 5)$c$, pg_temp.salao('exemplo-a54-teste')), 'fora_do_teste');

select pg_temp.igual('o histórico mostra o pagamento, que ainda pode ser cancelado', 'authenticated', pg_temp.conta('admin'),
  format($c$select jsonb_build_object('n', jsonb_array_length(h -> 'pagamentos'), 'pode', h -> 'pagamentos' -> 0 -> 'pode_cancelar')
    from public.admin_pagamentos(%L) h$c$, pg_temp.salao('exemplo-a54-teste')),
  '{"n": 1, "pode": true}');

select pg_temp.igual('cancelar o pagamento volta o vencimento, o status, o plano e o preço', 'authenticated', pg_temp.conta('admin'),
  format($c$select to_jsonb(public.admin_cancelar_pagamento(%s) is not null)$c$,
    (select id from privado.pagamentos_da_assinatura where salao_id = pg_temp.salao('exemplo-a54-teste'))), 'true');
select pg_temp.confere('depois do cancelamento a assinatura está como antes do pagamento',
  (select (to_jsonb(a) - 'atualizada_em') = ((select assinatura from antes_do_pagamento) - 'atualizada_em')
   from pg_temp.assinatura('exemplo-a54-teste') a));
select pg_temp.confere('o pagamento cancelado não é apagado, só marcado',
  (select count(*) = 1 and bool_and(g.cancelado_em is not null and g.cancelado_por = 'a5400000-0000-4000-8000-000000000004')
   from privado.pagamentos_da_assinatura g where g.salao_id = pg_temp.salao('exemplo-a54-teste'))
  and exists (select 1 from privado.registro_do_admin r where r.acao = 'cancelar_pagamento' and r.antes ->> 'status' = 'ativa'
    and r.depois ->> 'status' = 'teste'));
select pg_temp.recusa('cancelar de novo é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_cancelar_pagamento(%s)$c$,
    (select id from privado.pagamentos_da_assinatura where salao_id = pg_temp.salao('exemplo-a54-teste'))), 'ja_cancelado');
select pg_temp.igual('o pagamento cancelado não aparece como último pagamento na lista', 'authenticated', pg_temp.conta('admin'),
  format($c$select s -> 'ultimo_pagamento' from jsonb_array_elements(public.admin_saloes() -> 'saloes') s
    where s ->> 'salao_id' = %L$c$, pg_temp.salao('exemplo-a54-teste')), 'null');

select pg_temp.igual('depois de cancelar dá para registrar o pagamento certo', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 69.90, %L, 'transferencia') -> 'status'$c$,
    pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste') - 1), '"ativa"');
select pg_temp.igual('o último pagamento da lista é o novo, não o cancelado', 'authenticated', pg_temp.conta('admin'),
  format($c$select s -> 'ultimo_pagamento' -> 'forma' from jsonb_array_elements(public.admin_saloes() -> 'saloes') s
    where s ->> 'salao_id' = %L$c$, pg_temp.salao('exemplo-a54-teste')), '"transferencia"');
update privado.pagamentos_da_assinatura set registrado_em = now() - interval '24 hours 1 minute'
where salao_id = pg_temp.salao('exemplo-a54-teste') and cancelado_em is null;
select pg_temp.recusa('cancelar depois de 24 horas é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_cancelar_pagamento(%s)$c$,
    (select id from privado.pagamentos_da_assinatura where salao_id = pg_temp.salao('exemplo-a54-teste') and cancelado_em is null)), 'prazo_vencido');
update privado.pagamentos_da_assinatura set registrado_em = now() - interval '3 minutes'
where salao_id = pg_temp.salao('exemplo-a54-teste') and cancelado_em is null;
select pg_temp.igual('um segundo pagamento avança mais um mês', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_registrar_pagamento(%L, 69.90, %L, 'pix') -> 'vencimento'$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste')),
  to_jsonb(privado.proximo_vencimento(privado.proximo_vencimento(pg_temp.hoje('exemplo-a54-teste') + 10, 'mensal',
    (select dia_do_vencimento from pg_temp.assinatura('exemplo-a54-teste'))), 'mensal',
    (select dia_do_vencimento from pg_temp.assinatura('exemplo-a54-teste')))));
select pg_temp.recusa('só o último pagamento pode ser cancelado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_cancelar_pagamento(%s)$c$,
    (select min(id) from privado.pagamentos_da_assinatura where salao_id = pg_temp.salao('exemplo-a54-teste') and cancelado_em is null)), 'nao_e_o_ultimo');


select pg_temp.confere('--- PREÇO, PERÍODO, ISENÇÃO E TESTE', true);

select pg_temp.igual('o preço personalizado vale para a próxima cobrança', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_mudar_preco(%L, 20) -> 'valor_da_proxima_cobranca'$c$, pg_temp.salao('exemplo-a54-teste')), '20.00');
select pg_temp.recusa('preço inválido é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_mudar_preco(%L, 20.555)$c$, pg_temp.salao('exemplo-a54-teste')), 'preco_invalido');
select pg_temp.recusa('trocar para anual com preço personalizado exige o preço novo', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_mudar_periodo(%L, 'anual')$c$, pg_temp.salao('exemplo-a54-teste')), 'preco_obrigatorio');
select pg_temp.igual('trocar para anual com o preço novo', 'authenticated', pg_temp.conta('admin'),
  format($c$select jsonb_build_object('periodo', s -> 'periodo', 'valor', s -> 'valor_da_proxima_cobranca')
    from public.admin_mudar_periodo(%L, 'anual', 200) s$c$, pg_temp.salao('exemplo-a54-teste')),
  '{"valor": 200.00, "periodo": "anual"}');
select pg_temp.confere('a troca de período não mexe no vencimento atual, e entra no registro',
  (select a.vencimento = (select (g.vencimento_novo) from privado.pagamentos_da_assinatura g
      where g.salao_id = a.salao_id and g.cancelado_em is null order by g.id desc limit 1)
   from pg_temp.assinatura('exemplo-a54-teste') a)
  and exists (select 1 from privado.registro_do_admin r where r.acao = 'mudar_periodo'
    and r.antes ->> 'periodo' = 'mensal' and r.depois ->> 'periodo' = 'anual'));
update privado.pagamentos_da_assinatura set registrado_em = now() - interval '3 minutes'
where salao_id = pg_temp.salao('exemplo-a54-teste');
select pg_temp.confere('o pagamento seguinte avança 12 meses',
  (select (pg_temp.rodar('authenticated', pg_temp.conta('admin'),
     format($c$select public.admin_registrar_pagamento(%L, 200, %L, 'pix') -> 'vencimento'$c$, pg_temp.salao('exemplo-a54-teste'), pg_temp.hoje('exemplo-a54-teste')))
     -> 'resultado' #>> '{}')::date = privado.proximo_vencimento(a.vencimento, 'anual', a.dia_do_vencimento)
   from pg_temp.assinatura('exemplo-a54-teste') a));
select pg_temp.recusa('trocar para o mesmo período é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_mudar_periodo(%L, 'anual', 200)$c$, pg_temp.salao('exemplo-a54-teste')), 'sem_mudanca');

select pg_temp.recusa('tirar a isenção sem vencimento é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_isentar(%L, false)$c$, pg_temp.salao('exemplo-b54-teste')), 'vencimento_invalido');
select pg_temp.igual('tirar a isenção com vencimento deixa a assinatura ativa', 'authenticated', pg_temp.conta('admin'),
  format($c$select jsonb_build_object('status', s -> 'status', 'vencimento', s -> 'vencimento')
    from public.admin_isentar(%L, false, %L) s$c$, pg_temp.salao('exemplo-b54-teste'), pg_temp.hoje('exemplo-b54-teste') + 20),
  jsonb_build_object('status', 'ativa', 'vencimento', pg_temp.hoje('exemplo-b54-teste') + 20));
select pg_temp.igual('isentar de novo', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_isentar(%L, true) -> 'status'$c$, pg_temp.salao('exemplo-b54-teste')), '"isenta"');
select pg_temp.recusa('isentar quem já é isento é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_isentar(%L, true)$c$, pg_temp.salao('exemplo-b54-teste')), 'sem_mudanca');
select pg_temp.confere('isentar e tirar a isenção entram no registro',
  (select count(*) from privado.registro_do_admin r where r.salao_id = pg_temp.salao('exemplo-b54-teste')
     and r.acao in ('isentar', 'tirar_isencao') and r.conta = 'a5400000-0000-4000-8000-000000000004') = 2);

update privado.assinaturas set status = 'teste', vencimento = pg_temp.hoje('exemplo-a54-teste') + 3
where salao_id = pg_temp.salao('exemplo-a54-teste');
select pg_temp.recusa('estender o teste em 91 dias é recusado', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_estender_teste(%L, 91)$c$, pg_temp.salao('exemplo-a54-teste')), 'dias_invalidos');
select pg_temp.igual('estender o teste soma os dias ao vencimento', 'authenticated', pg_temp.conta('admin'),
  format($c$select public.admin_estender_teste(%L, 15) -> 'vencimento'$c$, pg_temp.salao('exemplo-a54-teste')),
  to_jsonb(pg_temp.hoje('exemplo-a54-teste') + 18));
select pg_temp.confere('estender o teste entra no registro',
  exists (select 1 from privado.registro_do_admin r where r.acao = 'estender_teste'
    and (r.depois ->> 'vencimento')::date = pg_temp.hoje('exemplo-a54-teste') + 18));


select pg_temp.confere('--- APAGAR O SALÃO', true);

select pg_temp.confere('apagar o salão novo apaga a assinatura e os pagamentos, e o registro continua',
  (select (privado.apagar_salao_novo('exemplo-a54-teste') ->> 'apagado') = 'exemplo-a54-teste')
  and not exists (select 1 from privado.assinaturas a left join public.salao s on s.id = a.salao_id where s.id is null)
  and not exists (select 1 from privado.pagamentos_da_assinatura g left join public.salao s on s.id = g.salao_id where s.id is null)
  and exists (select 1 from privado.registro_do_admin r where r.salao_slug = 'exemplo-a54-teste'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
