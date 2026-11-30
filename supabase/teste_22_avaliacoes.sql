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
delete from public.avaliacoes;
delete from privado.pedidos_de_avaliacao;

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

create function pg_temp.marcar(p_chave text, p_cliente text, p_profissional bigint, p_inicio timestamptz, p_status text) returns void
language plpgsql as $$
declare
  v_id bigint;
begin
  update public.agendamentos a set status = 'cancelado', forma_recebida = null
  where a.profissional_id = p_profissional and a.status <> 'cancelado'
    and tstzrange(a.inicio, a.fim) && tstzrange(p_inicio, p_inicio + interval '30 minutes');
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, codigo_hash)
  values ('00000000-0000-4000-8000-000000000001', pg_temp.lido(p_cliente)::bigint, p_profissional,
    p_inicio, p_inicio + interval '30 minutes', p_status, 45, extensions.digest('codigo-' || p_chave, 'sha256'))
  returning id into v_id;
  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, variacao_id, preco, duracao_min)
  values ('00000000-0000-4000-8000-000000000001', v_id, 1, null, 45, 30);
  perform pg_temp.guarde(p_chave, to_jsonb(v_id));
end;
$$;

create function pg_temp.avaliar(p_chave text, p_nota text, p_comentario text default null, p_codigo text default null) returns text
language sql as $$
  select format($c$select public.avaliar_atendimento(%s, %L, %s, %L)$c$,
    pg_temp.lido(p_chave), coalesce(p_codigo, 'codigo-' || p_chave), p_nota, p_comentario)
$$;

create function pg_temp.pedir(p_chave text) returns text
language sql as $$ select format($c$select to_jsonb(public.pedir_avaliacao(%s))$c$, pg_temp.lido(p_chave)) $$;

create function pg_temp.token(p_chave text) returns text
language sql as $$ select valor #>> '{}' from pg_temp.guardado where chave = p_chave $$;

create function pg_temp.agora_menos(p_intervalo interval) returns timestamptz
language sql as $$ select date_trunc('minute', now()) - p_intervalo $$;

select pg_temp.cliente('c1', 'Avalia Um Exemplo', '00900000990');
select pg_temp.cliente('c2', 'Avalia Dois Exemplo', '00900000991');
select pg_temp.cliente('c3', 'Avalia Tres Exemplo', '00900000992');

select pg_temp.marcar('concluido', 'c1', 1, pg_temp.agora_menos('3 days'), 'concluido');
select pg_temp.marcar('terminou', 'c2', 2, pg_temp.agora_menos('5 days'), 'agendado');
select pg_temp.marcar('em_andamento', 'c2', 2, pg_temp.agora_menos('10 minutes'), 'agendado');
select pg_temp.marcar('faltou', 'c2', 1, pg_temp.agora_menos('2 days'), 'faltou');
select pg_temp.marcar('cancelado', 'c3', 1, pg_temp.agora_menos('2 days 2 hours'), 'cancelado');
select pg_temp.marcar('futuro', 'c2', 1, pg_temp.agora_menos('-3 days'), 'agendado');
select pg_temp.marcar('velho', 'c3', 1, pg_temp.agora_menos('31 days'), 'concluido');
select pg_temp.marcar('limite', 'c3', 1, pg_temp.agora_menos('29 days 23 hours'), 'concluido');
select pg_temp.marcar('pelo_link', 'c3', 1, pg_temp.agora_menos('1 day'), 'concluido');
select pg_temp.marcar('da_ana', 'c2', 2, pg_temp.agora_menos('1 day 3 hours'), 'concluido');
select pg_temp.marcar('lote', 'c3', 1, pg_temp.agora_menos('4 days'), 'concluido');
select pg_temp.marcar('vai_cancelar', 'c3', 1, pg_temp.agora_menos('6 days'), 'concluido');


select pg_temp.confere('--- O CLIENTE AVALIA PELO CÓDIGO', true);

select pg_temp.igual('o cliente avalia o atendimento concluído, com o comentário aparado', 'anon', null,
  pg_temp.avaliar('concluido', '5', '  Ótimo corte, voltarei  '),
  jsonb_build_object('agendamento_id', pg_temp.lido('concluido')::bigint, 'nota', 5, 'comentario', 'Ótimo corte, voltarei'));
select pg_temp.confere('a avaliação guarda o profissional e a data do atendimento',
  (select profissional_id = 1 and atendimento_em = (select inicio from public.agendamentos where id = pg_temp.lido('concluido')::bigint)
   from public.avaliacoes where agendamento_id = pg_temp.lido('concluido')::bigint));
select pg_temp.recusa('código errado não avalia', 'anon', null, pg_temp.avaliar('concluido', '5', null, 'codigo-errado'), 'nao_encontrado');
select pg_temp.aceita('agendado que já terminou pode ser avaliado', 'anon', null, pg_temp.avaliar('terminou', '4'));
select pg_temp.recusa('atendimento que ainda não terminou não', 'anon', null, pg_temp.avaliar('em_andamento', '4'), 'nao_atendido');
select pg_temp.recusa('falta não', 'anon', null, pg_temp.avaliar('faltou', '1'), 'nao_atendido');
select pg_temp.recusa('cancelado não', 'anon', null, pg_temp.avaliar('cancelado', '1'), 'nao_atendido');
select pg_temp.recusa('horário futuro não', 'anon', null, pg_temp.avaliar('futuro', '5'), 'nao_atendido');
select pg_temp.recusa('depois de 30 dias não', 'anon', null, pg_temp.avaliar('velho', '5'), 'fora_do_prazo');
select pg_temp.aceita('no último dia dos 30 ainda pode', 'anon', null, pg_temp.avaliar('limite', '3'));
select pg_temp.recusa('nota 0 é recusada', 'anon', null, pg_temp.avaliar('limite', '0'), 'avaliacao_invalida');
select pg_temp.recusa('nota 6 é recusada', 'anon', null, pg_temp.avaliar('limite', '6'), 'avaliacao_invalida');
select pg_temp.recusa('sem nota é recusada', 'anon', null, pg_temp.avaliar('limite', 'null'), 'avaliacao_invalida');
select pg_temp.recusa('comentário com mais de 300 letras é recusado', 'anon', null, pg_temp.avaliar('limite', '3', repeat('a', 301)), 'avaliacao_invalida');
select pg_temp.igual('o cliente muda a avaliação; comentário vazio vira nulo', 'anon', null,
  pg_temp.avaliar('limite', '2', '   '),
  jsonb_build_object('agendamento_id', pg_temp.lido('limite')::bigint, 'nota', 2, 'comentario', null));
select pg_temp.confere('mudar não cria outra avaliação',
  (select count(*) from public.avaliacoes where agendamento_id = pg_temp.lido('limite')::bigint) = 1);
select pg_temp.igual('o aparelho lê só as avaliações dos códigos dele', 'anon', null,
  $c$select public.minhas_avaliacoes(array['codigo-concluido', 'codigo-faltou', 'codigo-errado'])$c$,
  jsonb_build_array(jsonb_build_object('agendamento_id', pg_temp.lido('concluido')::bigint, 'nota', 5, 'comentario', 'Ótimo corte, voltarei')));
select pg_temp.igual('sem códigos, lista vazia', 'anon', null, $c$select public.minhas_avaliacoes(array[]::text[])$c$, '[]');
select pg_temp.recusa('mais de 50 códigos é recusado', 'anon', null,
  $c$select public.minhas_avaliacoes(array_fill('x'::text, array[51]))$c$, 'codigos_demais');


select pg_temp.confere('--- PEDIR AVALIAÇÃO PELO WHATSAPP', true);

select pg_temp.guarde('t1', pg_temp.aceita('o dono pede a avaliação de um atendimento', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('pelo_link')));
select pg_temp.confere('o link traz um token de 64 letras e o banco guarda só o hash',
  pg_temp.token('t1') ~ '^[0-9a-f]{64}$'
  and exists (select 1 from privado.pedidos_de_avaliacao where token_hash = extensions.digest(pg_temp.token('t1'), 'sha256'))
  and not exists (select 1 from privado.pedidos_de_avaliacao p where position(pg_temp.token('t1') in p::text) > 0));
select pg_temp.recusa('a Ana não pede avaliação de atendimento do Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.pedir('lote'), 'sem_permissao');
select pg_temp.guarde('t_ana', pg_temp.aceita('a Ana pede a avaliação de um atendimento dela', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.pedir('da_ana')));
select pg_temp.recusa('não pede de horário futuro', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('futuro'), 'nao_atendido');
select pg_temp.recusa('não pede de falta', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('faltou'), 'nao_atendido');
select pg_temp.recusa('não pede depois de 30 dias', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('velho'), 'fora_do_prazo');
select pg_temp.recusa('não pede de quem já avaliou', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('concluido'), 'ja_avaliado');
select pg_temp.recusa('o visitante não pede', 'anon', null, pg_temp.pedir('lote'), 'permission denied');
select pg_temp.aceita('pedido 1 de 5', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('lote'));
select pg_temp.aceita('pedido 2 de 5', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('lote'));
select pg_temp.aceita('pedido 3 de 5', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('lote'));
select pg_temp.aceita('pedido 4 de 5', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('lote'));
select pg_temp.aceita('pedido 5 de 5', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('lote'));
select pg_temp.recusa('o 6º pedido do mesmo atendimento é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('lote'), 'pedidos_demais');


select pg_temp.confere('--- O CLIENTE AVALIA PELO LINK', true);

select pg_temp.guarde('link1', pg_temp.aceita('o link mostra o atendimento', 'anon', null,
  format($c$select public.atendimento_do_link(%L)$c$, pg_temp.token('t1'))));
select pg_temp.confere('com dia, hora, serviços, profissional e salão, sem nome nem celular do cliente',
  (select valor from pg_temp.guardado where chave = 'link1') @> jsonb_build_object(
    'salao', (select nome from public.salao where id = '00000000-0000-4000-8000-000000000001'), 'servicos', 'Corte masculino', 'avaliado', false,
    'dia', ((select inicio from public.agendamentos where id = pg_temp.lido('pelo_link')::bigint) at time zone 'America/Sao_Paulo')::date)
  and (select valor ->> 'profissional' from pg_temp.guardado where chave = 'link1') like 'Roberto%'
  and (select valor ->> 'hora' from pg_temp.guardado where chave = 'link1') ~ '^\d\d:\d\d$'
  and position('Avalia Tres' in (select valor::text from pg_temp.guardado where chave = 'link1')) = 0
  and position('00900000992' in (select valor::text from pg_temp.guardado where chave = 'link1')) = 0);
select pg_temp.recusa('token que não existe é recusado', 'anon', null,
  format($c$select public.atendimento_do_link(%L)$c$, repeat('0', 64)), 'link_invalido');
select pg_temp.igual('o cliente avalia pelo link', 'anon', null,
  format($c$select public.avaliar_pelo_link(%L, 4, %L)$c$, pg_temp.token('t1'), 'Gostei'),
  jsonb_build_object('agendamento_id', pg_temp.lido('pelo_link')::bigint, 'nota', 4, 'comentario', 'Gostei'));
select pg_temp.recusa('o link só vale uma vez', 'anon', null,
  format($c$select public.avaliar_pelo_link(%L, 1, null)$c$, pg_temp.token('t1')), 'ja_avaliado');
select pg_temp.confere('depois de usado, o link diz que já foi avaliado',
  (pg_temp.rodar('anon', null, format($c$select public.atendimento_do_link(%L)$c$, pg_temp.token('t1'))) -> 'resultado' ->> 'avaliado')::boolean);
select pg_temp.confere('a nota continua a do link', (select nota from public.avaliacoes where agendamento_id = pg_temp.lido('pelo_link')::bigint) = 4);
select pg_temp.recusa('nota inválida pelo link é recusada e o link continua valendo', 'anon', null,
  format($c$select public.avaliar_pelo_link(%L, 9, null)$c$, pg_temp.token('t_ana')), 'avaliacao_invalida');
select pg_temp.confere('o link da Ana não foi gastado',
  (select usado_em is null from privado.pedidos_de_avaliacao where token_hash = extensions.digest(pg_temp.token('t_ana'), 'sha256')));
insert into privado.pedidos_de_avaliacao (salao_id, agendamento_id, token_hash)
values ('00000000-0000-4000-8000-000000000001', pg_temp.lido('velho')::bigint, extensions.digest('token-velho', 'sha256'));
select pg_temp.recusa('link de atendimento com mais de 30 dias está vencido', 'anon', null,
  $c$select public.atendimento_do_link('token-velho')$c$, 'link_vencido');
select pg_temp.recusa('e não avalia', 'anon', null, $c$select public.avaliar_pelo_link('token-velho', 5, null)$c$, 'link_vencido');
select pg_temp.guarde('t_cancelar', pg_temp.aceita('o dono pede a avaliação de outro atendimento', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.pedir('vai_cancelar')));
update public.agendamentos set status = 'cancelado', forma_recebida = null where id = pg_temp.lido('vai_cancelar')::bigint;
select pg_temp.recusa('se o atendimento vira cancelado, o link deixa de valer', 'anon', null,
  format($c$select public.avaliar_pelo_link(%L, 5, null)$c$, pg_temp.token('t_cancelar')), 'link_invalido');


select pg_temp.confere('--- QUEM VÊ AS AVALIAÇÕES', true);

select pg_temp.confere('o dono vê todas as avaliações do salão',
  (pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001', 'select to_jsonb(count(*)) from public.avaliacoes') -> 'resultado')::integer = 4);
select pg_temp.confere('a Ana vê só as dela',
  (pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000002', 'select to_jsonb(count(*)) from public.avaliacoes') -> 'resultado')::integer = 1
  and (pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000002', 'select to_jsonb(min(profissional_id)) from public.avaliacoes') -> 'resultado')::integer = 2);
select pg_temp.recusa('o visitante não lê a tabela', 'anon', null, 'select count(*) from public.avaliacoes', 'permission denied');
select pg_temp.recusa('a equipe não grava direto', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('update public.avaliacoes set nota = 1 where agendamento_id = %s', pg_temp.lido('concluido')), 'permission denied');
select pg_temp.recusa('ninguém lê os pedidos de avaliação', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select count(*) from privado.pedidos_de_avaliacao', 'permission denied');


select pg_temp.confere('--- REMOVER DADOS DO CLIENTE', true);

select pg_temp.igual('remover os dados anonimiza o cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_dados_do_cliente(%s))$c$, pg_temp.lido('c3')), '"anonimizado"');
select pg_temp.confere('a nota fica e o comentário sai',
  (select nota = 4 and comentario is null from public.avaliacoes where agendamento_id = pg_temp.lido('pelo_link')::bigint));
select pg_temp.confere('os pedidos de avaliação dele são apagados',
  not exists (select 1 from privado.pedidos_de_avaliacao p join public.agendamentos a on a.id = p.agendamento_id where a.cliente_id = pg_temp.lido('c3')::bigint));
select pg_temp.confere('o comentário dos outros clientes continua',
  (select comentario from public.avaliacoes where agendamento_id = pg_temp.lido('concluido')::bigint) = 'Ótimo corte, voltarei');
select pg_temp.recusa('o cliente removido não avalia mais', 'anon', null, pg_temp.avaliar('limite', '5'), 'nao_encontrado');


select pg_temp.confere('--- SEGURANÇA', true);

select pg_temp.confere('RLS ligado nas duas tabelas',
  (select bool_and(relrowsecurity) from pg_class where oid in ('public.avaliacoes'::regclass, 'privado.pedidos_de_avaliacao'::regclass)));
select pg_temp.confere('a equipe só lê a tabela; o visitante nada; os pedidos para ninguém',
  has_table_privilege('authenticated', 'public.avaliacoes', 'select')
  and not has_table_privilege('authenticated', 'public.avaliacoes', 'insert, update, delete')
  and not has_table_privilege('anon', 'public.avaliacoes', 'select, insert, update, delete')
  and not has_table_privilege('authenticated', 'privado.pedidos_de_avaliacao', 'select, insert, update, delete')
  and not has_table_privilege('anon', 'privado.pedidos_de_avaliacao', 'select, insert, update, delete'));
select pg_temp.confere('as funções são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 8
   from pg_proc p where p.proname in ('avaliar_atendimento', 'minhas_avaliacoes', 'atendimento_do_link', 'avaliar_pelo_link', 'pedir_avaliacao',
     'erro_da_avaliacao', 'gravar_avaliacao', 'pedido_pelo_token')));
select pg_temp.confere('o cliente avalia; só a equipe pede o link',
  has_function_privilege('anon', 'public.avaliar_atendimento(bigint, text, integer, text)', 'execute')
  and has_function_privilege('anon', 'public.minhas_avaliacoes(text[])', 'execute')
  and has_function_privilege('anon', 'public.atendimento_do_link(text)', 'execute')
  and has_function_privilege('anon', 'public.avaliar_pelo_link(text, integer, text)', 'execute')
  and not has_function_privilege('anon', 'public.pedir_avaliacao(bigint)', 'execute')
  and has_function_privilege('authenticated', 'public.pedir_avaliacao(bigint)', 'execute'));
select pg_temp.confere('as funções de apoio não ficam liberadas para ninguém',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute'))
   from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in ('erro_da_avaliacao', 'gravar_avaliacao', 'pedido_pelo_token')));
select pg_temp.confere('o gatilho do tempo real existe nas avaliações',
  exists (select 1 from pg_trigger where tgname = 'avisar_mudanca' and tgrelid = 'public.avaliacoes'::regclass));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
