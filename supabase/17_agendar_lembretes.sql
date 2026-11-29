do $$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') or not exists (select 1 from pg_extension where extname = 'pg_net') then
    raise exception 'Ligue as extensões pg_cron e pg_net antes (Database > Extensions).';
  end if;
  if (select count(*) from vault.decrypted_secrets where name in ('lembretes_url', 'lembretes_segredo')) <> 2 then
    raise exception 'Crie no Vault os segredos lembretes_url e lembretes_segredo antes.';
  end if;
  if (select char_length(decrypted_secret) from vault.decrypted_secrets where name = 'lembretes_segredo') < 32 then
    raise exception 'O segredo lembretes_segredo precisa ter 32 letras ou mais.';
  end if;
  if (select decrypted_secret from vault.decrypted_secrets where name = 'lembretes_url') !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/lembretes$' then
    raise exception 'O lembretes_url precisa ser https://<ref>.supabase.co/functions/v1/lembretes';
  end if;
end;
$$;

select cron.unschedule('lembretes') where exists (select 1 from cron.job where jobname = 'lembretes');

select cron.schedule('lembretes', '*/10 * * * *', $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'lembretes_url'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-segredo-dos-lembretes', (select decrypted_secret from vault.decrypted_secrets where name = 'lembretes_segredo')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  )
$$);

select jobid, jobname, schedule, active from cron.job where jobname = 'lembretes';
