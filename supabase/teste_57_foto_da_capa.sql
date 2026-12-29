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

create function pg_temp.capa(p_slug text, p_chave text, p_extensao text default 'webp') returns text
language plpgsql as $$
begin
  if pg_temp.g('capa_' || p_chave) is null then
    perform pg_temp.guarde('capa_' || p_chave, gen_random_uuid()::text);
  end if;
  return pg_temp.salao(p_slug)::text || '/capa-' || pg_temp.g('capa_' || p_chave) || '.' || p_extensao;
end;
$$;

create function pg_temp.enviar(p_nome text) returns text
language sql as $$
  select format($c$with i as (insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text) returning 1) select to_jsonb(count(*)) from i$c$, p_nome)
$$;

create function pg_temp.salvar(p_caminho text) returns text
language sql as $$
  select format($c$select public.salvar_foto_da_capa(%L)$c$, p_caminho)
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
  if exists (select 1 from public.salao where slug in ('exemplo-a57-teste', 'exemplo-b57-teste'))
     or exists (select 1 from auth.users where id::text like 'a5700000-0000-4000-8000-%'
                or email like '%.a57@exemplo.com' or email like '%.b57@exemplo.com') then
    raise exception 'O teste_57 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
end;
$g$;

create function pg_temp.marca_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = any (p_saloes)
    union all select 'assinatura' || to_jsonb(x)::text from privado.assinaturas x where x.salao_id = any (p_saloes)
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
  ('a5700000-0000-4000-8000-000000000001', 'dono.a57@exemplo.com', now(), now(), now(), now()),
  ('a5700000-0000-4000-8000-000000000002', 'ana.a57@exemplo.com', now(), now(), now(), now()),
  ('a5700000-0000-4000-8000-000000000003', 'dono.b57@exemplo.com', now(), now(), now(), now());

select privado.criar_salao('Salão Exemplo A 57', 'exemplo-a57-teste', 'Dono Exemplo A 57', 'dono.a57@exemplo.com');
select privado.criar_salao('Salão Exemplo B 57', 'exemplo-b57-teste', 'Dono Exemplo B 57', 'dono.b57@exemplo.com');
insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.salao('exemplo-a57-teste'), 'a5700000-0000-4000-8000-000000000002', 'Ana Exemplo 57', 'profissional', true);

create temp table contas (nome text primary key, claims jsonb);
insert into contas values
  ('dono_a', pg_temp.claims('a5700000-0000-4000-8000-000000000001')),
  ('ana_a', pg_temp.claims('a5700000-0000-4000-8000-000000000002')),
  ('dono_b', pg_temp.claims('a5700000-0000-4000-8000-000000000003'));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

select pg_temp.confere('o 57 rodou: salvar_foto_da_capa existe, security definer com search_path vazio',
  exists (select 1 from pg_proc p where p.oid = to_regprocedure('public.salvar_foto_da_capa(text)')
    and p.prosecdef and p.proconfig = array['search_path=""']));
select pg_temp.confere('salvar_foto_da_capa só para authenticated',
  has_function_privilege('authenticated', 'public.salvar_foto_da_capa(text)', 'execute')
  and not has_function_privilege('anon', 'public.salvar_foto_da_capa(text)', 'execute')
  and not has_function_privilege('service_role', 'public.salvar_foto_da_capa(text)', 'execute'));
select pg_temp.confere('foto_registrada continua security definer, com search_path vazio e só para authenticated',
  exists (select 1 from pg_proc p where p.oid = to_regprocedure('privado.foto_registrada(text)')
    and p.prosecdef and p.proconfig = array['search_path=""'])
  and has_function_privilege('authenticated', 'privado.foto_registrada(text)', 'execute')
  and not has_function_privilege('anon', 'privado.foto_registrada(text)', 'execute'));
select pg_temp.confere('regras da galeria no Storage: as de sempre mais a da capa (e a da foto do profissional, depois do 62)',
  (select string_agg(p.policyname || '/' || p.cmd, ', ' order by p.policyname) from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname like 'galeria:%'
     and p.policyname <> 'galeria: equipe envia a foto do profissional')
  = 'galeria: apaga arquivo solto de quem enviou ou pelo dono/DELETE, galeria: dono envia a capa do salao/INSERT, galeria: equipe envia na pasta do salao/INSERT, galeria: equipe le a pasta do salao/SELECT'
  and (to_regprocedure('public.salvar_foto_do_profissional(bigint, text)') is null) = ((select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'galeria: equipe envia a foto do profissional') = 0),
  (select string_agg(p.policyname || '/' || p.cmd, ', ' order by p.policyname) from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname like 'galeria:%'));
select pg_temp.confere('em storage.objects, a única regra que deixa apagar é a dos arquivos soltos da galeria',
  (select coalesce(string_agg(p.policyname, ', '), '') from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.cmd in ('DELETE', 'ALL')
     and not (p.policyname = 'cortes: apaga arquivo solto de quem enviou ou pelo dono' and p.cmd = 'DELETE'
       and p.qual like '%bucket_id = ''cortes''%' and p.qual not like '%galeria%'))
  = 'galeria: apaga arquivo solto de quem enviou ou pelo dono');
select pg_temp.confere('ninguém da API atualiza a coluna foto_capa_url direto',
  not has_column_privilege('authenticated', 'public.salao', 'foto_capa_url', 'update')
  and not has_column_privilege('anon', 'public.salao', 'foto_capa_url', 'update'));

select pg_temp.aceita('o dono A envia uma capa .webp na pasta do salão A', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.capa('exemplo-a57-teste', 'c1')));
select pg_temp.aceita('o dono A envia uma capa .jpg na pasta do salão A', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg')));
select pg_temp.recusa('a profissional do salão A não envia capa', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.enviar(pg_temp.capa('exemplo-a57-teste', 'ana')), 'row-level security');
select pg_temp.recusa('o dono A não envia capa na pasta do salão B', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.capa('exemplo-b57-teste', 'invasor')), 'row-level security');
select pg_temp.recusa('o dono A não envia capa com outra extensão', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.capa('exemplo-a57-teste', 'png', 'png')), 'row-level security');
select pg_temp.recusa('o dono A não envia capa com nome de miniatura', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.salao('exemplo-a57-teste')::text || '/capa-' || gen_random_uuid() || '-mini.webp'), 'row-level security');
select pg_temp.recusa('o dono A não envia capa numa subpasta', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.enviar(pg_temp.salao('exemplo-a57-teste')::text || '/x/capa-' || gen_random_uuid() || '.webp'), 'row-level security');
select pg_temp.recusa('visitante não envia capa', 'anon', null,
  pg_temp.enviar(pg_temp.capa('exemplo-a57-teste', 'anon')), '');

insert into storage.objects (bucket_id, name, owner_id)
values ('galeria', pg_temp.capa('exemplo-a57-teste', 'da_ana'), 'a5700000-0000-4000-8000-000000000002');

select pg_temp.recusa('a profissional não salva a capa', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar(pg_temp.capa('exemplo-a57-teste', 'c1')), 'sem_permissao');
select pg_temp.recusa('visitante não chama salvar_foto_da_capa', 'anon', null,
  pg_temp.salvar(null), 'permission denied');
select pg_temp.recusa('o dono A não salva caminho do salão B', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.capa('exemplo-b57-teste', 'c1b')), 'foto_invalida');
select pg_temp.recusa('o dono A não salva caminho fora do formato', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.salao('exemplo-a57-teste')::text || '/foto.webp'), 'foto_invalida');
select pg_temp.recusa('o dono A não salva endereço de site', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar('https://exemplo.com/capa.webp'), 'foto_invalida');
select pg_temp.recusa('o dono A não salva capa que não foi enviada', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.capa('exemplo-a57-teste', 'nunca_enviada')), 'arquivo_nao_encontrado');
select pg_temp.recusa('o dono A não salva capa enviada por outra conta', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.capa('exemplo-a57-teste', 'da_ana')), 'arquivo_nao_encontrado');
select pg_temp.recusa('o dono A não muda a coluna direto', 'authenticated', pg_temp.conta('dono_a'),
  format($c$with u as (update public.salao set foto_capa_url = %L where id = %L returning 1) select to_jsonb(count(*)) from u$c$,
    pg_temp.capa('exemplo-a57-teste', 'c1'), pg_temp.salao('exemplo-a57-teste')), 'permission denied');

select pg_temp.igual('o dono A salva a primeira capa (sem anterior)', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.capa('exemplo-a57-teste', 'c1')),
  jsonb_build_object('foto_capa_url', pg_temp.capa('exemplo-a57-teste', 'c1'), 'anterior', null));
select pg_temp.igual('a vitrine do salão A traz a capa', 'anon', null,
  format($c$select public.vitrine(%L) -> 'salao' -> 'foto_capa_url'$c$, 'exemplo-a57-teste'),
  to_jsonb(pg_temp.capa('exemplo-a57-teste', 'c1')));
select pg_temp.recusa('salvar a mesma capa de novo dá sem_mudanca', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.capa('exemplo-a57-teste', 'c1')), 'sem_mudanca');
select pg_temp.confere('a capa em uso conta como foto registrada', privado.foto_registrada(pg_temp.capa('exemplo-a57-teste', 'c1')));
select pg_temp.confere('a capa em uso não pode ser apagada nem pelo dono',
  not pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.capa('exemplo-a57-teste', 'c1')));

select pg_temp.igual('o dono A troca a capa e recebe a anterior', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg')),
  jsonb_build_object('foto_capa_url', pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg'), 'anterior', pg_temp.capa('exemplo-a57-teste', 'c1')));
select pg_temp.confere('a capa antiga deixa de ser registrada e a nova passa a ser',
  not privado.foto_registrada(pg_temp.capa('exemplo-a57-teste', 'c1'))
  and privado.foto_registrada(pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg')));
select pg_temp.confere('o dono A pode apagar a capa antiga',
  pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.capa('exemplo-a57-teste', 'c1')));
select pg_temp.confere('o dono A não pode apagar a capa nova',
  not pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg')));
select pg_temp.confere('a profissional não pode apagar a capa antiga',
  not pg_temp.pode_apagar(pg_temp.conta('ana_a'), pg_temp.capa('exemplo-a57-teste', 'c1')));
select pg_temp.confere('o dono B não pode apagar a capa antiga do salão A',
  not pg_temp.pode_apagar(pg_temp.conta('dono_b'), pg_temp.capa('exemplo-a57-teste', 'c1')));

update storage.objects set created_at = timestamptz '2000-01-01 00:00+00'
where bucket_id = 'galeria' and name in (pg_temp.capa('exemplo-a57-teste', 'c1'), pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg'));
select pg_temp.igual('a limpeza lista a capa antiga e não lista a capa em uso', 'service_role', null,
  format($c$select to_jsonb(array[(public.arquivos_soltos_da_galeria() ? %L), (public.arquivos_soltos_da_galeria() ? %L)])$c$,
    pg_temp.capa('exemplo-a57-teste', 'c1'), pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg')),
  '[true, false]');

update privado.assinaturas
set status = 'ativa', vencimento = current_date - 3, dia_do_vencimento = extract(day from current_date - 3)::smallint,
  cancelada_em = now() - interval '10 days', cancelada_por = 'a5700000-0000-4000-8000-000000000003'
where salao_id = pg_temp.salao('exemplo-b57-teste');
select pg_temp.confere('o painel do salão B ficou bloqueado para o teste', privado.painel_bloqueado(pg_temp.salao('exemplo-b57-teste'), now()));
select pg_temp.recusa('com o painel bloqueado, o dono B não envia capa', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.enviar(pg_temp.capa('exemplo-b57-teste', 'bloqueado')), 'row-level security');
select pg_temp.recusa('com o painel bloqueado, o dono B não salva capa', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.salvar(null), 'sem_permissao');

select pg_temp.igual('o dono A tira a capa e recebe a anterior', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(null),
  jsonb_build_object('foto_capa_url', null, 'anterior', pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg')));
select pg_temp.igual('sem capa, a vitrine do salão A volta sem foto', 'anon', null,
  format($c$select public.vitrine(%L) -> 'salao' -> 'foto_capa_url'$c$, 'exemplo-a57-teste'), 'null');
select pg_temp.confere('depois de tirar, a capa deixa de ser registrada e o dono pode apagar',
  not privado.foto_registrada(pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg'))
  and pg_temp.pode_apagar(pg_temp.conta('dono_a'), pg_temp.capa('exemplo-a57-teste', 'c2', 'jpg')));
select pg_temp.recusa('tirar de novo dá sem_mudanca', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar(null), 'sem_mudanca');

select pg_temp.confere('os salões que já existiam antes do teste ficaram iguais (salão, assinatura e fotos)',
  pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]) = pg_temp.g('marca_de_fora'));
select pg_temp.confere('os arquivos que já existiam no Storage ficaram iguais',
  pg_temp.arquivos_de_fora(array[pg_temp.salao('exemplo-a57-teste'), pg_temp.salao('exemplo-b57-teste')]) = pg_temp.g('arquivos_de_fora'));
select pg_temp.confere('no Storage, só entraram os arquivos de exemplo do salão A',
  (select count(*) from storage.objects) = pg_temp.g('total_de_arquivos')::bigint + 3
  and (select count(*) from storage.objects where split_part(name, '/', 1) = pg_temp.salao('exemplo-a57-teste')::text) = 3);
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
