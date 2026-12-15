do $$
begin
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'cron' and p.proname = 'schedule')
    or not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'net' and p.proname = 'http_post') then
    raise exception 'Ligue as extensões pg_cron e pg_net antes (Database > Extensions).';
  end if;
  if to_regclass('vault.decrypted_secrets') is null
    or (select count(*) from vault.decrypted_secrets where name in ('lembretes_url', 'lembretes_chave')) <> 2 then
    raise exception 'Crie no Vault os segredos lembretes_url e lembretes_chave antes.';
  end if;
  if (select char_length(decrypted_secret) from vault.decrypted_secrets where name = 'lembretes_chave') < 32 then
    raise exception 'O segredo lembretes_chave precisa ter 32 letras ou mais.';
  end if;
  if (select decrypted_secret from vault.decrypted_secrets where name = 'lembretes_url') !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/lembretes$' then
    raise exception 'O lembretes_url precisa ser https://<ref>.supabase.co/functions/v1/lembretes';
  end if;
end;
$$;

select cron.unschedule('lembretes') where exists (select 1 from cron.job where jobname = 'lembretes');

select cron.schedule('lembretes', '*/10 * * * *', $$select privado.pedir_lembretes('{}'::jsonb, 30000)$$);

select jobid, jobname, schedule, active from cron.job where jobname = 'lembretes';
