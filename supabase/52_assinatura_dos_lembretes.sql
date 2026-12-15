create table privado.nonces_dos_lembretes (
  nonce text primary key check (nonce ~ '^[0-9a-f]{32}$'),
  usado_em timestamptz not null default now()
);

create index on privado.nonces_dos_lembretes (usado_em);

alter table privado.nonces_dos_lembretes enable row level security;
revoke all on privado.nonces_dos_lembretes from public, anon, authenticated, service_role;


create function privado.assinatura_dos_lembretes(p_chave text, p_horario bigint, p_nonce text, p_corpo text) returns text
language sql immutable set search_path = '' as $$
  select encode(
    extensions.hmac(
      convert_to(
        'marca-ai-lembretes.v1.' || p_horario::text || '.' || p_nonce || '.'
          || encode(extensions.digest(convert_to(p_corpo, 'UTF8'), 'sha256'), 'hex'),
        'UTF8'
      ),
      convert_to(p_chave, 'UTF8'),
      'sha256'
    ),
    'hex'
  )
$$;


create function privado.pedir_lembretes(p_corpo jsonb, p_prazo integer) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_chave text;
  v_url text;
  v_horario bigint := floor(extract(epoch from clock_timestamp()))::bigint;
  v_nonce text := encode(extensions.gen_random_bytes(16), 'hex');
begin
  select decrypted_secret into v_chave from vault.decrypted_secrets where name = 'lembretes_chave';
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'lembretes_url';
  if v_chave is null or char_length(v_chave) < 32 or v_url is null then
    raise exception 'configuracao_incompleta';
  end if;
  return net.http_post(
    url := v_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-lembretes-horario', v_horario::text,
      'x-lembretes-nonce', v_nonce,
      'x-lembretes-assinatura', privado.assinatura_dos_lembretes(v_chave, v_horario, v_nonce, p_corpo::text)
    ),
    body := p_corpo,
    timeout_milliseconds := p_prazo
  );
end;
$$;


create or replace function privado.chamar_avisos_da_equipe() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(current_setting('marca_aviso.equipe', true), '') = 'chamado' then
    return;
  end if;
  perform set_config('marca_aviso.equipe', 'chamado', true);
  begin
    perform privado.pedir_lembretes('{"avisos": true}'::jsonb, 10000);
  exception when others then
    null;
  end;
end;
$$;


create function public.usar_nonce_dos_lembretes(p_nonce text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if p_nonce is null or p_nonce !~ '^[0-9a-f]{32}$' then
    return false;
  end if;
  delete from privado.nonces_dos_lembretes where usado_em < now() - interval '1 hour';
  insert into privado.nonces_dos_lembretes (nonce) values (p_nonce) on conflict do nothing;
  return found;
end;
$$;


revoke all on function
  privado.assinatura_dos_lembretes(text, bigint, text, text),
  privado.pedir_lembretes(jsonb, integer),
  privado.chamar_avisos_da_equipe(),
  public.usar_nonce_dos_lembretes(text)
from public, anon, authenticated, service_role;

grant execute on function public.usar_nonce_dos_lembretes(text) to service_role;


do $$
begin
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'cron' and p.proname = 'schedule')
    or not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'net' and p.proname = 'http_post') then
    raise notice 'Sem pg_cron ou pg_net: o cron não foi trocado.';
    return;
  end if;
  if to_regclass('vault.decrypted_secrets') is null
    or (select count(*) from vault.decrypted_secrets where name in ('lembretes_url', 'lembretes_chave')) <> 2 then
    raise exception 'Crie no Vault o segredo lembretes_chave antes (o mesmo valor do secret LEMBRETES_CHAVE da função).';
  end if;
  if (select char_length(decrypted_secret) from vault.decrypted_secrets where name = 'lembretes_chave') < 32 then
    raise exception 'O segredo lembretes_chave precisa ter 32 letras ou mais.';
  end if;
  if exists (
    select 1 from vault.decrypted_secrets a join vault.decrypted_secrets b on a.decrypted_secret = b.decrypted_secret
    where a.name = 'lembretes_chave' and b.name = 'lembretes_segredo'
  ) then
    raise exception 'O lembretes_chave precisa ser diferente do lembretes_segredo.';
  end if;
  perform cron.unschedule('lembretes') where exists (select 1 from cron.job where jobname = 'lembretes');
  perform cron.schedule('lembretes', '*/10 * * * *', $c$select privado.pedir_lembretes('{}'::jsonb, 30000)$c$);
end;
$$;

select jobid, jobname, schedule, active, position('segredo' in command) = 0 as sem_segredo
from cron.job where jobname = 'lembretes';
