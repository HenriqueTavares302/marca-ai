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

create function pg_temp.arquivo(p_slug text, p_chave text, p_mini boolean default false, p_extensao text default 'webp', p_origem text default 'equipe-') returns text
language plpgsql as $$
begin
  if pg_temp.g('foto_' || p_chave) is null then
    perform pg_temp.guarde('foto_' || p_chave, gen_random_uuid()::text);
  end if;
  return pg_temp.salao(p_slug)::text || '/' || p_origem || pg_temp.g('foto_' || p_chave)
    || case when p_mini then '-mini.' else '.' end || p_extensao;
end;
$$;

create function pg_temp.enviar(p_nome text) returns text
language sql as $$
  select format($c$with i as (insert into storage.objects (bucket_id, name, owner_id) values ('cortes', %L, auth.uid()::text) returning 1) select to_jsonb(count(*)) from i$c$, p_nome)
$$;

create function pg_temp.enviar_par(p_slug text, p_chave text, p_extensao text default 'webp') returns text
language sql as $$
  select format($c$with i as (insert into storage.objects (bucket_id, name, owner_id) values ('cortes', %L, auth.uid()::text), ('cortes', %L, auth.uid()::text) returning 1) select to_jsonb(count(*)) from i$c$,
    pg_temp.arquivo(p_slug, p_chave, false, p_extensao), pg_temp.arquivo(p_slug, p_chave, true, p_extensao))
$$;

create function pg_temp.registrar(p_agendamento bigint, p_slug text, p_chave text, p_mais jsonb default '{}', p_extensao text default 'webp') returns text
language sql as $$
  select format($c$select public.registrar_foto_do_corte(%s, %L::jsonb)$c$, coalesce(p_agendamento::text, 'null'),
    jsonb_build_object('caminho', pg_temp.arquivo(p_slug, p_chave, false, p_extensao),
      'caminho_miniatura', pg_temp.arquivo(p_slug, p_chave, true, p_extensao), 'largura', 960, 'altura', 1280) || p_mais)
$$;

create function pg_temp.codigo(p_nome text) returns text
language sql as $$
  select encode(extensions.digest('codigo-de-exemplo-63-' || p_nome, 'sha256'), 'hex')
$$;

create function pg_temp.politica(p_nome text) returns text
language sql as $$
  select p.qual from pg_policies p
  where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname = p_nome
$$;

create function pg_temp.pode_apagar(p_claims jsonb, p_nome text) returns boolean
language plpgsql as $$
declare
  v boolean;
begin
  perform set_config('request.jwt.claims', p_claims::text, true);
  execute format('select (%s) from storage.objects where bucket_id = %L and name = %L',
    pg_temp.politica('cortes: apaga arquivo solto de quem enviou ou pelo dono'), 'cortes', p_nome) into v;
  perform set_config('request.jwt.claims', '', true);
  return coalesce(v, false);
end;
$$;

create function pg_temp.abre(p_papel text, p_claims jsonb, p_nome text) returns boolean
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims,
    format('select to_jsonb(count(*)) from storage.objects where bucket_id = %L and name = %L', 'cortes', p_nome));
begin
  return (r ->> 'ok')::boolean and (r ->> 'resultado')::integer = 1;
end;
$$;

do $g$
begin
  if exists (select 1 from public.salao where slug in ('exemplo-a63-teste', 'exemplo-b63-teste'))
     or exists (select 1 from auth.users where id::text like 'a6300000-0000-4000-8000-%'
                or email like '%.a63@exemplo.com' or email like '%.b63@exemplo.com') then
    raise exception 'O teste_63 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
end;
$g$;

create function pg_temp.marca_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = any (p_saloes)
    union all select 'assinatura' || to_jsonb(x)::text from privado.assinaturas x where x.salao_id = any (p_saloes)
    union all select 'profissional' || to_jsonb(x)::text from public.profissionais x where x.salao_id = any (p_saloes)
    union all select 'cliente' || to_jsonb(x)::text from public.clientes x where x.salao_id = any (p_saloes)
    union all select 'agendamento' || to_jsonb(x)::text from public.agendamentos x where x.salao_id = any (p_saloes)
    union all select 'foto' || to_jsonb(x)::text from public.fotos_da_galeria x where x.salao_id = any (p_saloes)
    union all select 'corte' || to_jsonb(x)::text from public.fotos_do_corte x where x.salao_id = any (p_saloes)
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

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a6300000-0000-4000-8000-000000000001', 'dono.a63@exemplo.com', now(), now(), now(), now()),
  ('a6300000-0000-4000-8000-000000000002', 'ana.a63@exemplo.com', now(), now(), now(), now()),
  ('a6300000-0000-4000-8000-000000000003', 'bia.a63@exemplo.com', now(), now(), now(), now()),
  ('a6300000-0000-4000-8000-000000000004', 'dani.a63@exemplo.com', now(), now(), now(), now()),
  ('a6300000-0000-4000-8000-000000000005', 'dono.b63@exemplo.com', now(), now(), now(), now()),
  ('a6300000-0000-4000-8000-000000000006', 'carla.b63@exemplo.com', now(), now(), now(), now()),
  ('a6300000-0000-4000-8000-000000000007', 'cliente.a63@exemplo.com', now(), now(), now(), null);

select privado.criar_salao('Salão Exemplo A 63', 'exemplo-a63-teste', 'Dono Exemplo A 63', 'dono.a63@exemplo.com');
select privado.criar_salao('Salão Exemplo B 63', 'exemplo-b63-teste', 'Dono Exemplo B 63', 'dono.b63@exemplo.com');
insert into public.profissionais (salao_id, user_id, nome, telefone, papel, ativo) values
  (pg_temp.salao('exemplo-a63-teste'), 'a6300000-0000-4000-8000-000000000002', 'Ana Exemplo 63', '00900000063', 'profissional', true),
  (pg_temp.salao('exemplo-a63-teste'), 'a6300000-0000-4000-8000-000000000003', 'Bia Exemplo 63', null, 'profissional', true),
  (pg_temp.salao('exemplo-a63-teste'), 'a6300000-0000-4000-8000-000000000004', 'Dani Exemplo 63', null, 'profissional', false),
  (pg_temp.salao('exemplo-b63-teste'), 'a6300000-0000-4000-8000-000000000006', 'Carla Exemplo 63', null, 'profissional', true);

create temp table contas (nome text primary key, conta uuid, claims jsonb);
insert into contas
select n, c, pg_temp.claims(c) from (values
  ('dono_a', 'a6300000-0000-4000-8000-000000000001'::uuid), ('ana_a', 'a6300000-0000-4000-8000-000000000002'),
  ('bia_a', 'a6300000-0000-4000-8000-000000000003'), ('dani_a', 'a6300000-0000-4000-8000-000000000004'),
  ('dono_b', 'a6300000-0000-4000-8000-000000000005'), ('carla_b', 'a6300000-0000-4000-8000-000000000006'),
  ('cliente', 'a6300000-0000-4000-8000-000000000007')) x(n, c);

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

create function pg_temp.prof(p_nome text) returns bigint
language sql as $$
  select p.id from public.profissionais p join pg_temp.contas c on c.conta = p.user_id where c.nome = p_nome
$$;

with x as (
  insert into public.clientes (salao_id, nome, telefone) values
    (pg_temp.salao('exemplo-a63-teste'), 'Cliente Um 63', '00900000631'),
    (pg_temp.salao('exemplo-a63-teste'), 'Cliente Dois 63', '00900000632'),
    (pg_temp.salao('exemplo-a63-teste'), 'Cliente Removido 63', null),
    (pg_temp.salao('exemplo-b63-teste'), 'Cliente B 63', '00900000633')
  returning id, nome)
select pg_temp.guarde('cliente_' || nome, id::text) from x;
update public.clientes set removido_em = now() where id = pg_temp.g('cliente_Cliente Removido 63')::bigint;

create function pg_temp.ag(p_nome text) returns bigint
language sql as $$
  select pg_temp.g('ag_' || p_nome)::bigint
$$;

create function pg_temp.marcar(p_nome text, p_cliente text, p_prof text, p_inicio timestamptz, p_status text) returns void
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, codigo_hash)
  select c.salao_id, c.id, pg_temp.prof(p_prof), p_inicio, p_inicio + interval '30 minutes', p_status, 'salao',
    extensions.digest(pg_temp.codigo(p_nome), 'sha256')
  from public.clientes c where c.id = pg_temp.g('cliente_' || p_cliente)::bigint
  returning id into v_id;
  perform pg_temp.guarde('ag_' || p_nome, v_id::text);
end;
$$;

select pg_temp.marcar('ana_concluido', 'Cliente Um 63', 'ana_a', now() - interval '2 days', 'concluido');
select pg_temp.marcar('ana_comecou', 'Cliente Um 63', 'ana_a', now() - interval '10 minutes', 'agendado');
select pg_temp.marcar('ana_futuro', 'Cliente Dois 63', 'ana_a', now() + interval '2 days', 'agendado');
select pg_temp.marcar('ana_faltou', 'Cliente Um 63', 'ana_a', now() - interval '3 days', 'faltou');
select pg_temp.marcar('ana_cancelado', 'Cliente Um 63', 'ana_a', now() - interval '4 days', 'cancelado');
select pg_temp.marcar('ana_removido', 'Cliente Removido 63', 'ana_a', now() - interval '5 days', 'concluido');
select pg_temp.marcar('dono_concluido', 'Cliente Um 63', 'dono_a', now() - interval '6 days', 'concluido');
select pg_temp.marcar('bia_concluido', 'Cliente Dois 63', 'bia_a', now() - interval '7 days', 'concluido');
select pg_temp.marcar('bia_vazio', 'Cliente Dois 63', 'bia_a', now() - interval '8 days', 'concluido');
select pg_temp.marcar('carla_concluido', 'Cliente B 63', 'carla_b', now() - interval '2 days', 'concluido');

create function pg_temp.fotos_de(p_nome text) returns integer
language sql as $$
  select count(*)::integer from public.fotos_do_corte f where f.agendamento_id = pg_temp.ag(p_nome)
$$;

create function pg_temp.id_da_foto(p_chave text) returns bigint
language sql as $$
  select f.id from public.fotos_do_corte f where f.caminho like '%' || pg_temp.g('foto_' || p_chave) || '.%'
$$;

create function pg_temp.lista(p_nomes text[]) returns text
language sql as $$
  select quote_literal((select array_agg(pg_temp.codigo(n) order by o) from unnest(p_nomes) with ordinality x(n, o))::text) || '::text[]'
$$;

select pg_temp.confere('--- ESTRUTURA E PERMISSÕES', true);
select pg_temp.confere('as 8 funções novas são security definer com search_path vazio',
  (select count(*) = 8 and bool_and(p.prosecdef and p.proconfig = array['search_path=""']) from pg_proc p
   where p.oid in (to_regprocedure('privado.vejo_fotos_do_atendimento(bigint)'), to_regprocedure('privado.foto_do_corte_registrada(text)'),
     to_regprocedure('privado.fotos_dos_codigos(text[])'), to_regprocedure('public.registrar_foto_do_corte(bigint, jsonb)'),
     to_regprocedure('public.tirar_foto_do_corte(bigint)'), to_regprocedure('public.minhas_fotos_do_corte(text[])'),
     to_regprocedure('public.fotos_do_corte_pelos_codigos(text[])'), to_regprocedure('public.limpar_fotos_do_corte()'))));
select pg_temp.confere('quem executa cada função: ' || f || ' → ' || esperado,
  coalesce((select string_agg(r, ',' order by r) from unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, f, 'execute')), 'ninguém') = esperado)
from (values
  ('privado.vejo_fotos_do_atendimento(bigint)', 'authenticated'), ('privado.foto_do_corte_registrada(text)', 'authenticated'),
  ('privado.fotos_dos_codigos(text[])', 'ninguém'), ('public.registrar_foto_do_corte(bigint, jsonb)', 'authenticated'),
  ('public.tirar_foto_do_corte(bigint)', 'authenticated'), ('public.minhas_fotos_do_corte(text[])', 'anon,authenticated'),
  ('public.fotos_do_corte_pelos_codigos(text[])', 'service_role'), ('public.limpar_fotos_do_corte()', 'service_role'),
  ('public.remover_dados_do_cliente(bigint)', 'authenticated')) x(f, esperado);
select pg_temp.confere('a tabela fotos_do_corte tem RLS, a equipe só lê e o visitante não tem nada',
  (select c.relrowsecurity from pg_class c where c.oid = 'public.fotos_do_corte'::regclass)
  and has_table_privilege('authenticated', 'public.fotos_do_corte', 'select')
  and not has_table_privilege('authenticated', 'public.fotos_do_corte', 'insert, update, delete, truncate')
  and not has_table_privilege('anon', 'public.fotos_do_corte', 'select, insert, update, delete, truncate')
  and not has_table_privilege('service_role', 'public.fotos_do_corte', 'select, insert, update, delete, truncate'));
select pg_temp.confere('o bucket cortes é privado, com limite de tamanho e só webp e jpeg',
  exists (select 1 from storage.buckets b where b.id = 'cortes' and not b.public and b.file_size_limit <= 307200
    and b.allowed_mime_types <@ array['image/webp', 'image/jpeg']));
select pg_temp.confere('as regras do bucket cortes são só três, todas só para a equipe logada e nenhuma de alterar',
  (select string_agg(p.policyname || '/' || p.cmd || '/' || array_to_string(p.roles, ','), ' | ' order by p.policyname) from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname like 'cortes:%')
  = 'cortes: apaga arquivo solto de quem enviou ou pelo dono/DELETE/authenticated | cortes: equipe abre as fotos que pode ver/SELECT/authenticated | cortes: equipe envia na pasta do salao/INSERT/authenticated');
select pg_temp.confere('nenhuma outra regra do Storage fala do bucket cortes ou vale para qualquer bucket',
  not exists (select 1 from pg_policies p where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname not like 'cortes:%'
    and coalesce(p.qual, p.with_check) not like '%bucket_id = ''galeria''%'));

select pg_temp.confere('--- ENVIO DO ARQUIVO', true);
select pg_temp.aceita('a Ana envia a foto e a miniatura na pasta do salão A', 'authenticated', pg_temp.conta('ana_a'), pg_temp.enviar_par('exemplo-a63-teste', 'ana' || n))
from generate_series(1, 7) n;
select pg_temp.aceita('a Ana envia em .jpg', 'authenticated', pg_temp.conta('ana_a'), pg_temp.enviar_par('exemplo-a63-teste', 'anajpg', 'jpg'));
select pg_temp.aceita('o dono A envia', 'authenticated', pg_temp.conta('dono_a'), pg_temp.enviar_par('exemplo-a63-teste', 'dono' || n))
from generate_series(1, 3) n;
select pg_temp.aceita('a Bia envia', 'authenticated', pg_temp.conta('bia_a'), pg_temp.enviar_par('exemplo-a63-teste', 'bia1'));
select pg_temp.aceita('a Carla envia na pasta do salão B', 'authenticated', pg_temp.conta('carla_b'), pg_temp.enviar_par('exemplo-b63-teste', 'carla1'));
select pg_temp.recusa(q.nome, 'authenticated', pg_temp.conta(q.conta), pg_temp.enviar(q.arquivo), 'row-level security')
from (values
  ('a Ana não envia na pasta do salão B', 'ana_a', pg_temp.arquivo('exemplo-b63-teste', 'x1')),
  ('a Ana não envia com o nome das fotos do cliente', 'ana_a', pg_temp.arquivo('exemplo-a63-teste', 'x2', false, 'webp', 'cliente-')),
  ('a Ana não envia com nome de foto da galeria', 'ana_a', pg_temp.arquivo('exemplo-a63-teste', 'x3', false, 'webp', '')),
  ('a Ana não envia com outra extensão', 'ana_a', pg_temp.arquivo('exemplo-a63-teste', 'x4', false, 'png')),
  ('a Ana não envia numa subpasta', 'ana_a', pg_temp.salao('exemplo-a63-teste')::text || '/x/equipe-' || gen_random_uuid() || '.webp'),
  ('a conta de cliente não envia', 'cliente', pg_temp.arquivo('exemplo-a63-teste', 'x5')),
  ('a Dani desativada não envia', 'dani_a', pg_temp.arquivo('exemplo-a63-teste', 'x6'))) q(nome, conta, arquivo);
select pg_temp.recusa('o visitante não envia', 'anon', null, pg_temp.enviar(pg_temp.arquivo('exemplo-a63-teste', 'x7')), '');

select pg_temp.confere('--- COLOCAR A FOTO NO ATENDIMENTO', true);
select pg_temp.recusa('o visitante não registra foto', 'anon', null,
  pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'ana1'), 'permission denied');
select pg_temp.recusa(q.nome, 'authenticated', pg_temp.conta(q.conta),
  pg_temp.registrar(pg_temp.ag(q.ag), q.slug, q.chave, q.mais::jsonb), q.erro)
from (values
  ('a conta de cliente não registra foto', 'cliente', 'ana_concluido', 'exemplo-a63-teste', 'ana1', '{}', 'sem_permissao'),
  ('a Dani desativada não registra foto', 'dani_a', 'ana_concluido', 'exemplo-a63-teste', 'ana1', '{}', 'sem_permissao'),
  ('a Ana não registra em atendimento do dono', 'ana_a', 'dono_concluido', 'exemplo-a63-teste', 'ana1', '{}', 'sem_permissao'),
  ('a Ana não registra em atendimento da Bia', 'ana_a', 'bia_concluido', 'exemplo-a63-teste', 'ana1', '{}', 'sem_permissao'),
  ('o dono B não registra em atendimento do salão A', 'dono_b', 'ana_concluido', 'exemplo-b63-teste', 'carla1', '{}', 'nao_encontrado'),
  ('a Ana não registra em atendimento do salão B', 'ana_a', 'carla_concluido', 'exemplo-a63-teste', 'ana1', '{}', 'nao_encontrado'),
  ('atendimento que não existe', 'dono_a', 'nenhum', 'exemplo-a63-teste', 'dono1', '{}', 'nao_encontrado'),
  ('atendimento futuro não recebe foto', 'ana_a', 'ana_futuro', 'exemplo-a63-teste', 'ana1', '{}', 'ainda_nao_comecou'),
  ('falta não recebe foto', 'ana_a', 'ana_faltou', 'exemplo-a63-teste', 'ana1', '{}', 'atendimento_cancelado'),
  ('cancelado não recebe foto', 'ana_a', 'ana_cancelado', 'exemplo-a63-teste', 'ana1', '{}', 'atendimento_cancelado'),
  ('cliente removido não recebe foto', 'ana_a', 'ana_removido', 'exemplo-a63-teste', 'ana1', '{}', 'cliente_nao_encontrado'),
  ('caminho da pasta de outro salão', 'ana_a', 'ana_concluido', 'exemplo-b63-teste', 'carla1', '{}', 'foto_invalida'),
  ('endereço de site no lugar do caminho', 'ana_a', 'ana_concluido', 'exemplo-a63-teste', 'ana1', '{"caminho": "https://exemplo.com/a.webp"}', 'foto_invalida'),
  ('miniatura de outra foto', 'ana_a', 'ana_concluido', 'exemplo-a63-teste', 'ana1',
    jsonb_build_object('caminho_miniatura', pg_temp.arquivo('exemplo-a63-teste', 'ana2', true))::text, 'foto_invalida'),
  ('largura maior que 1280', 'ana_a', 'ana_concluido', 'exemplo-a63-teste', 'ana1', '{"largura": 1281}', 'foto_invalida'),
  ('altura que não é número', 'ana_a', 'ana_concluido', 'exemplo-a63-teste', 'ana1', '{"altura": "1280"}', 'foto_invalida'),
  ('arquivo que não subiu', 'ana_a', 'ana_concluido', 'exemplo-a63-teste', 'nunca', '{}', 'arquivo_nao_encontrado'),
  ('arquivo enviado por outra pessoa', 'dono_a', 'ana_concluido', 'exemplo-a63-teste', 'ana1', '{}', 'arquivo_nao_encontrado')
) q(nome, conta, ag, slug, chave, mais, erro);
select pg_temp.confere('depois das recusas não ficou nenhuma foto registrada nos salões do teste',
  not exists (select 1 from public.fotos_do_corte f where f.salao_id in (pg_temp.salao('exemplo-a63-teste'), pg_temp.salao('exemplo-b63-teste'))));

select pg_temp.confere('a Ana coloca a 1ª foto no atendimento dela, sem o salão na resposta',
  r -> 'ok' = 'true' and (r -> 'resultado' ->> 'vaga')::integer = 1 and r -> 'resultado' ->> 'origem' = 'equipe'
  and not (r -> 'resultado' ? 'salao_id'), r::text)
from (select pg_temp.rodar('authenticated', pg_temp.conta('ana_a'), pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'ana1')) r) x;
select pg_temp.recusa('a mesma foto não entra duas vezes', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.registrar(pg_temp.ag('ana_comecou'), 'exemplo-a63-teste', 'ana1'), 'foto_invalida');
select pg_temp.aceita('agendado que já começou recebe foto', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.registrar(pg_temp.ag('ana_comecou'), 'exemplo-a63-teste', 'anajpg', '{}', 'jpg'));
select pg_temp.aceita('o dono coloca foto no atendimento da Ana', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'dono1'));
select pg_temp.aceita('o dono coloca foto no próprio atendimento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar(pg_temp.ag('dono_concluido'), 'exemplo-a63-teste', 'dono2'));
select pg_temp.aceita('a Bia coloca foto no atendimento dela', 'authenticated', pg_temp.conta('bia_a'),
  pg_temp.registrar(pg_temp.ag('bia_concluido'), 'exemplo-a63-teste', 'bia1'));
select pg_temp.aceita('a Carla coloca foto no atendimento dela, no salão B', 'authenticated', pg_temp.conta('carla_b'),
  pg_temp.registrar(pg_temp.ag('carla_concluido'), 'exemplo-b63-teste', 'carla1'));

select pg_temp.confere('--- LIMITE DE 5', true);
select pg_temp.aceita('a Ana coloca mais uma até a 5ª', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'ana' || n)) from generate_series(2, 4) n;
select pg_temp.confere('o atendimento tem 5 fotos, nas vagas 1 a 5',
  (select array_agg(f.vaga::integer order by f.vaga) from public.fotos_do_corte f where f.agendamento_id = pg_temp.ag('ana_concluido')) = array[1, 2, 3, 4, 5]);
select pg_temp.recusa('a 6ª foto é recusada para a Ana', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'ana5'), 'fotos_demais');
select pg_temp.recusa('a 6ª foto é recusada também para o dono', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'dono3'), 'fotos_demais');
create function pg_temp.direto(p_ag text, p_chave text, p_vaga integer, p_origem text, p_criado timestamptz default now()) returns text
language sql as $$
  select format($c$insert into public.fotos_do_corte (salao_id, agendamento_id, origem, vaga, caminho, caminho_miniatura, largura, altura, enviado_por, criado_em)
    values (%L, %s, %L, %s, %L, %L, 960, 1280, %s, %L) returning to_jsonb(vaga)$c$,
    pg_temp.salao('exemplo-a63-teste'), pg_temp.ag(p_ag), p_origem, p_vaga,
    pg_temp.arquivo('exemplo-a63-teste', p_chave, false, 'webp', p_origem || '-'),
    pg_temp.arquivo('exemplo-a63-teste', p_chave, true, 'webp', p_origem || '-'),
    case when p_origem = 'equipe' then pg_temp.prof('ana_a')::text else 'null' end, p_criado)
$$;
select pg_temp.recusa('nem pelo SQL Editor entra uma 6ª foto: vaga repetida', current_user, null, pg_temp.direto('ana_concluido', 'd1', 5, 'equipe'), 'fotos_do_corte_ate_cinco');
select pg_temp.recusa('nem pelo SQL Editor entra uma 6ª foto: vaga 6', current_user, null, pg_temp.direto('ana_concluido', 'd1', 6, 'equipe'), 'vaga_check');
select pg_temp.aceita('o banco já tem 5 vagas do cliente separadas das 5 da equipe', current_user, null, pg_temp.direto('ana_concluido', 'c' || n, n, 'cliente'))
from generate_series(1, 5) n;
select pg_temp.recusa('a 6ª do cliente também não entra', current_user, null, pg_temp.direto('ana_concluido', 'c6', 6, 'cliente'), 'vaga_check');
select pg_temp.recusa('a equipe ainda não tira foto do cliente (v1.39.0)', 'authenticated', pg_temp.conta('dono_a'),
  format('select public.tirar_foto_do_corte(%s)', pg_temp.id_da_foto('c1')), 'nao_encontrado');
delete from public.fotos_do_corte f where f.salao_id = pg_temp.salao('exemplo-a63-teste') and f.origem = 'cliente';

select pg_temp.confere('--- QUEM ABRE A FOTO', true);
select pg_temp.confere(q.nome, pg_temp.abre(q.papel, pg_temp.conta(q.conta), a) = q.espera and pg_temp.abre(q.papel, pg_temp.conta(q.conta), m) = q.espera)
from (values
  ('a Ana abre a foto do atendimento dela', 'authenticated', 'ana_a', 'a', 'ana1', true),
  ('a Ana abre a foto que o dono pôs no atendimento dela', 'authenticated', 'ana_a', 'a', 'dono1', true),
  ('a Ana abre a foto do atendimento do dono, de cliente que ela atende', 'authenticated', 'ana_a', 'a', 'dono2', true),
  ('a Bia não abre foto de cliente que ela não atende', 'authenticated', 'bia_a', 'a', 'ana1', false),
  ('o dono A abre a foto da Bia', 'authenticated', 'dono_a', 'a', 'bia1', true),
  ('o dono B não abre foto do salão A', 'authenticated', 'dono_b', 'a', 'ana1', false),
  ('o dono A não abre foto do salão B', 'authenticated', 'dono_a', 'b', 'carla1', false),
  ('a conta de cliente não abre pelo Storage', 'authenticated', 'cliente', 'a', 'ana1', false),
  ('a Dani desativada não abre', 'authenticated', 'dani_a', 'a', 'ana1', false),
  ('o visitante não abre pelo Storage', 'anon', 'ninguem', 'a', 'ana1', false)) q(nome, papel, conta, letra, chave, espera),
  lateral (select pg_temp.arquivo('exemplo-' || q.letra || '63-teste', q.chave) a, pg_temp.arquivo('exemplo-' || q.letra || '63-teste', q.chave, true) m) y;
select pg_temp.igual(q.nome, 'authenticated', pg_temp.conta(q.conta), 'select to_jsonb(count(*)) from public.fotos_do_corte', q.espera::jsonb)
from (values ('na tabela, o dono A lê as 8 do salão A', 'dono_a', '8'), ('na tabela, a Bia lê só a dela', 'bia_a', '1'),
  ('na tabela, o dono B lê só a do salão B', 'dono_b', '1'), ('na tabela, a conta de cliente não lê nada', 'cliente', '0')) q(nome, conta, espera);
select pg_temp.recusa('o visitante não lê a tabela', 'anon', null, 'select to_jsonb(count(*)) from public.fotos_do_corte', 'permission denied');
select pg_temp.recusa(q.nome, 'authenticated', pg_temp.conta('dono_a'), q.comando, 'permission denied')
from (values
  ('o dono não apaga direto na tabela', 'with d as (delete from public.fotos_do_corte returning 1) select to_jsonb(count(*)) from d'),
  ('o dono não altera direto na tabela', 'with d as (update public.fotos_do_corte set vaga = 5 returning 1) select to_jsonb(count(*)) from d')) q(nome, comando);

select pg_temp.confere('--- CLIENTE PELO CÓDIGO', true);
select pg_temp.igual('o visitante com o código vê quantas fotos há no atendimento dele', 'anon', null,
  format('select public.minhas_fotos_do_corte(%s)', pg_temp.lista(array['ana_concluido'])),
  jsonb_build_array(jsonb_build_object('agendamento_id', pg_temp.ag('ana_concluido'), 'quantidade', 5)));
select pg_temp.igual('a conta de cliente usa a mesma função', 'authenticated', pg_temp.conta('cliente'),
  format('select public.minhas_fotos_do_corte(%s)', pg_temp.lista(array['bia_concluido'])),
  jsonb_build_array(jsonb_build_object('agendamento_id', pg_temp.ag('bia_concluido'), 'quantidade', 1)));
select pg_temp.igual('atendimento sem foto não aparece', 'anon', null,
  format('select public.minhas_fotos_do_corte(%s)', pg_temp.lista(array['bia_vazio'])), '[]');
select pg_temp.igual('código errado, vazio ou fora do formato não devolve nada', 'anon', null,
  format('select public.minhas_fotos_do_corte(%s) || public.minhas_fotos_do_corte(array[]::text[]) || public.minhas_fotos_do_corte(null) || public.minhas_fotos_do_corte(array[%L, null, %L])',
    pg_temp.lista(array['codigo-que-nao-existe']), 'abc', upper(pg_temp.codigo('ana_concluido'))), '[]');
select pg_temp.recusa('mais de 100 códigos é recusado', 'anon', null,
  'select public.minhas_fotos_do_corte(array_fill(''a''::text, array[101]))', 'codigos_demais');
select pg_temp.recusa('o visitante não chama a função que devolve os caminhos', 'anon', null,
  format('select public.fotos_do_corte_pelos_codigos(%s)', pg_temp.lista(array['ana_concluido'])), 'permission denied');
select pg_temp.recusa('a equipe também não', 'authenticated', pg_temp.conta('dono_a'),
  format('select public.fotos_do_corte_pelos_codigos(%s)', pg_temp.lista(array['ana_concluido'])), 'permission denied');
select pg_temp.igual('a Edge Function recebe só as fotos dos códigos pedidos, na posição de cada um', 'service_role', null,
  format('select jsonb_agg(distinct (f ->> ''posicao'')::integer || '':'' || (f ->> ''caminho'')) from jsonb_array_elements(public.fotos_do_corte_pelos_codigos(%s)) f',
    pg_temp.lista(array['codigo-que-nao-existe', 'bia_concluido', 'dono_concluido', 'bia_concluido'])),
  (select jsonb_agg(x order by x) from unnest(array['1:' || pg_temp.arquivo('exemplo-a63-teste', 'bia1'), '2:' || pg_temp.arquivo('exemplo-a63-teste', 'dono2')]) x));
select pg_temp.igual('os dados de cada foto são só posição, caminhos e tamanho', 'service_role', null,
  format('select jsonb_agg(distinct k) from jsonb_array_elements(public.fotos_do_corte_pelos_codigos(%s)) f, jsonb_object_keys(f) k', pg_temp.lista(array['ana_concluido'])),
  '["altura", "caminho", "caminho_miniatura", "largura", "posicao"]');

update public.agendamentos set status = 'faltou' where id = pg_temp.ag('dono_concluido');
select pg_temp.igual('se virar falta, o cliente deixa de ver', 'anon', null,
  format('select public.minhas_fotos_do_corte(%s)', pg_temp.lista(array['dono_concluido'])), '[]');
select pg_temp.confere('mas a equipe continua vendo', pg_temp.abre('authenticated', pg_temp.conta('dono_a'), pg_temp.arquivo('exemplo-a63-teste', 'dono2')));
update public.agendamentos set codigo_hash = null where id = pg_temp.ag('bia_concluido');
select pg_temp.igual('sem o código (como na troca de cliente), o código antigo não abre mais', 'anon', null,
  format('select public.minhas_fotos_do_corte(%s)', pg_temp.lista(array['bia_concluido'])), '[]');

select pg_temp.confere('a vitrine não traz nada das fotos do corte',
  public.vitrine('exemplo-a63-teste')::text not like '%cortes%' and public.vitrine('exemplo-a63-teste')::text not like '%' || pg_temp.g('foto_ana1') || '%');
select pg_temp.confere('a galeria da vitrine também não',
  public.galeria_da_vitrine('exemplo-a63-teste') = '[]'::jsonb);
select pg_temp.confere('colocar foto não gerou aviso no celular da equipe nem do cliente',
  not exists (select 1 from privado.avisos_da_equipe a where a.salao_id = pg_temp.salao('exemplo-a63-teste'))
  and not exists (select 1 from privado.avisos_do_cliente a where a.salao_id = pg_temp.salao('exemplo-a63-teste')));

select pg_temp.confere('--- TIRAR A FOTO', true);
select pg_temp.confere('foto em uso não pode ser apagada no Storage nem por quem enviou nem pelo dono',
  not pg_temp.pode_apagar(pg_temp.conta('ana_a'), pg_temp.arquivo('exemplo-a63-teste', 'ana1'))
  and not pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.arquivo('exemplo-a63-teste', 'ana1')));
select pg_temp.recusa('o visitante não tira foto', 'anon', null, format('select public.tirar_foto_do_corte(%s)', pg_temp.id_da_foto('ana1')), 'permission denied');
select pg_temp.recusa(q.nome, 'authenticated', pg_temp.conta(q.conta), format('select public.tirar_foto_do_corte(%s)', pg_temp.id_da_foto(q.chave)), q.erro)
from (values
  ('a conta de cliente não tira foto', 'cliente', 'ana1', 'sem_permissao'),
  ('a Bia não tira foto do atendimento da Ana', 'bia_a', 'ana1', 'sem_permissao'),
  ('a Ana vê mas não tira a foto do atendimento do dono', 'ana_a', 'dono2', 'sem_permissao'),
  ('o dono B não tira foto do salão A', 'dono_b', 'ana1', 'nao_encontrado')) q(nome, conta, chave, erro);
select pg_temp.igual('a Ana tira a foto e recebe os dois caminhos', 'authenticated', pg_temp.conta('ana_a'),
  format('select public.tirar_foto_do_corte(%s)', pg_temp.id_da_foto('ana2')),
  jsonb_build_array(pg_temp.arquivo('exemplo-a63-teste', 'ana2'), pg_temp.arquivo('exemplo-a63-teste', 'ana2', true)));
select pg_temp.confere('o arquivo tirado pode ser apagado por quem enviou e pelo dono, e não pela Bia nem pelo salão B',
  pg_temp.pode_apagar(pg_temp.conta('ana_a'), pg_temp.arquivo('exemplo-a63-teste', 'ana2'))
  and pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.arquivo('exemplo-a63-teste', 'ana2', true))
  and not pg_temp.pode_apagar(pg_temp.conta('bia_a'), pg_temp.arquivo('exemplo-a63-teste', 'ana2'))
  and not pg_temp.pode_apagar(pg_temp.conta('dono_b'), pg_temp.arquivo('exemplo-a63-teste', 'ana2')));
select pg_temp.confere('a vaga 3 livre é reaproveitada pela próxima foto',
  (r -> 'resultado' ->> 'vaga')::integer = 3, r::text)
from (select pg_temp.rodar('authenticated', pg_temp.conta('ana_a'), pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'ana5')) r) x;
select pg_temp.aceita('o dono tira foto que a Ana colocou', 'authenticated', pg_temp.conta('dono_a'), format('select public.tirar_foto_do_corte(%s)', pg_temp.id_da_foto('ana3')));
select pg_temp.aceita('a Ana tira, no atendimento dela, a foto que o dono colocou', 'authenticated', pg_temp.conta('ana_a'), format('select public.tirar_foto_do_corte(%s)', pg_temp.id_da_foto('dono1')));

select pg_temp.confere('--- PRAZO DE 1 ANO', true);
select pg_temp.confere('uma foto fica com 1 ano e 1 dia e outra com 1 ano menos 1 dia', count(*) = 2)
from (select 1 from public.fotos_do_corte f where f.id in (pg_temp.id_da_foto('ana4'), pg_temp.id_da_foto('ana5'))) x;
update public.fotos_do_corte set criado_em = now() - interval '1 year 1 day' where id = pg_temp.id_da_foto('ana4');
update public.fotos_do_corte set criado_em = now() - interval '1 year' + interval '1 day' where id = pg_temp.id_da_foto('ana5');
select pg_temp.igual('antes mesmo da limpeza, o cliente já não vê a vencida', 'anon', null,
  format('select public.minhas_fotos_do_corte(%s)', pg_temp.lista(array['ana_concluido'])),
  jsonb_build_array(jsonb_build_object('agendamento_id', pg_temp.ag('ana_concluido'), 'quantidade', 2)));
update storage.objects set created_at = timestamptz '2000-01-01 00:00+00'
where bucket_id = 'cortes' and split_part(name, '/', 1) = pg_temp.salao('exemplo-a63-teste')::text
  and name not like '%' || pg_temp.g('foto_ana7') || '%';
select pg_temp.confere('a limpeza tira o registro vencido e lista os dois arquivos dele',
  r -> 'ok' = 'true' and pg_temp.id_da_foto('ana4') is null
  and r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'ana4') and r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'ana4', true), r::text)
from (select pg_temp.rodar('service_role', null, 'select public.limpar_fotos_do_corte()') r) x;
select pg_temp.confere('depois da limpeza, a de 1 ano menos 1 dia continua, com os dois arquivos em uso',
  pg_temp.id_da_foto('ana5') is not null and privado.foto_do_corte_registrada(pg_temp.arquivo('exemplo-a63-teste', 'ana5'))
  and privado.foto_do_corte_registrada(pg_temp.arquivo('exemplo-a63-teste', 'ana5', true)));
select pg_temp.confere('a limpeza lista as fotos tiradas e nunca as em uso nem as que acabaram de subir',
  r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'ana2') and r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'ana3', true)
  and r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'dono1')
  and not r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'ana1') and not r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'ana5')
  and not r -> 'resultado' ? pg_temp.arquivo('exemplo-a63-teste', 'ana7'), r::text)
from (select pg_temp.rodar('service_role', null, 'select public.limpar_fotos_do_corte()') r) x;
select pg_temp.recusa('a equipe não chama a limpeza', 'authenticated', pg_temp.conta('dono_a'), 'select public.limpar_fotos_do_corte()', 'permission denied');

select pg_temp.confere('--- FOTOS QUE SAEM JUNTO', true);
select pg_temp.aceita('a Ana coloca foto em outro atendimento do cliente', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.registrar(pg_temp.ag('ana_comecou'), 'exemplo-a63-teste', 'ana6'));
delete from public.agendamentos where id = pg_temp.ag('ana_comecou');
select pg_temp.confere('atendimento apagado leva as fotos e os arquivos ficam soltos para a limpeza',
  pg_temp.fotos_de('ana_comecou') = 0 and not privado.foto_do_corte_registrada(pg_temp.arquivo('exemplo-a63-teste', 'ana6'))
  and not privado.foto_do_corte_registrada(pg_temp.arquivo('exemplo-a63-teste', 'ana6', true)));
select pg_temp.confere('antes de remover os dados, o cliente tem fotos em dois atendimentos',
  pg_temp.fotos_de('ana_concluido') = 2 and pg_temp.fotos_de('dono_concluido') = 1);
select pg_temp.recusa('a Ana não remove dados do cliente', 'authenticated', pg_temp.conta('ana_a'),
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', pg_temp.g('cliente_Cliente Um 63')), 'sem_permissao');
select pg_temp.recusa('o dono B não remove dados de cliente do salão A', 'authenticated', pg_temp.conta('dono_b'),
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', pg_temp.g('cliente_Cliente Um 63')), 'cliente_nao_encontrado');
select pg_temp.igual('o dono remove os dados do cliente', 'authenticated', pg_temp.conta('dono_a'),
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', pg_temp.g('cliente_Cliente Um 63')), '"anonimizado"');
select pg_temp.confere('as fotos do cliente removido saem de todos os atendimentos e as dos outros ficam',
  pg_temp.fotos_de('ana_concluido') = 0 and pg_temp.fotos_de('dono_concluido') = 0 and pg_temp.fotos_de('bia_concluido') = 1);
select pg_temp.igual('a limpeza passa a listar os arquivos do cliente removido', 'service_role', null,
  format('select to_jsonb(public.limpar_fotos_do_corte() ?& %L::text[])', array[pg_temp.arquivo('exemplo-a63-teste', 'ana1'),
    pg_temp.arquivo('exemplo-a63-teste', 'ana1', true), pg_temp.arquivo('exemplo-a63-teste', 'dono2')]::text), 'true');
select pg_temp.recusa('o atendimento do cliente removido não recebe foto nova', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar(pg_temp.ag('ana_concluido'), 'exemplo-a63-teste', 'dono3'), 'cliente_nao_encontrado');

select pg_temp.confere('--- PAINEL BLOQUEADO E SALÃO EXCLUÍDO', true);
update privado.assinaturas
set status = 'ativa', vencimento = current_date - 3, dia_do_vencimento = extract(day from current_date - 3)::smallint,
  cancelada_em = now() - interval '10 days', cancelada_por = 'a6300000-0000-4000-8000-000000000005'
where salao_id = pg_temp.salao('exemplo-b63-teste');
select pg_temp.confere('o painel do salão B ficou bloqueado para o teste', privado.painel_bloqueado(pg_temp.salao('exemplo-b63-teste'), now()));
select pg_temp.recusa('com o painel bloqueado, ' || c || ' não envia arquivo', 'authenticated', pg_temp.conta(c),
  pg_temp.enviar(pg_temp.arquivo('exemplo-b63-teste', 'bloq_' || c)), 'row-level security') from unnest(array['carla_b', 'dono_b']) c;
select pg_temp.recusa('com o painel bloqueado, ' || c || ' não registra foto', 'authenticated', pg_temp.conta(c),
  pg_temp.registrar(pg_temp.ag('carla_concluido'), 'exemplo-b63-teste', 'carla1'), 'sem_permissao') from unnest(array['carla_b', 'dono_b']) c;
select pg_temp.recusa('com o painel bloqueado, ' || c || ' não tira foto', 'authenticated', pg_temp.conta(c),
  format('select public.tirar_foto_do_corte(%s)', pg_temp.id_da_foto('carla1')), 'sem_permissao') from unnest(array['carla_b', 'dono_b']) c;
select pg_temp.confere('com o painel bloqueado, a equipe não abre as fotos',
  not pg_temp.abre('authenticated', pg_temp.conta('carla_b'), pg_temp.arquivo('exemplo-b63-teste', 'carla1'))
  and not pg_temp.abre('authenticated', pg_temp.conta('dono_b'), pg_temp.arquivo('exemplo-b63-teste', 'carla1')));
select pg_temp.igual('com o painel bloqueado, o cliente continua vendo as dele', 'anon', null,
  format('select public.minhas_fotos_do_corte(%s)', pg_temp.lista(array['carla_concluido'])),
  jsonb_build_array(jsonb_build_object('agendamento_id', pg_temp.ag('carla_concluido'), 'quantidade', 1)));
select pg_temp.guarde('salao_b', pg_temp.salao('exemplo-b63-teste')::text);
select pg_temp.guarde('arquivo_b', pg_temp.arquivo('exemplo-b63-teste', 'carla1'));
update privado.assinaturas set exclusao_pedida_em = now() - interval '91 days', exclusao_pedida_por = 'a6300000-0000-4000-8000-000000000005',
  exclusao_em = now() - interval '1 day'
where salao_id = pg_temp.salao('exemplo-b63-teste');
select pg_temp.confere('o salão B é excluído pela rotina de sempre',
  privado.excluir_saloes_vencidos(now(), array[pg_temp.salao('exemplo-b63-teste')]) = 1 and pg_temp.salao('exemplo-b63-teste') is null);
select pg_temp.confere('com o salão excluído, as fotos saem e o arquivo fica solto para a limpeza',
  not exists (select 1 from public.fotos_do_corte f where f.salao_id = pg_temp.g('salao_b')::uuid)
  and not privado.foto_do_corte_registrada(pg_temp.g('arquivo_b'))
  and exists (select 1 from storage.objects o where o.bucket_id = 'cortes' and o.name = pg_temp.g('arquivo_b')));

select pg_temp.confere('--- NADA DE FORA MUDOU', true);
select pg_temp.confere('os salões que já existiam ficaram iguais (salão, assinatura, equipe, clientes, agendamentos e fotos)',
  pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]) = pg_temp.g('marca_de_fora'));
select pg_temp.confere('os arquivos que já existiam no Storage ficaram iguais',
  pg_temp.arquivos_de_fora(array[pg_temp.salao('exemplo-a63-teste'), pg_temp.g('salao_b')::uuid]) = pg_temp.g('arquivos_de_fora'));
select pg_temp.confere('além dos salões que já existiam, só sobrou o A do teste',
  (select count(*) from public.salao) = cardinality(pg_temp.g('saloes_de_fora')::uuid[]) + 1);

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
