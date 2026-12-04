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

  if to_regclass('privado.lembretes') is not null then
    execute 'delete from privado.lembretes';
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

delete from public.agendamento_servicos
where agendamento_id in (select id from public.agendamentos where inicio > now() - interval '1 day' and profissional_id = 1);
delete from public.agendamentos where inicio > now() - interval '1 day' and profissional_id = 1;

create temp table marcados (chave text primary key, id bigint);

create function pg_temp.marcar(p_chave text, p_inicio interval, p_criado interval, p_status text default 'agendado') returns bigint
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, criado_em, codigo_hash)
  values ('00000000-0000-4000-8000-000000000001', 1, 1, date_trunc('minute', now()) + p_inicio, date_trunc('minute', now()) + p_inicio + interval '30 minutes',
    p_status, 80, now() + p_criado, extensions.digest('codigo-' || p_chave, 'sha256'))
  returning id into v_id;
  insert into pg_temp.marcados values (p_chave, v_id);
  return v_id;
end;
$$;

create function pg_temp.id(p_chave text) returns bigint
language sql as $$ select id from pg_temp.marcados where chave = p_chave $$;

create function pg_temp.ligar(p_chave text, p_endpoint text, p_p256dh text default repeat('B', 87), p_auth text default repeat('C', 22), p_codigo text default null) returns text
language sql as $$
  select format($c$select public.ligar_lembrete(%s, %L, %L, %L, %L)$c$,
    pg_temp.id(p_chave), coalesce(p_codigo, 'codigo-' || p_chave), p_endpoint, p_p256dh, p_auth)
$$;

create function pg_temp.endpoint(p_n integer) returns text
language sql as $$ select 'https://fcm.googleapis.com/fcm/send/teste-' || p_n || ':APA91b-exemplo' $$;

select pg_temp.marcar('amanha', interval '23 hours', interval '-2 days');
insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
select '00000000-0000-4000-8000-000000000001', pg_temp.id('amanha'), s, p, 15 from (values (1, 45), (11, 35)) v (s, p);
select pg_temp.marcar('duas_horas', interval '90 minutes', interval '-1 day');
insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, variacao_id, preco, duracao_min)
select '00000000-0000-4000-8000-000000000001', pg_temp.id('duas_horas'), v.servico_id, v.id, 60, 30
from public.servico_variacoes v where v.servico_id = 7 order by v.ordem limit 1;
select pg_temp.marcar('marcado_ha_pouco', interval '23 hours 30 minutes', interval '-10 minutes');
select pg_temp.marcar('depois_de_amanha', interval '30 hours', interval '-3 days');
select pg_temp.marcar('em_uma_hora_marcado_agora', interval '60 minutes', interval '-30 minutes');
select pg_temp.marcar('cancelado', interval '20 hours', interval '-2 days', 'cancelado');
select pg_temp.marcar('vai_cancelar', interval '21 hours', interval '-2 days');
select pg_temp.marcar('vai_passar', interval '22 hours', interval '-2 days');
select pg_temp.marcar('remarcado', interval '26 hours', interval '-3 days');


select pg_temp.confere('--- LIGAR E DESLIGAR', true);

select pg_temp.igual('cliente liga o lembrete com o código', 'anon', null, pg_temp.ligar('amanha', pg_temp.endpoint(1)), '{"ligado": true}');
select pg_temp.confere('a inscrição guarda a data em que o horário foi marcado',
  (select l.marcado_em = a.criado_em from privado.lembretes l join public.agendamentos a on a.id = l.agendamento_id where a.id = pg_temp.id('amanha')));
select pg_temp.igual('ligar de novo no mesmo aparelho não repete', 'anon', null,
  pg_temp.ligar('amanha', pg_temp.endpoint(1), repeat('D', 87), repeat('E', 22)), '{"ligado": true}');
select pg_temp.confere('uma linha só, com as chaves novas',
  (select count(*) = 1 and bool_and(p256dh = repeat('D', 87)) from privado.lembretes where agendamento_id = pg_temp.id('amanha')));
select pg_temp.igual('cliente logado também liga', 'authenticated', null, pg_temp.ligar('duas_horas', pg_temp.endpoint(1)), '{"ligado": true}');
select pg_temp.recusa('código errado é recusado', 'anon', null, pg_temp.ligar('amanha', pg_temp.endpoint(2), p_codigo => 'codigo-outro'), 'nao_encontrado');
select pg_temp.recusa('cancelado é recusado', 'anon', null, pg_temp.ligar('cancelado', pg_temp.endpoint(1)), 'nao_agendado');
select pg_temp.recusa('endpoint sem https é recusado', 'anon', null, pg_temp.ligar('amanha', 'http://fcm.googleapis.com/fcm/send/x'), 'inscricao_invalida');
select pg_temp.recusa('endpoint fora dos serviços de push é recusado', 'anon', null, pg_temp.ligar('amanha', 'https://exemplo.com/push/1'), 'inscricao_invalida');
select pg_temp.recusa('endpoint que imita o serviço é recusado', 'anon', null, pg_temp.ligar('amanha', 'https://fcm.googleapis.com.exemplo.com/x'), 'inscricao_invalida');
select pg_temp.recusa('chave p256dh curta é recusada', 'anon', null, pg_temp.ligar('amanha', pg_temp.endpoint(2), repeat('B', 20)), 'inscricao_invalida');
select pg_temp.recusa('chave auth com caractere estranho é recusada', 'anon', null, pg_temp.ligar('amanha', pg_temp.endpoint(2), repeat('B', 87), repeat('C', 21) || '"'), 'inscricao_invalida');
select pg_temp.aceita('Firefox (Mozilla) é aceito', 'anon', null, pg_temp.ligar('amanha', 'https://updates.push.services.mozilla.com/wpush/v2/gAAAAAB-exemplo'));
select pg_temp.aceita('Safari (Apple) é aceito', 'anon', null, pg_temp.ligar('amanha', 'https://web.push.apple.com/QExemplo'));
select pg_temp.recusa('o 4º aparelho no mesmo horário é recusado', 'anon', null, pg_temp.ligar('amanha', pg_temp.endpoint(4)), 'lembretes_demais');
select pg_temp.igual('lembretes_ligados devolve os horários ligados neste aparelho', 'anon', null,
  format($c$select public.lembretes_ligados(array['codigo-amanha', 'codigo-duas_horas', 'codigo-depois_de_amanha'], %L)$c$, pg_temp.endpoint(1)),
  jsonb_build_array(pg_temp.id('amanha'), pg_temp.id('duas_horas')));
select pg_temp.igual('lembretes_ligados com outro aparelho não devolve nada', 'anon', null,
  format($c$select public.lembretes_ligados(array['codigo-amanha'], %L)$c$, pg_temp.endpoint(9)), '[]');
select pg_temp.igual('lembretes_ligados sem o código não devolve nada', 'anon', null,
  format($c$select public.lembretes_ligados(array['codigo-errado'], %L)$c$, pg_temp.endpoint(1)), '[]');
select pg_temp.igual('desligar apaga só a inscrição deste aparelho', 'anon', null,
  format($c$select public.desligar_lembrete(%s, 'codigo-amanha', 'https://web.push.apple.com/QExemplo')$c$, pg_temp.id('amanha')), '{"ligado": false}');
select pg_temp.confere('sobram as outras duas do horário',
  (select count(*) from privado.lembretes where agendamento_id = pg_temp.id('amanha')) = 2);
select pg_temp.recusa('desligar com o código errado é recusado', 'anon', null,
  format($c$select public.desligar_lembrete(%s, 'codigo-errado', %L)$c$, pg_temp.id('amanha'), pg_temp.endpoint(1)), 'nao_encontrado');


select pg_temp.confere('--- PERMISSÕES', true);

select pg_temp.recusa('anon não lê a tabela de lembretes', 'anon', null, 'select to_jsonb(count(*)) from privado.lembretes');
select pg_temp.recusa('equipe não lê a tabela de lembretes', 'authenticated', 'a0000000-0000-4000-8000-000000000001', 'select to_jsonb(count(*)) from privado.lembretes');
select pg_temp.recusa('anon não chama lembretes_para_enviar', 'anon', null, 'select public.lembretes_para_enviar()');
select pg_temp.recusa('equipe não chama lembretes_para_enviar', 'authenticated', 'a0000000-0000-4000-8000-000000000001', 'select public.lembretes_para_enviar()');
select pg_temp.recusa('anon não chama marcar_lembretes', 'anon', null, $c$select public.marcar_lembretes('[]', null)$c$);
select pg_temp.confere('ninguém executa as funções de apoio',
  not has_function_privilege('anon', 'privado.agendamento_pelo_codigo(bigint, text)', 'execute')
  and not has_function_privilege('authenticated', 'privado.agendamento_pelo_codigo(bigint, text)', 'execute')
  and not has_function_privilege('service_role', 'privado.agendamento_pelo_codigo(bigint, text)', 'execute')
  and not has_function_privilege('anon', 'privado.zerar_lembretes()', 'execute'));
select pg_temp.confere('as funções novas são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 7 from pg_proc p
   where p.proname in ('ligar_lembrete', 'desligar_lembrete', 'lembretes_ligados', 'lembretes_para_enviar', 'marcar_lembretes',
     'agendamento_pelo_codigo', 'zerar_lembretes')));


select pg_temp.confere('--- QUAIS LEMBRETES SAEM', true);

select pg_temp.aceita('liga os outros horários', 'anon', null, pg_temp.ligar(c, pg_temp.endpoint(1)))
from unnest(array['marcado_ha_pouco', 'depois_de_amanha', 'em_uma_hora_marcado_agora', 'vai_cancelar', 'vai_passar', 'remarcado']) c;
update public.agendamentos set status = 'cancelado' where id = pg_temp.id('vai_cancelar');
select pg_temp.confere('cancelar apaga os lembretes do horário (gatilho)',
  not exists (select 1 from privado.lembretes where agendamento_id = pg_temp.id('vai_cancelar')));
update public.agendamentos set inicio = now() - interval '1 hour', fim = now() - interval '30 minutes' where id = pg_temp.id('vai_passar');

select pg_temp.guarde('lista', pg_temp.aceita('service_role busca os lembretes', 'service_role', null, 'select public.lembretes_para_enviar()'));
select pg_temp.confere('saem 3: os dois do aparelho 1 e o do outro aparelho no de amanhã, e o de 2 horas',
  (select count(*) from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista'))) = 3,
  (select valor::text from pg_temp.guardado where chave = 'lista'));
select pg_temp.confere('o de 2 horas vem como "2h", com a hora e o serviço com o tamanho',
  exists (select 1 from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista')) e
    where e ->> 'tipo' = '2h'
      and e ->> 'hora' = to_char((date_trunc('minute', now()) + interval '90 minutes') at time zone 'America/Sao_Paulo', 'HH24:MI')
      and e ->> 'servicos' = (select 'Escova · ' || v.nome from public.servico_variacoes v where v.servico_id = 7 order by v.ordem limit 1)
      and e ->> 'dia' = case when ((now() + interval '90 minutes') at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date then 'hoje' else 'amanha' end
      and e ->> 'salao' = (select nome from public.salao where slug = 'salao-exemplo')),
  (select valor::text from pg_temp.guardado where chave = 'lista'));
select pg_temp.confere('o de amanhã vem como "1d", com os dois serviços e as chaves da inscrição',
  (select count(*) from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista')) e
    where e ->> 'tipo' = '1d' and e ->> 'servicos' = 'Corte masculino + Barba' and e ->> 'p256dh' ~ '^[A-Z]{87}$' and e ->> 'auth' ~ '^[A-Z]{22}$'
      and e ->> 'endpoint' like 'https://%') = 2);
select pg_temp.confere('marcado há menos de 24 h não recebe o de 1 dia',
  not exists (select 1 from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista')) e
    join privado.lembretes l on l.id = (e ->> 'id')::bigint where l.agendamento_id = pg_temp.id('marcado_ha_pouco')));
select pg_temp.confere('marcado há menos de 2 h não recebe o de 2 horas',
  not exists (select 1 from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista')) e
    join privado.lembretes l on l.id = (e ->> 'id')::bigint where l.agendamento_id = pg_temp.id('em_uma_hora_marcado_agora')));
select pg_temp.confere('daqui a 30 h ainda não sai',
  not exists (select 1 from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista')) e
    join privado.lembretes l on l.id = (e ->> 'id')::bigint where l.agendamento_id = pg_temp.id('depois_de_amanha')));
select pg_temp.confere('o horário que já passou teve o lembrete apagado',
  not exists (select 1 from privado.lembretes where agendamento_id = pg_temp.id('vai_passar')));
select pg_temp.confere('a resposta não traz cliente, celular nem código',
  not exists (select 1 from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista')) e, jsonb_object_keys(e) k
    where k not in ('id', 'tipo', 'endpoint', 'p256dh', 'auth', 'dia', 'hora', 'servicos', 'salao', 'slug')));

select pg_temp.igual('marcar os enviados e apagar uma inscrição recusada pelo serviço de push', 'service_role', null,
  format($c$select public.marcar_lembretes(%L, array[%s]::bigint[])$c$,
    (select jsonb_agg(jsonb_build_object('id', (e ->> 'id')::bigint, 'tipo', e ->> 'tipo')) from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'lista')) e
      where (e ->> 'id')::bigint <> (select min(l.id) from privado.lembretes l where l.agendamento_id = pg_temp.id('amanha'))),
    (select min(l.id) from privado.lembretes l where l.agendamento_id = pg_temp.id('amanha'))),
  '{"marcados": 2, "apagados": 1}');
select pg_temp.igual('depois de marcar, nada mais sai', 'service_role', null, 'select public.lembretes_para_enviar()', '[]');
select pg_temp.confere('o de 2 horas ficou com enviado_2h_em',
  (select enviado_2h_em is not null and enviado_1d_em is null from privado.lembretes where agendamento_id = pg_temp.id('duas_horas')));


select pg_temp.confere('--- REMARCAR', true);

update privado.lembretes set enviado_1d_em = now() where agendamento_id = pg_temp.id('remarcado');
update public.agendamentos set inicio = inicio + interval '3 days', fim = fim + interval '3 days' where id = pg_temp.id('remarcado');
select pg_temp.confere('remarcar zera os enviados e guarda a nova data de marcação',
  (select enviado_1d_em is null and enviado_2h_em is null and marcado_em = now() from privado.lembretes where agendamento_id = pg_temp.id('remarcado')));
update public.agendamentos set inicio = date_trunc('minute', now()) + interval '20 hours', fim = date_trunc('minute', now()) + interval '20 hours 30 minutes'
where id = pg_temp.id('remarcado');
select pg_temp.igual('remarcado para daqui a 20 h agora: não recebe o de 1 dia', 'service_role', null, 'select public.lembretes_para_enviar()', '[]');
update public.agendamentos set observacoes = 'mudou só a observação' where id = pg_temp.id('duas_horas');
select pg_temp.confere('mudar outra coisa não zera os enviados',
  (select enviado_2h_em is not null from privado.lembretes where agendamento_id = pg_temp.id('duas_horas')));
delete from public.agendamentos where id = pg_temp.id('depois_de_amanha');
select pg_temp.confere('apagar o agendamento apaga os lembretes',
  not exists (select 1 from privado.lembretes l where not exists (select 1 from public.agendamentos a where a.id = l.agendamento_id)));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
