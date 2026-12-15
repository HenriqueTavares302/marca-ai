begin;

do $$
begin
  if not exists (select 1 from pg_roles r where r.rolname = 'backup_leitura' and r.rolbypassrls and r.rolcanlogin) then
    raise exception 'backup_leitura_nao_encontrado: rode antes o 06_usuario_backup.sql';
  end if;
  if not has_schema_privilege(current_user, 'auth', 'USAGE WITH GRANT OPTION')
    or not has_table_privilege(current_user, 'auth.users', 'SELECT WITH GRANT OPTION')
    or not has_table_privilege(current_user, 'auth.identities', 'SELECT WITH GRANT OPTION') then
    raise exception 'sem_permissao_em_auth: o Supabase não deixa repassar a leitura de auth.users e auth.identities; nada foi mudado';
  end if;
end;
$$;

grant usage on schema public, privado to backup_leitura;
grant select on all tables in schema public, privado to backup_leitura;
grant select on all sequences in schema public, privado to backup_leitura;
alter default privileges for role postgres in schema public, privado grant select on tables to backup_leitura;
alter default privileges for role postgres in schema public, privado grant select on sequences to backup_leitura;
grant usage on schema auth to backup_leitura;
grant select on auth.users, auth.identities to backup_leitura;
revoke pg_read_all_data from backup_leitura;
alter role backup_leitura connection limit 2;

commit;

select r.rolbypassrls as bypassrls, r.rolconnlimit as limite_de_conexoes, r.rolvaliduntil as validade_da_senha,
  pg_has_role('backup_leitura', 'pg_read_all_data', 'member') as leitura_total
from pg_roles r where r.rolname = 'backup_leitura';
