begin;

create temp table resultados (n serial, resultado text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.pula(p_nome text, p_motivo text) returns void
language sql as $$
  insert into pg_temp.resultados (resultado) values ('PULADO   ' || p_nome || '  →  ' || p_motivo)
$$;

create function pg_temp.como_servidor(p_nonce text) returns jsonb
language plpgsql as $$
declare
  v_resultado boolean;
begin
  begin
    set local role service_role;
    v_resultado := public.usar_nonce_dos_lembretes(p_nonce);
    reset role;
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    reset role;
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.assinatura(p_chave text, p_horario bigint, p_nonce text, p_corpo text) returns text
language sql as $$
  select privado.assinatura_dos_lembretes(p_chave, p_horario, p_nonce, p_corpo)
$$;


select pg_temp.confere('o vetor fixo dá a assinatura esperada (a mesma do npm test)',
  pg_temp.assinatura('chave-de-teste-dos-lembretes-00000000', 1800000000, '0123456789abcdef0123456789abcdef', '{"avisos": true}')
    = 'ab52f5b88f7bd8f6d9e78587f2c5af4313d752eec39a745fc9c791d160b2dbf5');
select pg_temp.confere('o hash do corpo do vetor é o esperado',
  encode(extensions.digest(convert_to('{"avisos": true}', 'UTF8'), 'sha256'), 'hex')
    = '9e0e4faf8f305f6509a67be2d161cddab8afa629b958ab983449043cc6ca3396');
select pg_temp.confere('o jsonb dos dois corpos vira exatamente o texto assinado',
  '{"avisos": true}'::jsonb::text = '{"avisos": true}' and '{}'::jsonb::text = '{}');
select pg_temp.confere('trocar o corpo muda a assinatura',
  pg_temp.assinatura('chave-de-teste-dos-lembretes-00000000', 1800000000, '0123456789abcdef0123456789abcdef', '{}')
    <> 'ab52f5b88f7bd8f6d9e78587f2c5af4313d752eec39a745fc9c791d160b2dbf5');
select pg_temp.confere('trocar o nonce muda a assinatura',
  pg_temp.assinatura('chave-de-teste-dos-lembretes-00000000', 1800000000, '0123456789abcdef0123456789abcdee', '{"avisos": true}')
    <> 'ab52f5b88f7bd8f6d9e78587f2c5af4313d752eec39a745fc9c791d160b2dbf5');
select pg_temp.confere('trocar o horário muda a assinatura',
  pg_temp.assinatura('chave-de-teste-dos-lembretes-00000000', 1800000001, '0123456789abcdef0123456789abcdef', '{"avisos": true}')
    <> 'ab52f5b88f7bd8f6d9e78587f2c5af4313d752eec39a745fc9c791d160b2dbf5');
select pg_temp.confere('trocar a chave muda a assinatura',
  pg_temp.assinatura('chave-de-teste-dos-lembretes-00000001', 1800000000, '0123456789abcdef0123456789abcdef', '{"avisos": true}')
    <> 'ab52f5b88f7bd8f6d9e78587f2c5af4313d752eec39a745fc9c791d160b2dbf5');


select pg_temp.confere('o servidor usa um nonce novo',
  pg_temp.como_servidor('a5200000000000000000000000000001') = '{"ok": true, "resultado": true}'::jsonb);
select pg_temp.confere('o mesmo nonce de novo é recusado',
  pg_temp.como_servidor('a5200000000000000000000000000001') = '{"ok": true, "resultado": false}'::jsonb);
select pg_temp.confere('nonce com letra maiúscula é recusado',
  pg_temp.como_servidor('A5200000000000000000000000000002') = '{"ok": true, "resultado": false}'::jsonb);
select pg_temp.confere('nonce curto é recusado',
  pg_temp.como_servidor('a520000000000000000000000000002') = '{"ok": true, "resultado": false}'::jsonb);
select pg_temp.confere('nonce vazio é recusado',
  pg_temp.como_servidor(null) = '{"ok": true, "resultado": false}'::jsonb);
select pg_temp.confere('os recusados não foram gravados',
  not exists (select 1 from privado.nonces_dos_lembretes where nonce in ('A5200000000000000000000000000002', 'a520000000000000000000000000002')));

insert into privado.nonces_dos_lembretes (nonce, usado_em) values
  ('a5200000000000000000000000000003', now() - interval '2 hours'),
  ('a5200000000000000000000000000004', now() - interval '30 minutes');
select pg_temp.como_servidor('a5200000000000000000000000000005');
select pg_temp.confere('o nonce de mais de 1 hora é apagado na chamada seguinte',
  not exists (select 1 from privado.nonces_dos_lembretes where nonce = 'a5200000000000000000000000000003'));
select pg_temp.confere('o nonce de 30 minutos continua guardado',
  exists (select 1 from privado.nonces_dos_lembretes where nonce = 'a5200000000000000000000000000004'));
select pg_temp.confere('o nonce de 30 minutos continua recusado',
  pg_temp.como_servidor('a5200000000000000000000000000004') = '{"ok": true, "resultado": false}'::jsonb);


select pg_temp.confere('anon não usa nonce',
  not has_function_privilege('anon', 'public.usar_nonce_dos_lembretes(text)', 'execute'));
select pg_temp.confere('authenticated não usa nonce',
  not has_function_privilege('authenticated', 'public.usar_nonce_dos_lembretes(text)', 'execute'));
select pg_temp.confere('service_role usa nonce',
  has_function_privilege('service_role', 'public.usar_nonce_dos_lembretes(text)', 'execute'));
select pg_temp.confere('ninguém da API executa as funções do privado da assinatura',
  not exists (
    select 1
    from unnest(array['anon', 'authenticated', 'service_role']) papel,
      unnest(array['privado.assinatura_dos_lembretes(text,bigint,text,text)', 'privado.pedir_lembretes(jsonb,integer)',
        'privado.chamar_avisos_da_equipe()']) funcao
    where has_function_privilege(papel, funcao, 'execute')
  ));
select pg_temp.confere('o PUBLIC não executa nenhuma das quatro funções',
  not exists (
    select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
    where p.oid in ('privado.assinatura_dos_lembretes(text,bigint,text,text)'::regprocedure, 'privado.pedir_lembretes(jsonb,integer)'::regprocedure,
      'privado.chamar_avisos_da_equipe()'::regprocedure, 'public.usar_nonce_dos_lembretes(text)'::regprocedure)
      and a.grantee = 0
  ));
select pg_temp.confere('ninguém da API mexe na tabela de nonces',
  not exists (
    select 1 from unnest(array['anon', 'authenticated', 'service_role']) papel
    where has_table_privilege(papel, 'privado.nonces_dos_lembretes', 'select, insert, update, delete, truncate, references, trigger')
  ));
select pg_temp.confere('a tabela de nonces tem RLS ligado',
  (select relrowsecurity from pg_class where oid = 'privado.nonces_dos_lembretes'::regclass));
select pg_temp.confere('as quatro funções têm search_path vazio',
  (select count(*) from pg_proc
   where oid in ('privado.assinatura_dos_lembretes(text,bigint,text,text)'::regprocedure, 'privado.pedir_lembretes(jsonb,integer)'::regprocedure,
     'privado.chamar_avisos_da_equipe()'::regprocedure, 'public.usar_nonce_dos_lembretes(text)'::regprocedure)
     and proconfig = array['search_path=""']) = 4);
select pg_temp.confere('o pedir_lembretes e o usar_nonce são security definer',
  (select bool_and(prosecdef) from pg_proc
   where oid in ('privado.pedir_lembretes(jsonb,integer)'::regprocedure, 'public.usar_nonce_dos_lembretes(text)'::regprocedure)));


select pg_temp.confere('o chamar_avisos_da_equipe não cita o segredo antigo',
  position('x-segredo-dos-lembretes' in pg_get_functiondef('privado.chamar_avisos_da_equipe()'::regprocedure)) = 0
  and position('lembretes_segredo' in pg_get_functiondef('privado.chamar_avisos_da_equipe()'::regprocedure)) = 0);
select pg_temp.confere('o chamar_avisos_da_equipe usa o pedir_lembretes',
  position('privado.pedir_lembretes(' in pg_get_functiondef('privado.chamar_avisos_da_equipe()'::regprocedure)) > 0);
select pg_temp.confere('o pedir_lembretes não cita o segredo antigo',
  position('x-segredo-dos-lembretes' in pg_get_functiondef('privado.pedir_lembretes(jsonb,integer)'::regprocedure)) = 0
  and position('lembretes_segredo' in pg_get_functiondef('privado.pedir_lembretes(jsonb,integer)'::regprocedure)) = 0);
select pg_temp.confere('nenhuma função nossa chama o net.http_post com o segredo antigo',
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'privado') and p.prokind = 'f'
      and (position('x-segredo-dos-lembretes' in p.prosrc) > 0 or position('lembretes_segredo' in p.prosrc) > 0)
  ));

do $$
begin
  if to_regclass('cron.job') is null or not exists (select 1 from cron.job where jobname = 'lembretes') then
    perform pg_temp.pula('o cron lembretes usa a assinatura', 'sem o cron lembretes neste banco');
    return;
  end if;
  perform pg_temp.confere('o cron lembretes usa a assinatura, sem o segredo antigo',
    (select position('segredo' in command) = 0 and position('privado.pedir_lembretes(''{}''::jsonb, 30000)' in command) > 0
     from cron.job where jobname = 'lembretes'));
  perform pg_temp.confere('o cron lembretes continua a cada 10 minutos',
    (select schedule = '*/10 * * * *' and active from cron.job where jobname = 'lembretes'));
end;
$$;


do $$
declare
  v_chave text;
  v_segredo text;
  v_url text;
  v_id bigint;
  v_id_cron bigint;
  v_antes bigint;
  q record;
  q_cron record;
  q_aviso record;
  v_agora bigint := floor(extract(epoch from clock_timestamp()))::bigint;
begin
  if to_regclass('net.http_request_queue') is null or to_regclass('vault.decrypted_secrets') is null then
    perform pg_temp.pula('o pedido na fila do pg_net', 'sem pg_net ou Vault neste banco');
    return;
  end if;
  select decrypted_secret into v_chave from vault.decrypted_secrets where name = 'lembretes_chave';
  select decrypted_secret into v_segredo from vault.decrypted_secrets where name = 'lembretes_segredo';
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'lembretes_url';
  if v_chave is null then
    perform pg_temp.confere('o Vault tem o lembretes_chave', false);
    return;
  end if;

  v_id := privado.pedir_lembretes('{"avisos": true}'::jsonb, 10000);
  v_id_cron := privado.pedir_lembretes('{}'::jsonb, 30000);
  select * into q from net.http_request_queue where id = v_id;
  select * into q_cron from net.http_request_queue where id = v_id_cron;

  perform pg_temp.confere('o pedido entrou na fila (só nesta transação)', q.id is not null and q_cron.id is not null);
  perform pg_temp.confere('o pedido vai para o lembretes_url', q.url = v_url and q_cron.url = v_url);
  perform pg_temp.confere('o pedido tem os três cabeçalhos da assinatura',
    q.headers ?& array['x-lembretes-horario', 'x-lembretes-nonce', 'x-lembretes-assinatura']
    and q_cron.headers ?& array['x-lembretes-horario', 'x-lembretes-nonce', 'x-lembretes-assinatura']);
  perform pg_temp.confere('o pedido não tem o cabeçalho antigo',
    not q.headers ? 'x-segredo-dos-lembretes' and not q_cron.headers ? 'x-segredo-dos-lembretes');
  perform pg_temp.confere('o horário, o nonce e a assinatura estão no formato',
    q.headers ->> 'x-lembretes-horario' ~ '^[0-9]{10}$'
    and q.headers ->> 'x-lembretes-nonce' ~ '^[0-9a-f]{32}$'
    and q.headers ->> 'x-lembretes-assinatura' ~ '^[0-9a-f]{64}$');
  perform pg_temp.confere('o horário é de agora (até 5 s)',
    abs((q.headers ->> 'x-lembretes-horario')::bigint - v_agora) <= 5);
  perform pg_temp.confere('cada pedido tem um nonce diferente',
    q.headers ->> 'x-lembretes-nonce' <> q_cron.headers ->> 'x-lembretes-nonce');
  perform pg_temp.confere('o corpo na fila é exatamente o texto assinado',
    q.body = convert_to('{"avisos": true}', 'UTF8') and q_cron.body = convert_to('{}', 'UTF8'));
  perform pg_temp.confere('a assinatura confere com o corpo que está na fila',
    privado.assinatura_dos_lembretes(v_chave, (q.headers ->> 'x-lembretes-horario')::bigint, q.headers ->> 'x-lembretes-nonce',
      convert_from(q.body, 'UTF8')) = q.headers ->> 'x-lembretes-assinatura'
    and privado.assinatura_dos_lembretes(v_chave, (q_cron.headers ->> 'x-lembretes-horario')::bigint, q_cron.headers ->> 'x-lembretes-nonce',
      convert_from(q_cron.body, 'UTF8')) = q_cron.headers ->> 'x-lembretes-assinatura');
  perform pg_temp.confere('os prazos continuam 10 s nos avisos e 30 s no cron',
    q.timeout_milliseconds = 10000 and q_cron.timeout_milliseconds = 30000);
  perform pg_temp.confere('a chave não está nos cabeçalhos nem no corpo',
    position(v_chave in q.headers::text) = 0 and position(v_chave in q_cron.headers::text) = 0
    and position(convert_to(v_chave, 'UTF8') in q.body) = 0 and position(convert_to(v_chave, 'UTF8') in q_cron.body) = 0);
  perform pg_temp.confere('o segredo antigo não está nos cabeçalhos nem no corpo',
    v_segredo is null or (
      position(v_segredo in q.headers::text) = 0 and position(v_segredo in q_cron.headers::text) = 0
      and position(convert_to(v_segredo, 'UTF8') in q.body) = 0 and position(convert_to(v_segredo, 'UTF8') in q_cron.body) = 0));

  perform set_config('marca_aviso.equipe', '', true);
  select coalesce(max(id), 0) into v_antes from net.http_request_queue;
  perform privado.chamar_avisos_da_equipe();
  perform privado.chamar_avisos_da_equipe();
  select * into q_aviso from net.http_request_queue where id > v_antes order by id limit 1;
  perform pg_temp.confere('o chamar_avisos_da_equipe põe um pedido assinado só por transação',
    (select count(*) from net.http_request_queue where id > v_antes) = 1
    and q_aviso.headers ?& array['x-lembretes-horario', 'x-lembretes-nonce', 'x-lembretes-assinatura']
    and not q_aviso.headers ? 'x-segredo-dos-lembretes'
    and q_aviso.body = convert_to('{"avisos": true}', 'UTF8'));
end;
$$;


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU, '
    || count(*) filter (where resultado like 'PULADO%') || ' PULADO'
  from pg_temp.resultados
) x order by n;

rollback;
