begin;

do $$
begin
  if to_regclass('privado.termos_em_vigor') is not null then
    execute 'update privado.termos_em_vigor set pedir_aceite = false';
  end if;
end;
$$;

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

create function pg_temp.recusa(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_erro text default null) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(
    p_nome,
    not (r ->> 'ok')::boolean and (p_erro is null or r ->> 'erro' like '%' || p_erro || '%'),
    coalesce(r ->> 'erro', 'foi aceito: ' || coalesce(r -> 'resultado', 'null'::jsonb)::text)
  );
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

create function pg_temp.codigo(p_semente text) returns text
language sql as $$
  select encode(extensions.digest('codigo-de-teste-' || p_semente, 'sha256'), 'hex')
$$;

create temp table ids (chave text primary key, valor text not null);

create function pg_temp.id(p_chave text) returns text
language sql as $$ select valor from pg_temp.ids where chave = p_chave $$;

create function pg_temp.guarde(p_chave text, p_valor text) returns void
language sql as $$ insert into pg_temp.ids values (p_chave, p_valor) on conflict (chave) do update set valor = excluded.valor $$;

create function pg_temp.salao_b() returns uuid
language sql as $$ select id from public.salao where slug = 'exemplo-b-teste' $$;

create function pg_temp.marca_do_salao(p_salao uuid) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = p_salao
    union all select 'profissionais' || to_jsonb(x)::text from public.profissionais x where x.salao_id = p_salao
    union all select 'categorias' || to_jsonb(x)::text from public.categorias x where x.salao_id = p_salao
    union all select 'servicos' || to_jsonb(x)::text from public.servicos x where x.salao_id = p_salao
    union all select 'servico_variacoes' || to_jsonb(x)::text from public.servico_variacoes x where x.salao_id = p_salao
    union all select 'profissional_servicos' || to_jsonb(x)::text from public.profissional_servicos x where x.salao_id = p_salao
    union all select 'profissional_variacoes' || to_jsonb(x)::text from public.profissional_variacoes x where x.salao_id = p_salao
    union all select 'horarios_trabalho' || to_jsonb(x)::text from public.horarios_trabalho x where x.salao_id = p_salao
    union all select 'horarios_especiais' || to_jsonb(x)::text from public.horarios_especiais x where x.salao_id = p_salao
    union all select 'horarios_abertos' || to_jsonb(x)::text from public.horarios_abertos x where x.salao_id = p_salao
    union all select 'bloqueios' || to_jsonb(x)::text from public.bloqueios x where x.salao_id = p_salao
    union all select 'clientes' || to_jsonb(x)::text from public.clientes x where x.salao_id = p_salao
    union all select 'agendamentos' || to_jsonb(x)::text from public.agendamentos x where x.salao_id = p_salao
    union all select 'agendamento_servicos' || to_jsonb(x)::text from public.agendamento_servicos x where x.salao_id = p_salao
    union all select 'fichas' || to_jsonb(x)::text from public.fichas_do_atendimento x where x.salao_id = p_salao
    union all select 'fotos' || to_jsonb(x)::text from public.fotos_da_galeria x where x.salao_id = p_salao
    union all select 'fotos_do_corte' || to_jsonb(x)::text from public.fotos_do_corte x where x.salao_id = p_salao
    union all select 'avaliacoes' || to_jsonb(x)::text from public.avaliacoes x where x.salao_id = p_salao
    union all select 'despesas' || to_jsonb(x)::text from public.despesas x where x.salao_id = p_salao
    union all select 'despesas_fixas' || to_jsonb(x)::text from public.despesas_fixas x where x.salao_id = p_salao
    union all select 'series' || to_jsonb(x)::text from public.series x where x.salao_id = p_salao
    union all select 'regras_de_comissao' || to_jsonb(x)::text from public.regras_de_comissao x where x.salao_id = p_salao
    union all select 'comissoes' || to_jsonb(x)::text from public.comissoes x where x.salao_id = p_salao
    union all select 'pagamentos_de_comissao' || to_jsonb(x)::text from public.pagamentos_de_comissao x where x.salao_id = p_salao
    union all select 'lembretes' || to_jsonb(x)::text from privado.lembretes x where x.salao_id = p_salao
    union all select 'espera' || to_jsonb(x)::text from privado.lista_de_espera x where x.salao_id = p_salao
    union all select 'retornos' || to_jsonb(x)::text from privado.retornos_avisados x where x.salao_id = p_salao
    union all select 'pedidos' || to_jsonb(x)::text from privado.pedidos_de_avaliacao x where x.salao_id = p_salao
    union all select 'convites' || to_jsonb(x)::text from privado.convites x where x.salao_id = p_salao
    union all select 'aparelhos' || to_jsonb(x)::text from privado.aparelhos_da_equipe x where x.salao_id = p_salao
    union all select 'avisos_da_equipe' || to_jsonb(x)::text from privado.avisos_da_equipe x where x.salao_id = p_salao
    union all select 'avisos_do_cliente' || to_jsonb(x)::text from privado.avisos_do_cliente x where x.salao_id = p_salao
    union all select 'codigos_da_conta' || to_jsonb(x)::text from privado.codigos_da_conta x where x.salao_id = p_salao
    union all select 'avisos_do_fusivel' || to_jsonb(x)::text from privado.avisos_do_fusivel x where x.salao_id = p_salao
    union all select 'avisados_do_balcao' || to_jsonb(x)::text from privado.clientes_avisados_do_balcao x where x.salao_id = p_salao
    union all select 'aceites' || to_jsonb(x)::text from privado.aceites x where x.salao_id = p_salao
    union all select 'arquivos' || o.name || coalesce(o.owner_id, '') from storage.objects o
      where o.bucket_id = 'galeria' and split_part(o.name, '/', 1) = p_salao::text
  ) t
$$;

create function pg_temp.fotos_da_equipe() returns text
language sql as $$
  select coalesce(string_agg(linha, '|' order by linha), '') from (
    select 'foto ' || p.id || ' ' || p.foto_url as linha from public.profissionais p
      where p.foto_url is not null and p.salao_id in ('00000000-0000-4000-8000-000000000001', pg_temp.salao_b())
    union all select 'arquivo ' || o.name from storage.objects o
      where o.bucket_id = 'galeria' and split_part(o.name, '/', 2) like 'equipe-%'
        and split_part(o.name, '/', 1) in ('00000000-0000-4000-8000-000000000001', pg_temp.salao_b()::text)
  ) t
$$;

create function pg_temp.le(p_papel text, p_usuario uuid, p_topico_do_canal text, p_topico_da_linha text) returns integer
language plpgsql as $$
declare
  r jsonb;
begin
  perform set_config('realtime.topic', p_topico_do_canal, true);
  r := pg_temp.rodar(p_papel, p_usuario,
    format('select to_jsonb(count(*)) from realtime.messages where topic = %L', p_topico_da_linha));
  perform set_config('realtime.topic', '', true);
  return case when (r ->> 'ok')::boolean then (r ->> 'resultado')::integer else 0 end;
end;
$$;

select set_config('storage.allow_delete_query', 'true', false);


insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('c6000000-0000-4000-8000-000000000001', 'dono.a@exemplo.com', now(), now(), now(), now()),
  ('c6000000-0000-4000-8000-000000000002', 'profissional.a@exemplo.com', now(), now(), now(), now()),
  ('c6000000-0000-4000-8000-000000000011', 'dono.b@exemplo.com', now(), now(), now() - interval '2 days', now() - interval '2 days'),
  ('c6000000-0000-4000-8000-000000000012', 'profissional.b@exemplo.com', now(), now(), now(), now()),
  ('c6000000-0000-4000-8000-000000000031', 'cliente.com.codigos@exemplo.com', now(), now(), now(), null),
  ('c6000000-0000-4000-8000-000000000032', 'cliente.do.salao@exemplo.com', now(), now(), now(), null),
  ('c6000000-0000-4000-8000-000000000033', 'cadastro.sozinho@exemplo.com', null, null, now(), null),
  ('c6000000-0000-4000-8000-000000000034', 'cadastrado.antes@exemplo.com', null, null, now() - interval '1 day', now()),
  ('c6000000-0000-4000-8000-000000000041', 'dono.c@exemplo.com', null, null, now(), now());

update public.profissionais set user_id = null
where user_id in ('c6000000-0000-4000-8000-000000000001', 'c6000000-0000-4000-8000-000000000002');
update public.profissionais set user_id = 'c6000000-0000-4000-8000-000000000001', ativo = true where id = 1;
update public.profissionais set user_id = 'c6000000-0000-4000-8000-000000000002', ativo = true where id = 2;

insert into privado.codigos_da_conta (conta, salao_id, agendamento_id, codigo)
select 'c6000000-0000-4000-8000-000000000031', a.salao_id, a.id, pg_temp.codigo('conta-cliente')
from public.agendamentos a where a.id = 1;

insert into public.clientes (salao_id, user_id, nome, telefone)
values ('00000000-0000-4000-8000-000000000001', 'c6000000-0000-4000-8000-000000000032', 'Cliente Com Login Aexemplo', '00900000964');


select pg_temp.confere('--- SCRIPT 26', true);

select pg_temp.confere('criar_salao e apagar_salao_novo não ficam liberadas para ninguém da API',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('service_role', p.oid, 'execute') and not has_function_privilege('public', p.oid, 'execute'))
   from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in ('criar_salao', 'apagar_salao_novo'))
  and (select count(*) from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in ('criar_salao', 'apagar_salao_novo')) = 2);

select pg_temp.confere('as funções novas e as trocadas são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig @> array['search_path=""']) and count(*) = 7
   from pg_proc p
   where (p.pronamespace = 'privado'::regnamespace
          and p.proname in ('criar_salao', 'apagar_salao_novo', 'agendamento_para_o_cliente', 'espera_para_o_cliente'))
      or (p.pronamespace = 'public'::regnamespace
          and p.proname in ('lembretes_para_enviar', 'esperas_para_avisar', 'atendimento_do_link'))));

select pg_temp.confere('as funções trocadas mantêm as permissões de antes',
  has_function_privilege('anon', 'public.atendimento_do_link(text)', 'execute')
  and has_function_privilege('service_role', 'public.lembretes_para_enviar()', 'execute')
  and not has_function_privilege('anon', 'public.lembretes_para_enviar()', 'execute')
  and not has_function_privilege('authenticated', 'public.lembretes_para_enviar()', 'execute')
  and has_function_privilege('service_role', 'public.esperas_para_avisar()', 'execute')
  and not has_function_privilege('anon', 'public.esperas_para_avisar()', 'execute')
  and not has_function_privilege('authenticated', 'public.esperas_para_avisar()', 'execute')
  and not has_function_privilege('anon', 'privado.agendamento_para_o_cliente(bigint)', 'execute')
  and not has_function_privilege('authenticated', 'privado.espera_para_o_cliente(privado.lista_de_espera)', 'execute'));

select pg_temp.confere('as cinco regras novas existem na tabela do salão',
  (select count(*) from pg_constraint c where c.conrelid = 'public.salao'::regclass
     and c.conname in ('salao_slug_permitido', 'salao_whatsapp_formato', 'salao_telefone_formato', 'salao_endereco_tamanho',
       'salao_foto_capa_no_storage')) = 5);


select pg_temp.confere('--- CONTA SEM SALÃO (convite aceito e senha criada antes do criar_salao)', true);

select pg_temp.igual('a tela de login não acha profissional para a conta', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  $c$select to_jsonb(count(*)) from public.profissionais where user_id = auth.uid()$c$, '0');
select pg_temp.igual('conta sem salão, ' || t || ': nenhuma linha', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  format('select to_jsonb((select count(*) from public.%I))', t), '0')
from unnest(array['salao', 'profissionais', 'categorias', 'servicos', 'servico_variacoes', 'profissional_servicos',
  'profissional_variacoes', 'horarios_trabalho', 'bloqueios', 'clientes', 'agendamento_servicos', 'horarios_especiais',
  'horarios_abertos', 'fichas_do_atendimento', 'fotos_da_galeria', 'fotos_do_corte', 'avaliacoes']) t;
select pg_temp.igual('conta sem salão, agendamentos: nenhuma linha', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  'select to_jsonb((select count(id) from public.agendamentos))', '0');
select pg_temp.recusa('conta sem salão não vê a equipe', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  'select public.equipe_do_salao()', 'sem_permissao');
select pg_temp.igual('conta sem salão não tem salão', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  'select to_jsonb(privado.meu_salao())', 'null');


select pg_temp.confere('--- CRIAR SALÃO', true);

select pg_temp.guarde('saloes_antes', (select count(*)::text from public.salao));

select pg_temp.recusa('nome do salão curto é recusado', current_user, null,
  $c$select privado.criar_salao('B', 'exemplo-b-teste', 'Dona Bexemplo', 'dono.b@exemplo.com')$c$, 'nome_do_salao_invalido');
select pg_temp.recusa('nome do dono curto é recusado', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'exemplo-b-teste', ' D ', 'dono.b@exemplo.com')$c$, 'nome_do_dono_invalido');
select pg_temp.recusa('link reservado "' || s || '" é recusado', current_user, null,
  format($c$select privado.criar_salao('Salão Bexemplo', %L, 'Dona Bexemplo', 'dono.b@exemplo.com')$c$, s), 'link_invalido')
from unnest(array['salao', 'servicos', 'agendar', 'meus-agendamentos', 'avaliar', 'entrar', 'assets', 'admin', 'marca-ai']) s;
select pg_temp.recusa('link "' || s || '" fora do formato é recusado', current_user, null,
  format($c$select privado.criar_salao('Salão Bexemplo', %L, 'Dona Bexemplo', 'dono.b@exemplo.com')$c$, s), 'link_invalido')
from unnest(array['ab', 'Salao-B', 'salao--b', '-salao-b', 'salao b', 'salão-b', '', repeat('a', 61)]) s;
select pg_temp.recusa('link que começa com salao é recusado, mesmo sendo o de outro salão', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'salao-exemplo', 'Dona Bexemplo', 'dono.b@exemplo.com')$c$, 'link_invalido');
select pg_temp.recusa('e-mail sem conta é recusado', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'exemplo-b-teste', 'Dona Bexemplo', 'ninguem@exemplo.com')$c$, 'conta_nao_encontrada');
select pg_temp.recusa('conta do dono de outro salão é recusada', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'exemplo-b-teste', 'Dona Bexemplo', 'dono.a@exemplo.com')$c$, 'conta_ja_e_da_equipe');
select pg_temp.recusa('conta de cliente com agendamentos guardados é recusada', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'exemplo-b-teste', 'Dona Bexemplo', 'cliente.com.codigos@exemplo.com')$c$, 'conta_de_cliente');
select pg_temp.recusa('conta ligada a um cliente de salão é recusada', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'exemplo-b-teste', 'Dona Bexemplo', 'cliente.do.salao@exemplo.com')$c$, 'conta_de_cliente');
select pg_temp.recusa('conta criada pelo cadastro aberto, sem convite do painel, é recusada', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'exemplo-b-teste', 'Dona Bexemplo', 'cadastro.sozinho@exemplo.com')$c$, 'conta_sem_convite');
select pg_temp.recusa('conta que já existia antes do convite é recusada', current_user, null,
  $c$select privado.criar_salao('Salão Bexemplo', 'exemplo-b-teste', 'Dona Bexemplo', 'cadastrado.antes@exemplo.com')$c$, 'conta_criada_antes_do_convite');
select pg_temp.confere('nenhuma tentativa recusada deixou salão criado',
  (select count(*) from public.salao) = pg_temp.id('saloes_antes')::bigint);

select pg_temp.guarde('criado_b', coalesce(pg_temp.aceita('cria o salão B com a conta que já criou a senha (e-mail com maiúsculas e espaços)', current_user, null,
  $c$select privado.criar_salao('  Salão Bexemplo ', ' exemplo-b-teste ', ' Dona Bexemplo ', '  Dono.B@Exemplo.com ')$c$)::text, '{}'));
insert into public.salao (slug, nome) select 'exemplo-b-teste', 'Salão Bexemplo' where pg_temp.salao_b() is null;
insert into public.profissionais (salao_id, user_id, nome, papel)
select pg_temp.salao_b(), 'c6000000-0000-4000-8000-000000000011', 'Dona Bexemplo', 'dono'
where not exists (select 1 from public.profissionais where salao_id = pg_temp.salao_b());
select pg_temp.confere('devolve o salão, o dono e o link',
  pg_temp.id('criado_b')::jsonb ->> 'slug' = 'exemplo-b-teste'
  and pg_temp.id('criado_b')::jsonb ->> 'link' = '/exemplo-b-teste'
  and (pg_temp.id('criado_b')::jsonb ->> 'salao_id')::uuid = pg_temp.salao_b(),
  pg_temp.id('criado_b'));
select pg_temp.confere('o salão B nasce com o nome limpo e os valores padrão',
  exists (select 1 from public.salao s where s.id = pg_temp.salao_b() and s.nome = 'Salão Bexemplo'
    and s.intervalo_minutos = 30 and not s.pix_ativo and s.whatsapp is null and s.descricao is null));
select pg_temp.confere('o dono B fica ligado à conta, ativo e como dono',
  exists (select 1 from public.profissionais p where p.salao_id = pg_temp.salao_b() and p.nome = 'Dona Bexemplo'
    and p.user_id = 'c6000000-0000-4000-8000-000000000011' and p.papel = 'dono' and p.ativo
    and p.id = (pg_temp.id('criado_b')::jsonb ->> 'dono_id')::bigint));
select pg_temp.igual('depois do criar_salao, o login acha o profissional dono', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  $c$select to_jsonb(papel) from public.profissionais where user_id = auth.uid()$c$, '"dono"');
select pg_temp.confere('o dono B passa a ser do salão B',
  (pg_temp.rodar('authenticated', 'c6000000-0000-4000-8000-000000000011', 'select to_jsonb(privado.meu_salao())') ->> 'resultado')
    = pg_temp.salao_b()::text);
select pg_temp.recusa('o dono B não usa a conta de cliente', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  'select public.codigos_da_conta()', 'conta_da_equipe');
select pg_temp.recusa('a mesma conta não cria um segundo salão', current_user, null,
  $c$select privado.criar_salao('Salão Cexemplo', 'exemplo-c-teste', 'Dona Bexemplo', 'dono.b@exemplo.com')$c$, 'conta_ja_e_da_equipe');
select pg_temp.recusa('o link do salão B não serve para outro', current_user, null,
  $c$select privado.criar_salao('Salão Cexemplo', 'exemplo-b-teste', 'Dono Cexemplo', 'dono.c@exemplo.com')$c$, 'link_em_uso');

select pg_temp.guarde('criado_c', coalesce(pg_temp.aceita('cria o salão C com uma conta que ainda não entrou', current_user, null,
  $c$select privado.criar_salao('Salão Cexemplo', 'exemplo-c-teste', 'Dono Cexemplo', 'dono.c@exemplo.com')$c$)::text, '{}'));
select pg_temp.igual('apaga o salão C, que está vazio, e devolve o login para apagar no painel', current_user, null,
  $c$select privado.apagar_salao_novo('exemplo-c-teste')$c$,
  '{"apagado": "exemplo-c-teste", "logins_para_apagar_no_painel": ["dono.c@exemplo.com"]}');
select pg_temp.confere('o salão C e o profissional dele somem, e a conta continua',
  not exists (select 1 from public.salao where slug = 'exemplo-c-teste')
  and not exists (select 1 from public.profissionais where user_id = 'c6000000-0000-4000-8000-000000000041')
  and exists (select 1 from auth.users where id = 'c6000000-0000-4000-8000-000000000041'));
select pg_temp.recusa('não apaga o salão de exemplo, que tem agendamentos', current_user, null,
  $c$select privado.apagar_salao_novo('salao-exemplo')$c$, 'salao_em_uso');
select pg_temp.recusa('salão que não existe', current_user, null,
  $c$select privado.apagar_salao_novo('nao-existe')$c$, 'nao_encontrado');


select pg_temp.confere('--- REGRAS DO SALÃO', true);

select pg_temp.aceita('o dono continua salvando o nome do salão (a regra do link não atrapalha)', 'authenticated',
  'c6000000-0000-4000-8000-000000000001', $c$update public.salao set nome = 'Salão Exemplo' where true$c$);
select pg_temp.aceita('o dono salva WhatsApp e telefone no formato certo', 'authenticated',
  'c6000000-0000-4000-8000-000000000001', $c$update public.salao set whatsapp = '5500900000000', telefone = '0030000000' where true$c$);
select pg_temp.recusa('WhatsApp sem o 55 é recusado', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  $c$update public.salao set whatsapp = '00900000000' where true$c$, 'salao_whatsapp_formato');
select pg_temp.recusa('WhatsApp com letras é recusado', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  $c$update public.salao set whatsapp = '55009000abcd' where true$c$, 'salao_whatsapp_formato');
select pg_temp.recusa('telefone com símbolos é recusado', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  $c$update public.salao set telefone = '(00) 3000-0000' where true$c$, 'salao_telefone_formato');
select pg_temp.recusa('endereço com mais de 200 letras é recusado', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$update public.salao set endereco = %L where true$c$, repeat('a', 201)), 'salao_endereco_tamanho');
select pg_temp.recusa('o dono não troca o link do salão', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  $c$update public.salao set slug = 'outro-link' where true$c$, 'permission denied');

select pg_temp.confere('--- FOTO DA CAPA', true);

select pg_temp.confere('ninguém da API altera a foto da capa; os outros campos do dono continuam liberados',
  not has_column_privilege('authenticated', 'public.salao', 'foto_capa_url', 'update')
  and not has_column_privilege('anon', 'public.salao', 'foto_capa_url', 'update')
  and has_column_privilege('authenticated', 'public.salao', 'nome', 'update')
  and has_column_privilege('authenticated', 'public.salao', 'whatsapp', 'update')
  and has_column_privilege('authenticated', 'public.salao', 'foto_capa_url', 'select'));
select pg_temp.recusa('o dono não grava a foto da capa nem com um caminho certo', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  $c$update public.salao set foto_capa_url = id::text || '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp' where true$c$, 'permission denied');
select pg_temp.recusa('o dono não apaga a foto da capa pela API', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  $c$update public.salao set foto_capa_url = null where true$c$, 'permission denied');
select pg_temp.aceita('pelo SQL Editor, a capa aceita um arquivo do Storage na pasta do próprio salão (webp)', current_user, null,
  $c$update public.salao set foto_capa_url = id::text || '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp' where slug = 'salao-exemplo'$c$);
select pg_temp.aceita('pelo SQL Editor, a capa aceita jpg e volta a ficar vazia', current_user, null,
  $c$update public.salao set foto_capa_url = id::text || '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.jpg' where slug = 'salao-exemplo'$c$);
select pg_temp.confere('a vitrine devolve só o caminho, sem endereço de site',
  public.vitrine('salao-exemplo') -> 'salao' ->> 'foto_capa_url'
    = (select id::text from public.salao where slug = 'salao-exemplo') || '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.jpg');
select pg_temp.aceita('pelo SQL Editor, a capa pode ficar vazia', current_user, null,
  $c$update public.salao set foto_capa_url = null where slug = 'salao-exemplo'$c$);
select pg_temp.recusa('capa "' || u || '" é recusada', current_user, null,
  format($c$update public.salao set foto_capa_url = %L where slug = 'salao-exemplo'$c$, u), 'salao_foto_capa_no_storage')
from unnest(array[
  'https://exemplo.com/capa.jpg',
  'http://exemplo.com/capa.webp',
  '//exemplo.com/capa.jpg',
  'data:image/png;base64,AAAA',
  'javascript:alert(1)'
]) u;
select pg_temp.recusa('capa com o endereço público do Storage, de qualquer projeto, é recusada', current_user, null,
  $c$update public.salao set foto_capa_url = 'https://exemplo.supabase.co/storage/v1/object/public/galeria/' || id::text
    || '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp' where slug = 'salao-exemplo'$c$, 'salao_foto_capa_no_storage');
select pg_temp.recusa('capa na pasta de outro salão é recusada', current_user, null,
  $c$update public.salao set foto_capa_url = (select id::text from public.salao where slug = 'exemplo-b-teste')
    || '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp' where slug = 'salao-exemplo'$c$, 'salao_foto_capa_no_storage');
select pg_temp.recusa('capa "' || c || '" é recusada', current_user, null,
  format($c$update public.salao set foto_capa_url = id::text || %L where slug = 'salao-exemplo'$c$, c), 'salao_foto_capa_no_storage')
from unnest(array[
  '/6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp',
  '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.png',
  '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp?x=1',
  '/../capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp',
  '/sub/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp',
  '/capa-6A0E1F2B-3C4D-4E5F-8A9B-0C1D2E3F4A5B.webp',
  '/capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp' || chr(10)
]) c;
select pg_temp.recusa('caminho sem a pasta do salão é recusado', current_user, null,
  $c$update public.salao set foto_capa_url = 'capa-6a0e1f2b-3c4d-4e5f-8a9b-0c1d2e3f4a5b.webp' where slug = 'salao-exemplo'$c$, 'salao_foto_capa_no_storage');
select pg_temp.recusa('salão novo não nasce com capa de fora', current_user, null,
  $c$insert into public.salao (slug, nome, foto_capa_url) values ('capa-de-fora', 'Salão Capa Exemplo', 'https://exemplo.com/capa.jpg')$c$,
  'salao_foto_capa_no_storage');
select pg_temp.recusa('nem o banco aceita um salão com link reservado', current_user, null,
  $c$insert into public.salao (slug, nome) values ('servicos', 'Salão Reservado Exemplo')$c$, 'salao_slug_permitido');


select pg_temp.confere('--- DADOS DO SALÃO B', true);

with x as (insert into public.profissionais (salao_id, user_id, nome, papel)
  values (pg_temp.salao_b(), 'c6000000-0000-4000-8000-000000000012', 'Profissional Bexemplo', 'profissional') returning id)
select pg_temp.guarde('b_prof', id::text) from x;
select pg_temp.guarde('b_dono', (select id::text from public.profissionais where salao_id = pg_temp.salao_b() and papel = 'dono'));
with x as (insert into public.categorias (salao_id, nome) values (pg_temp.salao_b(), 'Cabelo Bexemplo') returning id)
select pg_temp.guarde('b_categoria', id::text) from x;
with x as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco, retorno_dias)
  values (pg_temp.salao_b(), pg_temp.id('b_categoria')::bigint, 'Corte Bexemplo', 30, 50, 30) returning id)
select pg_temp.guarde('b_servico', id::text) from x;
with x as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values (pg_temp.salao_b(), pg_temp.id('b_categoria')::bigint, 'Escova Bexemplo', 30, 40) returning id)
select pg_temp.guarde('b_servico2', id::text) from x;
with x as (insert into public.servico_variacoes (salao_id, servico_id, nome, preco, duracao_min)
  values (pg_temp.salao_b(), pg_temp.id('b_servico2')::bigint, 'Longo Bexemplo', 70, 45) returning id)
select pg_temp.guarde('b_variacao', id::text) from x;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
select pg_temp.salao_b(), p, s
from unnest(array[pg_temp.id('b_prof')::bigint, pg_temp.id('b_dono')::bigint]) p,
     unnest(array[pg_temp.id('b_servico')::bigint, pg_temp.id('b_servico2')::bigint]) s;
insert into public.profissional_variacoes (salao_id, profissional_id, variacao_id, preco)
values (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, pg_temp.id('b_variacao')::bigint, 70);
insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
select pg_temp.salao_b(), p, d, '08:00', '20:00'
from unnest(array[pg_temp.id('b_prof')::bigint, pg_temp.id('b_dono')::bigint]) p, generate_series(0, 6) d;
insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, now() + interval '10 days', now() + interval '10 days 1 hour', 'Bloqueio Bexemplo');
insert into public.horarios_especiais (salao_id, profissional_id, data, inicio, fim)
values (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, current_date + 30, '09:00', '12:00');
with x as (insert into public.clientes (salao_id, nome, telefone, observacoes)
  values (pg_temp.salao_b(), 'Cliente Bexemplo', '00900000961', 'Observação Bexemplo') returning id)
select pg_temp.guarde('b_cliente', id::text) from x;

with x as (insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, codigo_hash)
  values (pg_temp.salao_b(), pg_temp.id('b_cliente')::bigint, pg_temp.id('b_prof')::bigint,
          date_trunc('minute', now()) + interval '90 minutes', date_trunc('minute', now()) + interval '120 minutes',
          'agendado', 'salao', extensions.digest(pg_temp.codigo('b-futuro'), 'sha256')) returning id)
select pg_temp.guarde('b_ag', id::text) from x;
with x as (insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, codigo_hash)
  values (pg_temp.salao_b(), pg_temp.id('b_cliente')::bigint, pg_temp.id('b_prof')::bigint,
          date_trunc('minute', now()) - interval '40 days', date_trunc('minute', now()) - interval '40 days' + interval '30 minutes',
          'concluido', 'salao', extensions.digest(pg_temp.codigo('b-passado'), 'sha256')) returning id)
select pg_temp.guarde('b_ag_passado', id::text) from x;
with x as (insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, codigo_hash)
  values (pg_temp.salao_b(), pg_temp.id('b_cliente')::bigint, pg_temp.id('b_prof')::bigint,
          date_trunc('minute', now()) - interval '5 days', date_trunc('minute', now()) - interval '5 days' + interval '30 minutes',
          'concluido', 'salao', extensions.digest(pg_temp.codigo('b-avaliar'), 'sha256')) returning id)
select pg_temp.guarde('b_ag_avaliar', id::text) from x;
insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
select pg_temp.salao_b(), pg_temp.id(a)::bigint, pg_temp.id('b_servico')::bigint, 50, 30
from unnest(array['b_ag', 'b_ag_passado', 'b_ag_avaliar']) a;

with x as (insert into public.fichas_do_atendimento (salao_id, agendamento_id, cliente_id, registrado_por, como_foi_feito)
  values (pg_temp.salao_b(), pg_temp.id('b_ag_passado')::bigint, pg_temp.id('b_cliente')::bigint, pg_temp.id('b_prof')::bigint,
          'Ficha Bexemplo') returning id)
select pg_temp.guarde('b_ficha', id::text) from x;
select pg_temp.guarde('b_arquivo', pg_temp.salao_b()::text || '/' || gen_random_uuid()::text);
insert into storage.objects (bucket_id, name, owner_id) values
  ('galeria', pg_temp.id('b_arquivo') || '.webp', 'c6000000-0000-4000-8000-000000000012'),
  ('galeria', pg_temp.id('b_arquivo') || '-mini.webp', 'c6000000-0000-4000-8000-000000000012');
with x as (insert into public.fotos_da_galeria (salao_id, caminho, caminho_miniatura, largura, altura, legenda, servico_id,
    profissional_id, enviado_por, cliente_id, agendamento_id, autorizada_em)
  values (pg_temp.salao_b(), pg_temp.id('b_arquivo') || '.webp', pg_temp.id('b_arquivo') || '-mini.webp', 1200, 1600,
          'Foto Bexemplo', pg_temp.id('b_servico')::bigint, pg_temp.id('b_prof')::bigint, pg_temp.id('b_prof')::bigint,
          pg_temp.id('b_cliente')::bigint, pg_temp.id('b_ag_passado')::bigint, now()) returning id)
select pg_temp.guarde('b_foto', id::text) from x;
select pg_temp.guarde('b_arquivo_corte', pg_temp.salao_b()::text || '/equipe-' || gen_random_uuid()::text);
insert into storage.objects (bucket_id, name, owner_id) values
  ('cortes', pg_temp.id('b_arquivo_corte') || '.webp', 'c6000000-0000-4000-8000-000000000012'),
  ('cortes', pg_temp.id('b_arquivo_corte') || '-mini.webp', 'c6000000-0000-4000-8000-000000000012');
with x as (insert into public.fotos_do_corte (salao_id, agendamento_id, origem, vaga, caminho, caminho_miniatura, largura, altura, enviado_por)
  values (pg_temp.salao_b(), pg_temp.id('b_ag_passado')::bigint, 'equipe', 1, pg_temp.id('b_arquivo_corte') || '.webp',
          pg_temp.id('b_arquivo_corte') || '-mini.webp', 960, 1280, pg_temp.id('b_prof')::bigint) returning id)
select pg_temp.guarde('b_corte', id::text) from x;
insert into public.avaliacoes (salao_id, agendamento_id, profissional_id, atendimento_em, nota, comentario)
select pg_temp.salao_b(), a.id, a.profissional_id, a.inicio, 5, 'Comentário Bexemplo'
from public.agendamentos a where a.id = pg_temp.id('b_ag_passado')::bigint;
insert into privado.pedidos_de_avaliacao (salao_id, agendamento_id, token_hash, pedido_por)
values (pg_temp.salao_b(), pg_temp.id('b_ag_avaliar')::bigint, extensions.digest('token-bexemplo', 'sha256'), pg_temp.id('b_dono')::bigint);
insert into privado.retornos_avisados (agendamento_id, salao_id, avisado_por)
values (pg_temp.id('b_ag_passado')::bigint, pg_temp.salao_b(), pg_temp.id('b_dono')::bigint);
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
values (pg_temp.salao_b(), pg_temp.id('b_ag')::bigint, 'https://fcm.googleapis.com/fcm/send/bexemplo',
        repeat('B', 87), repeat('b', 22), now() - interval '1 day');
with x as (insert into privado.lista_de_espera (salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash,
    endpoint, p256dh, auth, tinha_vaga)
  values (pg_temp.salao_b(), current_date + 2, pg_temp.id('b_prof')::bigint,
          jsonb_build_array(jsonb_build_object('servico_id', pg_temp.id('b_servico')::bigint)), 'qualquer', 'Espera Bexemplo',
          '00900000963', extensions.digest(pg_temp.codigo('b-espera'), 'sha256'),
          'https://fcm.googleapis.com/fcm/send/espera-bexemplo', repeat('E', 87), repeat('e', 22), false) returning id)
select pg_temp.guarde('b_espera', id::text) from x;

with x as (insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, codigo_hash)
  values ('00000000-0000-4000-8000-000000000001', 1, 1,
          (current_date + 20 + time '07:00') at time zone 'America/Sao_Paulo',
          (current_date + 20 + time '07:30') at time zone 'America/Sao_Paulo',
          'agendado', 'salao', extensions.digest(pg_temp.codigo('a-futuro'), 'sha256')) returning id)
select pg_temp.guarde('a_ag', id::text) from x;
insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
values ('00000000-0000-4000-8000-000000000001', pg_temp.id('a_ag')::bigint, 1, 40, 30);
select pg_temp.guarde('a_arquivo', '00000000-0000-4000-8000-000000000001/' || gen_random_uuid()::text);
insert into storage.objects (bucket_id, name, owner_id) values
  ('galeria', pg_temp.id('a_arquivo') || '.webp', 'c6000000-0000-4000-8000-000000000002'),
  ('galeria', pg_temp.id('a_arquivo') || '-mini.webp', 'c6000000-0000-4000-8000-000000000002');
with x as (insert into public.fotos_da_galeria (salao_id, caminho, caminho_miniatura, largura, altura, legenda,
    profissional_id, enviado_por, autorizada_em)
  values ('00000000-0000-4000-8000-000000000001', pg_temp.id('a_arquivo') || '.webp', pg_temp.id('a_arquivo') || '-mini.webp',
          1200, 1600, 'Foto Aexemplo', 2, 2, now()) returning id)
select pg_temp.guarde('a_foto', id::text) from x;
select pg_temp.guarde('a_arquivo_corte', '00000000-0000-4000-8000-000000000001' || '/equipe-' || gen_random_uuid()::text);
insert into storage.objects (bucket_id, name, owner_id) values
  ('cortes', pg_temp.id('a_arquivo_corte') || '.webp', 'c6000000-0000-4000-8000-000000000002'),
  ('cortes', pg_temp.id('a_arquivo_corte') || '-mini.webp', 'c6000000-0000-4000-8000-000000000002');
with x as (insert into public.fotos_do_corte (salao_id, agendamento_id, origem, vaga, caminho, caminho_miniatura, largura, altura, enviado_por)
  values ('00000000-0000-4000-8000-000000000001', 1, 'equipe', 1, pg_temp.id('a_arquivo_corte') || '.webp',
          pg_temp.id('a_arquivo_corte') || '-mini.webp', 960, 1280, 2) returning id)
select pg_temp.guarde('a_corte', id::text) from x;
with x as (insert into privado.lista_de_espera (salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash)
  values ('00000000-0000-4000-8000-000000000001', current_date + 2, null, '[{"servico_id": 1}]', 'qualquer', 'Espera Aexemplo',
          '00900000965', extensions.digest(pg_temp.codigo('a-espera'), 'sha256')) returning id)
select pg_temp.guarde('a_espera', id::text) from x;
with x as (insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim)
  values (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, current_date + 12, '20:00', '21:00') returning id)
select pg_temp.guarde('b_aberto', id::text) from x;
with x as (insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim)
  values ('00000000-0000-4000-8000-000000000001', 1, current_date + 12, '20:00', '21:00') returning id)
select pg_temp.guarde('a_aberto', id::text) from x;
with x as (insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, (current_date - 1 + time '10:00') at time zone 'America/Sao_Paulo',
    (current_date - 1 + time '11:00') at time zone 'America/Sao_Paulo', 'Fechado Bexemplo', 'ocupado') returning id)
select pg_temp.guarde('b_fechado', id::text) from x;
with x as (insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values ('00000000-0000-4000-8000-000000000001', 1, (current_date - 1 + time '10:00') at time zone 'America/Sao_Paulo',
    (current_date - 1 + time '11:00') at time zone 'America/Sao_Paulo', 'Fechado Aexemplo', 'ocupado') returning id)
select pg_temp.guarde('a_fechado', id::text) from x;

with x as (insert into public.despesas_fixas (salao_id, descricao, valor, forma_pagamento, categoria, dia, lancada_ate)
  values (pg_temp.salao_b(), 'Aluguel Bexemplo', 900, 'boleto', 'aluguel', 5, date_trunc('month', current_date)::date) returning id)
select pg_temp.guarde('b_despesa_fixa', id::text) from x;
with x as (insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data)
  values (pg_temp.salao_b(), 'Shampoo Bexemplo', 35, 'pix', 'produtos', current_date) returning id)
select pg_temp.guarde('b_despesa', id::text) from x;
with x as (insert into public.despesas_fixas (salao_id, descricao, valor, forma_pagamento, categoria, dia, lancada_ate)
  values ('00000000-0000-4000-8000-000000000001', 'Aluguel Aexemplo', 800, 'boleto', 'aluguel', 5, date_trunc('month', current_date)::date) returning id)
select pg_temp.guarde('a_despesa_fixa', id::text) from x;
with x as (insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data)
  values ('00000000-0000-4000-8000-000000000001', 'Shampoo Aexemplo', 25, 'pix', 'produtos', current_date) returning id)
select pg_temp.guarde('a_despesa', id::text) from x;

insert into public.regras_de_comissao (salao_id, profissional_id, servico_id, percentual) values
  (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, null, 40),
  (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, pg_temp.id('b_servico')::bigint, 50),
  ('00000000-0000-4000-8000-000000000001', 2, null, 35);
with x as (insert into public.pagamentos_de_comissao (salao_id, profissional_id, de, ate, valor, quantidade, despesa_id)
  values (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, current_date - 30, current_date, 20, 1, pg_temp.id('b_despesa')::bigint) returning id)
select pg_temp.guarde('b_pagamento', id::text) from x;
insert into public.comissoes (agendamento_id, salao_id, profissional_id, atendimento_em, valor_cobrado, valor, itens, pagamento_id)
select a.id, a.salao_id, a.profissional_id, a.inicio, 40, 20, '[]', pg_temp.id('b_pagamento')::bigint
from public.agendamentos a where a.id = pg_temp.id('b_ag_passado')::bigint;
with x as (insert into public.pagamentos_de_comissao (salao_id, profissional_id, de, ate, valor, quantidade, despesa_id)
  values ('00000000-0000-4000-8000-000000000001', 2, current_date - 30, current_date, 15, 1, pg_temp.id('a_despesa')::bigint) returning id)
select pg_temp.guarde('a_pagamento', id::text) from x;

with x as (insert into privado.aparelhos_da_equipe (salao_id, profissional_id, conta, endpoint, p256dh, auth)
  values (pg_temp.salao_b(), pg_temp.id('b_prof')::bigint, 'c6000000-0000-4000-8000-000000000012',
          'https://fcm.googleapis.com/fcm/send/aparelho-bexemplo', repeat('A', 87), repeat('a', 22)) returning id)
select pg_temp.guarde('b_aparelho', id::text) from x;
insert into privado.avisos_da_equipe (salao_id, aparelho_id, titulo, corpo, url)
values (pg_temp.salao_b(), pg_temp.id('b_aparelho')::bigint, 'Novo agendamento', 'Corte Bexemplo · seg 10/12 10:00',
        '/salao?data=' || to_char(current_date + 3, 'YYYY-MM-DD'));
insert into privado.avisos_do_cliente (salao_id, lote, tipo, endpoint, p256dh, auth, agendamentos, primeiro_inicio)
values (pg_temp.salao_b(), 'lote-bexemplo', 'cancelado', 'https://fcm.googleapis.com/fcm/send/bexemplo', repeat('B', 87), repeat('b', 22),
        array[pg_temp.id('b_ag')::bigint], now() + interval '90 minutes');
insert into privado.codigos_da_conta (conta, salao_id, agendamento_id, codigo)
values ('c6000000-0000-4000-8000-000000000031', pg_temp.salao_b(), pg_temp.id('b_ag')::bigint, pg_temp.codigo('b-futuro'));
insert into privado.avisos_do_fusivel (salao_id, avisado_em) values (pg_temp.salao_b(), now() - interval '1 hour');
insert into privado.clientes_avisados_do_balcao (salao_id, cliente_id, profissional_id)
values (pg_temp.salao_b(), pg_temp.id('b_cliente')::bigint, pg_temp.id('b_prof')::bigint);

select pg_temp.confere('os dados do salão B foram montados',
  (select count(*) from public.agendamentos where salao_id = pg_temp.salao_b()) = 3
  and (select count(*) from public.fotos_da_galeria where salao_id = pg_temp.salao_b()) = 1
  and (select count(*) from privado.lista_de_espera where salao_id = pg_temp.salao_b()) = 1
  and (select count(*) from privado.aparelhos_da_equipe where salao_id = pg_temp.salao_b()) = 1
  and (select count(*) from privado.avisos_da_equipe where salao_id = pg_temp.salao_b()) = 1
  and (select count(*) from privado.avisos_do_cliente where salao_id = pg_temp.salao_b()) = 1
  and (select count(*) from privado.codigos_da_conta where salao_id = pg_temp.salao_b()) = 1);


create temp table alvos (vitima text, chave text, valor text, primary key (vitima, chave));
insert into pg_temp.alvos values
  ('B', 'salao', pg_temp.salao_b()::text),
  ('B', 'ag', pg_temp.id('b_ag')),
  ('B', 'ag_passado', pg_temp.id('b_ag_passado')),
  ('B', 'cliente', pg_temp.id('b_cliente')),
  ('B', 'servico', pg_temp.id('b_servico')),
  ('B', 'categoria', pg_temp.id('b_categoria')),
  ('B', 'prof', pg_temp.id('b_prof')),
  ('B', 'foto', pg_temp.id('b_foto')),
  ('B', 'corte', pg_temp.id('b_corte')),
  ('B', 'arquivo_corte', pg_temp.id('b_arquivo_corte')),
  ('B', 'espera', pg_temp.id('b_espera')),
  ('B', 'despesa', pg_temp.id('b_despesa')),
  ('B', 'despesa_fixa', pg_temp.id('b_despesa_fixa')),
  ('B', 'pagamento', pg_temp.id('b_pagamento')),
  ('B', 'aberto', pg_temp.id('b_aberto')),
  ('B', 'fechado', pg_temp.id('b_fechado')),
  ('B', 'arquivo', pg_temp.id('b_arquivo')),
  ('B', 'meu_slug', 'salao-exemplo'),
  ('B', 'meu_ag', pg_temp.id('a_ag')),
  ('B', 'meu_codigo', pg_temp.codigo('a-futuro')),
  ('B', 'meu_servico', '1'),
  ('B', 'meu_prof', '1'),
  ('B', 'meu_cliente', '1'),
  ('B', 'meu_dono', 'c6000000-0000-4000-8000-000000000001'),
  ('B', 'minha_pasta', '00000000-0000-4000-8000-000000000001'),
  ('A', 'salao', '00000000-0000-4000-8000-000000000001'),
  ('A', 'ag', pg_temp.id('a_ag')),
  ('A', 'ag_passado', '1'),
  ('A', 'cliente', '1'),
  ('A', 'servico', '1'),
  ('A', 'categoria', (select categoria_id::text from public.servicos where id = 1)),
  ('A', 'prof', '1'),
  ('A', 'foto', pg_temp.id('a_foto')),
  ('A', 'corte', pg_temp.id('a_corte')),
  ('A', 'arquivo_corte', pg_temp.id('a_arquivo_corte')),
  ('A', 'espera', pg_temp.id('a_espera')),
  ('A', 'despesa', pg_temp.id('a_despesa')),
  ('A', 'despesa_fixa', pg_temp.id('a_despesa_fixa')),
  ('A', 'pagamento', pg_temp.id('a_pagamento')),
  ('A', 'aberto', pg_temp.id('a_aberto')),
  ('A', 'fechado', pg_temp.id('a_fechado')),
  ('A', 'arquivo', pg_temp.id('a_arquivo')),
  ('A', 'meu_slug', 'exemplo-b-teste'),
  ('A', 'meu_ag', pg_temp.id('b_ag')),
  ('A', 'meu_codigo', pg_temp.codigo('b-futuro')),
  ('A', 'meu_servico', pg_temp.id('b_servico')),
  ('A', 'meu_prof', pg_temp.id('b_prof')),
  ('A', 'meu_cliente', pg_temp.id('b_cliente')),
  ('A', 'meu_dono', 'c6000000-0000-4000-8000-000000000011'),
  ('A', 'minha_pasta', pg_temp.salao_b()::text);

create temp table atacantes (vitima text, papel text, usuario uuid, nome text);
insert into pg_temp.atacantes values
  ('B', 'authenticated', 'c6000000-0000-4000-8000-000000000001', 'dono A'),
  ('B', 'authenticated', 'c6000000-0000-4000-8000-000000000002', 'profissional A'),
  ('B', 'authenticated', 'c6000000-0000-4000-8000-000000000031', 'conta de cliente'),
  ('B', 'anon', null, 'visitante'),
  ('A', 'authenticated', 'c6000000-0000-4000-8000-000000000011', 'dono B'),
  ('A', 'authenticated', 'c6000000-0000-4000-8000-000000000012', 'profissional B'),
  ('A', 'anon', null, 'visitante');

create function pg_temp.montar(p_vitima text, p_comando text) returns text
language plpgsql as $$
declare
  v_comando text := p_comando;
  v_alvo record;
begin
  for v_alvo in select chave, valor from pg_temp.alvos where vitima = p_vitima order by length(chave) desc loop
    v_comando := replace(v_comando, '{' || v_alvo.chave || '}', v_alvo.valor);
  end loop;
  v_comando := replace(v_comando, '{futuro}',
    ((current_date + 3 + time '10:00') at time zone 'America/Sao_Paulo')::text);
  return v_comando;
end;
$$;

create function pg_temp.marcas_da_vitima(p_vitima text) returns text
language sql as $$
  select case p_vitima
    when 'B' then 'bexemplo|' || pg_temp.salao_b()::text
    else 'aexemplo|roberto silva|ana souza|mariana costa|corte masculino|00000000-0000-4000-8000-000000000001'
  end
$$;


select pg_temp.confere('--- TABELAS: NINGUÉM DE FORA LÊ OU MUDA O OUTRO SALÃO', true);

select pg_temp.guarde('marca_a', pg_temp.marca_do_salao('00000000-0000-4000-8000-000000000001'));
select pg_temp.guarde('marca_b', pg_temp.marca_do_salao(pg_temp.salao_b()));
select pg_temp.guarde('fotos_da_equipe', pg_temp.fotos_da_equipe());

create function pg_temp.zero(p_nome text, p_papel text, p_usuario uuid, p_comando text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(p_nome, not (r ->> 'ok')::boolean or (r ->> 'resultado')::integer = 0,
    'leu ' || coalesce(r ->> 'resultado', '?') || ' linhas');
end;
$$;

select pg_temp.zero(a.nome || ' lê 0 linhas de ' || t || ' do salão ' || a.vitima, a.papel, a.usuario,
  format('select to_jsonb(count(*)) from (select 1 from public.%I x where x.salao_id = %L) y', t, pg_temp.montar(a.vitima, '{salao}')))
from pg_temp.atacantes a,
  unnest(array['profissionais', 'categorias', 'servicos', 'servico_variacoes', 'profissional_servicos',
    'profissional_variacoes', 'horarios_trabalho', 'bloqueios', 'clientes', 'agendamentos', 'agendamento_servicos',
    'horarios_especiais', 'horarios_abertos', 'fichas_do_atendimento', 'fotos_da_galeria', 'fotos_do_corte', 'avaliacoes', 'despesas', 'despesas_fixas', 'series',
    'regras_de_comissao', 'comissoes', 'pagamentos_de_comissao']) t
order by a.vitima, a.nome, t;
select pg_temp.zero(a.nome || ' lê 0 linhas da tabela salao do salão ' || a.vitima, a.papel, a.usuario,
  format('select to_jsonb(count(*)) from (select 1 from public.salao x where x.id = %L) y', pg_temp.montar(a.vitima, '{salao}')))
from pg_temp.atacantes a;

select count(pg_temp.rodar(a.papel, a.usuario, pg_temp.montar(a.vitima, c))) as tentativas
from pg_temp.atacantes a, unnest(array[
  $c$update public.salao set nome = 'Invadido', descricao = 'Invadido' where id = '{salao}'$c$,
  $c$update public.servicos set nome = 'Invadido' where salao_id = '{salao}'$c$,
  $c$update public.categorias set nome = 'Invadido' where salao_id = '{salao}'$c$,
  $c$update public.servico_variacoes set nome = 'Invadido' where salao_id = '{salao}'$c$,
  $c$update public.horarios_trabalho set fim = '23:00' where salao_id = '{salao}'$c$,
  $c$update public.horarios_especiais set fim = '23:00' where salao_id = '{salao}'$c$,
  $c$update public.bloqueios set motivo = 'Invadido' where salao_id = '{salao}'$c$,
  $c$update public.profissional_variacoes set preco = 1 where salao_id = '{salao}'$c$,
  $c$update public.profissional_servicos set preco = 1 where salao_id = '{salao}'$c$,
  $c$delete from public.bloqueios where salao_id = '{salao}'$c$,
  $c$delete from public.horarios_trabalho where salao_id = '{salao}'$c$,
  $c$delete from public.horarios_especiais where salao_id = '{salao}'$c$,
  $c$update public.horarios_abertos set fim = '23:00' where salao_id = '{salao}'$c$,
  $c$delete from public.horarios_abertos where salao_id = '{salao}'$c$,
  $c$delete from public.profissional_variacoes where salao_id = '{salao}'$c$,
  $c$delete from public.profissional_servicos where salao_id = '{salao}'$c$,
  $c$delete from public.servico_variacoes where salao_id = '{salao}'$c$,
  $c$delete from public.servicos where salao_id = '{salao}'$c$,
  $c$delete from public.categorias where salao_id = '{salao}'$c$,
  $c$update public.despesas set valor = 1 where salao_id = '{salao}'$c$,
  $c$update public.despesas_fixas set parada_em = now() where salao_id = '{salao}'$c$,
  $c$delete from public.despesas where salao_id = '{salao}'$c$,
  $c$update public.series set frequencia = 'mensal' where salao_id = '{salao}'$c$,
  $c$update public.agendamentos set serie_id = null where salao_id = '{salao}'$c$,
  $c$update public.regras_de_comissao set percentual = 100 where salao_id = '{salao}'$c$,
  $c$delete from public.regras_de_comissao where salao_id = '{salao}'$c$,
  $c$update public.comissoes set valor = 0, pagamento_id = null where salao_id = '{salao}'$c$,
  $c$delete from public.comissoes where salao_id = '{salao}'$c$,
  $c$update public.pagamentos_de_comissao set valor = 1 where salao_id = '{salao}'$c$,
  $c$delete from public.pagamentos_de_comissao where salao_id = '{salao}'$c$,
  $c$update public.profissionais set nome = 'Invadido', papel = 'dono', ativo = false, telefone = '00900000999' where salao_id = '{salao}'$c$,
  $c$delete from public.profissionais where salao_id = '{salao}'$c$,
  $c$update public.clientes set nome = 'Invadido', observacoes = 'Invadido', telefone = '00900000998', email = 'invadido@exemplo.com' where salao_id = '{salao}'$c$,
  $c$delete from public.clientes where salao_id = '{salao}'$c$
]) c;

select pg_temp.zero(a.nome || ' não muda ' || split_part(c, '|', 1) || ' do salão ' || a.vitima, a.papel, a.usuario,
  pg_temp.montar(a.vitima, split_part(c, '|', 2)))
from pg_temp.atacantes a, unnest(array[
  $c$profissionais|with u as (update public.profissionais set nome = 'Invadido', papel = 'dono' where salao_id = '{salao}' returning 1) select to_jsonb(count(*)) from u$c$,
  $c$profissionais (desativar)|with u as (update public.profissionais set ativo = false where id = {prof} returning 1) select to_jsonb(count(*)) from u$c$,
  $c$profissionais (apagar)|with u as (delete from public.profissionais where id = {prof} returning 1) select to_jsonb(count(*)) from u$c$,
  $c$clientes|with u as (update public.clientes set nome = 'Invadido', observacoes = 'Invadido' where salao_id = '{salao}' returning 1) select to_jsonb(count(*)) from u$c$,
  $c$clientes (apagar)|with u as (delete from public.clientes where id = {cliente} returning 1) select to_jsonb(count(*)) from u$c$
]) c
order by a.vitima, a.nome, c;

select pg_temp.recusa(a.nome || ' não inclui profissional no salão ' || a.vitima, a.papel, a.usuario,
  pg_temp.montar(a.vitima, $c$insert into public.profissionais (salao_id, nome, papel) values ('{salao}', 'Invasor', 'dono')$c$))
from pg_temp.atacantes a
where a.papel = 'authenticated';

select pg_temp.zero('dono ' || v.dono || ' não leva ' || t || ' do próprio salão para o salão ' || v.vitima, 'authenticated', v.usuario,
  pg_temp.montar(v.vitima, format($c$with u as (update public.%I set salao_id = '{salao}' where salao_id = '{minha_pasta}' returning 1) select to_jsonb(count(*)) from u$c$, t)))
from (values ('B', 'A', 'c6000000-0000-4000-8000-000000000001'::uuid), ('A', 'B', 'c6000000-0000-4000-8000-000000000011'::uuid)) v(vitima, dono, usuario),
  unnest(array(
    select c.relname::text from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
      and has_any_column_privilege('authenticated', c.oid, 'update')
    order by c.relname)) t
order by v.vitima, t;
select pg_temp.confere('a conferência do salao_id passou pelas 11 tabelas que a equipe altera',
  (select string_agg(c.relname, ',' order by c.relname) from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and has_any_column_privilege('authenticated', c.oid, 'update'))
  = 'bloqueios,categorias,clientes,horarios_especiais,horarios_trabalho,profissionais,profissional_servicos,profissional_variacoes,salao,servico_variacoes,servicos');

select pg_temp.recusa(a.nome || ' não grava em ' || split_part(c, '|', 1) || ' do salão ' || a.vitima, a.papel, a.usuario,
  pg_temp.montar(a.vitima, split_part(c, '|', 2)))
from pg_temp.atacantes a, unnest(array[
  $c$categorias|insert into public.categorias (salao_id, nome) values ('{salao}', 'Invasora')$c$,
  $c$servicos|insert into public.servicos (salao_id, categoria_id, nome, duracao_min) select '{salao}', c.id, 'Invasor', 30 from public.categorias c limit 1$c$,
  $c$horarios_trabalho|insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim) values ('{salao}', {prof}, 1, '08:00', '09:00')$c$,
  $c$horarios_especiais|insert into public.horarios_especiais (salao_id, profissional_id, data, inicio, fim) values ('{salao}', {prof}, current_date + 40, '08:00', '09:00')$c$,
  $c$horarios_abertos|insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim) values ('{salao}', {prof}, current_date + 40, '20:00', '21:00')$c$,
  $c$bloqueios|insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo) values ('{salao}', {prof}, now() + interval '50 days', now() + interval '50 days 1 hour', 'Invasor')$c$,
  $c$profissional_servicos|insert into public.profissional_servicos (salao_id, profissional_id, servico_id) values ('{salao}', {meu_prof}, {servico})$c$,
  $c$servicos com categoria de fora|insert into public.servicos (salao_id, categoria_id, nome, duracao_min) values ('{minha_pasta}', {categoria}, 'Invasor', 30)$c$,
  $c$horarios_trabalho do próprio salão com profissional de fora|insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim) values ('{minha_pasta}', {prof}, 1, '08:00', '09:00')$c$,
  $c$clientes|insert into public.clientes (salao_id, nome, telefone) values ('{salao}', 'Cliente Invasor', '00900000966')$c$,
  $c$despesas|insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data) values ('{salao}', 'Invasora', 1, 'pix', 'outros', current_date)$c$,
  $c$despesas_fixas|insert into public.despesas_fixas (salao_id, descricao, valor, forma_pagamento, categoria, dia, lancada_ate) values ('{salao}', 'Invasora', 1, 'pix', 'outros', 1, date_trunc('month', current_date)::date)$c$,
  $c$series|insert into public.series (salao_id, frequencia) values ('{salao}', 'semanal')$c$,
  $c$regras_de_comissao|insert into public.regras_de_comissao (salao_id, profissional_id, percentual) values ('{salao}', {prof}, 100)$c$,
  $c$pagamentos_de_comissao|insert into public.pagamentos_de_comissao (salao_id, profissional_id, de, ate, valor, quantidade) values ('{salao}', {prof}, current_date, current_date, 1, 1)$c$
]) c
where a.papel = 'authenticated' and a.nome not like 'conta%';

select pg_temp.confere('nenhuma tentativa pelas tabelas mudou o salão B',
  pg_temp.marca_do_salao(pg_temp.salao_b()) = pg_temp.id('marca_b'));
select pg_temp.confere('nenhuma tentativa pelas tabelas mudou o salão A',
  pg_temp.marca_do_salao('00000000-0000-4000-8000-000000000001') = pg_temp.id('marca_a'));

select pg_temp.igual('o dono B vê só o próprio salão', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  'select to_jsonb(array_agg(slug)) from public.salao', '["exemplo-b-teste"]');
select pg_temp.igual('o dono B vê a própria equipe e os próprios serviços', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  $c$select jsonb_build_array((select count(*) from public.profissionais), (select count(*) from public.servicos), (select count(*) from public.clientes), (select count(id) from public.agendamentos))$c$,
  '[2, 2, 1, 3]');
select pg_temp.igual('a profissional B vê os agendamentos do salão B', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  'select to_jsonb(count(id)) from public.agendamentos', '3');


select pg_temp.confere('--- FUNÇÕES: IDS DO OUTRO SALÃO', true);

create temp table ataques (funcao text, quem text, modo text, comando text);
insert into pg_temp.ataques values
  ('apagar_ficha_do_atendimento', 'equipe', 'recusa', $c$select to_jsonb(public.apagar_ficha_do_atendimento({ag_passado})::text)$c$),
  ('apagar_foto_da_galeria', 'equipe', 'recusa', $c$select to_jsonb(public.apagar_foto_da_galeria({foto})::text)$c$),
  ('apagar_servico', 'equipe', 'recusa', $c$select to_jsonb(public.apagar_servico({servico})::text)$c$),
  ('esconder_foto_da_galeria', 'equipe', 'recusa', $c$select to_jsonb(public.esconder_foto_da_galeria({foto}, true)::text)$c$),
  ('lembrete_de_retorno', 'equipe', 'recusa', $c$select to_jsonb(public.lembrete_de_retorno({cliente}, false)::text)$c$),
  ('marcar_avisado_na_espera', 'equipe', 'recusa', $c$select to_jsonb(public.marcar_avisado_na_espera({espera})::text)$c$),
  ('marcar_pix_pago', 'equipe', 'recusa', $c$select to_jsonb(public.marcar_pix_pago({ag}, true)::text)$c$),
  ('marcar_retorno_avisado', 'equipe', 'recusa', $c$select to_jsonb(public.marcar_retorno_avisado({ag_passado})::text)$c$),
  ('mudar_status_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.mudar_status_agendamento({ag}, 'cancelado', null, null)::text)$c$),
  ('pedir_avaliacao', 'equipe', 'recusa', $c$select to_jsonb(public.pedir_avaliacao({ag_passado})::text)$c$),
  ('registrar_foto_da_galeria', 'equipe', 'recusa', $c$select to_jsonb(public.registrar_foto_da_galeria(jsonb_build_object('caminho', '{arquivo}.webp', 'caminho_miniatura', '{arquivo}-mini.webp', 'largura', 1200, 'altura', 1600, 'autorizada', true))::text)$c$),
  ('registrar_foto_da_galeria', 'equipe', 'recusa', $c$select to_jsonb(public.registrar_foto_da_galeria(jsonb_build_object('caminho', '{minha_pasta}/' || gen_random_uuid() || '.webp', 'caminho_miniatura', '{minha_pasta}/' || gen_random_uuid() || '-mini.webp', 'largura', 1200, 'altura', 1600, 'autorizada', true, 'servico_id', {servico}))::text)$c$),
  ('remover_da_agenda', 'equipe', 'sem_dados', $c$select to_jsonb(public.remover_da_agenda(array[{ag_passado}]::bigint[])::text)$c$),
  ('remover_dados_do_cliente', 'equipe', 'recusa', $c$select to_jsonb(public.remover_dados_do_cliente({cliente})::text)$c$),
  ('retorno_do_cliente', 'equipe', 'recusa', $c$select to_jsonb(public.retorno_do_cliente({cliente})::text)$c$),
  ('salao_criar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_criar_agendamento(jsonb_build_array(jsonb_build_object('servico_id', {servico})), {meu_prof}, '{futuro}', {meu_cliente})::text)$c$),
  ('salao_criar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_criar_agendamento(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, '{futuro}', {meu_cliente})::text)$c$),
  ('salao_criar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_criar_agendamento(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {meu_prof}, '{futuro}', {cliente})::text)$c$),
  ('salao_dias_abertos', 'equipe', 'recusa', $c$select to_jsonb(public.salao_dias_abertos(jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, current_date, current_date + 7)::text)$c$),
  ('salao_dias_abertos', 'equipe', 'recusa', $c$select to_jsonb(public.salao_dias_abertos(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, current_date, current_date + 7)::text)$c$),
  ('salao_horarios_livres', 'equipe', 'recusa', $c$select to_jsonb(public.salao_horarios_livres(jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, current_date + 3)::text)$c$),
  ('salao_horarios_livres', 'equipe', 'recusa', $c$select to_jsonb(public.salao_horarios_livres(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, current_date + 3)::text)$c$),
  ('salvar_ficha_do_atendimento', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_ficha_do_atendimento({ag_passado}, '{"como_foi_feito": "Invadido"}')::text)$c$),
  ('salvar_horarios_do_profissional', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_horarios_do_profissional({prof}, '[]')::text)$c$),
  ('salvar_horarios_especiais', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_horarios_especiais({prof}, current_date + 30, '[]')::text)$c$),
  ('abrir_horario', 'equipe', 'recusa', $c$select to_jsonb(public.abrir_horario({prof}, current_date + 10, '20:00', 60)::text)$c$),
  ('fechar_horario_aberto', 'equipe', 'recusa', $c$select to_jsonb(public.fechar_horario_aberto({aberto})::text)$c$),
  ('salvar_servico', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_servico(jsonb_build_object('id', {servico}, 'nome', 'Invadido', 'categoria', 'Invadida', 'descricao', '', 'tipo_preco', 'fixo', 'preco', 10, 'duracao_min', 30))::text)$c$),
  ('trocar_ordem_servico', 'equipe', 'recusa', $c$select to_jsonb(public.trocar_ordem_servico({servico}, 'subir')::text)$c$),
  ('conferir_encaixe', 'equipe', 'recusa', $c$select to_jsonb(public.conferir_encaixe({prof}, '{futuro}', 30)::text)$c$),
  ('lista_de_espera_do_dia', 'equipe', 'sem_dados', $c$select to_jsonb(public.lista_de_espera_do_dia(current_date + 2)::text)$c$),
  ('retornos_para_avisar', 'equipe', 'sem_dados', $c$select to_jsonb(public.retornos_para_avisar()::text)$c$),
  ('equipe_do_salao', 'equipe', 'sem_dados', $c$select to_jsonb(public.equipe_do_salao()::text)$c$),
  ('avaliacoes_para_a_vitrine', 'equipe', 'sem_dados', $c$select to_jsonb(public.avaliacoes_para_a_vitrine()::text)$c$),
  ('ligar_avisos_da_equipe', 'equipe', 'sem_dados', $c$select to_jsonb(public.ligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/invasor-avisos', repeat('I', 87), repeat('i', 22))::text)$c$),
  ('desligar_avisos_da_equipe', 'equipe', 'sem_dados', $c$select to_jsonb(public.desligar_avisos_da_equipe('https://fcm.googleapis.com/fcm/send/bexemplo')::text)$c$),
  ('avisos_da_equipe_do_aparelho', 'equipe', 'sem_dados', $c$select to_jsonb(public.avisos_da_equipe_do_aparelho('https://fcm.googleapis.com/fcm/send/bexemplo')::text)$c$),
  ('salvar_despesa', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_despesa({despesa}, jsonb_build_object('descricao', 'Invadido', 'valor', 1, 'data', current_date::text, 'forma_pagamento', 'pix', 'categoria', 'outros'))::text)$c$),
  ('apagar_despesa', 'equipe', 'recusa', $c$select to_jsonb(public.apagar_despesa({despesa})::text)$c$),
  ('parar_despesa_fixa', 'equipe', 'recusa', $c$select to_jsonb(public.parar_despesa_fixa({despesa_fixa})::text)$c$),
  ('previa_da_repeticao', 'equipe', 'recusa', $c$select to_jsonb(public.previa_da_repeticao({prof}, '{futuro}', 30, '{"frequencia": "semanal", "vezes": 3}')::text)$c$),
  ('repetir_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.repetir_agendamento({ag}, '{"frequencia": "semanal", "vezes": 3}', true)::text)$c$),
  ('salao_criar_agendamento_repetido', 'equipe', 'recusa', $c$select to_jsonb(public.salao_criar_agendamento_repetido(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, '{futuro}', {meu_cliente}, null, null, null, 'salao', null, '{"frequencia": "semanal", "vezes": 3}', true)::text)$c$),
  ('salao_criar_agendamento_repetido', 'equipe', 'recusa', $c$select to_jsonb(public.salao_criar_agendamento_repetido(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {meu_prof}, '{futuro}', {cliente}, null, null, null, 'salao', null, '{"frequencia": "semanal", "vezes": 3}', true)::text)$c$),
  ('cancelar_este_e_os_proximos', 'equipe', 'recusa', $c$select to_jsonb(public.cancelar_este_e_os_proximos({ag})::text)$c$),
  ('previa_da_remarcacao', 'equipe', 'recusa', $c$select to_jsonb(public.previa_da_remarcacao({ag}, '{futuro}', {meu_prof}, true)::text)$c$),
  ('previa_da_remarcacao', 'equipe', 'recusa', $c$select to_jsonb(public.previa_da_remarcacao({meu_ag}, '{futuro}', {prof}, false)::text)$c$),
  ('salao_remarcar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_remarcar_agendamento({ag}, '{futuro}', {meu_prof}, true, true)::text)$c$),
  ('salao_remarcar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_remarcar_agendamento({meu_ag}, '{futuro}', {prof}, false, true)::text)$c$),
  ('previa_da_edicao', 'equipe', 'recusa', $c$select to_jsonb(public.previa_da_edicao({ag}, null)::text)$c$),
  ('previa_da_edicao', 'equipe', 'recusa', $c$select to_jsonb(public.previa_da_edicao({meu_ag}, jsonb_build_array(jsonb_build_object('servico_id', {servico})))::text)$c$),
  ('editar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.editar_agendamento({ag}, '{"valor": 0}', true)::text)$c$),
  ('editar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.editar_agendamento({ag}, '{"observacoes": "Invasor"}', true)::text)$c$),
  ('editar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.editar_agendamento({meu_ag}, jsonb_build_object('cliente_id', {cliente}), true)::text)$c$),
  ('editar_agendamento', 'equipe', 'recusa', $c$select to_jsonb(public.editar_agendamento({meu_ag}, jsonb_build_object('itens', jsonb_build_array(jsonb_build_object('servico_id', {servico}))), true)::text)$c$),
  ('resumo_dos_clientes', 'equipe', 'falso', $c$select to_jsonb(exists (select 1 from jsonb_array_elements(public.resumo_dos_clientes()) r where (r ->> 'cliente_id')::bigint = {cliente}))$c$),
  ('servicos_usados', 'equipe', 'falso', $c$select to_jsonb(public.servicos_usados() @> jsonb_build_array({servico}))$c$),
  ('atendimentos_para_concluir', 'equipe', 'falso', $c$select to_jsonb(exists (select 1 from jsonb_array_elements(public.atendimentos_para_concluir() -> 'lista') e where (e ->> 'id')::bigint in ({ag}, {ag_passado})))$c$),
  ('salao_registrar_atendimento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_registrar_atendimento(jsonb_build_array(jsonb_build_object('servico_id', {servico})), {prof}, now() - interval '1 day', {meu_cliente}, null, null, null, null, 'concluido', 10, 'pix')::text)$c$),
  ('salao_registrar_atendimento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_registrar_atendimento(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {meu_prof}, now() - interval '1 day', {cliente}, null, null, null, null, 'faltou')::text)$c$),
  ('salao_registrar_atendimento', 'equipe', 'recusa', $c$select to_jsonb(public.salao_registrar_atendimento(jsonb_build_array(jsonb_build_object('servico_id', {servico})), {meu_prof}, now() - interval '1 day', null, 'Cliente Invasor', null, null, null, 'concluido', 10, 'pix')::text)$c$),
  ('salao_registrar_no_fechado', 'equipe', 'recusa', $c$select to_jsonb(public.salao_registrar_no_fechado({fechado}, jsonb_build_array(jsonb_build_object('servico_id', {servico})), (current_date - 1 + time '10:00') at time zone 'America/Sao_Paulo', {cliente}, null, null, null, null, 'concluido', 10, 'pix')::text)$c$),
  ('salao_registrar_no_fechado', 'equipe', 'recusa', $c$select to_jsonb(public.salao_registrar_no_fechado({fechado}, null, (current_date - 1 + time '10:00') at time zone 'America/Sao_Paulo', null, 'Cliente Invasor', null, null, 30, 'faltou')::text)$c$),
  ('salao_horarios_passados', 'equipe', 'recusa', $c$select to_jsonb(public.salao_horarios_passados(jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, current_date - 1)::text)$c$),
  ('agenda_em_lista', 'equipe', 'recusa', $c$select to_jsonb(public.agenda_em_lista('todos', null, {prof})::text)$c$),
  ('agenda_em_lista', 'equipe', 'sem_dados', $c$select to_jsonb(public.agenda_em_lista('todos')::text)$c$),
  ('agenda_em_lista', 'equipe', 'sem_dados', $c$select to_jsonb(public.agenda_em_lista('recentes', null, {meu_prof})::text)$c$),
  ('salvar_comissao_do_profissional', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_comissao_do_profissional({prof}, 100, '[]')::text)$c$),
  ('salvar_comissao_do_profissional', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_comissao_do_profissional({meu_prof}, 10, jsonb_build_array(jsonb_build_object('servico_id', {servico}, 'percentual', 100)))::text)$c$),
  ('comissoes_do_periodo', 'equipe', 'sem_dados', $c$select to_jsonb(public.comissoes_do_periodo(current_date - 60, current_date)::text)$c$),
  ('pagar_comissao', 'equipe', 'recusa', $c$select to_jsonb(public.pagar_comissao({prof}, current_date - 60, current_date, true, 'pix')::text)$c$),
  ('desfazer_pagamento_de_comissao', 'equipe', 'recusa', $c$select to_jsonb(public.desfazer_pagamento_de_comissao({pagamento}, true)::text)$c$),
  ('resumo_do_caixa', 'equipe', 'sem_dados', $c$select to_jsonb(public.resumo_do_caixa(current_date - 30, current_date)::text)$c$),
  ('aviso_do_fusivel', 'equipe', 'sem_dados', $c$select to_jsonb(public.aviso_do_fusivel()::text)$c$),
  ('termos_pendentes', 'equipe', 'sem_dados', $c$select to_jsonb(public.termos_pendentes()::text)$c$),
  ('aceitar_termos', 'equipe', 'sem_dados', $c$select to_jsonb(public.aceitar_termos('2026-12-16', '2026-12-16')::text)$c$),
  ('minha_assinatura', 'equipe', 'sem_dados', $c$select to_jsonb(public.minha_assinatura()::text)$c$),
  ('admin_saloes', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_saloes()::text)$c$),
  ('admin_ligar_bloqueio', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_ligar_bloqueio(true)::text)$c$),
  ('situacao_do_painel', 'equipe', 'sem_dados', $c$select to_jsonb(public.situacao_do_painel()::text)$c$),
  ('agenda_do_painel_bloqueado', 'equipe', 'sem_dados', $c$select to_jsonb(public.agenda_do_painel_bloqueado()::text)$c$),
  ('cancelar_assinatura', 'equipe', 'sem_dados', $c$select to_jsonb(public.cancelar_assinatura()::text)$c$),
  ('reativar_assinatura', 'equipe', 'sem_dados', $c$select to_jsonb(public.reativar_assinatura()::text)$c$),
  ('exportar_dados_do_salao', 'equipe', 'sem_dados', $c$select to_jsonb(public.exportar_dados_do_salao()::text)$c$),
  ('pedir_exclusao_do_salao', 'equipe', 'recusa', $c$select to_jsonb(public.pedir_exclusao_do_salao('salao-exemplo')::text)$c$),
  ('pedir_exclusao_do_salao', 'equipe', 'recusa', $c$select to_jsonb(public.pedir_exclusao_do_salao('exemplo-b-teste')::text)$c$),
  ('desistir_da_exclusao', 'equipe', 'sem_dados', $c$select to_jsonb(public.desistir_da_exclusao()::text)$c$),
  ('salvar_foto_da_capa', 'equipe', 'recusa', $c$select to_jsonb(public.salvar_foto_da_capa('{salao}/capa-00000000-0000-4000-8000-000000000057.webp')::text)$c$),
  ('salvar_foto_do_profissional', 'equipe', 'recusa', $c$select public.salvar_foto_do_profissional({prof}, null)$c$),
  ('salvar_foto_do_profissional', 'equipe', 'recusa', $c$select public.salvar_foto_do_profissional({prof}, '{salao}/equipe-00000000-0000-4000-8000-000000000062.webp')$c$),
  ('salvar_foto_do_profissional', 'equipe', 'recusa', $c$select public.salvar_foto_do_profissional({meu_prof}, '{salao}/equipe-00000000-0000-4000-8000-000000000062.webp')$c$),
  ('registrar_foto_do_corte', 'equipe', 'recusa', $c$select to_jsonb(public.registrar_foto_do_corte({ag_passado}, jsonb_build_object('caminho', '{arquivo_corte}.webp', 'caminho_miniatura', '{arquivo_corte}-mini.webp', 'largura', 960, 'altura', 1280))::text)$c$),
  ('registrar_foto_do_corte', 'equipe', 'recusa', $c$select to_jsonb(public.registrar_foto_do_corte({ag_passado}, jsonb_build_object('caminho', '{minha_pasta}/equipe-00000000-0000-4000-8000-000000000063.webp', 'caminho_miniatura', '{minha_pasta}/equipe-00000000-0000-4000-8000-000000000063-mini.webp', 'largura', 960, 'altura', 1280))::text)$c$),
  ('registrar_foto_do_corte', 'equipe', 'recusa', $c$select to_jsonb(public.registrar_foto_do_corte({meu_ag}, jsonb_build_object('caminho', '{arquivo_corte}.webp', 'caminho_miniatura', '{arquivo_corte}-mini.webp', 'largura', 960, 'altura', 1280))::text)$c$),
  ('tirar_foto_do_corte', 'equipe', 'recusa', $c$select to_jsonb(public.tirar_foto_do_corte({corte})::text)$c$),
  ('vejo_fotos_do_atendimento', 'equipe', 'falso', $c$select to_jsonb(privado.vejo_fotos_do_atendimento({ag_passado}))$c$),
  ('foto_do_corte_registrada', 'equipe', 'sem_dados', $c$select to_jsonb(privado.foto_do_corte_registrada('{arquivo_corte}.webp')::text)$c$),
  ('informar_forma_recebida', 'equipe', 'recusa', $c$select public.informar_forma_recebida({ag}, 'pix')$c$),
  ('gerar_link_do_horario', 'equipe', 'recusa', $c$select to_jsonb(public.gerar_link_do_horario({ag}))$c$),
  ('situacao_do_link', 'equipe', 'sem_dados', $c$select public.situacao_do_link({ag})$c$),
  ('minha_cobranca', 'equipe', 'sem_dados', $c$select to_jsonb(public.minha_cobranca()::text)$c$),
  ('salvar_dados_de_cobranca', 'equipe', 'sem_dados', $c$select to_jsonb(public.salvar_dados_de_cobranca('00000000191', 'Invasor Exemplo')::text)$c$),
  ('admin_avisos_do_asaas', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_avisos_do_asaas()::text)$c$),
  ('admin_resolver_aviso_do_asaas', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_resolver_aviso_do_asaas(1)::text)$c$),
  ('admin_registrar_pagamento', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_registrar_pagamento('{salao}', 10, current_date, 'pix')::text)$c$),
  ('admin_mudar_preco', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_mudar_preco('{salao}', 10)::text)$c$),
  ('admin_isentar', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_isentar('{salao}', true)::text)$c$),
  ('admin_estender_teste', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_estender_teste('{salao}', 10)::text)$c$),
  ('admin_mudar_periodo', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_mudar_periodo('{salao}', 'anual')::text)$c$),
  ('admin_pagamentos', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_pagamentos('{salao}')::text)$c$),
  ('admin_cancelar_pagamento', 'equipe', 'sem_dados', $c$select to_jsonb(public.admin_cancelar_pagamento(1)::text)$c$),
  ('salvar_pix', 'equipe', 'sem_dados', $c$select to_jsonb(public.salvar_pix(false, null, null, null, null, 'inteiro', null)::text)$c$),
  ('atendi_cliente', 'equipe', 'falso', $c$select to_jsonb(privado.atendi_cliente({cliente}))$c$),
  ('vejo_cliente', 'equipe', 'falso', $c$select to_jsonb(privado.vejo_cliente({cliente}))$c$),
  ('foto_registrada', 'equipe', 'sem_dados', $c$select to_jsonb(privado.foto_registrada('{arquivo}.webp')::text)$c$),
  ('meu_salao', 'equipe', 'sem_dados', $c$select to_jsonb(privado.meu_salao()::text)$c$),
  ('meu_profissional', 'equipe', 'sem_dados', $c$select to_jsonb(privado.meu_profissional()::text)$c$),
  ('sou_dono', 'equipe', 'sem_dados', $c$select to_jsonb(privado.sou_dono()::text)$c$),
  ('cancelar_agendamento', 'publico', 'recusa', $c$select to_jsonb(public.cancelar_agendamento({ag}, '{meu_codigo}')::text)$c$),
  ('remarcar_agendamento', 'publico', 'recusa', $c$select to_jsonb(public.remarcar_agendamento({ag}, '{meu_codigo}', '{futuro}', {prof})::text)$c$),
  ('remarcar_agendamento', 'publico', 'recusa', $c$select to_jsonb(public.remarcar_agendamento({meu_ag}, '{meu_codigo}', '{futuro}', {prof})::text)$c$),
  ('avaliar_atendimento', 'publico', 'recusa', $c$select to_jsonb(public.avaliar_atendimento({ag_passado}, '{meu_codigo}', 1, 'Invadido')::text)$c$),
  ('ligar_lembrete', 'publico', 'recusa', $c$select to_jsonb(public.ligar_lembrete({ag}, '{meu_codigo}', 'https://fcm.googleapis.com/fcm/send/invasor', repeat('I', 87), repeat('i', 22))::text)$c$),
  ('desligar_lembrete', 'publico', 'recusa', $c$select to_jsonb(public.desligar_lembrete({ag}, '{meu_codigo}', 'https://fcm.googleapis.com/fcm/send/bexemplo')::text)$c$),
  ('sair_da_lista_de_espera', 'publico', 'recusa', $c$select to_jsonb(public.sair_da_lista_de_espera({espera}, '{meu_codigo}')::text)$c$),
  ('meus_agendamentos', 'publico', 'sem_dados', $c$select to_jsonb(public.meus_agendamentos(array['{meu_codigo}'])::text)$c$),
  ('minhas_avaliacoes', 'publico', 'sem_dados', $c$select to_jsonb(public.minhas_avaliacoes(array['{meu_codigo}'])::text)$c$),
  ('minhas_fotos_do_corte', 'publico', 'sem_dados', $c$select to_jsonb(public.minhas_fotos_do_corte(array['{meu_codigo}'])::text)$c$),
  ('minhas_esperas', 'publico', 'sem_dados', $c$select to_jsonb(public.minhas_esperas(array['{meu_codigo}'])::text)$c$),
  ('lembretes_ligados', 'publico', 'sem_dados', $c$select to_jsonb(public.lembretes_ligados(array['{meu_codigo}'], 'https://fcm.googleapis.com/fcm/send/bexemplo')::text)$c$),
  ('dias_abertos', 'publico', 'recusa', $c$select to_jsonb(public.dias_abertos('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, current_date, current_date + 7, null, null)::text)$c$),
  ('dias_abertos', 'publico', 'recusa', $c$select to_jsonb(public.dias_abertos('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, current_date, current_date + 7, null, null)::text)$c$),
  ('dias_abertos', 'publico', 'recusa', $c$select to_jsonb(public.dias_abertos('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), null, current_date, current_date + 7, {ag}, '{meu_codigo}')::text)$c$),
  ('horarios_livres', 'publico', 'recusa', $c$select to_jsonb(public.horarios_livres('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, current_date + 3, null, null)::text)$c$),
  ('horarios_livres', 'publico', 'recusa', $c$select to_jsonb(public.horarios_livres('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, current_date + 3, null, null)::text)$c$),
  ('vitrine', 'publico', 'sem_dados', $c$select to_jsonb(public.vitrine('{meu_slug}')::text)$c$),
  ('galeria_da_vitrine', 'publico', 'sem_dados', $c$select to_jsonb(public.galeria_da_vitrine('{meu_slug}')::text)$c$),
  ('app_do_salao', 'publico', 'sem_dados', $c$select to_jsonb(public.app_do_salao('{meu_slug}')::text)$c$),
  ('atendimento_do_link', 'publico', 'recusa', $c$select to_jsonb(public.atendimento_do_link('{meu_codigo}')::text)$c$),
  ('avaliar_pelo_link', 'publico', 'recusa', $c$select to_jsonb(public.avaliar_pelo_link('{meu_codigo}', 1, 'Invadido')::text)$c$),
  ('criar_agendamento', 'servidor', 'recusa', $c$select to_jsonb(public.criar_agendamento('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, '{futuro}', 'Cliente Invasor', '00900000966')::text)$c$),
  ('criar_agendamento', 'servidor', 'recusa', $c$select to_jsonb(public.criar_agendamento('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, '{futuro}', 'Cliente Invasor', '00900000966')::text)$c$),
  ('agendar_pela_vitrine', 'servidor', 'recusa', $c$select to_jsonb(public.agendar_pela_vitrine(repeat('a', 64), repeat('b', 64), '{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, '{futuro}', 'Cliente Invasor', '00900000966', null, 'salao')::text)$c$),
  ('agendar_pela_vitrine', 'servidor', 'recusa', $c$select to_jsonb(public.agendar_pela_vitrine(repeat('a', 64), repeat('b', 64), '{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, '{futuro}', 'Cliente Invasor', '00900000966', null, 'salao')::text)$c$),
  ('entrar_na_lista_de_espera', 'servidor', 'recusa', $c$select to_jsonb(public.entrar_na_lista_de_espera('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, current_date + 2, 'qualquer', 'Cliente Invasor', '00900000966', null, null, null)::text)$c$),
  ('entrar_na_lista_de_espera', 'servidor', 'recusa', $c$select to_jsonb(public.entrar_na_lista_de_espera('{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {meu_servico})), {prof}, current_date + 2, 'qualquer', 'Cliente Invasor', '00900000966', null, null, null)::text)$c$),
  ('esperar_pela_vitrine', 'servidor', 'recusa', $c$select to_jsonb(public.esperar_pela_vitrine(repeat('a', 64), '{meu_slug}', jsonb_build_array(jsonb_build_object('servico_id', {servico})), null, current_date + 2, 'qualquer', 'Cliente Invasor', '00900000966', null, null, null)::text)$c$),
  ('convite_preparar', 'servidor', 'recusa', $c$select to_jsonb(public.convite_preparar('{meu_dono}', {prof}, 'invasor@exemplo.com')::text)$c$),
  ('convite_cancelar', 'servidor', 'recusa', $c$select to_jsonb(public.convite_cancelar('{meu_dono}', {prof})::text)$c$),
  ('fotos_do_corte_pelos_codigos', 'servidor', 'nada', $c$select to_jsonb(public.fotos_do_corte_pelos_codigos(array['{meu_codigo}', repeat('0', 64)])::text)$c$),
  ('usar_link_do_horario', 'servidor', 'nada', $c$select public.usar_link_do_horario(repeat('a', 64), '{meu_slug}', repeat('0', 64))$c$),
  ('asaas_aplicar', 'servidor', 'nada', $c$select to_jsonb(public.asaas_aplicar('evt_invasor26', 'PAYMENT_RECEIVED', 'sandbox', jsonb_build_object('id', 'pay_invasor26', 'status', 'RECEIVED', 'value', 10, 'externalReference', '{salao}', 'customer', 'cus_invasor26'))::text)$c$),
  ('asaas_guardar_cobranca', 'servidor', 'nada', $c$select public.asaas_guardar_cobranca('{salao}', 'pay_invasor26', 'cus_invasor26', null, null, null, null, null)$c$);

create function pg_temp.atacar(p_vitima text, p_papel text, p_usuario uuid, p_quem text, p_funcao text, p_modo text, p_comando text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, pg_temp.montar(p_vitima, p_comando));
  v_nome text := p_quem || ' → ' || p_funcao || ' com ids do salão ' || p_vitima;
begin
  if p_modo = 'recusa' then
    perform pg_temp.confere(v_nome || ': recusado', not (r ->> 'ok')::boolean,
      'foi aceito: ' || left(coalesce(r -> 'resultado', 'null'::jsonb)::text, 200));
  elsif p_modo = 'nada' then
    perform pg_temp.confere(v_nome || ': nada de nenhum salão',
      not (r ->> 'ok')::boolean
      or not (coalesce(r -> 'resultado', 'null'::jsonb)::text ~* (pg_temp.marcas_da_vitima('A') || '|' || pg_temp.marcas_da_vitima('B'))),
      left(coalesce(r -> 'resultado', 'null'::jsonb)::text, 300));
  elsif p_modo = 'falso' then
    perform pg_temp.confere(v_nome || ': falso', (r ->> 'ok')::boolean and r -> 'resultado' = 'false'::jsonb,
      coalesce(r ->> 'erro', r -> 'resultado' ->> 0));
  else
    perform pg_temp.confere(v_nome || ': nada do outro salão',
      not (r ->> 'ok')::boolean or not (coalesce(r -> 'resultado', 'null'::jsonb)::text ~* pg_temp.marcas_da_vitima(p_vitima)),
      left(coalesce(r -> 'resultado', 'null'::jsonb)::text, 300));
  end if;
end;
$$;

select pg_temp.atacar(a.vitima, a.papel, a.usuario, a.nome, k.funcao, k.modo, k.comando)
from pg_temp.ataques k
join pg_temp.atacantes a on (k.quem = 'equipe' and a.papel = 'authenticated' and a.nome not like 'conta%')
  or (k.quem = 'publico' and (a.papel = 'anon' or a.nome like 'dono%'))
where k.quem in ('equipe', 'publico')
order by a.vitima desc, a.nome, k.funcao;

select pg_temp.atacar(v.vitima, 'service_role', null, 'servidor', k.funcao, k.modo, k.comando)
from pg_temp.ataques k, (values ('A'), ('B')) v(vitima)
where k.quem = 'servidor'
order by v.vitima desc, k.funcao;

select pg_temp.atacar(v.vitima, 'authenticated', 'c6000000-0000-4000-8000-000000000031', 'conta de cliente (sem equipe)', k.funcao,
  case when k.modo = 'recusa' then 'recusa' else 'nada' end, k.comando)
from pg_temp.ataques k, (values ('A'), ('B')) v(vitima)
where k.quem = 'equipe'
order by v.vitima desc, k.funcao;

select pg_temp.confere('o aparelho ligado nas tentativas ficou só no salão e na conta de quem ligou',
  (select count(*) = 1 and bool_and(a.salao_id = p.salao_id and a.conta = p.user_id)
   from privado.aparelhos_da_equipe a join public.profissionais p on p.id = a.profissional_id
   where a.endpoint = 'https://fcm.googleapis.com/fcm/send/invasor-avisos'));
delete from privado.aparelhos_da_equipe where endpoint = 'https://fcm.googleapis.com/fcm/send/invasor-avisos';

select pg_temp.confere('nenhuma função com ids de fora mudou o salão B',
  pg_temp.marca_do_salao(pg_temp.salao_b()) = pg_temp.id('marca_b'));
select pg_temp.confere('nenhuma função com ids de fora mudou o salão A',
  pg_temp.marca_do_salao('00000000-0000-4000-8000-000000000001') = pg_temp.id('marca_a'));

select pg_temp.confere('nenhuma função liberada para o visitante ou para quem está logado fica sem teste com 2 salões',
  not exists (
    select 1 from pg_proc p
    where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace)
      and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
      and p.proname not in (select funcao from pg_temp.ataques)
      and p.proname not in ('codigos_da_conta', 'guardar_codigos_na_conta', 'esquecer_codigos_da_conta')
  ),
  (select string_agg(p.proname, ', ') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace)
     and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
     and p.proname not in (select funcao from pg_temp.ataques)
     and p.proname not in ('codigos_da_conta', 'guardar_codigos_na_conta', 'esquecer_codigos_da_conta')));
select pg_temp.confere('nenhuma função do servidor que recebe slug ou ids fica sem teste com 2 salões',
  not exists (
    select 1 from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and has_function_privilege('service_role', p.oid, 'execute')
      and not has_function_privilege('authenticated', p.oid, 'execute')
      and p.proname not in (select funcao from pg_temp.ataques)
      and p.proname not in ('arquivos_soltos_da_galeria', 'limpar_fotos_do_corte', 'conta_pode_ser_apagada', 'convite_desfazer', 'convite_ligar',
        'esperas_para_avisar', 'lembretes_para_enviar', 'marcar_esperas_avisadas', 'marcar_lembretes',
        'avisos_da_equipe_para_enviar', 'marcar_avisos_da_equipe', 'avisos_do_cliente_para_enviar', 'marcar_avisos_do_cliente',
        'usar_nonce_dos_lembretes', 'asaas_reservar_cobrancas', 'asaas_guardar_cliente', 'asaas_falhou', 'asaas_cobrancas_para_conferir',
        'asaas_pendencias', 'asaas_pendencia_feita', 'asaas_evento_da_chave', 'asaas_chave_recusada')
  ),
  (select string_agg(p.proname, ', ') from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and has_function_privilege('service_role', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
     and p.proname not in (select funcao from pg_temp.ataques)
     and p.proname not in ('arquivos_soltos_da_galeria', 'limpar_fotos_do_corte', 'conta_pode_ser_apagada', 'convite_desfazer', 'convite_ligar',
       'esperas_para_avisar', 'lembretes_para_enviar', 'marcar_esperas_avisadas', 'marcar_lembretes',
       'avisos_da_equipe_para_enviar', 'marcar_avisos_da_equipe', 'avisos_do_cliente_para_enviar', 'marcar_avisos_do_cliente',
        'usar_nonce_dos_lembretes', 'asaas_reservar_cobrancas', 'asaas_guardar_cliente', 'asaas_falhou', 'asaas_cobrancas_para_conferir',
        'asaas_pendencias', 'asaas_pendencia_feita', 'asaas_evento_da_chave', 'asaas_chave_recusada')));


select pg_temp.confere('--- CADA SALÃO NO PRÓPRIO SALÃO', true);

select pg_temp.confere('a equipe do salão B mostra só a equipe de B',
  (pg_temp.rodar('authenticated', 'c6000000-0000-4000-8000-000000000011', 'select public.equipe_do_salao()') -> 'resultado')
    @> '[{"nome": "Dona Bexemplo", "papel": "dono"}, {"nome": "Profissional Bexemplo", "papel": "profissional"}]'
  and jsonb_array_length(pg_temp.rodar('authenticated', 'c6000000-0000-4000-8000-000000000011', 'select public.equipe_do_salao()') -> 'resultado') = 2);
select pg_temp.igual('a vitrine de B mostra o nome de B', 'anon', null,
  $c$select to_jsonb(public.vitrine('exemplo-b-teste') -> 'salao' ->> 'nome')$c$, '"Salão Bexemplo"');
select pg_temp.confere('a vitrine de B lista só os serviços de B',
  not ((pg_temp.rodar('anon', null, $c$select public.vitrine('exemplo-b-teste')$c$) -> 'resultado')::text ~* 'corte masculino|roberto silva|ana souza')
  and (pg_temp.rodar('anon', null, $c$select public.vitrine('exemplo-b-teste')$c$) -> 'resultado')::text like '%Corte Bexemplo%');
select pg_temp.confere('a galeria da vitrine de B mostra a foto de B e não a de A',
  (pg_temp.rodar('anon', null, $c$select public.galeria_da_vitrine('exemplo-b-teste')$c$) -> 'resultado')::text like '%Foto Bexemplo%'
  and not ((pg_temp.rodar('anon', null, $c$select public.galeria_da_vitrine('exemplo-b-teste')$c$) -> 'resultado')::text like '%Aexemplo%'));
select pg_temp.recusa('a vitrine de um link que não existe não mostra nada', 'anon', null,
  $c$select to_jsonb(public.vitrine('nao-existe-exemplo'))$c$, 'salao_nao_encontrado');


select pg_temp.confere('--- GALERIA (STORAGE)', true);

select pg_temp.igual('o dono A não lista os arquivos de B', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'galeria' and name like %L$c$, pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.igual('o dono B lista os arquivos de B e não os de A', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  $c$select jsonb_build_array(count(*) filter (where name like '00000000-0000-4000-8000-000000000001/%'), count(*)) from storage.objects where bucket_id = 'galeria'$c$,
  '[0, 2]');
select pg_temp.recusa('o dono A não envia arquivo na pasta de B', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/' || gen_random_uuid()::text || '.webp'));
select pg_temp.recusa('a profissional B não envia arquivo na pasta de A', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text)$c$,
    '00000000-0000-4000-8000-000000000001/' || gen_random_uuid()::text || '.webp'));
select pg_temp.igual('o dono A não apaga arquivo de B', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$with d as (delete from storage.objects where bucket_id = 'galeria' and name like %L returning 1) select to_jsonb(count(*)) from d$c$,
    pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.igual('o dono A não altera arquivo de B', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$with u as (update storage.objects set metadata = '{"invadido": true}' where bucket_id = 'galeria' and name like %L returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.igual('o dono A não move arquivo de B para a pasta de A', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$with u as (update storage.objects set name = replace(name, %L, '00000000-0000-4000-8000-000000000001') where bucket_id = 'galeria' and name like %L returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.salao_b()::text, pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.igual('a profissional B não move o próprio arquivo para a pasta de A', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format($c$with u as (update storage.objects set name = replace(name, %L, '00000000-0000-4000-8000-000000000001') where bucket_id = 'galeria' and name like %L returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.salao_b()::text, pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.igual('a profissional B não troca o nome do próprio arquivo', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format($c$with u as (update storage.objects set name = name || '.jpg' where bucket_id = 'galeria' and name like %L returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.confere('os arquivos de B continuam com o mesmo nome e os mesmos dados',
  (select count(*) from storage.objects where bucket_id = 'galeria' and name like pg_temp.salao_b()::text || '/%' and metadata is null) = 2
  and (select count(*) from storage.objects where bucket_id = 'galeria' and name in (pg_temp.id('b_arquivo') || '.webp', pg_temp.id('b_arquivo') || '-mini.webp')) = 2);
select pg_temp.confere('o storage tem só as regras da galeria (3, mais a da capa do 57 e a da foto do profissional do 62) e as 3 dos cortes do 63, nenhuma de update',
  (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname not like 'cortes:%')
    = 3 + (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'galeria: dono envia a capa do salao')
    + (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'galeria: equipe envia a foto do profissional')
  and (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'galeria:%'
       and cmd in ('SELECT', 'INSERT', 'DELETE'))
    = (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname not like 'cortes:%')
  and (select string_agg(policyname || '/' || cmd, ', ' order by policyname) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'cortes:%')
    = 'cortes: apaga arquivo solto de quem enviou ou pelo dono/DELETE, cortes: equipe abre as fotos que pode ver/SELECT, cortes: equipe envia na pasta do salao/INSERT'
  and not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and cmd in ('UPDATE', 'ALL'))
  and not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'buckets'),
  (select string_agg(tablename || ':' || policyname || ':' || cmd, ', ') from pg_policies where schemaname = 'storage'));
select pg_temp.aceita('a profissional B envia na pasta de B', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/' || gen_random_uuid()::text || '.webp'));


select pg_temp.confere('--- FOTO DO CORTE (STORAGE)', true);

select pg_temp.igual('foto do corte: o dono A não abre os arquivos de B', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like %L$c$, pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.igual('foto do corte: o dono B não abre os arquivos de A', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  format($c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like %L$c$, '00000000-0000-4000-8000-000000000001' || '/%'), '0');
select pg_temp.igual('foto do corte: o dono B abre os dois de B', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  format($c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like %L$c$, pg_temp.salao_b()::text || '/%'), '2');
select pg_temp.igual('foto do corte: a conta de cliente não abre os de B', 'authenticated', 'c6000000-0000-4000-8000-000000000031',
  format($c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like %L$c$, pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.recusa('foto do corte: o dono A não envia na pasta de B', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('cortes', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000063.webp'), 'row-level security');
select pg_temp.recusa('foto do corte: a profissional B não envia na pasta de A', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('cortes', %L, auth.uid()::text)$c$,
    '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp'), 'row-level security');
select pg_temp.recusa('foto do corte: a conta de cliente não envia na pasta de B', 'authenticated', 'c6000000-0000-4000-8000-000000000031',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('cortes', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000063.webp'), 'row-level security');
select pg_temp.igual('foto do corte: o dono B não move o arquivo para a pasta de A', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  format($c$with u as (update storage.objects set name = replace(name, %L, '00000000-0000-4000-8000-000000000001') where bucket_id = 'cortes' and name like %L returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.salao_b()::text, pg_temp.salao_b()::text || '/%'), '0');


select pg_temp.confere('--- TEMPO REAL', true);

select realtime.send('{"tipo":"teste"}'::jsonb, 'agendamentos', 'salao:' || pg_temp.salao_b()::text, true);
select realtime.send('{"tipo":"teste"}'::jsonb, 'agendamentos', 'salao:00000000-0000-4000-8000-000000000001', true);
select pg_temp.confere('realtime.send grava (se falhar: abra a Agenda logado uma vez, para o Realtime criar as partições de realtime.messages)',
  exists (select 1 from realtime.messages m where m.topic = 'salao:' || pg_temp.salao_b()::text));
select pg_temp.confere('o dono A não ouve o canal de B',
  pg_temp.le('authenticated', 'c6000000-0000-4000-8000-000000000001', 'salao:' || pg_temp.salao_b()::text, 'salao:' || pg_temp.salao_b()::text) = 0);
select pg_temp.confere('o dono A, no próprio canal, não lê avisos de B',
  pg_temp.le('authenticated', 'c6000000-0000-4000-8000-000000000001', 'salao:00000000-0000-4000-8000-000000000001', 'salao:' || pg_temp.salao_b()::text) = 0);
select pg_temp.confere('a profissional B não ouve o canal de A',
  pg_temp.le('authenticated', 'c6000000-0000-4000-8000-000000000012', 'salao:00000000-0000-4000-8000-000000000001', 'salao:00000000-0000-4000-8000-000000000001') = 0);
select pg_temp.confere('a conta de cliente não ouve nenhum canal',
  pg_temp.le('authenticated', 'c6000000-0000-4000-8000-000000000031', 'salao:' || pg_temp.salao_b()::text, 'salao:' || pg_temp.salao_b()::text) = 0);
select pg_temp.confere('o dono B ouve o canal de B',
  pg_temp.le('authenticated', 'c6000000-0000-4000-8000-000000000011', 'salao:' || pg_temp.salao_b()::text, 'salao:' || pg_temp.salao_b()::text) >= 1);


select pg_temp.confere('--- SLUG NAS RESPOSTAS', true);

select pg_temp.confere('meus_agendamentos diz o salão de cada agendamento',
  (pg_temp.rodar('anon', null, format($c$select public.meus_agendamentos(array[%L, %L])$c$, pg_temp.codigo('b-futuro'), pg_temp.codigo('a-futuro'))) -> 'resultado')
    @> jsonb_build_array(jsonb_build_object('id', pg_temp.id('b_ag')::bigint, 'salao_slug', 'exemplo-b-teste'),
                         jsonb_build_object('id', pg_temp.id('a_ag')::bigint, 'salao_slug', 'salao-exemplo')));
select pg_temp.confere('minhas_esperas diz o salão de cada espera',
  (pg_temp.rodar('anon', null, format($c$select public.minhas_esperas(array[%L, %L])$c$, pg_temp.codigo('b-espera'), pg_temp.codigo('a-espera'))) -> 'resultado')
    @> jsonb_build_array(jsonb_build_object('id', pg_temp.id('b_espera')::bigint, 'salao_slug', 'exemplo-b-teste'),
                         jsonb_build_object('id', pg_temp.id('a_espera')::bigint, 'salao_slug', 'salao-exemplo')));
select pg_temp.igual('atendimento_do_link diz o salão', 'anon', null,
  $c$select jsonb_build_object('salao', r ->> 'salao', 'slug', r ->> 'slug') from public.atendimento_do_link('token-bexemplo') r$c$,
  '{"salao": "Salão Bexemplo", "slug": "exemplo-b-teste"}');
select pg_temp.confere('lembretes_para_enviar diz o salão',
  (pg_temp.rodar('service_role', null, 'select public.lembretes_para_enviar()') -> 'resultado')
    @> '[{"endpoint": "https://fcm.googleapis.com/fcm/send/bexemplo", "salao": "Salão Bexemplo", "slug": "exemplo-b-teste", "tipo": "2h"}]');
select pg_temp.confere('esperas_para_avisar diz o salão',
  (pg_temp.rodar('service_role', null, 'select public.esperas_para_avisar()') -> 'resultado')
    @> '[{"endpoint": "https://fcm.googleapis.com/fcm/send/espera-bexemplo", "salao": "Salão Bexemplo", "slug": "exemplo-b-teste"}]');


select pg_temp.confere('--- DADOS DE COBRANÇA: CADA DONO SÓ NO PRÓPRIO SALÃO', true);

create function pg_temp.cobranca_do_salao(p_salao uuid) returns text
language sql as $$
  select coalesce((select md5(to_jsonb(d)::text) from privado.dados_de_cobranca d where d.salao_id = p_salao), 'sem dados')
    || '|' || (select count(*) from privado.cobrancas_do_asaas c where c.salao_id = p_salao and c.status <> 'cancelada')
$$;

create function pg_temp.isento(p_salao uuid) returns boolean
language sql as $$
  select coalesce((select a.status = 'isenta' from privado.assinaturas a where a.salao_id = p_salao), false)
$$;

create function pg_temp.salvar_cobranca(p_documento text, p_nome text) returns text
language sql as $$
  select format('select public.salvar_dados_de_cobranca(%L, %L)', p_documento, p_nome)
$$;

create function pg_temp.dono_salva_no_proprio(p_dono text, p_usuario uuid, p_salao uuid, p_outro uuid, p_documento text, p_nome text) returns void
language plpgsql as $$
declare
  v_outro_antes text := pg_temp.cobranca_do_salao(p_outro);
  v_proprio_antes text := pg_temp.cobranca_do_salao(p_salao);
  r jsonb := pg_temp.rodar('authenticated', p_usuario, pg_temp.salvar_cobranca(p_documento, p_nome));
begin
  if pg_temp.isento(p_salao) then
    perform pg_temp.confere('cobrança ligada: o dono ' || p_dono || ', com o salão isento, é recusado e nada muda',
      not (r ->> 'ok')::boolean and r ->> 'erro' like '%salao_isento%' and pg_temp.cobranca_do_salao(p_salao) = v_proprio_antes,
      coalesce(r ->> 'erro', 'foi aceito'));
  else
    perform pg_temp.confere('cobrança ligada: o dono ' || p_dono || ' grava os dados no próprio salão',
      (r ->> 'ok')::boolean
      and exists (select 1 from privado.dados_de_cobranca d where d.salao_id = p_salao and d.nome = p_nome
        and d.documento = p_documento and d.informado_por = p_usuario),
      coalesce(r ->> 'erro', (r -> 'resultado')::text));
    perform pg_temp.confere('cobrança ligada: a resposta ao dono ' || p_dono || ' traz só os dados do próprio salão',
      (r -> 'resultado' -> 'dados' ->> 'nome') = p_nome,
      (r -> 'resultado')::text);
  end if;
  perform pg_temp.confere('cobrança ligada: o dono ' || p_dono || ' não mexe nos dados de cobrança do outro salão',
    pg_temp.cobranca_do_salao(p_outro) = v_outro_antes);
  perform pg_temp.confere('cobrança ligada: os dados que o dono ' || p_dono || ' mandou não foram para outro salão',
    not exists (select 1 from privado.dados_de_cobranca d where d.nome = p_nome and d.salao_id <> p_salao));
end;
$$;

select pg_temp.confere('salvar_dados_de_cobranca e minha_cobranca não recebem id de salão',
  (select bool_and(p.pronargs = case p.proname when 'salvar_dados_de_cobranca' then 2 else 0 end
     and not ('uuid'::regtype = any (p.proargtypes::oid[])) and not ('bigint'::regtype = any (p.proargtypes::oid[])))
     and count(*) = 2
   from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('salvar_dados_de_cobranca', 'minha_cobranca')));

update privado.cobranca_pelo_asaas set ligada = false;
select pg_temp.guarde('cobranca_a', pg_temp.cobranca_do_salao('00000000-0000-4000-8000-000000000001'));
select pg_temp.guarde('cobranca_b', pg_temp.cobranca_do_salao(pg_temp.salao_b()));
select pg_temp.recusa('cobrança desligada: o dono ' || d.nome || ' não grava dados de cobrança', 'authenticated', d.usuario,
  pg_temp.salvar_cobranca('00000000272', 'Cobrança Desligada Exemplo'), 'cobranca_desligada')
from (values ('A', 'c6000000-0000-4000-8000-000000000001'::uuid), ('B', 'c6000000-0000-4000-8000-000000000011'::uuid)) d(nome, usuario);
select pg_temp.confere('cobrança desligada: os dados de cobrança dos dois salões ficaram iguais',
  pg_temp.cobranca_do_salao('00000000-0000-4000-8000-000000000001') = pg_temp.id('cobranca_a')
  and pg_temp.cobranca_do_salao(pg_temp.salao_b()) = pg_temp.id('cobranca_b')
  and not exists (select 1 from privado.dados_de_cobranca where nome = 'Cobrança Desligada Exemplo'));

update privado.cobranca_pelo_asaas set ligada = true;
select pg_temp.dono_salva_no_proprio('B', 'c6000000-0000-4000-8000-000000000011', pg_temp.salao_b(),
  '00000000-0000-4000-8000-000000000001', '00000000353', 'Cobrança Bexemplo');
select pg_temp.dono_salva_no_proprio('A', 'c6000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000001',
  pg_temp.salao_b(), '00000000272', 'Cobrança Aexemplo');
select pg_temp.confere('cobrança ligada: o dono A não lê os dados de cobrança do salão B',
  not ((pg_temp.rodar('authenticated', 'c6000000-0000-4000-8000-000000000001', 'select public.minha_cobranca()') -> 'resultado')::text ~* 'bexemplo|\*\*\*\.000\.003'),
  (pg_temp.rodar('authenticated', 'c6000000-0000-4000-8000-000000000001', 'select public.minha_cobranca()') -> 'resultado')::text);
select pg_temp.confere('cobrança ligada: o dono B não lê os dados de cobrança do salão A',
  not ((pg_temp.rodar('authenticated', 'c6000000-0000-4000-8000-000000000011', 'select public.minha_cobranca()') -> 'resultado')::text ~* 'aexemplo|\*\*\*\.000\.002'),
  (pg_temp.rodar('authenticated', 'c6000000-0000-4000-8000-000000000011', 'select public.minha_cobranca()') -> 'resultado')::text);
select pg_temp.guarde('cobranca_a', pg_temp.cobranca_do_salao('00000000-0000-4000-8000-000000000001'));
select pg_temp.guarde('cobranca_b', pg_temp.cobranca_do_salao(pg_temp.salao_b()));
select pg_temp.recusa('cobrança ligada: ' || q.nome || ' não grava dados de cobrança', q.papel, q.usuario,
  pg_temp.salvar_cobranca('00000000191', 'Cobrança Invasora Exemplo'), q.erro)
from (values
  ('a profissional A', 'authenticated', 'c6000000-0000-4000-8000-000000000002'::uuid, 'sem_permissao'),
  ('a profissional B', 'authenticated', 'c6000000-0000-4000-8000-000000000012'::uuid, 'sem_permissao'),
  ('a conta de cliente', 'authenticated', 'c6000000-0000-4000-8000-000000000031'::uuid, 'sem_permissao'),
  ('o visitante', 'anon', null::uuid, 'permission denied')) q(nome, papel, usuario, erro);
select pg_temp.recusa('cobrança ligada: ' || q.nome || ' não lê dados de cobrança', q.papel, q.usuario,
  'select public.minha_cobranca()', q.erro)
from (values
  ('a profissional A', 'authenticated', 'c6000000-0000-4000-8000-000000000002'::uuid, 'sem_permissao'),
  ('a conta de cliente', 'authenticated', 'c6000000-0000-4000-8000-000000000031'::uuid, 'sem_permissao'),
  ('o visitante', 'anon', null::uuid, 'permission denied')) q(nome, papel, usuario, erro);
select pg_temp.confere('cobrança ligada: depois das recusas os dados de cobrança dos dois salões ficaram iguais',
  pg_temp.cobranca_do_salao('00000000-0000-4000-8000-000000000001') = pg_temp.id('cobranca_a')
  and pg_temp.cobranca_do_salao(pg_temp.salao_b()) = pg_temp.id('cobranca_b')
  and not exists (select 1 from privado.dados_de_cobranca where nome = 'Cobrança Invasora Exemplo'));


select pg_temp.recusa('foto do profissional: o dono A não envia arquivo de profissional na pasta do salão B', 'authenticated', 'c6000000-0000-4000-8000-000000000001',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000062.webp'), 'row-level security');
select pg_temp.recusa('foto do profissional: a profissional A não envia arquivo de profissional na pasta do salão B', 'authenticated', 'c6000000-0000-4000-8000-000000000002',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000062.webp'), 'row-level security');
select pg_temp.recusa('foto do profissional: a conta de cliente não envia arquivo de profissional', 'authenticated', 'c6000000-0000-4000-8000-000000000031',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000062.webp'), 'row-level security');
select pg_temp.recusa('foto do profissional: o visitante não envia arquivo de profissional', 'anon', null,
  format($c$insert into storage.objects (bucket_id, name) values ('galeria', %L)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000062.webp'), '');
update privado.assinaturas
set status = 'ativa', vencimento = current_date - 3, dia_do_vencimento = extract(day from current_date - 3)::smallint,
  cancelada_em = now() - interval '10 days', cancelada_por = 'c6000000-0000-4000-8000-000000000011'
where salao_id = pg_temp.salao_b();
select pg_temp.confere('foto do profissional: o painel do salão B ficou bloqueado para o teste', privado.painel_bloqueado(pg_temp.salao_b(), now()));
select pg_temp.recusa('foto do profissional: com o painel bloqueado, o dono B não chama salvar_foto_do_profissional', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  format('select public.salvar_foto_do_profissional(%s, null)', pg_temp.id('b_prof')), 'sem_permissao');
select pg_temp.recusa('foto do profissional: com o painel bloqueado, a profissional B não chama salvar_foto_do_profissional', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format('select public.salvar_foto_do_profissional(%s, null)', pg_temp.id('b_prof')), 'sem_permissao');
select pg_temp.recusa('foto do profissional: com o painel bloqueado, a profissional B não envia arquivo de profissional', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000062.webp'), 'row-level security');
select pg_temp.recusa('foto do corte: com o painel bloqueado, a profissional B não envia', 'authenticated', 'c6000000-0000-4000-8000-000000000012',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('cortes', %L, auth.uid()::text)$c$,
    pg_temp.salao_b()::text || '/equipe-00000000-0000-4000-8000-000000000063.webp'), 'row-level security');
select pg_temp.recusa('foto do corte: com o painel bloqueado, o dono B não tira foto', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  format('select public.tirar_foto_do_corte(%s)', pg_temp.id('b_corte')), 'sem_permissao');
select pg_temp.igual('foto do corte: com o painel bloqueado, o dono B não abre as fotos', 'authenticated', 'c6000000-0000-4000-8000-000000000011',
  format($c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like %L$c$, pg_temp.salao_b()::text || '/%'), '0');
select pg_temp.confere('foto do profissional: nenhum arquivo de profissional entrou e nenhuma foto da equipe mudou',
  pg_temp.fotos_da_equipe() = pg_temp.id('fotos_da_equipe'));

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
