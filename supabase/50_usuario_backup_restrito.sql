begin;

do $$
begin
  if not exists (select 1 from pg_roles r where r.rolname = 'backup_leitura' and r.rolbypassrls and r.rolcanlogin) then
    raise exception 'backup_leitura_nao_encontrado: rode antes o 06_usuario_backup.sql';
  end if;
  if not has_table_privilege(current_user, 'auth.users', 'SELECT')
    or not has_table_privilege(current_user, 'auth.identities', 'SELECT') then
    raise exception 'sem_leitura_de_auth: rode o 50 no SQL Editor; nada foi mudado';
  end if;
end;
$$;

create or replace function privado.logins_para_o_backup()
returns table (tabela text, linha jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  select 'users', to_jsonb(u) || jsonb_build_object(
      'confirmation_token', '', 'recovery_token', '', 'email_change_token_new', '',
      'email_change_token_current', '', 'phone_change_token', '', 'reauthentication_token', '')
  from auth.users u
  union all
  select 'identities', to_jsonb(i) from auth.identities i
$$;

revoke all on function privado.logins_para_o_backup() from public, anon, authenticated, service_role;
grant execute on function privado.logins_para_o_backup() to backup_leitura;

grant usage on schema public, privado to backup_leitura;
grant select on all tables in schema public, privado to backup_leitura;
grant select on all sequences in schema public, privado to backup_leitura;
alter default privileges for role postgres in schema public, privado grant select on tables to backup_leitura;
alter default privileges for role postgres in schema public, privado grant select on sequences to backup_leitura;

do $$
begin
  if (select count(*) from privado.logins_para_o_backup() l where l.tabela = 'users') <> (select count(*) from auth.users)
    or (select count(*) from privado.logins_para_o_backup() l where l.tabela = 'identities') <> (select count(*) from auth.identities) then
    raise exception 'logins_incompletos: a função não devolveu todos os logins; nada foi mudado';
  end if;
end;
$$;

commit;

select r.rolbypassrls as bypassrls,
  has_function_privilege('backup_leitura', 'privado.logins_para_o_backup()', 'EXECUTE') as le_os_logins,
  (select count(*) from privado.logins_para_o_backup() l where l.tabela = 'users') as logins,
  pg_has_role('backup_leitura', 'pg_read_all_data', 'member') as leitura_total
from pg_roles r where r.rolname = 'backup_leitura';
