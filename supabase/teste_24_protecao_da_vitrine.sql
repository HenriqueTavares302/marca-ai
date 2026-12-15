begin;

create function pg_temp.dia_de_trabalho(passos integer) returns date
language plpgsql as $$
declare
  dia date := (now() at time zone 'America/Sao_Paulo')::date;
  restantes integer := passos;
begin
  while extract(dow from dia) not between 2 and 6 loop
    dia := dia + 1;
  end loop;
  while restantes > 0 loop
    dia := dia + 1;
    if extract(dow from dia) between 2 and 6 then
      restantes := restantes - 1;
    end if;
  end loop;
  return dia;
end;
$$;

create function pg_temp.momento(passos integer, hora time) returns timestamptz
language sql as $$
  select (pg_temp.dia_de_trabalho(passos) + hora) at time zone 'America/Sao_Paulo'
$$;

create temp table resultados (n serial, resultado text);
create temp table guardado (chave text primary key, valor jsonb);

create function pg_temp.guarde(p_chave text, p_valor jsonb) returns void
language sql as $$
  insert into pg_temp.guardado values (p_chave, p_valor)
  on conflict (chave) do update set valor = excluded.valor
$$;

create function pg_temp.lido(p_chave text) returns text
language sql as $$
  select valor #>> '{}' from pg_temp.guardado where chave = p_chave
$$;

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.rodar(p_papel text, p_usuario uuid, p_comando text) returns jsonb
language plpgsql as $$
declare
  v_resultado jsonb;
begin
  begin
    perform set_config('request.jwt.claims',
      case when p_usuario is null then '' else json_build_object('sub', p_usuario, 'role', p_papel)::text end, true);
    execute format('set local role %I', p_papel);
    if p_comando ~* '^\s*(select|with)' then
      execute p_comando into v_resultado;
    else
      execute p_comando;
    end if;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.aceita(p_nome text, p_papel text, p_usuario uuid, p_comando text) returns jsonb
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean, r ->> 'erro');
  return r -> 'resultado';
end;
$$;

create function pg_temp.recusa(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_erro text default null) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(
    p_nome,
    not (r ->> 'ok')::boolean and (p_erro is null or r ->> 'erro' like '%' || p_erro || '%'),
    coalesce(r ->> 'erro', 'foi aceito')
  );
end;
$$;

create function pg_temp.igual(p_nome text, p_papel text, p_usuario uuid, p_comando text, p_esperado jsonb) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_usuario, p_comando);
begin
  perform pg_temp.confere(
    p_nome,
    (r ->> 'ok')::boolean and r -> 'resultado' = p_esperado,
    coalesce(r ->> 'erro', 'veio ' || coalesce(r -> 'resultado', 'null'::jsonb)::text || ', esperado ' || p_esperado::text)
  );
end;
$$;



do $$
begin
  delete from public.agendamentos
  where salao_id = '00000000-0000-4000-8000-000000000001' and id > 18;

  if exists (
    select 1 from information_schema.columns c
    where c.table_schema = 'public' and c.table_name = 'agendamentos' and c.column_name = 'removido_da_agenda_em'
  ) then
    execute $c$update public.agendamentos set removido_da_agenda_em = null where salao_id = '00000000-0000-4000-8000-000000000001' and removido_da_agenda_em is not null$c$;
  end if;

  update public.agendamentos a
  set status = s.status, valor_total = s.valor_total, forma_pagamento = s.forma_pagamento,
      pago = s.pago, forma_recebida = null, observacoes = s.observacoes
  from (values
    (1, 'concluido', 45::numeric, 'salao', true, null::text),
    (2, 'concluido', 65, 'salao', true, null),
    (3, 'concluido', 190, 'salao', true, null),
    (4, 'faltou', 80, 'salao', false, null),
    (5, 'concluido', 70, 'salao', true, null),
    (6, 'concluido', 130, 'salao', true, null),
    (7, 'cancelado', 75, 'salao', false, 'Cliente desmarcou pelo WhatsApp.'),
    (8, 'concluido', 45, 'salao', true, null),
    (9, 'agendado', 145, 'pix', true, null),
    (10, 'agendado', null, 'salao', false, 'Valor combinado na avaliação.'),
    (11, 'agendado', 200, 'salao', false, null),
    (12, 'agendado', 45, 'salao', false, null),
    (13, 'cancelado', 35, 'salao', false, null),
    (14, 'agendado', 90, 'salao', false, null),
    (15, 'agendado', 90, 'salao', false, null),
    (16, 'agendado', 80, 'salao', false, null),
    (17, 'agendado', 130, 'salao', false, null),
    (18, 'agendado', 150, 'salao', false, null)
  ) as s (id, status, valor_total, forma_pagamento, pago, observacoes)
  where a.id = s.id and a.salao_id = '00000000-0000-4000-8000-000000000001';

  update public.clientes c
  set nome = s.nome, telefone = s.telefone, email = null, observacoes = s.observacoes, user_id = null
  from (values
    (1, 'Mariana Costa', '00900000001', null::text),
    (2, 'Juliana Ferreira', '00900000002', 'Prefere escova mais lisa.'),
    (3, 'Patrícia Lima', '00900000003', 'Coloração 6.0 com 20 volumes.'),
    (4, 'Rafael Oliveira', '00900000004', null),
    (5, 'Lucas Almeida', '00900000005', null),
    (6, 'Fernanda Rocha', '00900000006', null),
    (7, 'Camila Martins', '00900000007', 'Alergia a amônia.'),
    (8, 'Bruno Santos', '00900000008', null)
  ) as s (id, nome, telefone, observacoes)
  where c.id = s.id and c.salao_id = '00000000-0000-4000-8000-000000000001';

  if exists (
    select 1 from information_schema.columns c
    where c.table_schema = 'public' and c.table_name = 'clientes' and c.column_name = 'removido_em'
  ) then
    execute $c$update public.clientes set removido_em = null where salao_id = '00000000-0000-4000-8000-000000000001' and id between 1 and 8 and removido_em is not null$c$;
  end if;

  if exists (
    select 1 from information_schema.columns c
    where c.table_schema = 'public' and c.table_name = 'salao' and c.column_name = 'pix_chave'
  ) then
    execute $c$update public.salao set pix_ativo = false, pix_tipo_chave = null, pix_chave = null, pix_nome = null, pix_cidade = null, pix_cobranca = 'inteiro', pix_sinal = null where id = '00000000-0000-4000-8000-000000000001'$c$;
    execute $c$update public.agendamentos set valor_pix = case when forma_pagamento = 'pix' then valor_total end where salao_id = '00000000-0000-4000-8000-000000000001' and id between 1 and 18$c$;
  end if;

  if to_regclass('public.fichas_do_atendimento') is not null then
    execute 'delete from public.fichas_do_atendimento';
  end if;

  delete from public.profissional_variacoes where salao_id = '00000000-0000-4000-8000-000000000001';
  delete from public.servico_variacoes where salao_id = '00000000-0000-4000-8000-000000000001' and id > 9;
  delete from public.servicos where salao_id = '00000000-0000-4000-8000-000000000001' and id > 12;

  insert into public.categorias (id, salao_id, nome, ordem)
  overriding system value values
    (1, '00000000-0000-4000-8000-000000000001', 'Corte', 1),
    (2, '00000000-0000-4000-8000-000000000001', 'Coloração', 2),
    (3, '00000000-0000-4000-8000-000000000001', 'Escova', 3),
    (4, '00000000-0000-4000-8000-000000000001', 'Tratamento', 4),
    (5, '00000000-0000-4000-8000-000000000001', 'Barba', 5)
  on conflict (id) do update set nome = excluded.nome, ordem = excluded.ordem;

  insert into public.servicos (id, salao_id, categoria_id, nome, descricao, foto_url, duracao_min, preco, tipo_preco, ativo, ordem, criado_em)
  overriding system value values
    (1, '00000000-0000-4000-8000-000000000001', 1, 'Corte masculino', 'Corte na tesoura ou máquina, com lavagem.', null, 30, 45, 'fixo', true, 1, '2026-01-10T12:00:00Z'),
    (2, '00000000-0000-4000-8000-000000000001', 1, 'Corte feminino', 'Corte com lavagem e finalização.', null, 60, 80, 'fixo', true, 2, '2026-01-10T12:00:00Z'),
    (3, '00000000-0000-4000-8000-000000000001', 1, 'Corte infantil', 'Para crianças até 12 anos.', null, 30, 35, 'fixo', true, 3, '2026-01-10T12:00:00Z'),
    (4, '00000000-0000-4000-8000-000000000001', 2, 'Tintura', 'Coloração completa. O preço muda com o tamanho do cabelo.', null, 90, 120, 'a_partir', true, 4, '2026-01-10T12:00:00Z'),
    (5, '00000000-0000-4000-8000-000000000001', 2, 'Mechas', 'Luzes ou mechas. O valor é combinado depois de avaliar o cabelo.', null, 180, null, 'consulta', true, 5, '2026-01-10T12:00:00Z'),
    (6, '00000000-0000-4000-8000-000000000001', 2, 'Retoque de raiz', 'Tintura só na raiz.', null, 60, 90, 'fixo', true, 6, '2026-01-10T12:00:00Z'),
    (7, '00000000-0000-4000-8000-000000000001', 3, 'Escova', 'Escova modelada. O preço muda com o tamanho do cabelo.', null, 40, 50, 'a_partir', true, 7, '2026-01-10T12:00:00Z'),
    (8, '00000000-0000-4000-8000-000000000001', 3, 'Escova progressiva', 'Alisamento que dura meses. O valor final depende do volume do cabelo.', null, 150, 200, 'a_partir', true, 8, '2026-01-10T12:00:00Z'),
    (9, '00000000-0000-4000-8000-000000000001', 4, 'Hidratação', 'Hidratação profunda. O preço muda com o tamanho do cabelo.', null, 40, 60, 'a_partir', true, 9, '2026-01-10T12:00:00Z'),
    (10, '00000000-0000-4000-8000-000000000001', 4, 'Cauterização', 'Reconstrução para cabelo danificado.', null, 90, 150, 'fixo', true, 10, '2026-01-10T12:00:00Z'),
    (11, '00000000-0000-4000-8000-000000000001', 5, 'Barba', 'Barba com toalha quente e navalha.', null, 30, 35, 'fixo', true, 11, '2026-01-10T12:00:00Z'),
    (12, '00000000-0000-4000-8000-000000000001', 5, 'Corte e barba', 'Corte masculino e barba juntos.', null, 60, 70, 'fixo', true, 12, '2026-01-10T12:00:00Z')
  on conflict (id) do update set
    categoria_id = excluded.categoria_id, nome = excluded.nome, descricao = excluded.descricao, foto_url = excluded.foto_url,
    duracao_min = excluded.duracao_min, preco = excluded.preco, tipo_preco = excluded.tipo_preco,
    ativo = excluded.ativo, ordem = excluded.ordem;

  delete from public.categorias where salao_id = '00000000-0000-4000-8000-000000000001' and id > 5;

  insert into public.servico_variacoes (id, salao_id, servico_id, nome, preco, duracao_min, ordem, ativa)
  overriding system value values
    (1, '00000000-0000-4000-8000-000000000001', 4, 'Curto', 120, 90, 1, true),
    (2, '00000000-0000-4000-8000-000000000001', 4, 'Médio', 150, 110, 2, true),
    (3, '00000000-0000-4000-8000-000000000001', 4, 'Longo', 190, 130, 3, true),
    (4, '00000000-0000-4000-8000-000000000001', 7, 'Curto', 50, 40, 1, true),
    (5, '00000000-0000-4000-8000-000000000001', 7, 'Médio', 65, 50, 2, true),
    (6, '00000000-0000-4000-8000-000000000001', 7, 'Longo', 80, 60, 3, true),
    (7, '00000000-0000-4000-8000-000000000001', 9, 'Curto', 60, 40, 1, true),
    (8, '00000000-0000-4000-8000-000000000001', 9, 'Médio', 75, 50, 2, true),
    (9, '00000000-0000-4000-8000-000000000001', 9, 'Longo', 90, 60, 3, true)
  on conflict (id) do update set
    servico_id = excluded.servico_id, nome = excluded.nome, preco = excluded.preco,
    duracao_min = excluded.duracao_min, ordem = excluded.ordem, ativa = excluded.ativa;

  delete from public.profissional_servicos where salao_id = '00000000-0000-4000-8000-000000000001';
  insert into public.profissional_servicos (salao_id, profissional_id, servico_id, preco)
  select '00000000-0000-4000-8000-000000000001', profissional_id, servico_id, null
  from (values
    (1, 1), (1, 2), (1, 3), (1, 4), (1, 5), (1, 6), (1, 7), (1, 9), (1, 10), (1, 11), (1, 12),
    (2, 1), (2, 2), (2, 3), (2, 7), (2, 8), (2, 9), (2, 10), (2, 11), (2, 12)
  ) as ligacoes (profissional_id, servico_id);

  delete from public.bloqueios
  where salao_id = '00000000-0000-4000-8000-000000000001'
    and id > (select min(b.id) from public.bloqueios b where b.salao_id = '00000000-0000-4000-8000-000000000001');

  if to_regclass('public.horarios_especiais') is not null then
    execute $c$delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001'$c$;
  end if;

  delete from public.horarios_trabalho
  where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id in (1, 2);
  insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
  select '00000000-0000-4000-8000-000000000001', profissional_id, dia_semana, inicio, fim
  from (
    values (1, 1, time '09:00', time '12:00')
    union all
    select profissional_id, dia_semana, intervalo.inicio, intervalo.fim
    from (values (1), (2)) as pessoas (profissional_id)
    cross join generate_series(2, 6) as dia_semana
    cross join (values (time '09:00', time '12:00'), (time '13:00', time '19:00')) as intervalo (inicio, fim)
  ) as horarios (profissional_id, dia_semana, inicio, fim);

  update public.profissionais set ativo = true
  where salao_id = '00000000-0000-4000-8000-000000000001' and id in (1, 2);
  update public.salao
  set intervalo_minutos = 30, antecedencia_minima_minutos = 60, cancelamento_minimo_minutos = 120
  where id = '00000000-0000-4000-8000-000000000001';

  perform set_config('marca_aviso.' || t, '', true)
  from unnest(array['agendamentos', 'bloqueios', 'horarios', 'clientes', 'servicos', 'equipe', 'salao']) t;
end;
$$;



insert into auth.users (id, email, last_sign_in_at) values
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com', now());
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;

create function pg_temp.agendar(p_ip text, p_chave text, p_telefone text, p_inicio timestamptz, p_profissional integer default 1) returns text
language sql as $$
  select format(
    $c$select public.agendar_pela_vitrine(%s, %L, 'salao-exemplo', '[{"servico_id": 1}]', %s, %L, '  Cliente Protegido Exemplo  ', %L)$c$,
    coalesce(quote_literal(p_ip), 'null'), p_chave, p_profissional, p_inicio, p_telefone)
$$;

create function pg_temp.esperar(p_ip text, p_telefone text, p_data date) returns text
language sql as $$
  select format(
    $c$select public.esperar_pela_vitrine(%s, 'salao-exemplo', '[{"servico_id": 1}]', null, %L::date, 'qualquer', 'Cliente Espera Exemplo', %L)$c$,
    coalesce(quote_literal(p_ip), 'null'), p_data, p_telefone)
$$;

create function pg_temp.chave() returns text
language sql as $$
  select encode(extensions.gen_random_bytes(32), 'hex')
$$;

create function pg_temp.semear(p_tipo text, p_ip text, p_quantos integer, p_ha interval default interval '5 minutes') returns void
language sql as $$
  insert into privado.envios_da_vitrine (salao_id, tipo, ip_hash, telefone, criado_em)
  select '00000000-0000-4000-8000-000000000001', p_tipo, decode(p_ip, 'hex'), '00900000799', now() - p_ha
  from generate_series(1, p_quantos)
$$;

select pg_temp.guarde('ip_a', to_jsonb(repeat('a', 64)));
select pg_temp.guarde('ip_b', to_jsonb(repeat('b', 64)));
select pg_temp.guarde('ip_c', to_jsonb(repeat('c', 64)));
select pg_temp.guarde('k1', to_jsonb(pg_temp.chave()));
select pg_temp.guarde('k2', to_jsonb(pg_temp.chave()));
select pg_temp.guarde('k3', to_jsonb(pg_temp.chave()));


select pg_temp.confere('--- QUEM PODE AGENDAR', true);

select pg_temp.recusa('o visitante não chama mais criar_agendamento direto', 'anon', null,
  format($c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Direto Exemplo', '00900000801')$c$, pg_temp.momento(20, '14:00')),
  'permission denied');
select pg_temp.recusa('quem está logado também não', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Cliente Direto Exemplo', '00900000801')$c$, pg_temp.momento(20, '14:00')),
  'permission denied');
select pg_temp.recusa('o visitante não entra direto na lista de espera', 'anon', null,
  format($c$select public.entrar_na_lista_de_espera('salao-exemplo', '[{"servico_id": 1}]', null, %L::date, 'qualquer', 'Cliente Espera Exemplo', '00900000802')$c$, pg_temp.dia_de_trabalho(20)),
  'permission denied');
select pg_temp.recusa('o visitante não chama agendar_pela_vitrine', 'anon', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k1'), '00900000801', pg_temp.momento(20, '14:00')), 'permission denied');
select pg_temp.recusa('quem está logado não chama agendar_pela_vitrine', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k1'), '00900000801', pg_temp.momento(20, '14:00')), 'permission denied');
select pg_temp.recusa('o visitante não chama esperar_pela_vitrine', 'anon', null,
  pg_temp.esperar(pg_temp.lido('ip_a'), '00900000802', pg_temp.dia_de_trabalho(20)), 'permission denied');
select pg_temp.guarde('a1', pg_temp.aceita('a Edge Function (service_role) agenda', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k1'), '00900000801', pg_temp.momento(20, '14:00'))));
select pg_temp.confere('... devolve o agendamento com o código secreto e o nome aparado',
  (select valor ->> 'codigo' ~ '^[0-9a-f]{64}$' and (valor -> 'cliente' ->> 'nome') = 'Cliente Protegido Exemplo' and valor ->> 'status' = 'agendado'
   from pg_temp.guardado where chave = 'a1'));


select pg_temp.confere('--- O QUE FICA GUARDADO', true);

select pg_temp.confere('o envio guarda o hash da conexão e da chave, o celular e o agendamento',
  (select count(*) = 1
     and bool_and(e.tipo = 'agendamento' and e.ip_hash = decode(pg_temp.lido('ip_a'), 'hex')
       and e.chave_hash = extensions.digest(pg_temp.lido('k1'), 'sha256') and e.telefone = '00900000801'
       and e.agendamento_id = (pg_temp.lido('a1')::jsonb ->> 'id')::bigint)
   from privado.envios_da_vitrine e));
select pg_temp.confere('a chave de envio não fica guardada como veio',
  not exists (select 1 from privado.envios_da_vitrine e where e.chave_hash = convert_to(pg_temp.lido('k1'), 'UTF8') or e.chave_hash = decode(pg_temp.lido('k1'), 'hex')));
select pg_temp.confere('o banco guarda só o hash do código do agendamento',
  (select a.codigo_hash = extensions.digest(pg_temp.lido('a1')::jsonb ->> 'codigo', 'sha256')
   from public.agendamentos a where a.id = (pg_temp.lido('a1')::jsonb ->> 'id')::bigint));


select pg_temp.confere('--- CHAVE DE ENVIO (RESPOSTA PERDIDA)', true);

select pg_temp.guarde('total_antes', to_jsonb((select count(*) from public.agendamentos)));
select pg_temp.guarde('a1b', pg_temp.aceita('repetir a mesma chave devolve o agendamento', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_b'), pg_temp.lido('k1'), '00900000801', pg_temp.momento(20, '14:00'))));
select pg_temp.confere('... o mesmo agendamento, com um código novo',
  (pg_temp.lido('a1b')::jsonb ->> 'id') = (pg_temp.lido('a1')::jsonb ->> 'id')
  and (pg_temp.lido('a1b')::jsonb ->> 'codigo') ~ '^[0-9a-f]{64}$'
  and (pg_temp.lido('a1b')::jsonb ->> 'codigo') <> (pg_temp.lido('a1')::jsonb ->> 'codigo'));
select pg_temp.confere('... sem criar outro agendamento nem outro envio',
  (select count(*) from public.agendamentos) = pg_temp.lido('total_antes')::bigint
  and (select count(*) from privado.envios_da_vitrine) = 1);
select pg_temp.igual('o código antigo deixa de abrir o agendamento', 'anon', null,
  format($c$select to_jsonb(jsonb_array_length(public.meus_agendamentos(array[%L])))$c$, pg_temp.lido('a1')::jsonb ->> 'codigo'), '0');
select pg_temp.igual('o código novo abre', 'anon', null,
  format($c$select to_jsonb(jsonb_array_length(public.meus_agendamentos(array[%L])))$c$, pg_temp.lido('a1b')::jsonb ->> 'codigo'), '1');
select pg_temp.recusa('a mesma chave com outro celular é recusada', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k1'), '00900000803', pg_temp.momento(20, '14:00')), 'pedido_invalido');
select pg_temp.recusa('a mesma chave com outro horário é recusada', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k1'), '00900000801', pg_temp.momento(20, '15:00')), 'pedido_invalido');
select pg_temp.recusa('chave fora do formato é recusada', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), 'chave-curta', '00900000801', pg_temp.momento(20, '15:00')), 'pedido_invalido');
select pg_temp.recusa('chave em maiúsculas é recusada', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), upper(pg_temp.lido('k2')), '00900000801', pg_temp.momento(20, '15:00')), 'pedido_invalido');
select pg_temp.recusa('conexão fora do formato é recusada', 'service_role', null,
  pg_temp.agendar('192.168.0.1', pg_temp.lido('k2'), '00900000801', pg_temp.momento(20, '15:00')), 'pedido_invalido');
select pg_temp.recusa('salão que não existe', 'service_role', null,
  replace(pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k2'), '00900000801', pg_temp.momento(20, '15:00')), 'salao-exemplo', 'salao-que-nao-existe'),
  'salao_nao_encontrado');
update privado.envios_da_vitrine set criado_em = now() - interval '31 minutes'
where chave_hash = extensions.digest(pg_temp.lido('k1'), 'sha256');
select pg_temp.recusa('depois de 30 minutos a chave não vale mais', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k1'), '00900000801', pg_temp.momento(20, '14:00')), 'pedido_invalido');

select pg_temp.recusa('horário ocupado é recusado', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k2'), '00900000804', pg_temp.momento(20, '14:00')), 'horario_ocupado');
select pg_temp.confere('... e a recusa não gasta a chave nem conta como envio',
  not exists (select 1 from privado.envios_da_vitrine e where e.chave_hash = extensions.digest(pg_temp.lido('k2'), 'sha256')));
select pg_temp.guarde('a2', pg_temp.aceita('a mesma chave serve para tentar outro horário depois da recusa', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k2'), '00900000804', pg_temp.momento(20, '15:00'))));
select pg_temp.aceita('o cliente cancela pelo código', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, %L)$c$, pg_temp.lido('a2')::jsonb ->> 'id', pg_temp.lido('a2')::jsonb ->> 'codigo'));
select pg_temp.recusa('repetir a chave de um agendamento cancelado é recusado', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.lido('k2'), '00900000804', pg_temp.momento(20, '15:00')), 'pedido_invalido');


select pg_temp.confere('--- LIMITE POR CONEXÃO', true);

delete from privado.envios_da_vitrine;
select pg_temp.semear('agendamento', pg_temp.lido('ip_a'), 49);
select pg_temp.aceita('o 50º agendamento da mesma conexão na hora passa', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.chave(), '00900000811', pg_temp.momento(21, '14:00')));
select pg_temp.recusa('o 51º da mesma conexão é recusado', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.chave(), '00900000812', pg_temp.momento(21, '14:30')), 'muitos_pedidos');
select pg_temp.aceita('outra conexão passa', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_b'), pg_temp.chave(), '00900000812', pg_temp.momento(21, '14:30')));
select pg_temp.aceita('sem conexão conhecida passa (o fusível do salão continua valendo)', 'service_role', null,
  pg_temp.agendar(null, pg_temp.chave(), '00900000813', pg_temp.momento(21, '15:00')));
select pg_temp.confere('... e fica guardado sem conexão',
  exists (select 1 from privado.envios_da_vitrine e where e.telefone = '00900000813' and e.ip_hash is null));
update privado.envios_da_vitrine set criado_em = now() - interval '61 minutes' where ip_hash = decode(pg_temp.lido('ip_a'), 'hex');
select pg_temp.aceita('uma hora depois, a mesma conexão volta a agendar', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.chave(), '00900000814', pg_temp.momento(21, '15:30')));

select pg_temp.semear('espera', pg_temp.lido('ip_c'), 10);
select pg_temp.recusa('a 11ª entrada na lista de espera da mesma conexão na hora é recusada', 'service_role', null,
  pg_temp.esperar(pg_temp.lido('ip_c'), '00900000821', pg_temp.dia_de_trabalho(22)), 'muitos_pedidos');
select pg_temp.aceita('outra conexão entra na lista', 'service_role', null,
  pg_temp.esperar(pg_temp.lido('ip_b'), '00900000821', pg_temp.dia_de_trabalho(22)));
select pg_temp.confere('... e a entrada conta como envio de espera',
  exists (select 1 from privado.envios_da_vitrine e where e.tipo = 'espera' and e.telefone = '00900000821' and e.ip_hash = decode(pg_temp.lido('ip_b'), 'hex')));
select pg_temp.aceita('a lista de espera não pesa no limite de agendamentos', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_c'), pg_temp.chave(), '00900000822', pg_temp.momento(21, '16:00')));
select pg_temp.recusa('a lista de espera continua com as regras dela', 'service_role', null,
  pg_temp.esperar(pg_temp.lido('ip_b'), '123', pg_temp.dia_de_trabalho(22)), 'telefone_invalido');


select pg_temp.confere('--- FUSÍVEL DO SALÃO', true);

delete from privado.envios_da_vitrine;
select pg_temp.semear('agendamento', repeat('d', 64), 99);
select pg_temp.aceita('o 100º agendamento pelo app na hora passa', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_a'), pg_temp.chave(), '00900000831', pg_temp.momento(23, '14:00')));
select pg_temp.recusa('o 101º é recusado, de qualquer conexão', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_b'), pg_temp.chave(), '00900000832', pg_temp.momento(23, '14:30')), 'agenda_movimentada');
select pg_temp.recusa('... e também sem conexão conhecida', 'service_role', null,
  pg_temp.agendar(null, pg_temp.chave(), '00900000832', pg_temp.momento(23, '14:30')), 'agenda_movimentada');
select pg_temp.aceita('a lista de espera não tem fusível', 'service_role', null,
  pg_temp.esperar(pg_temp.lido('ip_b'), '00900000833', pg_temp.dia_de_trabalho(23)));
select pg_temp.aceita('o balcão não passa pelo fusível', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Cliente Balcao Exemplo'))$c$, pg_temp.momento(23, '15:00')));
update privado.envios_da_vitrine set criado_em = now() - interval '61 minutes';
select pg_temp.aceita('uma hora depois, o salão volta a receber pelo app', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_b'), pg_temp.chave(), '00900000832', pg_temp.momento(23, '14:30')));


select pg_temp.confere('--- LIMPEZA', true);

select pg_temp.semear('agendamento', pg_temp.lido('ip_c'), 3, interval '25 hours');
select pg_temp.semear('espera', pg_temp.lido('ip_c'), 2, interval '2 days');
select pg_temp.aceita('um envio novo', 'service_role', null,
  pg_temp.agendar(pg_temp.lido('ip_c'), pg_temp.chave(), '00900000841', pg_temp.momento(24, '14:00')));
select pg_temp.confere('... apaga os registros com mais de 1 dia',
  not exists (select 1 from privado.envios_da_vitrine e where e.criado_em < now() - interval '1 day'));
delete from public.agendamentos a where a.id in (
  select e.agendamento_id from privado.envios_da_vitrine e where e.telefone = '00900000841');
select pg_temp.confere('apagar o agendamento apaga o envio junto (on delete cascade)',
  not exists (select 1 from privado.envios_da_vitrine e where e.telefone = '00900000841'));


select pg_temp.confere('--- SEGURANÇA', true);

select pg_temp.confere('RLS ligado e ninguém da API lê a tabela de envios',
  (select c.relrowsecurity from pg_class c where c.oid = 'privado.envios_da_vitrine'::regclass)
  and not has_table_privilege('anon', 'privado.envios_da_vitrine', 'select, insert, update, delete')
  and not has_table_privilege('authenticated', 'privado.envios_da_vitrine', 'select, insert, update, delete')
  and not has_table_privilege('service_role', 'privado.envios_da_vitrine', 'select, insert, update, delete'));
select pg_temp.confere('agendar e esperar pela vitrine só para a service_role',
  has_function_privilege('service_role', 'public.agendar_pela_vitrine(text, text, text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute')
  and has_function_privilege('service_role', 'public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])', 'execute')
  and has_function_privilege('service_role', 'public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute')
  and has_function_privilege('service_role', 'public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text)', 'execute')
  and not has_function_privilege('anon', 'public.agendar_pela_vitrine(text, text, text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.esperar_pela_vitrine(text, text, jsonb, bigint, date, text, text, text, text, text, text, text[])', 'execute')
  and not has_function_privilege('anon', 'public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.criar_agendamento(text, jsonb, bigint, timestamptz, text, text, text, text)', 'execute')
  and not has_function_privilege('anon', 'public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text)', 'execute'));
select pg_temp.confere('a função dos limites não é liberada para ninguém',
  not has_function_privilege('anon', 'privado.conferir_limites_da_vitrine(uuid, text, bytea)', 'execute')
  and not has_function_privilege('authenticated', 'privado.conferir_limites_da_vitrine(uuid, text, bytea)', 'execute')
  and not has_function_privilege('service_role', 'privado.conferir_limites_da_vitrine(uuid, text, bytea)', 'execute'));
select pg_temp.confere('as 3 funções novas são security definer com search_path vazio',
  (select count(*) = 3 and bool_and(p.prosecdef and p.proconfig = array['search_path=""'])
   from pg_proc p where p.proname in ('agendar_pela_vitrine', 'esperar_pela_vitrine', 'conferir_limites_da_vitrine')));
select pg_temp.confere('as outras funções do visitante continuam liberadas',
  has_function_privilege('anon', 'public.vitrine(text)', 'execute')
  and has_function_privilege('anon', 'public.meus_agendamentos(text[])', 'execute')
  and has_function_privilege('anon', 'public.cancelar_agendamento(bigint, text)', 'execute')
  and has_function_privilege('anon', 'public.minhas_esperas(text[])', 'execute'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
