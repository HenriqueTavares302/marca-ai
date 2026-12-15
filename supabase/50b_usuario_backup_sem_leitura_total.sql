begin;

do $$
begin
  if to_regprocedure('privado.logins_para_o_backup()') is null then
    raise exception 'falta_a_parte_1: rode antes o 50_usuario_backup_restrito.sql; nada foi mudado';
  end if;
  if not has_function_privilege('backup_leitura', 'privado.logins_para_o_backup()', 'EXECUTE')
    or not has_table_privilege('backup_leitura', 'public.salao', 'SELECT') then
    raise exception 'falta_a_parte_1: rode antes o 50_usuario_backup_restrito.sql; nada foi mudado';
  end if;
end;
$$;

revoke pg_read_all_data from backup_leitura;
alter role backup_leitura connection limit 2;

commit;

select r.rolbypassrls as bypassrls, r.rolconnlimit as limite_de_conexoes, r.rolvaliduntil as validade_da_senha,
  pg_has_role('backup_leitura', 'pg_read_all_data', 'member') as leitura_total
from pg_roles r where r.rolname = 'backup_leitura';
