begin;

create temp table resultados (n serial, resultado text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.le(p_tabela text) returns boolean
language sql stable as $$
  select to_regclass(p_tabela) is not null
    and has_schema_privilege('backup_leitura', split_part(p_tabela, '.', 1), 'USAGE')
    and has_table_privilege('backup_leitura', to_regclass(p_tabela), 'SELECT')
$$;

select pg_temp.confere('backup_leitura existe, entra e tem bypassrls',
  exists (select 1 from pg_roles r where r.rolname = 'backup_leitura' and r.rolcanlogin and r.rolbypassrls));
select pg_temp.confere('sem pg_read_all_data', not pg_has_role('backup_leitura', 'pg_read_all_data', 'member'));
select pg_temp.confere('sem nenhum outro papel', not exists (
  select 1 from pg_auth_members m join pg_roles r on r.oid = m.member where r.rolname = 'backup_leitura'));
select pg_temp.confere('no máximo 2 conexões',
  (select r.rolconnlimit from pg_roles r where r.rolname = 'backup_leitura') = 2);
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
select pg_temp.confere('lê auth.users', pg_temp.le('auth.users'));
select pg_temp.confere('lê auth.identities', pg_temp.le('auth.identities'));
select pg_temp.confere('não grava em nada de public e privado', not exists (
  select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'privado') and c.relkind in ('r', 'p')
    and has_table_privilege('backup_leitura', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE')));
select pg_temp.confere('tabelas novas de public e privado entram sozinhas no backup',
  (select count(*) from pg_default_acl d join pg_namespace n on n.oid = d.defaclnamespace
   where n.nspname in ('public', 'privado') and d.defaclobjtype in ('r', 'S')
     and d.defaclrole = 'postgres'::regrole
     and exists (select 1 from aclexplode(d.defaclacl) a where a.grantee = 'backup_leitura'::regrole and a.privilege_type = 'SELECT')) = 4);

select pg_temp.confere('não lê ' || t, not pg_temp.le(t))
from unnest(array['auth.sessions', 'auth.refresh_tokens', 'auth.mfa_factors', 'auth.one_time_tokens',
  'vault.secrets', 'vault.decrypted_secrets', 'cron.job', 'cron.job_run_details',
  'storage.objects', 'storage.buckets', 'realtime.messages']) t;

select pg_temp.confere('não lê nenhuma outra tabela fora de public, privado, auth.users e auth.identities', not exists (
  select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
    and n.nspname not in ('public', 'privado', 'pg_catalog', 'information_schema') and n.nspname not like 'pg\_%'
    and not (n.nspname = 'auth' and c.relname in ('users', 'identities'))
    and has_schema_privilege('backup_leitura', n.oid, 'USAGE')
    and has_table_privilege('backup_leitura', c.oid, 'SELECT')),
  (select string_agg(n.nspname || '.' || c.relname, ', ') from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
     and n.nspname not in ('public', 'privado', 'pg_catalog', 'information_schema') and n.nspname not like 'pg\_%'
     and not (n.nspname = 'auth' and c.relname in ('users', 'identities'))
     and has_schema_privilege('backup_leitura', n.oid, 'USAGE')
     and has_table_privilege('backup_leitura', c.oid, 'SELECT')));

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
