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

insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000002', 'ana@exemplo.com');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002' where id = 2;

create function pg_temp.pix(p_cobranca text, p_sinal numeric, p_ativo boolean default true) returns void
language plpgsql as $$
begin
  perform pg_temp.aceita('dono salva o Pix (' || p_cobranca || coalesce(' ' || p_sinal, '') || case when p_ativo then '' else ', desligado' end || ')',
    'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
    $c$select to_jsonb(public.salvar_pix(%L, 'aleatoria', '123E4567-E12B-12D1-A456-426655440000', 'Salão  Exemplo', 'Cidade Exemplo', %L, %L))$c$,
    p_ativo, p_cobranca, p_sinal));
end;
$$;

create function pg_temp.reservar(p_chave text, p_itens text, p_profissional integer, p_passos integer, p_hora time, p_telefone text, p_forma text default 'pix') returns jsonb
language plpgsql as $$
declare
  r jsonb;
begin
  r := pg_temp.rodar('service_role', null, format(
    $c$select public.criar_agendamento('salao-exemplo', %L, %s, %L, 'Pessoa Exemplo', %L, null, %L)$c$,
    p_itens, p_profissional, pg_temp.momento(p_passos, p_hora), p_telefone, p_forma));
  if (r ->> 'ok')::boolean then
    perform pg_temp.guarde(p_chave, r -> 'resultado');
  end if;
  return r;
end;
$$;

create function pg_temp.balcao(p_itens text, p_passos integer, p_hora time, p_nome text) returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001', format(
    $c$select to_jsonb(public.salao_criar_agendamento(%L, 1, %L, null, %L, null, null, 'pix'))$c$,
    p_itens, pg_temp.momento(p_passos, p_hora), p_nome))
$$;

create function pg_temp.valor_pix(p_id text) returns numeric
language sql as $$
  select a.valor_pix from public.agendamentos a where a.id = p_id::bigint
$$;


select pg_temp.confere('salvar_pix e marcar_pix_pago só para quem entrou',
  not has_function_privilege('anon', 'public.salvar_pix(boolean, text, text, text, text, text, numeric)', 'execute')
  and not has_function_privilege('anon', 'public.marcar_pix_pago(bigint, boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.salvar_pix(boolean, text, text, text, text, text, numeric)', 'execute')
  and has_function_privilege('authenticated', 'public.marcar_pix_pago(bigint, boolean)', 'execute'));
select pg_temp.confere('funções novas do privado fechadas para todos',
  (select bool_and(not has_function_privilege(r, f, 'execute'))
   from unnest(array['anon', 'authenticated']) r,
        unnest(array['privado.cpf_valido(text)', 'privado.cnpj_valido(text)', 'privado.chave_pix(text, text)', 'privado.valor_do_pix(bigint)']) f));
select pg_temp.confere('valor_do_pix, salvar_pix e marcar_pix_pago com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 3 from pg_proc p
   where (p.pronamespace = 'privado'::regnamespace and p.proname = 'valor_do_pix')
      or (p.pronamespace = 'public'::regnamespace and p.proname in ('salvar_pix', 'marcar_pix_pago'))));
select pg_temp.recusa('dono não liga o Pix direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.salao set pix_ativo = true$c$, 'permission denied');
select pg_temp.recusa('dono não troca a chave direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.salao set pix_chave = 'outra@exemplo.com'$c$, 'permission denied');
select pg_temp.recusa('o banco não aceita Pix ligado sem chave', 'postgres', null,
  $c$update public.salao set pix_ativo = true$c$, 'pix_completo');
select pg_temp.recusa('o banco não aceita sinal em porcentagem quebrada', 'postgres', null,
  $c$update public.salao set pix_cobranca = 'porcentagem', pix_sinal = 30.5$c$, 'pix_sinal_da_cobranca');

select pg_temp.confere('chave aleatória fica em minúsculas',
  privado.chave_pix('aleatoria', ' 123E4567-E12B-12D1-A456-426655440000 ') = '123e4567-e12b-12d1-a456-426655440000');
select pg_temp.confere('celular com máscara vira +55 com DDD',
  privado.chave_pix('celular', '(00) 90000-0000') = '+5500900000000');
select pg_temp.confere('celular com +55 também',
  privado.chave_pix('celular', '+55 00 90000-0000') = '+5500900000000');
select pg_temp.confere('e-mail fica em minúsculas',
  privado.chave_pix('email', ' Pix@Exemplo.com ') = 'pix@exemplo.com');
select pg_temp.confere('CPF com pontos vira só números',
  privado.chave_pix('cpf', '000.000.001-91') = '00000000191');
select pg_temp.confere('CNPJ com letras (exemplo da Receita)',
  privado.chave_pix('cnpj', '12.abc.345/01de-35') = '12ABC34501DE35');

select pg_temp.recusa('chave aleatória curta', 'postgres', null,
  $c$select to_jsonb(privado.chave_pix('aleatoria', '123e4567-e12b-12d1-a456'))$c$, 'chave_pix_invalida');
select pg_temp.recusa('telefone fixo não é chave de celular', 'postgres', null,
  $c$select to_jsonb(privado.chave_pix('celular', '0030000000'))$c$, 'chave_pix_invalida');
select pg_temp.recusa('celular com letras', 'postgres', null,
  $c$select to_jsonb(privado.chave_pix('celular', '00 90000-000a0'))$c$, 'chave_pix_invalida');
select pg_temp.recusa('e-mail sem arroba', 'postgres', null,
  $c$select to_jsonb(privado.chave_pix('email', 'pix.exemplo.com'))$c$, 'chave_pix_invalida');
select pg_temp.recusa('CPF com dígito errado', 'postgres', null,
  $c$select to_jsonb(privado.chave_pix('cpf', '000.000.001-92'))$c$, 'chave_pix_invalida');
select pg_temp.recusa('CPF com todos os números iguais', 'postgres', null,
  $c$select to_jsonb(privado.chave_pix('cpf', '111.111.111-11'))$c$, 'chave_pix_invalida');
select pg_temp.recusa('CNPJ com dígito errado', 'postgres', null,
  $c$select to_jsonb(privado.chave_pix('cnpj', '11.222.333/0001-82'))$c$, 'chave_pix_invalida');

select pg_temp.recusa('visitante não salva o Pix', 'anon', null,
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo', 'inteiro', null))$c$, 'permission denied');
select pg_temp.recusa('Ana não salva o Pix', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo', 'inteiro', null))$c$, 'sem_permissao');
select pg_temp.recusa('ligar sem chave', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', '', 'Salão Exemplo', 'Cidade Exemplo', 'inteiro', null))$c$, 'chave_pix_invalida');
select pg_temp.recusa('tipo de chave desconhecido', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'rg', '123', 'Salão Exemplo', 'Cidade Exemplo', 'inteiro', null))$c$, 'chave_pix_invalida');
select pg_temp.recusa('ligar sem nome', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', '  ', 'Cidade Exemplo', 'inteiro', null))$c$, 'nome_pix_invalido');
select pg_temp.recusa('nome com mais de 25 letras', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo de Cortes e Cor', 'Cidade Exemplo', 'inteiro', null))$c$, 'nome_pix_invalido');
select pg_temp.recusa('ligar sem cidade', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', null, 'inteiro', null))$c$, 'cidade_pix_invalida');
select pg_temp.recusa('cidade com mais de 15 letras', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo Grande', 'inteiro', null))$c$, 'cidade_pix_invalida');
select pg_temp.recusa('sinal fixo de zero', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo', 'fixo', 0))$c$, 'sinal_invalido');
select pg_temp.recusa('sinal fixo vazio', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo', 'fixo', null))$c$, 'sinal_invalido');
select pg_temp.recusa('porcentagem quebrada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo', 'porcentagem', 30.5))$c$, 'sinal_invalido');
select pg_temp.recusa('porcentagem acima de 100', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo', 'porcentagem', 101))$c$, 'sinal_invalido');
select pg_temp.recusa('forma de cobrança desconhecida', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salvar_pix(true, 'email', 'pix@exemplo.com', 'Salão Exemplo', 'Cidade Exemplo', 'metade', null))$c$, 'pedido_invalido');
select pg_temp.igual('nada foi salvo pelas tentativas recusadas', 'postgres', null,
  $c$select to_jsonb(s.pix_ativo or s.pix_chave is not null) from public.salao s where s.slug = 'salao-exemplo'$c$, 'false');

select pg_temp.igual('vitrine com o Pix desligado não traz a cobrança', 'anon', null,
  $c$select public.vitrine('salao-exemplo') -> 'salao' -> 'pix_cobranca'$c$, 'null');

select pg_temp.pix('porcentagem', 30);
select pg_temp.igual('o Pix fica salvo arrumado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select jsonb_build_object('ativo', s.pix_ativo, 'tipo', s.pix_tipo_chave, 'chave', s.pix_chave, 'nome', s.pix_nome,
    'cidade', s.pix_cidade, 'cobranca', s.pix_cobranca, 'sinal', s.pix_sinal) from public.salao s$c$,
  '{"ativo": true, "tipo": "aleatoria", "chave": "123e4567-e12b-12d1-a456-426655440000", "nome": "Salão Exemplo", "cidade": "Cidade Exemplo", "cobranca": "porcentagem", "sinal": 30}');
select pg_temp.igual('vitrine traz a forma de cobrança', 'anon', null,
  $c$select (public.vitrine('salao-exemplo') -> 'salao') - array['id', 'nome', 'descricao', 'foto_capa_url', 'endereco', 'telefone', 'whatsapp', 'intervalo_minutos', 'antecedencia_minima_minutos', 'cancelamento_minimo_minutos', 'prazo_para_agendar_dias', 'fuso_horario', 'lista_de_espera', 'aceita_agendamentos']$c$,
  '{"pix_ativo": true, "pix_cobranca": "porcentagem", "pix_sinal": 30}');
select pg_temp.confere('vitrine nunca traz a chave, o nome nem a cidade do Pix',
  (select v::text not like '%123e4567%' and not (v -> 'salao') ?| array['pix_chave', 'pix_tipo_chave', 'pix_nome', 'pix_cidade']
   from public.vitrine('salao-exemplo') v));

select pg_temp.confere('porcentagem: 30% de um corte feminino de 80 = 24 no Pix',
  (pg_temp.reservar('p30', '[{"servico_id": 2}]', 1, 10, '09:00', '00900000101') #>> '{resultado,valor_pix}')::numeric = 24);
select pg_temp.igual('quem agendou com Pix recebe a chave, o nome e a cidade', 'postgres', null,
  $c$select (select valor -> 'pix' from pg_temp.guardado where chave = 'p30')$c$,
  '{"chave": "123e4567-e12b-12d1-a456-426655440000", "nome": "Salão Exemplo", "cidade": "Cidade Exemplo"}');
select pg_temp.confere('o valor do Pix fica gravado no agendamento',
  pg_temp.valor_pix((select valor ->> 'id' from pg_temp.guardado where chave = 'p30')) = 24);
select pg_temp.pix('porcentagem', 1);
select pg_temp.confere('porcentagem pequena não fica abaixo de R$ 1,00',
  (pg_temp.reservar('p1', '[{"servico_id": 3}]', 1, 10, '10:00', '00900000102') #>> '{resultado,valor_pix}')::numeric = 1);
select pg_temp.recusa('porcentagem com serviço sob consulta: sem Pix', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 5}]', 1, %L, 'Pessoa Exemplo', '00900000103', null, 'pix')$c$,
  pg_temp.momento(11, '13:00')), 'forma_de_pagamento_invalida');
select pg_temp.confere('a recusa não deixa cliente nem agendamento',
  not exists (select 1 from public.clientes c where c.telefone = '00900000103'));

select pg_temp.pix('inteiro', null);
select pg_temp.confere('valor inteiro: corte masculino de 45 = 45 no Pix',
  (pg_temp.reservar('inteiro', '[{"servico_id": 1}]', 1, 10, '10:30', '00900000104') #>> '{resultado,valor_pix}')::numeric = 45);
select pg_temp.pix('fixo', 20);
select pg_temp.confere('o valor gravado não muda quando o dono muda a cobrança',
  pg_temp.valor_pix((select valor ->> 'id' from pg_temp.guardado where chave = 'inteiro')) = 45);
select pg_temp.confere('sinal fixo: R$ 20 num corte infantil de 35',
  (pg_temp.reservar('fixo', '[{"servico_id": 3}]', 1, 10, '11:00', '00900000105') #>> '{resultado,valor_pix}')::numeric = 20);
select pg_temp.confere('sinal fixo com serviço sob consulta: aceito',
  (pg_temp.reservar('consulta', '[{"servico_id": 5}]', 1, 11, '13:00', '00900000106') #>> '{resultado,valor_pix}')::numeric = 20);
select pg_temp.pix('fixo', 50);
select pg_temp.confere('sinal fixo maior que o serviço: cobra só o serviço',
  (pg_temp.reservar('teto', '[{"servico_id": 3}]', 1, 11, '09:00', '00900000107') #>> '{resultado,valor_pix}')::numeric = 35);
select pg_temp.igual('pagar no salão não tem valor de Pix nem chave', 'postgres', null,
  format($c$select jsonb_build_object('valor_pix', r -> 'valor_pix', 'pix', r -> 'pix') from (select (%L::jsonb) -> 'resultado' r) x$c$,
    pg_temp.reservar('salao', '[{"servico_id": 1}]', 1, 11, '10:00', '00900000108', 'salao')),
  '{"valor_pix": null, "pix": null}');

select pg_temp.igual('Meus agendamentos traz o Pix a pagar', 'anon', null,
  format($c$select public.meus_agendamentos(array[%L]) -> 0 -> 'pix' -> 'chave'$c$,
    (select valor ->> 'codigo' from pg_temp.guardado where chave = 'p30')),
  '"123e4567-e12b-12d1-a456-426655440000"');

select pg_temp.recusa('visitante não marca Pix como pago', 'anon', null,
  format($c$select to_jsonb(public.marcar_pix_pago(%s, true))$c$, (select valor ->> 'id' from pg_temp.guardado where chave = 'p30')),
  'permission denied');
select pg_temp.recusa('Ana não marca Pix como pago', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.marcar_pix_pago(%s, true))$c$, (select valor ->> 'id' from pg_temp.guardado where chave = 'p30')),
  'sem_permissao');
select pg_temp.recusa('pagamento no salão não é marcado por aqui', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.marcar_pix_pago(%s, true))$c$, (select valor ->> 'id' from pg_temp.guardado where chave = 'salao')),
  'nao_encontrado');
select pg_temp.recusa('agendamento que não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.marcar_pix_pago(999999, true))$c$, 'nao_encontrado');
select pg_temp.recusa('pago vazio', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.marcar_pix_pago(%s, null))$c$, (select valor ->> 'id' from pg_temp.guardado where chave = 'p30')),
  'pedido_invalido');
select pg_temp.aceita('dono marca o Pix como pago', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.marcar_pix_pago(%s, true))$c$, (select valor ->> 'id' from pg_temp.guardado where chave = 'p30')));
select pg_temp.igual('depois de pago, Meus agendamentos não mostra mais a chave', 'anon', null,
  format($c$select jsonb_build_object('pago', a -> 'pago', 'pix', a -> 'pix') from (select public.meus_agendamentos(array[%L]) -> 0 a) x$c$,
    (select valor ->> 'codigo' from pg_temp.guardado where chave = 'p30')),
  '{"pago": true, "pix": null}');
select pg_temp.aceita('dono desfaz o pago', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.marcar_pix_pago(%s, false))$c$, (select valor ->> 'id' from pg_temp.guardado where chave = 'p30')));
select pg_temp.confere('desfeito, volta a ficar a pagar',
  not (select a.pago from public.agendamentos a where a.id = (select (valor ->> 'id')::bigint from pg_temp.guardado where chave = 'p30')));
select pg_temp.aceita('cliente cancela o agendamento do Pix', 'anon', null,
  format($c$select public.cancelar_agendamento(%s, %L)$c$,
    (select valor ->> 'id' from pg_temp.guardado where chave = 'fixo'), (select valor ->> 'codigo' from pg_temp.guardado where chave = 'fixo')));
select pg_temp.igual('cancelado, Meus agendamentos não mostra mais a chave', 'anon', null,
  format($c$select public.meus_agendamentos(array[%L]) -> 0 -> 'pix'$c$, (select valor ->> 'codigo' from pg_temp.guardado where chave = 'fixo')),
  'null');

update public.profissional_servicos set preco = 100 where profissional_id = 2 and servico_id = 2;
select pg_temp.pix('porcentagem', 30);
select pg_temp.confere('remarcar com a Ana, que cobra 100, recalcula o Pix ainda não pago',
  (pg_temp.rodar('anon', null, format($c$select public.remarcar_agendamento(%s, %L, %L, 2)$c$,
    (select valor ->> 'id' from pg_temp.guardado where chave = 'p30'), (select valor ->> 'codigo' from pg_temp.guardado where chave = 'p30'),
    pg_temp.momento(12, '09:00'))) #>> '{resultado,valor_pix}')::numeric = 30);
select pg_temp.confere('outro Pix de 24 para remarcar depois de pago',
  (pg_temp.reservar('pago', '[{"servico_id": 2}]', 1, 12, '13:00', '00900000109') #>> '{resultado,valor_pix}')::numeric = 24);
select pg_temp.aceita('dono marca esse Pix como pago', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.marcar_pix_pago(%s, true))$c$, (select valor ->> 'id' from pg_temp.guardado where chave = 'pago')));
select pg_temp.confere('remarcar com a Ana um Pix já pago não muda o valor',
  (pg_temp.rodar('anon', null, format($c$select public.remarcar_agendamento(%s, %L, %L, 2)$c$,
    (select valor ->> 'id' from pg_temp.guardado where chave = 'pago'), (select valor ->> 'codigo' from pg_temp.guardado where chave = 'pago'),
    pg_temp.momento(12, '15:00'))) #>> '{resultado,valor_pix}')::numeric = 24);
select pg_temp.pix('fixo', 10);
select pg_temp.confere('remarcar com o mesmo profissional mantém o valor combinado',
  (pg_temp.rodar('anon', null, format($c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$,
    (select valor ->> 'id' from pg_temp.guardado where chave = 'inteiro'), (select valor ->> 'codigo' from pg_temp.guardado where chave = 'inteiro'),
    pg_temp.momento(13, '09:00'))) #>> '{resultado,valor_pix}')::numeric = 45);

select pg_temp.confere('balcão: sinal fixo sem serviço',
  pg_temp.valor_pix(pg_temp.balcao('[]', 13, '10:00', 'Cliente Balcão') #>> '{resultado}') = 10);
select pg_temp.pix('porcentagem', 30);
select pg_temp.recusa('balcão: porcentagem sem serviço não tem Pix', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Outro Cliente', null, null, 'pix'))$c$,
    pg_temp.momento(13, '11:00')), 'forma_de_pagamento_invalida');
select pg_temp.confere('balcão: porcentagem com serviço',
  pg_temp.valor_pix(pg_temp.balcao('[{"servico_id": 2}]', 13, '13:00', 'Cliente Balcão') #>> '{resultado}') = 24);
select pg_temp.pix('porcentagem', 30, false);
select pg_temp.recusa('balcão: Pix desligado é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, %L, null, 'Outro Cliente', null, null, 'pix'))$c$,
    pg_temp.momento(13, '15:00')), 'forma_de_pagamento_invalida');
select pg_temp.recusa('vitrine: Pix desligado é recusado', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Pessoa Exemplo', '00900000110', null, 'pix')$c$,
  pg_temp.momento(13, '16:00')), 'forma_de_pagamento_invalida');
select pg_temp.igual('desligar guarda a chave para ligar de novo', 'postgres', null,
  $c$select jsonb_build_object('ativo', s.pix_ativo, 'chave', s.pix_chave) from public.salao s where s.slug = 'salao-exemplo'$c$,
  '{"ativo": false, "chave": "123e4567-e12b-12d1-a456-426655440000"}');
select pg_temp.confere('quem já agendou com Pix continua vendo a chave com o Pix desligado',
  (select public.meus_agendamentos(array[(select valor ->> 'codigo' from pg_temp.guardado where chave = 'inteiro')]) -> 0 -> 'pix' ->> 'chave')
  = '123e4567-e12b-12d1-a456-426655440000');


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
