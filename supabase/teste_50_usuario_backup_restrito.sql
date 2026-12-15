begin;

create temp table resultados (n serial, resultado text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.parte_2_rodada() returns boolean
language sql stable as $$
  select not pg_has_role('backup_leitura', 'pg_read_all_data', 'member')
$$;

create function pg_temp.confere_parte_2(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  select case when not pg_temp.parte_2_rodada() then 'PENDENTE ' || p_nome || '  →  rode o 50b'
    when coalesce(p_ok, false) then 'OK       ' || p_nome
    else 'FALHOU   ' || p_nome || coalesce('  →  ' || p_detalhe, '') end
$$;

create function pg_temp.fila_do_pg_net(p_objeto oid) returns boolean
language sql stable as $$
  select exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where c.oid = p_objeto and n.nspname = 'net'
      and c.relname in ('http_request_queue', '_http_response', 'http_request_queue_id_seq'))
$$;

create function pg_temp.le(p_tabela text) returns boolean
language sql stable as $$
  select to_regclass(p_tabela) is not null
    and has_schema_privilege('backup_leitura', split_part(p_tabela, '.', 1), 'USAGE')
    and has_table_privilege('backup_leitura', to_regclass(p_tabela), 'SELECT')
$$;

select pg_temp.confere('backup_leitura existe, entra e tem bypassrls',
  exists (select 1 from pg_roles r where r.rolname = 'backup_leitura' and r.rolcanlogin and r.rolbypassrls));
select pg_temp.confere('senha sem validade',
  (select r.rolvaliduntil from pg_roles r where r.rolname = 'backup_leitura') is null);
select pg_temp.confere('não é superusuário nem cria nada', exists (
  select 1 from pg_roles r where r.rolname = 'backup_leitura'
    and not r.rolsuper and not r.rolcreaterole and not r.rolcreatedb and not r.rolreplication));

select pg_temp.confere('lê todas as tabelas e sequências de public e privado', not exists (
  select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'privado') and c.relkind in ('r', 'p', 'S')
    and not has_table_privilege('backup_leitura', c.oid, 'SELECT')),
  (select string_agg(n.nspname || '.' || c.relname, ', ') from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname in ('public', 'privado') and c.relkind in ('r', 'p', 'S')
     and not has_table_privilege('backup_leitura', c.oid, 'SELECT')));
select pg_temp.confere('não grava em nada de public e privado', not exists (
  select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'privado') and c.relkind in ('r', 'p')
    and has_table_privilege('backup_leitura', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE')));
select pg_temp.confere('tabelas novas de public e privado entram sozinhas no backup',
  (select count(*) from pg_default_acl d join pg_namespace n on n.oid = d.defaclnamespace
   where n.nspname in ('public', 'privado') and d.defaclobjtype in ('r', 'S')
     and d.defaclrole = 'postgres'::regrole
     and exists (select 1 from aclexplode(d.defaclacl) a where a.grantee = 'backup_leitura'::regrole and a.privilege_type = 'SELECT')) = 4);

select pg_temp.confere('a função dos logins existe, é security definer, com search_path vazio e dono postgres', exists (
  select 1 from pg_proc p
  where p.oid = to_regprocedure('privado.logins_para_o_backup()')
    and p.prosecdef and p.proconfig = array['search_path=""'] and p.proowner = 'postgres'::regrole));
select pg_temp.confere('backup_leitura executa a função dos logins',
  to_regprocedure('privado.logins_para_o_backup()') is not null
  and has_function_privilege('backup_leitura', 'privado.logins_para_o_backup()', 'EXECUTE'));
select pg_temp.confere('ninguém mais executa a função dos logins', exists (
  select 1 from pg_proc p
  where p.oid = to_regprocedure('privado.logins_para_o_backup()') and p.proacl is not null
    and not exists (select 1 from aclexplode(p.proacl) a
      where a.privilege_type = 'EXECUTE' and a.grantee not in (p.proowner, 'backup_leitura'::regrole))),
  (select string_agg(case when a.grantee = 0 then 'public' else a.grantee::regrole::text end, ', ')
   from pg_proc p, aclexplode(p.proacl) a
   where p.oid = to_regprocedure('privado.logins_para_o_backup()')
     and a.grantee not in (p.proowner, 'backup_leitura'::regrole)));

create temp table logins (tabela text, linha jsonb);
do $$
begin
  if to_regprocedure('privado.logins_para_o_backup()') is not null then
    execute 'insert into pg_temp.logins select l.tabela, l.linha from privado.logins_para_o_backup() l';
  end if;
end;
$$;

select pg_temp.confere('a função devolve todos os logins de auth.users',
  (select count(*) from pg_temp.logins where tabela = 'users') = (select count(*) from auth.users));
select pg_temp.confere('a função devolve todas as linhas de auth.identities',
  (select count(*) from pg_temp.logins where tabela = 'identities') = (select count(*) from auth.identities));
select pg_temp.confere('a senha criptografada vai junto', exists (select 1 from pg_temp.logins where tabela = 'users')
  and not exists (select 1 from pg_temp.logins where tabela = 'users' and not linha ? 'encrypted_password'));
select pg_temp.confere('os códigos pendentes saem vazios', not exists (
  select 1 from pg_temp.logins l, unnest(array['confirmation_token', 'recovery_token', 'email_change_token_new',
    'email_change_token_current', 'phone_change_token', 'reauthentication_token']) k
  where l.tabela = 'users' and l.linha ->> k is distinct from ''));

select pg_temp.confere_parte_2('sem pg_read_all_data', pg_temp.parte_2_rodada());
select pg_temp.confere_parte_2('sem nenhum outro papel', not exists (
  select 1 from pg_auth_members m join pg_roles r on r.oid = m.member where r.rolname = 'backup_leitura'));
select pg_temp.confere_parte_2('no máximo 2 conexões',
  (select r.rolconnlimit from pg_roles r where r.rolname = 'backup_leitura') = 2);
select pg_temp.confere_parte_2('não entra no esquema auth', not has_schema_privilege('backup_leitura', 'auth', 'USAGE'));

select pg_temp.confere_parte_2('não lê ' || t, not pg_temp.le(t))
from unnest(array['auth.users', 'auth.identities', 'auth.sessions', 'auth.refresh_tokens', 'auth.mfa_factors',
  'auth.one_time_tokens', 'vault.secrets', 'vault.decrypted_secrets', 'cron.job', 'cron.job_run_details',
  'storage.objects', 'storage.buckets', 'realtime.messages']) t;

select pg_temp.confere_parte_2('não lê nenhuma tabela fora de public e privado, tirando a fila do pg_net', not exists (
  select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
    and n.nspname not in ('public', 'privado', 'pg_catalog', 'information_schema') and n.nspname not like 'pg\_%'
    and not pg_temp.fila_do_pg_net(c.oid)
    and has_schema_privilege('backup_leitura', n.oid, 'USAGE')
    and has_table_privilege('backup_leitura', c.oid, 'SELECT')),
  (select string_agg(n.nspname || '.' || c.relname, ', ') from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
     and n.nspname not in ('public', 'privado', 'pg_catalog', 'information_schema') and n.nspname not like 'pg\_%'
     and not pg_temp.fila_do_pg_net(c.oid)
     and has_schema_privilege('backup_leitura', n.oid, 'USAGE')
     and has_table_privilege('backup_leitura', c.oid, 'SELECT')));

with lidos as (
  select n.nspname || '.' || c.relname as nome,
    c.relowner = 'postgres'::regrole as dono_postgres,
    exists (select 1 from aclexplode(c.relacl) a where a.grantee = 'backup_leitura'::regrole) as dado_direto
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where pg_temp.fila_do_pg_net(c.oid)
    and has_schema_privilege('backup_leitura', n.oid, 'USAGE')
    and has_table_privilege('backup_leitura', c.oid, 'SELECT')
)
insert into pg_temp.resultados (resultado)
select case
  when not pg_temp.parte_2_rodada() then 'PENDENTE fila do pg_net  →  rode o 50b'
  when not exists (select 1 from lidos) then 'OK       não lê a fila do pg_net'
  when exists (select 1 from lidos where dono_postgres or dado_direto) then
    'FALHOU   fila do pg_net com permissão que o postgres consegue tirar  →  '
      || (select string_agg(nome, ', ' order by nome) from lidos where dono_postgres or dado_direto)
  else 'AVISO    lê e grava na fila do pg_net: ' || (select string_agg(nome, ', ' order by nome) from lidos)
    || '  →  permissão do PUBLIC dada pelo Supabase ao instalar o pg_net; o postgres não consegue tirar e o net.http_post depende dela (limite conhecido)'
end;

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
    || case when count(*) filter (where resultado like 'AVISO%') > 0
      then ', ' || count(*) filter (where resultado like 'AVISO%') || ' AVISO' else '' end
    || case when count(*) filter (where resultado like 'PENDENTE%') > 0
      then ', ' || count(*) filter (where resultado like 'PENDENTE%') || ' PENDENTE (falta a parte 2, o 50b)'
      else '' end
  from pg_temp.resultados
) x order by n;

rollback;
