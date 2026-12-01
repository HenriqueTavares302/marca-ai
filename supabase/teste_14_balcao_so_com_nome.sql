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

insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo) values
  ('00000000-0000-4000-8000-000000000001', 1, pg_temp.momento(5, '10:00'), pg_temp.momento(5, '11:00'), 'Curso');

create temp table vistos (id text primary key);

create function pg_temp.avisos() returns text
language plpgsql as $$
declare
  v_tipos text;
begin
  select string_agg(m.payload ->> 'tipo', ',' order by m.payload ->> 'tipo') into v_tipos
  from realtime.messages m
  where m.topic = 'salao:00000000-0000-4000-8000-000000000001' and m.id::text not in (select v.id from pg_temp.vistos v);
  insert into pg_temp.vistos select m.id::text from realtime.messages m on conflict do nothing;
  perform set_config('marca_aviso.' || t, '', true)
  from unnest(array['agendamentos', 'bloqueios', 'horarios', 'clientes', 'servicos', 'equipe', 'salao']) t;
  return coalesce(v_tipos, '');
end;
$$;

select pg_temp.avisos();


select pg_temp.confere('--- ESTRUTURA', true);

select pg_temp.confere('coluna clientes.removido_em (timestamptz, vazia por padrão)',
  exists (select 1 from information_schema.columns c
          where c.table_schema = 'public' and c.table_name = 'clientes' and c.column_name = 'removido_em'
            and c.data_type = 'timestamp with time zone' and c.is_nullable = 'YES' and c.column_default is null));
select pg_temp.confere('a equipe lê removido_em e não grava pela API',
  has_column_privilege('authenticated', 'public.clientes', 'removido_em', 'select')
  and not has_column_privilege('authenticated', 'public.clientes', 'removido_em', 'update')
  and not has_column_privilege('authenticated', 'public.clientes', 'removido_em', 'insert')
  and not has_column_privilege('anon', 'public.clientes', 'removido_em', 'select'));
select pg_temp.confere('os clientes do 02 não estão marcados como removidos',
  not exists (select 1 from public.clientes where id between 1 and 8 and removido_em is not null));
select pg_temp.confere('salao_criar_agendamento existe uma vez só, com p_duracao_min',
  (select count(*) = 1 and bool_and(pg_get_function_identity_arguments(p.oid) like '%p_duracao_min integer')
   from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'salao_criar_agendamento'));
select pg_temp.confere('salao_criar_agendamento é security definer com search_path vazio, só para authenticated',
  (select p.prosecdef and p.proconfig = array['search_path=""']
     and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')
     and not exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0)
   from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'salao_criar_agendamento'));
select pg_temp.confere('remover_dados_do_cliente continua security definer com search_path vazio',
  (select p.prosecdef and p.proconfig = array['search_path=""'] from pg_proc p where p.oid = 'public.remover_dados_do_cliente(bigint)'::regprocedure));


select pg_temp.confere('--- BALCÃO SÓ COM O NOME, SEM SERVIÇO', true);

select pg_temp.guarde('maria', pg_temp.aceita('dono marca sem serviço para cliente novo só com o nome', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, '  Maria   Teste  '))$c$, pg_temp.momento(3, '10:00'))));
select pg_temp.confere('... ocupa o intervalo do salão (30 min), sem itens e com valor vazio (a combinar)',
  (select a.fim - a.inicio = interval '30 minutes' and a.valor_total is null and a.profissional_id = 1 and a.status = 'agendado'
     and not exists (select 1 from public.agendamento_servicos i where i.agendamento_id = a.id)
   from public.agendamentos a where a.id = pg_temp.lido('maria')::bigint));
select pg_temp.confere('... e cria o cliente só com o nome (espaços arrumados), sem celular, cadastrado pelo Roberto',
  (select c.nome = 'Maria Teste' and c.telefone is null and c.removido_em is null and c.criado_por_profissional_id = 1
   from public.agendamentos a join public.clientes c on c.id = a.cliente_id where a.id = pg_temp.lido('maria')::bigint));
select pg_temp.confere('marcar avisa "agendamentos" no canal do salão', pg_temp.avisos() = 'agendamentos');
select pg_temp.guarde('uma_hora', pg_temp.aceita('sem serviço com duração de 1h', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, 3, null, null, null, 'salao', 60))$c$, pg_temp.momento(3, '14:00'))));
select pg_temp.confere('... ocupa 1h e usa o cliente escolhido (Patrícia)',
  (select a.fim - a.inicio = interval '60 minutes' and a.cliente_id = 3 from public.agendamentos a where a.id = pg_temp.lido('uma_hora')::bigint));
select pg_temp.aceita('sem serviço fora do expediente (21h) é aceito pelo balcão', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, 4))$c$, pg_temp.momento(3, '21:00')));
select pg_temp.recusa('sem serviço em cima de outro atendimento', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, 4))$c$, pg_temp.momento(3, '10:15')), 'horario_ocupado');
select pg_temp.recusa('sem serviço dentro de um bloqueio', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, 4))$c$, pg_temp.momento(5, '10:30')), 'horario_bloqueado');
select pg_temp.recusa('sem serviço no passado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, now() - interval '2 hours', 4))$c$, 'ja_passou');
select pg_temp.recusa('sem serviço a mais de 1 ano', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, now() + interval '400 days', 4))$c$, 'muito_distante');
select pg_temp.recusa('duração de 3 min', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, 4, null, null, null, 'salao', 3))$c$, pg_temp.momento(6, '09:00')), 'horario_invalido');
select pg_temp.recusa('duração de 721 min', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, 4, null, null, null, 'salao', 721))$c$, pg_temp.momento(6, '09:00')), 'horario_invalido');
select pg_temp.recusa('nome com uma letra', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'A'))$c$, pg_temp.momento(6, '09:00')), 'nome_invalido');
select pg_temp.recusa('nome em branco', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, '   '))$c$, pg_temp.momento(6, '09:00')), 'nome_invalido');
select pg_temp.recusa('celular informado continua validado', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Pessoa Nova', '123'))$c$, pg_temp.momento(6, '09:00')), 'telefone_invalido');
select pg_temp.guarde('rafael', pg_temp.aceita('celular de um cliente que já existe usa o cadastro dele', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Outro Nome', '00900000004'))$c$, pg_temp.momento(6, '09:00'))));
select pg_temp.confere('... é o Rafael, e o nome dele não muda',
  (select a.cliente_id = 4 and c.nome = 'Rafael Oliveira' from public.agendamentos a join public.clientes c on c.id = a.cliente_id
   where a.id = pg_temp.lido('rafael')::bigint));
select pg_temp.aceita('outro cliente novo com o mesmo nome e sem celular é outro cadastro (a tela é que pergunta)', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Maria Teste'))$c$, pg_temp.momento(6, '10:00')));
select pg_temp.confere('... são dois cadastros "Maria Teste" sem celular',
  (select count(*) = 2 from public.clientes where nome = 'Maria Teste' and telefone is null));
select pg_temp.confere('as recusas não criaram cliente',
  not exists (select 1 from public.clientes where nome in ('A', 'Pessoa Nova')));
select pg_temp.aceita('Ana marca sem serviço para ela', 'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 2, %L, null, 'Cliente da Ana'))$c$, pg_temp.momento(3, '09:00')));
select pg_temp.recusa('Ana não marca sem serviço para o Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Cliente da Ana'))$c$, pg_temp.momento(6, '11:00')), 'sem_permissao');
select pg_temp.recusa('visitante não chama a função do balcão', 'anon', null, format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, null, 'Visitante'))$c$, pg_temp.momento(6, '11:00')), 'permission denied');

insert into public.profissionais (salao_id, nome, telefone, papel, ativo)
values ('00000000-0000-4000-8000-000000000001', 'Carla Dias', '00900000012', 'profissional', false);
select pg_temp.guarde('carla', to_jsonb(id)) from public.profissionais where nome = 'Carla Dias';
select pg_temp.recusa('sem serviço para a Carla desativada: mesmo erro do caminho com serviço', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', %s, %L, 4))$c$, pg_temp.lido('carla'), pg_temp.momento(6, '11:00')), 'profissional_invalido');
select pg_temp.recusa('... e o caminho com serviço dá o mesmo erro', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', %s, %L, 4))$c$, pg_temp.lido('carla'), pg_temp.momento(6, '11:00')), 'profissional_invalido');
select pg_temp.recusa('sem serviço para a Carla desativada num horário passado: continua profissional_invalido', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', %s, now() - interval '2 hours', 4))$c$, pg_temp.lido('carla')), 'profissional_invalido');
select pg_temp.recusa('sem serviço para profissional de outro salão', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 999999, %L, 4))$c$, pg_temp.momento(6, '11:00')), 'profissional_invalido');
update public.clientes set nome = 'Cliente removido', telefone = null, observacoes = null, removido_em = now() where id = 7;
select pg_temp.recusa('sem serviço para um cliente removido', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 1, %L, 7))$c$, pg_temp.momento(6, '11:00')), 'cliente_nao_encontrado');
select pg_temp.recusa('com serviço para um cliente removido', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, %L, 7))$c$, pg_temp.momento(6, '11:00')), 'cliente_nao_encontrado');
select pg_temp.recusa('Ana também não marca para um cliente removido', 'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[]', 2, %L, 7))$c$, pg_temp.momento(6, '11:00')), 'cliente_nao_encontrado');


select pg_temp.confere('--- COM SERVIÇO, IGUAL A ANTES', true);

select pg_temp.guarde('corte', pg_temp.aceita('dono marca com serviço (corte) para cliente só com o nome', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, %L, null, 'Cliente do Corte'))$c$, pg_temp.momento(6, '14:00'))));
select pg_temp.confere('... duração e valor do serviço, com o item gravado',
  (select a.fim - a.inicio = interval '30 minutes' and a.valor_total = 45
     and (select count(*) from public.agendamento_servicos i where i.agendamento_id = a.id) = 1
   from public.agendamentos a where a.id = pg_temp.lido('corte')::bigint));
select pg_temp.recusa('serviço que não existe continua recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 999}]', 1, %L, 4))$c$, pg_temp.momento(6, '15:00')), 'servicos_invalidos');
select pg_temp.recusa('p_duracao_min não muda a duração de quem tem serviço', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, %L, 4, null, null, null, 'salao', 120))$c$, pg_temp.momento(6, '14:00')), 'horario_ocupado');


select pg_temp.confere('--- CONCLUIR SEM SERVIÇO', true);

select pg_temp.aceita('concluir sem serviço com o valor cobrado', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.mudar_status_agendamento(%s, 'concluido', 50, 'dinheiro'))$c$, pg_temp.lido('maria')));
select pg_temp.confere('... grava o valor cobrado e a forma',
  (select valor_total = 50 and forma_recebida = 'dinheiro' and status = 'concluido' from public.agendamentos where id = pg_temp.lido('maria')::bigint));
select pg_temp.aceita('voltar para agendado', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.mudar_status_agendamento(%s, 'agendado'))$c$, pg_temp.lido('maria')));
select pg_temp.confere('... o valor volta a ficar vazio (a combinar)',
  (select valor_total is null and forma_recebida is null from public.agendamentos where id = pg_temp.lido('maria')::bigint));


select pg_temp.confere('--- CLIENTE SEM CELULAR E REMOÇÃO DE DADOS', true);

select pg_temp.igual('o dono completa o celular depois, pela ficha', 'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$with u as (update public.clientes set telefone = '00900000077' where id = (select cliente_id from public.agendamentos where id = %s) returning 1) select to_jsonb(count(*)) from u$c$,
  pg_temp.lido('maria')), '1');
select pg_temp.igual('remover dados de quem só tem histórico (Lucas) anonimiza', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_dados_do_cliente(5))$c$, '"anonimizado"');
select pg_temp.confere('... e marca removido_em',
  (select nome = 'Cliente removido' and telefone is null and removido_em is not null from public.clientes where id = 5));
select pg_temp.igual('remover de novo continua anonimizando', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_dados_do_cliente(5))$c$, '"anonimizado"');
select pg_temp.confere('cliente só com o nome não fica marcado como removido',
  not exists (select 1 from public.clientes where nome = 'Maria Teste' and removido_em is not null));
insert into public.clientes (salao_id, nome) values ('00000000-0000-4000-8000-000000000001', 'Sem Historico');
select pg_temp.igual('remover quem nunca agendou continua apagando', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_dados_do_cliente(%s))$c$, (select id from public.clientes where nome = 'Sem Historico')), '"apagado"');


select pg_temp.confere('--- VITRINE IGUAL', true);

select pg_temp.recusa('na vitrine, sem celular continua recusado', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Pessoa Nova', null)$c$, pg_temp.momento(7, '10:00')), 'telefone_invalido');
select pg_temp.recusa('na vitrine, sem serviço continua recusado', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[]', 1, %L, 'Pessoa Nova', '00900000088')$c$, pg_temp.momento(7, '10:00')));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
