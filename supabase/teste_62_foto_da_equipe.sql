begin;

create temp table resultados (n serial, resultado text);
create temp table guardados (nome text primary key, valor text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.claims(p_conta uuid) returns jsonb
language sql as $$
  select case when p_conta is null then null
    else jsonb_build_object('sub', p_conta, 'role', 'authenticated', 'aal', 'aal1') end
$$;

create function pg_temp.rodar(p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  v_resultado jsonb;
begin
  begin
    perform set_config('request.jwt.claims', coalesce(p_claims::text,
      case when p_papel in ('anon', 'service_role') then jsonb_build_object('role', p_papel)::text else '' end), true);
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

create function pg_temp.aceita(p_nome text, p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean, r ->> 'erro');
  return r -> 'resultado';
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

create function pg_temp.guarde(p_nome text, p_valor text) returns void
language sql as $$
  insert into pg_temp.guardados values (p_nome, p_valor) on conflict (nome) do update set valor = excluded.valor
$$;

create function pg_temp.g(p_nome text) returns text
language sql as $$
  select valor from pg_temp.guardados where nome = p_nome
$$;

create function pg_temp.salao(p_slug text) returns uuid
language sql as $$
  select id from public.salao where slug = p_slug
$$;

create function pg_temp.foto(p_slug text, p_chave text, p_extensao text default 'webp') returns text
language plpgsql as $$
begin
  if pg_temp.g('foto_' || p_chave) is null then
    perform pg_temp.guarde('foto_' || p_chave, gen_random_uuid()::text);
  end if;
  return pg_temp.salao(p_slug)::text || '/equipe-' || pg_temp.g('foto_' || p_chave) || '.' || p_extensao;
end;
$$;

create function pg_temp.enviar(p_nome text) returns text
language sql as $$
  select format($c$with i as (insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text) returning 1) select to_jsonb(count(*)) from i$c$, p_nome)
$$;

create function pg_temp.salvar(p_profissional_id bigint, p_caminho text) returns text
language sql as $$
  select format($c$select public.salvar_foto_do_profissional(%s, %L)$c$, coalesce(p_profissional_id::text, 'null'), p_caminho)
$$;

create function pg_temp.politica_de_apagar() returns text
language sql as $$
  select p.qual from pg_policies p
  where p.schemaname = 'storage' and p.tablename = 'objects'
    and p.policyname = 'galeria: apaga arquivo solto de quem enviou ou pelo dono'
$$;

create function pg_temp.pode_apagar(p_claims jsonb, p_nome text) returns boolean
language plpgsql as $$
declare
  v boolean;
begin
  perform set_config('request.jwt.claims', p_claims::text, true);
  execute format('select (%s) from storage.objects where bucket_id = %L and name = %L', pg_temp.politica_de_apagar(), 'galeria', p_nome)
    into v;
  perform set_config('request.jwt.claims', '', true);
  return coalesce(v, false);
end;
$$;

do $g$
begin
  if exists (select 1 from public.salao where slug in ('exemplo-a62-teste', 'exemplo-b62-teste'))
     or exists (select 1 from auth.users where id::text like 'a6200000-0000-4000-8000-%'
                or email like '%.a62@exemplo.com' or email like '%.b62@exemplo.com') then
    raise exception 'O teste_62 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
end;
$g$;

create function pg_temp.marca_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = any (p_saloes)
    union all select 'assinatura' || to_jsonb(x)::text from privado.assinaturas x where x.salao_id = any (p_saloes)
    union all select 'profissional' || to_jsonb(x)::text from public.profissionais x where x.salao_id = any (p_saloes)
    union all select 'foto' || to_jsonb(x)::text from public.fotos_da_galeria x where x.salao_id = any (p_saloes)
  ) y
$$;

create function pg_temp.arquivos_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(o.bucket_id || ':' || o.name || ':' || coalesce(o.owner_id, '') || ':' || coalesce(o.created_at::text, ''),
    '|' order by o.bucket_id, o.name), ''))
  from storage.objects o
  where not (split_part(o.name, '/', 1) = any (select x::text from unnest(p_saloes) x))
$$;

select pg_temp.guarde('saloes_de_fora', (select coalesce(array_agg(id), '{}')::text from public.salao));
select pg_temp.guarde('marca_de_fora', pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]));
select pg_temp.guarde('arquivos_de_fora', pg_temp.arquivos_de_fora('{}'::uuid[]));
select pg_temp.guarde('total_de_arquivos', (select count(*)::text from storage.objects));

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a6200000-0000-4000-8000-000000000001', 'dono.a62@exemplo.com', now(), now(), now(), now()),
  ('a6200000-0000-4000-8000-000000000002', 'ana.a62@exemplo.com', now(), now(), now(), now()),
  ('a6200000-0000-4000-8000-000000000003', 'bia.a62@exemplo.com', now(), now(), now(), now()),
  ('a6200000-0000-4000-8000-000000000004', 'dani.a62@exemplo.com', now(), now(), now(), now()),
  ('a6200000-0000-4000-8000-000000000005', 'dono.b62@exemplo.com', now(), now(), now(), now()),
  ('a6200000-0000-4000-8000-000000000006', 'carla.b62@exemplo.com', now(), now(), now(), now()),
  ('a6200000-0000-4000-8000-000000000007', 'cliente.a62@exemplo.com', now(), now(), now(), null);

select privado.criar_salao('Salão Exemplo A 62', 'exemplo-a62-teste', 'Dono Exemplo A 62', 'dono.a62@exemplo.com');
select privado.criar_salao('Salão Exemplo B 62', 'exemplo-b62-teste', 'Dono Exemplo B 62', 'dono.b62@exemplo.com');
insert into public.profissionais (salao_id, user_id, nome, telefone, papel, ativo) values
  (pg_temp.salao('exemplo-a62-teste'), 'a6200000-0000-4000-8000-000000000002', 'Ana Exemplo 62', '00900000062', 'profissional', true),
  (pg_temp.salao('exemplo-a62-teste'), 'a6200000-0000-4000-8000-000000000003', 'Bia Exemplo 62', null, 'profissional', true),
  (pg_temp.salao('exemplo-a62-teste'), 'a6200000-0000-4000-8000-000000000004', 'Dani Exemplo 62', null, 'profissional', true),
  (pg_temp.salao('exemplo-b62-teste'), 'a6200000-0000-4000-8000-000000000006', 'Carla Exemplo 62', null, 'profissional', true);

create temp table contas (nome text primary key, conta uuid, claims jsonb);
insert into contas values
  ('dono_a', 'a6200000-0000-4000-8000-000000000001', pg_temp.claims('a6200000-0000-4000-8000-000000000001')),
  ('ana_a', 'a6200000-0000-4000-8000-000000000002', pg_temp.claims('a6200000-0000-4000-8000-000000000002')),
  ('bia_a', 'a6200000-0000-4000-8000-000000000003', pg_temp.claims('a6200000-0000-4000-8000-000000000003')),
  ('dani_a', 'a6200000-0000-4000-8000-000000000004', pg_temp.claims('a6200000-0000-4000-8000-000000000004')),
  ('dono_b', 'a6200000-0000-4000-8000-000000000005', pg_temp.claims('a6200000-0000-4000-8000-000000000005')),
  ('carla_b', 'a6200000-0000-4000-8000-000000000006', pg_temp.claims('a6200000-0000-4000-8000-000000000006')),
  ('cliente', 'a6200000-0000-4000-8000-000000000007', pg_temp.claims('a6200000-0000-4000-8000-000000000007'));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

create function pg_temp.prof(p_nome text) returns bigint
language sql as $$
  select p.id from public.profissionais p join pg_temp.contas c on c.conta = p.user_id where c.nome = p_nome
$$;

create function pg_temp.foto_de(p_nome text) returns text
language sql as $$
  select p.foto_url from public.profissionais p where p.id = pg_temp.prof(p_nome)
$$;

select pg_temp.confere('o 62 rodou: salvar_foto_do_profissional existe, security definer com search_path vazio',
  exists (select 1 from pg_proc p where p.oid = to_regprocedure('public.salvar_foto_do_profissional(bigint, text)')
    and p.prosecdef and p.proconfig = array['search_path=""']));
select pg_temp.confere('salvar_foto_do_profissional só para authenticated',
  has_function_privilege('authenticated', 'public.salvar_foto_do_profissional(bigint, text)', 'execute')
  and not has_function_privilege('anon', 'public.salvar_foto_do_profissional(bigint, text)', 'execute')
  and not has_function_privilege('service_role', 'public.salvar_foto_do_profissional(bigint, text)', 'execute'));
select pg_temp.confere('a função do gatilho que tira a foto não é liberada para ninguém da API',
  not has_function_privilege('anon', 'privado.tirar_foto_de_quem_sai()', 'execute')
  and not has_function_privilege('authenticated', 'privado.tirar_foto_de_quem_sai()', 'execute')
  and not has_function_privilege('service_role', 'privado.tirar_foto_de_quem_sai()', 'execute'));
select pg_temp.confere('o gatilho tirar_foto_de_quem_sai está em profissionais, antes do update',
  exists (select 1 from pg_trigger t where t.tgrelid = 'public.profissionais'::regclass
    and t.tgname = 'tirar_foto_de_quem_sai' and not t.tgisinternal and t.tgenabled = 'O'
    and t.tgtype & 2 = 2 and t.tgtype & 16 = 16));
select pg_temp.confere('foto_registrada continua security definer, com search_path vazio e só para authenticated',
  exists (select 1 from pg_proc p where p.oid = to_regprocedure('privado.foto_registrada(text)')
    and p.prosecdef and p.proconfig = array['search_path=""'])
  and has_function_privilege('authenticated', 'privado.foto_registrada(text)', 'execute')
  and not has_function_privilege('anon', 'privado.foto_registrada(text)', 'execute'));
select pg_temp.confere('regras da galeria no Storage: as de sempre, a da capa e a da foto do profissional',
  (select string_agg(p.policyname || '/' || p.cmd, ', ' order by p.policyname) from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname like 'galeria:%')
  = 'galeria: apaga arquivo solto de quem enviou ou pelo dono/DELETE, galeria: dono envia a capa do salao/INSERT, galeria: equipe envia a foto do profissional/INSERT, galeria: equipe envia na pasta do salao/INSERT, galeria: equipe le a pasta do salao/SELECT',
  (select string_agg(p.policyname || '/' || p.cmd, ', ' order by p.policyname) from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname like 'galeria:%'));
select pg_temp.confere('em storage.objects, a única regra que deixa apagar continua sendo a dos arquivos soltos da galeria',
  (select coalesce(string_agg(p.policyname, ', '), '') from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.cmd in ('DELETE', 'ALL')
     and not (p.policyname = 'cortes: apaga arquivo solto de quem enviou ou pelo dono' and p.cmd = 'DELETE'
       and p.qual like '%bucket_id = ''cortes''%' and p.qual not like '%galeria%'))
  = 'galeria: apaga arquivo solto de quem enviou ou pelo dono');
select pg_temp.confere('ninguém da API grava a coluna foto_url direto; a leitura continua',
  not has_column_privilege('authenticated', 'public.profissionais', 'foto_url', 'update')
  and not has_column_privilege('authenticated', 'public.profissionais', 'foto_url', 'insert')
  and not has_column_privilege('anon', 'public.profissionais', 'foto_url', 'update')
  and not has_column_privilege('anon', 'public.profissionais', 'foto_url', 'insert')
  and has_column_privilege('authenticated', 'public.profissionais', 'foto_url', 'select'));
select pg_temp.confere('o dono continua gravando nome, telefone, papel e ativo',
  has_column_privilege('authenticated', 'public.profissionais', 'nome', 'update')
  and has_column_privilege('authenticated', 'public.profissionais', 'telefone', 'update')
  and has_column_privilege('authenticated', 'public.profissionais', 'papel', 'update')
  and has_column_privilege('authenticated', 'public.profissionais', 'ativo', 'update')
  and has_column_privilege('authenticated', 'public.profissionais', 'nome', 'insert'));
select pg_temp.confere('a restrição profissionais_foto_no_storage e o índice único da foto existem',
  exists (select 1 from pg_constraint c where c.conrelid = 'public.profissionais'::regclass and c.conname = 'profissionais_foto_no_storage')
  and exists (select 1 from pg_indexes i where i.schemaname = 'public' and i.tablename = 'profissionais'
    and i.indexname = 'profissionais_foto_unica' and i.indexdef like '%UNIQUE%' and i.indexdef like '%foto_url IS NOT NULL%'));

select pg_temp.igual('meu_profissional devolve a Ana para a conta dela', 'authenticated', pg_temp.conta('ana_a'),
  'select to_jsonb(privado.meu_profissional())', to_jsonb(pg_temp.prof('ana_a')));
select pg_temp.igual('meu_profissional volta vazio para a conta de cliente', 'authenticated', pg_temp.conta('cliente'),
  'select to_jsonb(privado.meu_profissional())', 'null');

select pg_temp.aceita('a Ana envia uma foto .webp de profissional na pasta do salão A', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'ana1')));
select pg_temp.aceita('a Ana envia uma foto .jpg de profissional na pasta do salão A', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg')));
select pg_temp.aceita('a Bia envia a foto dela', 'authenticated', pg_temp.conta('bia_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'bia1')));
select pg_temp.aceita('a Dani envia a foto dela', 'authenticated', pg_temp.conta('dani_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'dani1')));
select pg_temp.aceita('o dono A envia fotos de profissional', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'dono1')));
select pg_temp.aceita('o dono A envia a foto que vai pôr na Bia', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'bia_pelo_dono')));
select pg_temp.aceita('o dono A envia a foto que vai pôr na Ana', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono')));
select pg_temp.aceita('a Carla envia a foto dela na pasta do salão B', 'authenticated', pg_temp.conta('carla_b'),
  pg_temp.enviar(pg_temp.foto('exemplo-b62-teste', 'carla1')));
select pg_temp.aceita('o dono B envia uma foto de profissional na pasta do salão B', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.enviar(pg_temp.foto('exemplo-b62-teste', 'dono_b1')));
select pg_temp.recusa('a Ana não envia foto de profissional na pasta do salão B', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-b62-teste', 'invasora')), 'row-level security');
select pg_temp.recusa('a Ana não envia foto de profissional com outra extensão', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'png', 'png')), 'row-level security');
select pg_temp.recusa('a Ana não envia foto de profissional com nome de miniatura', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.salao('exemplo-a62-teste')::text || '/equipe-' || gen_random_uuid() || '-mini.webp'), 'row-level security');
select pg_temp.recusa('a Ana não envia foto de profissional numa subpasta', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.salao('exemplo-a62-teste')::text || '/x/equipe-' || gen_random_uuid() || '.webp'), 'row-level security');
select pg_temp.recusa('a Ana continua sem enviar capa', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.salao('exemplo-a62-teste')::text || '/capa-' || gen_random_uuid() || '.webp'), 'row-level security');
select pg_temp.recusa('conta de cliente não envia foto de profissional', 'authenticated', pg_temp.conta('cliente'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'cliente')), 'row-level security');
select pg_temp.recusa('visitante não envia foto de profissional', 'anon', null,
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'anon')), '');

select pg_temp.recusa('visitante não chama salvar_foto_do_profissional', 'anon', null,
  pg_temp.salvar(pg_temp.prof('ana_a'), null), 'permission denied');
select pg_temp.recusa('conta de cliente não chama salvar_foto_do_profissional', 'authenticated', pg_temp.conta('cliente'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana1')), 'sem_permissao');
select pg_temp.recusa('pedido sem profissional dá sem_permissao', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(null, null), 'sem_permissao');
select pg_temp.recusa('profissional que não existe dá sem_permissao', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(-1, null), 'sem_permissao');

select pg_temp.igual('a Ana salva a própria primeira foto (sem anterior)', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana1')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-a62-teste', 'ana1'), 'anterior', null));
select pg_temp.igual('a Bia salva a própria foto', 'authenticated', pg_temp.conta('bia_a'),
  pg_temp.salvar(pg_temp.prof('bia_a'), pg_temp.foto('exemplo-a62-teste', 'bia1')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-a62-teste', 'bia1'), 'anterior', null));
select pg_temp.igual('o dono A salva a própria foto', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('dono_a'), pg_temp.foto('exemplo-a62-teste', 'dono1')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-a62-teste', 'dono1'), 'anterior', null));
select pg_temp.igual('a Carla salva a própria foto no salão B', 'authenticated', pg_temp.conta('carla_b'),
  pg_temp.salvar(pg_temp.prof('carla_b'), pg_temp.foto('exemplo-b62-teste', 'carla1')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-b62-teste', 'carla1'), 'anterior', null));
select pg_temp.recusa('salvar a mesma foto de novo dá sem_mudanca', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana1')), 'sem_mudanca');

select pg_temp.igual('a vitrine do salão A traz o caminho da foto da Ana', 'anon', null,
  format($c$select (select p -> 'foto_url' from jsonb_array_elements(public.vitrine(%L) -> 'profissionais') p where (p ->> 'id')::bigint = %s)$c$,
    'exemplo-a62-teste', pg_temp.prof('ana_a')),
  to_jsonb(pg_temp.foto('exemplo-a62-teste', 'ana1')));
select pg_temp.igual('na vitrine, cada profissional continua só com id, nome e foto_url', 'anon', null,
  format($c$select to_jsonb(array_agg(distinct (select string_agg(k, ',' order by k) from jsonb_object_keys(p) k)))
    from jsonb_array_elements(public.vitrine(%L) -> 'profissionais') p$c$, 'exemplo-a62-teste'),
  '["foto_url,id,nome"]');
select pg_temp.igual('a lista da Equipe do dono A traz a foto de cada um', 'authenticated', pg_temp.conta('dono_a'),
  'select to_jsonb(array_agg(e ->> ''foto_url'' order by (e ->> ''id'')::bigint)) from jsonb_array_elements(public.equipe_do_salao()) e',
  to_jsonb(array[pg_temp.foto('exemplo-a62-teste', 'dono1'), pg_temp.foto('exemplo-a62-teste', 'ana1'),
    pg_temp.foto('exemplo-a62-teste', 'bia1'), null]));
select pg_temp.recusa('a Ana continua sem ler a lista da Equipe', 'authenticated', pg_temp.conta('ana_a'),
  'select public.equipe_do_salao()', 'sem_permissao');

select pg_temp.confere('a foto em uso conta como registrada', privado.foto_registrada(pg_temp.foto('exemplo-a62-teste', 'ana1')));
select pg_temp.confere('a foto em uso não pode ser apagada nem por quem enviou nem pelo dono',
  not pg_temp.pode_apagar(pg_temp.conta('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana1'))
  and not pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.foto('exemplo-a62-teste', 'ana1')));
select pg_temp.igual('a limpeza não lista a foto em uso', 'service_role', null,
  format($c$select to_jsonb(public.arquivos_soltos_da_galeria() ? %L)$c$, pg_temp.foto('exemplo-a62-teste', 'ana1')), 'false');

select pg_temp.recusa('a Ana não troca a foto da Bia', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('bia_a'), pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg')), 'sem_permissao');
select pg_temp.recusa('a Ana não tira a foto da Bia', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('bia_a'), null), 'sem_permissao');
select pg_temp.recusa('a Ana não troca a foto do dono', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('dono_a'), pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg')), 'sem_permissao');
select pg_temp.recusa('a Ana não tira a foto do dono', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('dono_a'), null), 'sem_permissao');
select pg_temp.recusa('a Bia não tira a foto da Ana', 'authenticated', pg_temp.conta('bia_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), null), 'sem_permissao');
select pg_temp.confere('depois das recusas, as fotos da Bia, do dono e da Ana continuam as mesmas',
  pg_temp.foto_de('bia_a') = pg_temp.foto('exemplo-a62-teste', 'bia1')
  and pg_temp.foto_de('dono_a') = pg_temp.foto('exemplo-a62-teste', 'dono1')
  and pg_temp.foto_de('ana_a') = pg_temp.foto('exemplo-a62-teste', 'ana1'));

select pg_temp.recusa('o dono A não mexe na foto da Carla, do salão B', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('carla_b'), null), 'sem_permissao');
select pg_temp.recusa('a Ana não mexe na foto da Carla, do salão B', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('carla_b'), null), 'sem_permissao');
select pg_temp.recusa('o dono B não mexe na foto da Ana, do salão A', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.salvar(pg_temp.prof('ana_a'), null), 'sem_permissao');
select pg_temp.recusa('o dono B não põe uma foto do salão B na Ana', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-b62-teste', 'dono_b1')), 'sem_permissao');
select pg_temp.recusa('o dono A não salva caminho do salão B', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-b62-teste', 'dono_b1')), 'foto_invalida');
select pg_temp.recusa('o dono A não salva caminho de capa como foto de profissional', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.salao('exemplo-a62-teste')::text || '/capa-' || gen_random_uuid() || '.webp'), 'foto_invalida');
select pg_temp.recusa('o dono A não salva caminho de foto da galeria', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.salao('exemplo-a62-teste')::text || '/' || gen_random_uuid() || '.webp'), 'foto_invalida');
select pg_temp.recusa('o dono A não salva endereço de site', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), 'https://exemplo.com/foto.webp'), 'foto_invalida');
select pg_temp.recusa('o dono A não salva foto que não foi enviada', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-a62-teste', 'nunca_enviada')), 'arquivo_nao_encontrado');
select pg_temp.recusa('o dono A não usa foto enviada pela Ana', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('bia_a'), pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg')), 'arquivo_nao_encontrado');
select pg_temp.recusa('a Ana não usa foto enviada pelo dono', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono')), 'arquivo_nao_encontrado');
select pg_temp.recusa('o dono A não põe na Bia a foto que já é dele', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('bia_a'), pg_temp.foto('exemplo-a62-teste', 'dono1')), 'foto_invalida');

select pg_temp.recusa('o dono A não grava foto_url direto na tabela', 'authenticated', pg_temp.conta('dono_a'),
  format($c$with u as (update public.profissionais set foto_url = %L where id = %s returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono'), pg_temp.prof('ana_a')), 'permission denied');
select pg_temp.recusa('o dono A não tira foto_url direto na tabela', 'authenticated', pg_temp.conta('dono_a'),
  format($c$with u as (update public.profissionais set foto_url = null where id = %s returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.prof('ana_a')), 'permission denied');
select pg_temp.recusa('o dono A não cadastra profissional já com foto_url', 'authenticated', pg_temp.conta('dono_a'),
  format($c$with i as (insert into public.profissionais (salao_id, nome, foto_url) values (%L, 'Nova Exemplo 62', %L) returning 1) select to_jsonb(count(*)) from i$c$,
    pg_temp.salao('exemplo-a62-teste'), pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono')), 'permission denied');
select pg_temp.recusa('pelo SQL Editor, endereço de site em foto_url é recusado', current_user, null,
  format($c$update public.profissionais set foto_url = 'https://exemplo.com/foto.webp' where id = %s$c$, pg_temp.prof('bia_a')),
  'profissionais_foto_no_storage');
select pg_temp.recusa('pelo SQL Editor, foto na pasta de outro salão é recusada', current_user, null,
  format($c$update public.profissionais set foto_url = %L where id = %s$c$, pg_temp.foto('exemplo-b62-teste', 'dono_b1'), pg_temp.prof('bia_a')),
  'profissionais_foto_no_storage');
select pg_temp.recusa('pelo SQL Editor, duas pessoas não ficam com o mesmo arquivo', current_user, null,
  format($c$update public.profissionais set foto_url = %L where id = %s$c$, pg_temp.foto('exemplo-a62-teste', 'ana1'), pg_temp.prof('bia_a')),
  'profissionais_foto_unica');

select pg_temp.igual('a Ana troca a própria foto e recebe a anterior', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg'), 'anterior', pg_temp.foto('exemplo-a62-teste', 'ana1')));
select pg_temp.confere('a foto antiga da Ana deixa de ser registrada e a nova passa a ser',
  not privado.foto_registrada(pg_temp.foto('exemplo-a62-teste', 'ana1'))
  and privado.foto_registrada(pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg')));
select pg_temp.confere('a Ana pode apagar a foto antiga que ela enviou',
  pg_temp.pode_apagar(pg_temp.conta('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana1')));
select pg_temp.confere('a Bia não pode apagar a foto antiga da Ana',
  not pg_temp.pode_apagar(pg_temp.conta('bia_a'), pg_temp.foto('exemplo-a62-teste', 'ana1')));
select pg_temp.confere('o dono B não pode apagar a foto antiga da Ana',
  not pg_temp.pode_apagar(pg_temp.conta('dono_b'), pg_temp.foto('exemplo-a62-teste', 'ana1')));

select pg_temp.igual('o dono A troca a foto da Bia', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('bia_a'), pg_temp.foto('exemplo-a62-teste', 'bia_pelo_dono')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-a62-teste', 'bia_pelo_dono'), 'anterior', pg_temp.foto('exemplo-a62-teste', 'bia1')));
select pg_temp.igual('o dono A troca a foto da Ana', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono'), 'anterior', pg_temp.foto('exemplo-a62-teste', 'ana2', 'jpg')));
select pg_temp.confere('o dono A pode apagar a foto antiga da Bia, enviada por ela',
  pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.foto('exemplo-a62-teste', 'bia1')));
select pg_temp.igual('a Ana tira a foto que o dono pôs nela', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), null),
  jsonb_build_object('foto_url', null, 'anterior', pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono')));
select pg_temp.confere('a Ana não apaga o arquivo que o dono enviou; o dono pode, e ele fica solto para a limpeza',
  not pg_temp.pode_apagar(pg_temp.conta('ana_a'), pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono'))
  and pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono'))
  and not privado.foto_registrada(pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono')));
select pg_temp.recusa('tirar de novo dá sem_mudanca', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.prof('ana_a'), null), 'sem_mudanca');
select pg_temp.igual('o dono A tira a foto da Bia', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('bia_a'), null),
  jsonb_build_object('foto_url', null, 'anterior', pg_temp.foto('exemplo-a62-teste', 'bia_pelo_dono')));
select pg_temp.igual('sem foto, a Ana aparece na vitrine com foto_url vazio', 'anon', null,
  format($c$select (select p -> 'foto_url' from jsonb_array_elements(public.vitrine(%L) -> 'profissionais') p where (p ->> 'id')::bigint = %s)$c$,
    'exemplo-a62-teste', pg_temp.prof('ana_a')),
  'null');

select pg_temp.igual('a Dani salva a própria foto', 'authenticated', pg_temp.conta('dani_a'),
  pg_temp.salvar(pg_temp.prof('dani_a'), pg_temp.foto('exemplo-a62-teste', 'dani1')),
  jsonb_build_object('foto_url', pg_temp.foto('exemplo-a62-teste', 'dani1'), 'anterior', null));
select pg_temp.aceita('a Dani envia outra foto enquanto está ativa', 'authenticated', pg_temp.conta('dani_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'dani2')));
select pg_temp.aceita('o dono A desativa a Dani pela tela de sempre', 'authenticated', pg_temp.conta('dono_a'),
  format($c$with u as (update public.profissionais set ativo = false where id = %s returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.prof('dani_a')));
select pg_temp.confere('desativada, a Dani fica sem foto e a foto antiga deixa de ser registrada',
  pg_temp.foto_de('dani_a') is null
  and not privado.foto_registrada(pg_temp.foto('exemplo-a62-teste', 'dani1')));
select pg_temp.igual('meu_profissional volta vazio para a Dani desativada', 'authenticated', pg_temp.conta('dani_a'),
  'select to_jsonb(privado.meu_profissional())', 'null');
select pg_temp.recusa('desativada, a Dani não envia foto pela regra nova', 'authenticated', pg_temp.conta('dani_a'),
  pg_temp.enviar(pg_temp.foto('exemplo-a62-teste', 'dani_desativada')), 'row-level security');
select pg_temp.recusa('desativada, a Dani não chama salvar_foto_do_profissional', 'authenticated', pg_temp.conta('dani_a'),
  pg_temp.salvar(pg_temp.prof('dani_a'), pg_temp.foto('exemplo-a62-teste', 'dani2')), 'sem_permissao');
select pg_temp.recusa('o dono A não põe foto na Dani desativada', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.prof('dani_a'), pg_temp.foto('exemplo-a62-teste', 'dono1')), 'profissional_inativo');
select pg_temp.igual('desativada, a Dani sai da vitrine', 'anon', null,
  format($c$select to_jsonb(exists (select 1 from jsonb_array_elements(public.vitrine(%L) -> 'profissionais') p where (p ->> 'id')::bigint = %s))$c$,
    'exemplo-a62-teste', pg_temp.prof('dani_a')),
  'false');
select pg_temp.aceita('o dono A reativa a Dani', 'authenticated', pg_temp.conta('dono_a'),
  format($c$with u as (update public.profissionais set ativo = true where id = %s returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.prof('dani_a')));
select pg_temp.confere('reativada, a Dani volta sem foto e a foto antiga continua fora de foto_registrada',
  pg_temp.foto_de('dani_a') is null
  and not privado.foto_registrada(pg_temp.foto('exemplo-a62-teste', 'dani1')));
select pg_temp.igual('reativada, a Dani aparece na vitrine sem foto', 'anon', null,
  format($c$select (select p -> 'foto_url' from jsonb_array_elements(public.vitrine(%L) -> 'profissionais') p where (p ->> 'id')::bigint = %s)$c$,
    'exemplo-a62-teste', pg_temp.prof('dani_a')),
  'null');

update storage.objects set created_at = timestamptz '2000-01-01 00:00+00'
where bucket_id = 'galeria' and split_part(name, '/', 1) = pg_temp.salao('exemplo-a62-teste')::text;
select pg_temp.igual('a limpeza lista as fotos trocadas, tiradas e da desativada, e não lista a do dono em uso', 'service_role', null,
  format($c$select to_jsonb(array[(public.arquivos_soltos_da_galeria() ? %L), (public.arquivos_soltos_da_galeria() ? %L),
    (public.arquivos_soltos_da_galeria() ? %L), (public.arquivos_soltos_da_galeria() ? %L), (public.arquivos_soltos_da_galeria() ? %L)])$c$,
    pg_temp.foto('exemplo-a62-teste', 'ana1'), pg_temp.foto('exemplo-a62-teste', 'ana_pelo_dono'),
    pg_temp.foto('exemplo-a62-teste', 'bia_pelo_dono'), pg_temp.foto('exemplo-a62-teste', 'dani1'),
    pg_temp.foto('exemplo-a62-teste', 'dono1')),
  '[true, true, true, true, false]');

update privado.assinaturas
set status = 'ativa', vencimento = current_date - 3, dia_do_vencimento = extract(day from current_date - 3)::smallint,
  cancelada_em = now() - interval '10 days', cancelada_por = 'a6200000-0000-4000-8000-000000000005'
where salao_id = pg_temp.salao('exemplo-b62-teste');
select pg_temp.confere('o painel do salão B ficou bloqueado para o teste', privado.painel_bloqueado(pg_temp.salao('exemplo-b62-teste'), now()));
select pg_temp.igual('meu_profissional volta vazio para a Carla com o painel bloqueado', 'authenticated', pg_temp.conta('carla_b'),
  'select to_jsonb(privado.meu_profissional())', 'null');
select pg_temp.igual('meu_profissional volta vazio para o dono B com o painel bloqueado', 'authenticated', pg_temp.conta('dono_b'),
  'select to_jsonb(privado.meu_profissional())', 'null');
select pg_temp.recusa('com o painel bloqueado, a Carla não envia foto pela regra nova', 'authenticated', pg_temp.conta('carla_b'),
  pg_temp.enviar(pg_temp.foto('exemplo-b62-teste', 'carla_bloqueada')), 'row-level security');
select pg_temp.recusa('com o painel bloqueado, o dono B não envia foto pela regra nova', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.enviar(pg_temp.foto('exemplo-b62-teste', 'dono_b_bloqueado')), 'row-level security');
select pg_temp.recusa('com o painel bloqueado, a Carla não tira a própria foto', 'authenticated', pg_temp.conta('carla_b'),
  pg_temp.salvar(pg_temp.prof('carla_b'), null), 'sem_permissao');
select pg_temp.recusa('com o painel bloqueado, o dono B não põe foto na Carla', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.salvar(pg_temp.prof('carla_b'), pg_temp.foto('exemplo-b62-teste', 'dono_b1')), 'sem_permissao');
select pg_temp.confere('com o painel bloqueado, a foto da Carla continua a mesma',
  pg_temp.foto_de('carla_b') = pg_temp.foto('exemplo-b62-teste', 'carla1'));

select pg_temp.confere('os salões que já existiam antes do teste ficaram iguais (salão, assinatura, profissionais e fotos)',
  pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]) = pg_temp.g('marca_de_fora'));
select pg_temp.confere('os arquivos que já existiam no Storage ficaram iguais',
  pg_temp.arquivos_de_fora(array[pg_temp.salao('exemplo-a62-teste'), pg_temp.salao('exemplo-b62-teste')]) = pg_temp.g('arquivos_de_fora'));
select pg_temp.confere('no Storage, só entraram os arquivos de exemplo dos salões A e B',
  (select count(*) from storage.objects) = pg_temp.g('total_de_arquivos')::bigint + 10
  and (select count(*) from storage.objects where split_part(name, '/', 1) = pg_temp.salao('exemplo-a62-teste')::text) = 8
  and (select count(*) from storage.objects where split_part(name, '/', 1) = pg_temp.salao('exemplo-b62-teste')::text) = 2);
select pg_temp.confere('além dos salões que já existiam, só entraram o A e o B do teste',
  (select count(*) from public.salao) = cardinality(pg_temp.g('saloes_de_fora')::uuid[]) + 2);

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
