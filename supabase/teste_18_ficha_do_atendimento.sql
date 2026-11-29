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

create temp table marcados (chave text primary key, id bigint);

create function pg_temp.marcar(p_chave text, p_cliente bigint, p_profissional bigint, p_quando interval, p_status text) returns bigint
language plpgsql as $$
declare
  v_id bigint;
begin
  update public.agendamentos a set status = 'cancelado', forma_recebida = null
  where a.profissional_id = p_profissional and a.status <> 'cancelado'
    and tstzrange(a.inicio, a.fim) && tstzrange(date_trunc('minute', now()) + p_quando, date_trunc('minute', now()) + p_quando + interval '30 minutes');
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_recebida)
  values ('00000000-0000-4000-8000-000000000001', p_cliente, p_profissional,
    date_trunc('minute', now()) + p_quando, date_trunc('minute', now()) + p_quando + interval '30 minutes',
    p_status, 45, case when p_status = 'concluido' then 'dinheiro' end)
  returning id into v_id;
  insert into pg_temp.marcados values (p_chave, v_id);
  return v_id;
end;
$$;

create function pg_temp.id(p_chave text) returns bigint
language sql as $$ select id from pg_temp.marcados where chave = p_chave $$;

create function pg_temp.salvar(p_chave text, p_dados text) returns text
language sql as $$ select format($c$select public.salvar_ficha_do_atendimento(%s, %L::jsonb)$c$, coalesce(pg_temp.id(p_chave), 0), p_dados) $$;

create function pg_temp.apagar(p_chave text) returns text
language sql as $$ select format($c$select to_jsonb(public.apagar_ficha_do_atendimento(%s))$c$, coalesce(pg_temp.id(p_chave), 0)) $$;

insert into public.clientes (salao_id, nome, telefone) values
  ('00000000-0000-4000-8000-000000000001', 'Cliente Do Roberto Exemplo', '00900000901'),
  ('00000000-0000-4000-8000-000000000001', 'Cliente Que Sai Exemplo', '00900000902');

select pg_temp.marcar('roberto_passado', 1, 1, interval '-40 days 3 minutes', 'concluido');
select pg_temp.marcar('roberto_futuro', 1, 1, interval '40 days 7 minutes', 'agendado');
select pg_temp.marcar('ana_passado', 1, 2, interval '-35 days 3 minutes', 'concluido');
select pg_temp.marcar('ana_do_dono', 1, 2, interval '-30 days 3 minutes', 'concluido');
select pg_temp.marcar('ana_cancelado', 2, 2, interval '-25 days 3 minutes', 'cancelado');
select pg_temp.marcar('ana_faltou', 3, 2, interval '-20 days 3 minutes', 'faltou');
select pg_temp.marcar('so_do_roberto', (select id from public.clientes where telefone = '00900000901'), 1, interval '-45 days 3 minutes', 'concluido');
select pg_temp.marcar('cliente_que_sai', (select id from public.clientes where telefone = '00900000902'), 1, interval '-50 days 3 minutes', 'concluido');


select pg_temp.confere('--- SALVAR', true);

select pg_temp.confere('dono registra como foi feito no próprio atendimento',
  (pg_temp.aceita('roberto salva', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
    pg_temp.salvar('roberto_passado', '{"como_foi_feito": "  máquina 2 nas laterais, tesoura em cima  "}')) ->> 'como_foi_feito')
  = 'máquina 2 nas laterais, tesoura em cima');
select pg_temp.confere('a resposta não traz o salao_id e marca quem registrou',
  (select (r ? 'salao_id') = false and (r ->> 'registrado_por')::bigint = 1 from (
    select pg_temp.aceita('roberto salva de novo', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
      pg_temp.salvar('roberto_passado', '{"como_foi_feito": "máquina 2 nas laterais, tesoura em cima, risco do lado esquerdo"}')) as r) x));
select pg_temp.confere('salvar de novo atualiza a mesma ficha',
  (select count(*) = 1 and bool_and(como_foi_feito like '%risco do lado esquerdo') and bool_and(atualizado_em >= criado_em)
   from public.fichas_do_atendimento where agendamento_id = pg_temp.id('roberto_passado')));
select pg_temp.aceita('profissional registra no próprio atendimento, com coloração', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.salvar('ana_passado', '{"como_foi_feito": "Raiz e pontas", "cor_marca": "Wella Koleston", "cor_formula": "60 g 7.1 + 30 g 7.0", "cor_oxidante": "20 vol", "cor_pausa_min": 35, "observacoes": "Couro cabeludo sensível"}'));
select pg_temp.confere('a coloração foi guardada inteira',
  (select cor_marca = 'Wella Koleston' and cor_formula = '60 g 7.1 + 30 g 7.0' and cor_oxidante = '20 vol' and cor_pausa_min = 35
     and observacoes = 'Couro cabeludo sensível' and registrado_por = 2
   from public.fichas_do_atendimento where agendamento_id = pg_temp.id('ana_passado')));
select pg_temp.aceita('só a coloração, sem "como foi feito", também vale', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_futuro', '{"cor_marca": "Igora", "cor_pausa_min": 30}'));
select pg_temp.aceita('atendimento ainda agendado aceita ficha', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_futuro', '{"como_foi_feito": "Barba com navalha"}'));
select pg_temp.confere('campo que não veio fica vazio ao salvar de novo',
  (select cor_marca is null and como_foi_feito = 'Barba com navalha' from public.fichas_do_atendimento where agendamento_id = pg_temp.id('roberto_futuro')));


select pg_temp.confere('--- RECUSAS', true);

select pg_temp.recusa('ficha vazia é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('roberto_passado', '{}'), 'ficha_vazia');
select pg_temp.recusa('só espaços conta como vazia', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_passado', '{"como_foi_feito": "   ", "observacoes": ""}'), 'ficha_vazia');
select pg_temp.recusa('"como foi feito" com 501 letras é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_passado', json_build_object('como_foi_feito', repeat('a', 501))::text), 'ficha_invalida');
select pg_temp.aceita('"como foi feito" com 500 letras é aceito', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_passado', json_build_object('como_foi_feito', repeat('a', 500))::text));
select pg_temp.recusa('marca com 61 letras é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_passado', json_build_object('cor_marca', repeat('a', 61))::text), 'ficha_invalida');
select pg_temp.recusa('fórmula com 201 letras é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_passado', json_build_object('cor_formula', repeat('a', 201))::text), 'ficha_invalida');
select pg_temp.recusa('oxidante com 31 letras é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_passado', json_build_object('cor_oxidante', repeat('a', 31))::text), 'ficha_invalida');
select pg_temp.recusa('observações com 501 letras são recusadas', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('roberto_passado', json_build_object('observacoes', repeat('a', 501))::text), 'ficha_invalida');
select pg_temp.recusa('pausa 0 é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('roberto_passado', '{"cor_pausa_min": 0}'), 'ficha_invalida');
select pg_temp.recusa('pausa 241 é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('roberto_passado', '{"cor_pausa_min": 241}'), 'ficha_invalida');
select pg_temp.recusa('pausa quebrada é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('roberto_passado', '{"cor_pausa_min": 12.5}'), 'ficha_invalida');
select pg_temp.recusa('pausa em texto é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('roberto_passado', '{"cor_pausa_min": "30"}'), 'ficha_invalida');
select pg_temp.recusa('número no lugar de texto é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('roberto_passado', '{"cor_marca": 5}'), 'ficha_invalida');
select pg_temp.recusa('dados que não são um objeto são recusados', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('roberto_passado', '["a"]'), 'ficha_invalida');
select pg_temp.recusa('cancelado não recebe ficha', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('ana_cancelado', '{"como_foi_feito": "x"}'), 'atendimento_cancelado');
select pg_temp.recusa('falta não recebe ficha', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('ana_faltou', '{"como_foi_feito": "x"}'), 'atendimento_cancelado');
select pg_temp.recusa('atendimento que não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.salvar('nenhum', '{"como_foi_feito": "x"}'), 'nao_encontrado');
select pg_temp.recusa('profissional não registra no atendimento de colega', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.salvar('roberto_passado', '{"como_foi_feito": "x"}'), 'sem_permissao');
select pg_temp.recusa('visitante não salva ficha', 'anon', null, pg_temp.salvar('roberto_passado', '{"como_foi_feito": "x"}'));


select pg_temp.confere('--- QUEM EDITA E APAGA', true);

select pg_temp.aceita('dono registra no atendimento da profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('ana_do_dono', '{"como_foi_feito": "Feito pelo dono"}'));
select pg_temp.recusa('a profissional não edita a ficha que o dono registrou', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.salvar('ana_do_dono', '{"como_foi_feito": "mudei"}'), 'sem_permissao');
select pg_temp.recusa('a profissional não apaga a ficha que o dono registrou', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.apagar('ana_do_dono'), 'sem_permissao');
select pg_temp.aceita('o dono edita a ficha da profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('ana_passado', '{"como_foi_feito": "Raiz e pontas, ajustado pelo dono", "cor_marca": "Wella Koleston"}'));
select pg_temp.confere('editar não muda quem registrou',
  (select registrado_por = 2 from public.fichas_do_atendimento where agendamento_id = pg_temp.id('ana_passado')));
select pg_temp.aceita('a autora edita a própria ficha', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.salvar('ana_passado', '{"como_foi_feito": "Raiz e pontas", "cor_marca": "Wella Koleston", "cor_formula": "60 g 7.1 + 30 g 7.0", "cor_oxidante": "20 vol", "cor_pausa_min": 35}'));
select pg_temp.recusa('apagar ficha que não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.apagar('ana_faltou'), 'nao_encontrado');


select pg_temp.confere('--- QUEM VÊ', true);

select pg_temp.recusa('visitante não lê fichas', 'anon', null, 'select to_jsonb(count(*)) from public.fichas_do_atendimento');
select pg_temp.igual('a profissional vê as fichas de colegas de clientes que ela já atendeu', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(count(*)) from public.fichas_do_atendimento where agendamento_id in (%s, %s, %s)$c$,
    pg_temp.id('roberto_passado'), pg_temp.id('roberto_futuro'), pg_temp.id('ana_passado')), '3');
select pg_temp.aceita('dono registra no cliente que só ele atendeu', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('so_do_roberto', '{"como_foi_feito": "Degradê"}'));
select pg_temp.igual('a profissional não vê a ficha de cliente que ela nunca atendeu', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(count(*)) from public.fichas_do_atendimento where agendamento_id = %s$c$, pg_temp.id('so_do_roberto')), '0');
select pg_temp.igual('o dono vê todas', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select to_jsonb(count(*)) from public.fichas_do_atendimento', '5');
select pg_temp.recusa('ninguém grava direto na tabela (insert)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$insert into public.fichas_do_atendimento (salao_id, agendamento_id, cliente_id, registrado_por, como_foi_feito) values ('00000000-0000-4000-8000-000000000001', %s, 1, 1, 'x')$c$, pg_temp.id('ana_cancelado')));
select pg_temp.recusa('ninguém grava direto na tabela (update)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'update public.fichas_do_atendimento set como_foi_feito = $$x$$');
select pg_temp.recusa('ninguém apaga direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'delete from public.fichas_do_atendimento');
select pg_temp.confere('RLS ligado na tabela', (select relrowsecurity from pg_class where oid = 'public.fichas_do_atendimento'::regclass));
select pg_temp.confere('as funções são security definer com search_path vazio e só para a equipe',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']
     and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute'))
   from pg_proc p where p.proname in ('salvar_ficha_do_atendimento', 'apagar_ficha_do_atendimento'))
  and not has_function_privilege('authenticated', 'privado.texto_da_ficha(jsonb, text, integer)', 'execute')
  and not has_function_privilege('anon', 'privado.texto_da_ficha(jsonb, text, integer)', 'execute'));
select pg_temp.confere('o gatilho de tempo real avisa como "clientes"',
  exists (select 1 from pg_trigger t where t.tgname = 'avisar_mudanca' and t.tgrelid = 'public.fichas_do_atendimento'::regclass
    and encode(t.tgargs, 'escape') like 'clientes%'));


select pg_temp.confere('--- APAGAR E REMOVER DADOS', true);

select pg_temp.igual('a autora apaga a própria ficha', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.apagar('ana_passado'), 'true');
select pg_temp.igual('o dono apaga qualquer ficha', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.apagar('ana_do_dono'), 'true');
select pg_temp.aceita('ficha do cliente que vai sair', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('cliente_que_sai', '{"como_foi_feito": "Corte", "observacoes": "Alergia a amônia"}'));
select pg_temp.igual('remover dados do cliente anonimiza', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_dados_do_cliente(%s))$c$, (select id from public.clientes where telefone = '00900000902')), '"anonimizado"');
select pg_temp.confere('e apaga as fichas dele',
  not exists (select 1 from public.fichas_do_atendimento where agendamento_id = pg_temp.id('cliente_que_sai')));
select pg_temp.recusa('cliente removido não recebe ficha nova', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.salvar('cliente_que_sai', '{"como_foi_feito": "x"}'), 'cliente_nao_encontrado');
select pg_temp.recusa('com agendamento futuro, não remove', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select to_jsonb(public.remover_dados_do_cliente(1))', 'tem_agendamento_futuro');
select pg_temp.confere('e as fichas desse cliente continuam',
  exists (select 1 from public.fichas_do_atendimento where agendamento_id = pg_temp.id('roberto_passado')));
delete from public.agendamentos where id = pg_temp.id('roberto_futuro');
select pg_temp.confere('apagar o agendamento apaga a ficha',
  not exists (select 1 from public.fichas_do_atendimento where agendamento_id = pg_temp.id('roberto_futuro')));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
