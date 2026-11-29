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


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000002', 'ana@exemplo.com');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002' where id = 2;
delete from privado.retornos_avisados;
update public.servicos set retorno_dias = null where salao_id = '00000000-0000-4000-8000-000000000001';
update public.clientes set sem_retorno_em = null where salao_id = '00000000-0000-4000-8000-000000000001';
update public.servicos set retorno_dias = 30 where id in (1, 12);
update public.servicos set retorno_dias = 15 where id = 11;

create function pg_temp.hoje() returns date
language sql as $$ select (now() at time zone 'America/Sao_Paulo')::date $$;

create function pg_temp.cliente(p_chave text, p_nome text, p_telefone text) returns void
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.clientes (salao_id, nome, telefone)
  values ('00000000-0000-4000-8000-000000000001', p_nome, p_telefone)
  returning id into v_id;
  perform pg_temp.guarde(p_chave, to_jsonb(v_id));
end;
$$;

create function pg_temp.visita(p_chave text, p_cliente text, p_profissional bigint, p_dias integer, p_status text, p_servicos bigint[], p_hora time default '10:00') returns void
language plpgsql as $$
declare
  v_id bigint;
  v_inicio timestamptz := ((pg_temp.hoje() - p_dias) + p_hora) at time zone 'America/Sao_Paulo';
begin
  update public.agendamentos a set status = 'cancelado', forma_recebida = null
  where a.profissional_id = p_profissional and a.status <> 'cancelado'
    and tstzrange(a.inicio, a.fim) && tstzrange(v_inicio, v_inicio + interval '30 minutes');
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total)
  values ('00000000-0000-4000-8000-000000000001', pg_temp.lido(p_cliente)::bigint, p_profissional,
    v_inicio, v_inicio + interval '30 minutes', p_status, 45)
  returning id into v_id;
  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, variacao_id, preco, duracao_min)
  select '00000000-0000-4000-8000-000000000001', v_id, s, null, 45, 30
  from unnest(p_servicos) s;
  perform pg_temp.guarde(p_chave, to_jsonb(v_id));
end;
$$;

create function pg_temp.lista(p_usuario uuid) returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, 'select public.retornos_para_avisar()') -> 'resultado'
$$;

create function pg_temp.na_lista(p_usuario uuid, p_cliente text) returns jsonb
language sql as $$
  select r from jsonb_array_elements(pg_temp.lista(p_usuario)) r
  where (r ->> 'cliente_id')::bigint = pg_temp.lido(p_cliente)::bigint
$$;

create function pg_temp.retorno(p_usuario uuid, p_cliente text) returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, format('select public.retorno_do_cliente(%s)', pg_temp.lido(p_cliente))) -> 'resultado'
$$;

create function pg_temp.servico(p_dados text) returns text
language sql as $$
  select format($c$select to_jsonb(public.salvar_servico(%L::jsonb))$c$,
    '{"categoria":"Corte","descricao":"","tipo_preco":"fixo","preco":40,"duracao_min":30,"variacoes":[],"profissional_ids":[1]' || p_dados || '}')
$$;

select pg_temp.cliente('c1', 'Retorno Um Exemplo', '00900000961');
select pg_temp.cliente('c2', 'Retorno Dois Exemplo', '00900000962');
select pg_temp.cliente('c3', 'Retorno Tres Exemplo', '00900000963');
select pg_temp.cliente('c3b', 'Retorno Limite Exemplo', '00900000973');
select pg_temp.cliente('c4', 'Retorno Quatro Exemplo', '00900000964');
select pg_temp.cliente('c5', 'Retorno Cinco Exemplo', '00900000965');
select pg_temp.cliente('c6', 'Retorno Seis Exemplo', '00900000966');
select pg_temp.cliente('c7', 'Retorno Sete Exemplo', '00900000967');
select pg_temp.cliente('c8', 'Retorno Oito Exemplo', null);
select pg_temp.cliente('c9', 'Retorno Nove Exemplo', '00900000969');
select pg_temp.cliente('c10', 'Retorno Dez Exemplo', '00900000970');
select pg_temp.cliente('c11', 'Retorno Onze Exemplo', '00900000971');
select pg_temp.cliente('c12', 'Retorno Doze Exemplo', '00900000972');

select pg_temp.visita('a1', 'c1', 1, 35, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a2', 'c2', 1, 20, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a3', 'c3', 1, 95, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a3b', 'c3b', 1, 90, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a4', 'c4', 2, 31, 'agendado', array[12::bigint], '10:00');
select pg_temp.visita('a5', 'c5', 1, 40, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a5f', 'c5', 1, 25, 'faltou', array[1::bigint], '10:00');
select pg_temp.visita('a5c', 'c5', 1, 24, 'cancelado', array[1::bigint], '10:00');
select pg_temp.visita('a6', 'c6', 1, 40, 'concluido', array[1::bigint], '11:00');
select pg_temp.visita('a6f', 'c6', 1, -30, 'agendado', array[1::bigint], '07:00');
select pg_temp.visita('a7', 'c7', 1, 35, 'concluido', array[1::bigint, 11::bigint], '11:00');
select pg_temp.visita('a8', 'c8', 1, 35, 'concluido', array[1::bigint], '12:00');
select pg_temp.visita('a9', 'c9', 1, 35, 'concluido', array[1::bigint], '15:00');
select pg_temp.visita('a10v', 'c10', 1, 60, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a10', 'c10', 1, 35, 'concluido', array[7::bigint], '13:00');
select pg_temp.visita('a11', 'c11', 2, 35, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a12v', 'c12', 2, 50, 'concluido', array[1::bigint], '10:00');
select pg_temp.visita('a12', 'c12', 1, 35, 'concluido', array[1::bigint], '14:00');


select pg_temp.confere('--- PRAZO DE RETORNO NO SERVIÇO', true);

select pg_temp.guarde('s1', pg_temp.aceita('o dono cria um serviço com retorno de 21 dias', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.servico(',"nome":"Corte de volta exemplo","retorno_dias":21')));
select pg_temp.confere('o prazo fica gravado no serviço',
  (select retorno_dias from public.servicos where id = pg_temp.lido('s1')::bigint) = 21);
select pg_temp.aceita('editar sem mandar o prazo mantém o prazo', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.servico(',"id":' || pg_temp.lido('s1') || ',"nome":"Corte de volta exemplo"'));
select pg_temp.confere('o prazo continua 21 dias',
  (select retorno_dias from public.servicos where id = pg_temp.lido('s1')::bigint) = 21);
select pg_temp.aceita('o dono tira o prazo (sem lembrete)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.servico(',"id":' || pg_temp.lido('s1') || ',"nome":"Corte de volta exemplo","retorno_dias":null'));
select pg_temp.confere('sem prazo fica vazio',
  (select retorno_dias from public.servicos where id = pg_temp.lido('s1')::bigint) is null);
select pg_temp.recusa('prazo de 6 dias é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.servico(',"id":' || pg_temp.lido('s1') || ',"nome":"Corte de volta exemplo","retorno_dias":6'), 'servico_invalido');
select pg_temp.recusa('prazo de 366 dias é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.servico(',"id":' || pg_temp.lido('s1') || ',"nome":"Corte de volta exemplo","retorno_dias":366'), 'servico_invalido');
select pg_temp.recusa('a profissional não muda o prazo pelo salvar_servico', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.servico(',"id":' || pg_temp.lido('s1') || ',"nome":"Corte de volta exemplo","retorno_dias":30'), 'sem_permissao');
select pg_temp.aceita('a profissional tenta mudar o prazo direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  'update public.servicos set retorno_dias = 7 where id = 1');
select pg_temp.confere('o prazo do serviço não muda',
  (select retorno_dias from public.servicos where id = 1) = 30);
select pg_temp.confere('a vitrine não mostra o prazo de retorno',
  position('retorno' in (pg_temp.rodar('anon', null, $c$select public.vitrine('salao-exemplo')$c$) -> 'resultado')::text) = 0);


select pg_temp.confere('--- QUEM ESTÁ NA HORA DE VOLTAR', true);

select pg_temp.confere('passou do prazo: entra na lista com dias, prazo, serviços e profissional',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c1') @> jsonb_build_object(
    'nome', 'Retorno Um Exemplo', 'telefone', '00900000961', 'dias', 35, 'prazo', 30,
    'servicos', 'Corte masculino', 'profissional_id', 1, 'agendamento_id', pg_temp.lido('a1')::bigint,
    'ultima_visita', pg_temp.hoje() - 35, 'vence_em', pg_temp.hoje() - 5)
  and pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c1') ->> 'profissional' like 'Roberto%'
  and pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c1') -> 'avisado_em' = 'null'::jsonb);
select pg_temp.confere('a lista nunca traz observações nem e-mail',
  not exists (select 1 from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000001')) r
              where r ? 'observacoes' or r ? 'email'));
select pg_temp.confere('antes do prazo não entra', pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c2') is null);
select pg_temp.confere('no último dia da janela (60 dias depois do prazo) ainda entra',
  (pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c3b') ->> 'dias')::integer = 90);
select pg_temp.confere('depois da janela de 60 dias sai da lista', pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c3') is null);
select pg_temp.confere('agendado que já passou sem ser concluído conta como visita',
  (pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c4') ->> 'agendamento_id')::bigint = pg_temp.lido('a4')::bigint);
select pg_temp.confere('falta e cancelado não contam como visita',
  (pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c5') ->> 'agendamento_id')::bigint = pg_temp.lido('a5')::bigint
  and (pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c5') ->> 'dias')::integer = 40);
select pg_temp.confere('quem já tem horário marcado não entra', pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c6') is null);
select pg_temp.confere('com dois serviços vale o menor prazo',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c7') @> jsonb_build_object(
    'prazo', 15, 'servicos', 'Corte masculino + Barba', 'vence_em', pg_temp.hoje() - 20));
select pg_temp.confere('cliente sem celular não entra', pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c8') is null);
select pg_temp.confere('vale o último atendimento: serviço sem prazo não gera lembrete',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c10') is null);
select pg_temp.confere('a lista vem do mais atrasado para o mais recente',
  (select bool_and(coalesce(anterior <= atual, true)) from (
     select (r ->> 'vence_em')::date as atual, lag((r ->> 'vence_em')::date) over (order by n) as anterior
     from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000001')) with ordinality as x (r, n)) y));
select pg_temp.recusa('o visitante não lê a lista', 'anon', null, 'select public.retornos_para_avisar()', 'permission denied');
select pg_temp.recusa('ninguém lê as marcas direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select count(*) from privado.retornos_avisados', 'permission denied');


select pg_temp.confere('--- O PROFISSIONAL VÊ SÓ OS DELE', true);

select pg_temp.confere('a Ana vê os clientes cujo último atendimento foi com ela',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000002', 'c4') is not null
  and pg_temp.na_lista('a0000000-0000-4000-8000-000000000002', 'c11') is not null);
select pg_temp.confere('a Ana não vê os clientes do Roberto',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000002', 'c1') is null
  and (select bool_and((r ->> 'profissional_id')::bigint = 2) from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000002')) r));
select pg_temp.confere('cliente que passou com a Ana e depois com o Roberto fica só com o Roberto',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000002', 'c12') is null
  and pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c12') is not null);
select pg_temp.confere('o dono vê os da Ana também',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c11') ->> 'profissional' like 'Ana%');
select pg_temp.confere('na ficha, a Ana vê o cliente mas não o retorno que é do Roberto',
  pg_temp.retorno('a0000000-0000-4000-8000-000000000002', 'c12') -> 'retorno' = 'null'::jsonb);
select pg_temp.recusa('a Ana não abre o retorno de quem ela nunca atendeu', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format('select public.retorno_do_cliente(%s)', pg_temp.lido('c1')), 'nao_encontrado');


select pg_temp.confere('--- AVISAR PELO WHATSAPP', true);

select pg_temp.recusa('a Ana não marca como avisado o cliente do Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format('select public.marcar_retorno_avisado(%s)', pg_temp.lido('a1')), 'nao_encontrado');
select pg_temp.aceita('a Ana marca o cliente dela como avisado', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format('select to_jsonb(public.marcar_retorno_avisado(%s))', pg_temp.lido('a11')));
select pg_temp.confere('quem foi avisado continua na lista, com a data, depois dos que faltam avisar',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c11') -> 'avisado_em' <> 'null'::jsonb
  and (select (r ->> 'cliente_id')::bigint from jsonb_array_elements(pg_temp.lista('a0000000-0000-4000-8000-000000000001')) with ordinality x (r, n)
       order by n desc limit 1) = pg_temp.lido('c11')::bigint);
select pg_temp.confere('a marca guarda quem avisou',
  (select avisado_por from privado.retornos_avisados where agendamento_id = pg_temp.lido('a11')::bigint) = 2);
select pg_temp.aceita('o dono avisa de novo', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.marcar_retorno_avisado(%s))', pg_temp.lido('a11')));
select pg_temp.confere('avisar de novo não duplica e troca quem avisou',
  (select count(*) from privado.retornos_avisados where agendamento_id = pg_temp.lido('a11')::bigint) = 1
  and (select avisado_por from privado.retornos_avisados where agendamento_id = pg_temp.lido('a11')::bigint) = 1);
select pg_temp.recusa('só o último atendimento pode ser marcado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select public.marcar_retorno_avisado(%s)', pg_temp.lido('a10v')), 'nao_encontrado');
select pg_temp.recusa('o visitante não marca', 'anon', null,
  format('select public.marcar_retorno_avisado(%s)', pg_temp.lido('a1')), 'permission denied');
select pg_temp.visita('a11n', 'c11', 2, 2, 'concluido', array[1::bigint], '10:00');
select pg_temp.confere('quando o cliente volta, sai da lista e começa um ciclo novo, sem a marca antiga',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c11') is null
  and pg_temp.retorno('a0000000-0000-4000-8000-000000000001', 'c11') -> 'retorno' @> jsonb_build_object(
    'agendamento_id', pg_temp.lido('a11n')::bigint, 'dias', 2, 'vence_em', pg_temp.hoje() + 28, 'avisado_em', null));


select pg_temp.confere('--- FICHA DO CLIENTE', true);

select pg_temp.confere('antes do prazo a ficha mostra quando vence',
  pg_temp.retorno('a0000000-0000-4000-8000-000000000001', 'c2') @> jsonb_build_object('sem_retorno', false, 'tem_horario_marcado', false)
  and pg_temp.retorno('a0000000-0000-4000-8000-000000000001', 'c2') -> 'retorno' @> jsonb_build_object('vence_em', pg_temp.hoje() + 10, 'prazo', 30));
select pg_temp.confere('a ficha avisa quando o cliente já tem horário marcado',
  pg_temp.retorno('a0000000-0000-4000-8000-000000000001', 'c6') @> '{"tem_horario_marcado": true}');
select pg_temp.confere('sem atendimento com prazo, a ficha não tem retorno',
  pg_temp.retorno('a0000000-0000-4000-8000-000000000001', 'c10') -> 'retorno' = 'null'::jsonb);
select pg_temp.recusa('o visitante não abre o retorno', 'anon', null,
  format('select public.retorno_do_cliente(%s)', pg_temp.lido('c1')), 'permission denied');


select pg_temp.confere('--- NÃO LEMBRAR MAIS', true);

select pg_temp.igual('o dono para o lembrete de um cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.lembrete_de_retorno(%s, false))', pg_temp.lido('c9')), 'false');
select pg_temp.confere('quem pediu para parar sai da lista e a ficha mostra',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c9') is null
  and pg_temp.retorno('a0000000-0000-4000-8000-000000000001', 'c9') @> '{"sem_retorno": true}');
select pg_temp.igual('o dono volta a lembrar', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.lembrete_de_retorno(%s, true))', pg_temp.lido('c9')), 'true');
select pg_temp.confere('o cliente volta para a lista',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c9') is not null);
select pg_temp.recusa('a Ana não muda o lembrete de quem ela nunca atendeu', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format('select public.lembrete_de_retorno(%s, false)', pg_temp.lido('c1')), 'nao_encontrado');
select pg_temp.aceita('a Ana muda o lembrete de um cliente dela', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format('select to_jsonb(public.lembrete_de_retorno(%s, false))', pg_temp.lido('c4')));
select pg_temp.recusa('ninguém grava a coluna direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('update public.clientes set sem_retorno_em = null where id = %s', pg_temp.lido('c4')), 'permission denied');
select pg_temp.recusa('o visitante não muda o lembrete', 'anon', null,
  format('select public.lembrete_de_retorno(%s, false)', pg_temp.lido('c1')), 'permission denied');


select pg_temp.confere('--- REMOVER DADOS DO CLIENTE', true);

select pg_temp.aceita('o dono marca o cliente como avisado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.marcar_retorno_avisado(%s))', pg_temp.lido('a5')));
select pg_temp.aceita('o dono marca outro cliente como avisado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.marcar_retorno_avisado(%s))', pg_temp.lido('a1')));
select pg_temp.igual('remover os dados anonimiza o cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', pg_temp.lido('c5')), '"anonimizado"');
select pg_temp.confere('o cliente removido sai da lista e as marcas dele são apagadas',
  pg_temp.na_lista('a0000000-0000-4000-8000-000000000001', 'c5') is null
  and not exists (select 1 from privado.retornos_avisados where agendamento_id = pg_temp.lido('a5')::bigint));
select pg_temp.confere('as marcas dos outros clientes continuam',
  exists (select 1 from privado.retornos_avisados where agendamento_id = pg_temp.lido('a1')::bigint));


select pg_temp.confere('--- SEGURANÇA', true);

select pg_temp.confere('RLS ligado e nenhuma permissão na tabela das marcas',
  (select relrowsecurity from pg_class where oid = 'privado.retornos_avisados'::regclass)
  and not has_table_privilege('anon', 'privado.retornos_avisados', 'select, insert, update, delete')
  and not has_table_privilege('authenticated', 'privado.retornos_avisados', 'select, insert, update, delete'));
select pg_temp.confere('as funções são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 8
   from pg_proc p where p.proname in ('retornos_para_avisar', 'retorno_do_cliente', 'marcar_retorno_avisado', 'lembrete_de_retorno',
     'servicos_do_agendamento', 'retornos_do_salao', 'retorno_em_jsonb', 'tem_horario_marcado')));
select pg_temp.confere('a equipe usa as funções; o visitante e o servidor não',
  has_function_privilege('authenticated', 'public.retornos_para_avisar()', 'execute')
  and has_function_privilege('authenticated', 'public.retorno_do_cliente(bigint)', 'execute')
  and has_function_privilege('authenticated', 'public.marcar_retorno_avisado(bigint)', 'execute')
  and has_function_privilege('authenticated', 'public.lembrete_de_retorno(bigint, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.retornos_para_avisar()', 'execute')
  and not has_function_privilege('anon', 'public.lembrete_de_retorno(bigint, boolean)', 'execute')
  and not has_function_privilege('service_role', 'public.retornos_para_avisar()', 'execute'));
select pg_temp.confere('as funções de apoio não ficam liberadas para ninguém',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute'))
   from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in
     ('servicos_do_agendamento', 'retornos_do_salao', 'retorno_em_jsonb', 'tem_horario_marcado')));
select pg_temp.confere('o salvar_servico continua security invoker e só para a equipe',
  (select not p.prosecdef from pg_proc p where p.oid = 'public.salvar_servico(jsonb)'::regprocedure)
  and not has_function_privilege('anon', 'public.salvar_servico(jsonb)', 'execute'));
select pg_temp.confere('o gatilho do tempo real existe na tabela das marcas',
  exists (select 1 from pg_trigger where tgname = 'avisar_mudanca' and tgrelid = 'privado.retornos_avisados'::regclass));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
