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
delete from privado.lista_de_espera;

create function pg_temp.entrar(p_telefone text, p_data date, p_itens text, p_profissional text, p_periodo text, p_push boolean default false, p_nome text default 'Cliente Espera Exemplo') returns text
language sql as $$
  select format(
    $c$select public.entrar_na_lista_de_espera('salao-exemplo', %L::jsonb, %s, %L::date, %L, %L, %L, %s, %s, %s)$c$,
    p_itens, p_profissional, p_data, p_periodo, p_nome, p_telefone,
    case when p_push then quote_literal('https://fcm.googleapis.com/fcm/send/exemplo-' || p_telefone) else 'null' end,
    case when p_push then quote_literal(repeat('B', 87)) else 'null' end,
    case when p_push then quote_literal(repeat('a', 22)) else 'null' end)
$$;

create function pg_temp.codigo(p_chave text) returns text
language sql as $$ select valor ->> 'codigo' from pg_temp.guardado where chave = p_chave $$;

create function pg_temp.id_da(p_chave text) returns bigint
language sql as $$ select (valor ->> 'id')::bigint from pg_temp.guardado where chave = p_chave $$;

create function pg_temp.bloquear(p_data date, p_inicio time, p_fim time) returns bigint
language sql as $$
  insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
  values ('00000000-0000-4000-8000-000000000001', 1, (p_data + p_inicio) at time zone 'America/Sao_Paulo', (p_data + p_fim) at time zone 'America/Sao_Paulo', 'Teste da lista')
  returning id
$$;

create function pg_temp.avisos() returns jsonb
language plpgsql as $$
declare
  r jsonb;
begin
  set local role service_role;
  r := public.esperas_para_avisar();
  reset role;
  return r;
end;
$$;

create function pg_temp.avisa(p_id bigint) returns boolean
language sql as $$
  select exists (select 1 from jsonb_array_elements(pg_temp.avisos()) a where (a ->> 'id')::bigint = p_id)
$$;

select pg_temp.guarde('d1', to_jsonb(pg_temp.dia_de_trabalho(5)));
select pg_temp.guarde('d2', to_jsonb(pg_temp.dia_de_trabalho(6)));
select pg_temp.guarde('d3', to_jsonb(pg_temp.dia_de_trabalho(7)));
select pg_temp.guarde('d4', to_jsonb(pg_temp.dia_de_trabalho(8)));
select pg_temp.guarde('d5', to_jsonb(pg_temp.dia_de_trabalho(9)));
select pg_temp.guarde('d6', to_jsonb(pg_temp.dia_de_trabalho(10)));


select pg_temp.confere('--- ENTRAR NA LISTA', true);

select pg_temp.guarde('e1', pg_temp.aceita('o visitante entra na lista de um dia', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d1')::date, '[{"servico_id": 5, "variacao_id": null}]', '1', 'manha', false, '  Cliente Espera Exemplo  ')));
select pg_temp.confere('a resposta traz o código uma vez e os dados da espera',
  pg_temp.codigo('e1') ~ '^[0-9a-f]{64}$'
  and (select valor from pg_temp.guardado where chave = 'e1') ->> 'servicos' = 'Mechas'
  and (select valor from pg_temp.guardado where chave = 'e1') #>> '{profissional,nome}' = (select nome from public.profissionais where id = 1)
  and (select valor from pg_temp.guardado where chave = 'e1') ->> 'periodo' = 'manha'
  and ((select valor from pg_temp.guardado where chave = 'e1') ->> 'notificacao')::boolean = false);
select pg_temp.confere('a resposta não traz nome nem celular',
  not ((select valor from pg_temp.guardado where chave = 'e1') ?| array['nome', 'telefone']));
select pg_temp.confere('o banco guarda o nome aparado e só o hash do código',
  (select nome = 'Cliente Espera Exemplo' and codigo_hash = extensions.digest(pg_temp.codigo('e1'), 'sha256')
   from privado.lista_de_espera where id = pg_temp.id_da('e1')));
select pg_temp.aceita('hoje também vale', 'service_role', null,
  pg_temp.entrar('00900000959', (now() at time zone 'America/Sao_Paulo')::date, '[{"servico_id": 1, "variacao_id": null}]', 'null', 'qualquer'));
select pg_temp.recusa('nome curto é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d1')::date, '[{"servico_id": 5, "variacao_id": null}]', '1', 'manha', false, 'A'), 'nome_invalido');
select pg_temp.recusa('celular fora do formato é recusado', 'service_role', null,
  pg_temp.entrar('009000', pg_temp.lido('d1')::date, '[{"servico_id": 5, "variacao_id": null}]', '1', 'manha'), 'telefone_invalido');
select pg_temp.recusa('período fora da lista é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d1')::date, '[{"servico_id": 5, "variacao_id": null}]', '1', 'noite'), 'periodo_invalido');
select pg_temp.recusa('ontem é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', (now() at time zone 'America/Sao_Paulo')::date - 1, '[{"servico_id": 5, "variacao_id": null}]', '1', 'manha'), 'data_invalida');
select pg_temp.recusa('mais de 90 dias é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', (now() at time zone 'America/Sao_Paulo')::date + 91, '[{"servico_id": 5, "variacao_id": null}]', '1', 'manha'), 'data_invalida');
select pg_temp.recusa('serviço que não existe é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d1')::date, '[{"servico_id": 999999, "variacao_id": null}]', '1', 'manha'), 'servicos_invalidos');
select pg_temp.recusa('profissional que não faz o serviço é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d1')::date, '[{"servico_id": 5, "variacao_id": null}]', '2', 'manha'), 'profissional_nao_faz_o_servico');
select pg_temp.recusa('serviço com tamanho sem o tamanho é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d1')::date, '[{"servico_id": 4, "variacao_id": null}]', '1', 'manha'), 'tamanho_invalido');
select pg_temp.recusa('notificação incompleta é recusada', 'service_role', null,
  format($c$select public.entrar_na_lista_de_espera('salao-exemplo', '[{"servico_id": 5}]', 1, %L::date, 'manha', 'Cliente Exemplo', '00900000951', 'https://fcm.googleapis.com/fcm/send/x', null, null)$c$, pg_temp.lido('d1')), 'inscricao_invalida');
select pg_temp.recusa('notificação para outro endereço é recusada', 'service_role', null,
  format($c$select public.entrar_na_lista_de_espera('salao-exemplo', '[{"servico_id": 5}]', 1, %L::date, 'manha', 'Cliente Exemplo', '00900000951', 'https://exemplo.com/push', %L, %L)$c$, pg_temp.lido('d1'), repeat('B', 87), repeat('a', 22)), 'inscricao_invalida');
select pg_temp.recusa('salão que não existe', 'service_role', null,
  format($c$select public.entrar_na_lista_de_espera('nao-existe', '[{"servico_id": 5}]', 1, %L::date, 'manha', 'Cliente Exemplo', '00900000951')$c$, pg_temp.lido('d1')), 'salao_nao_encontrado');

select pg_temp.guarde('e1b', pg_temp.aceita('o mesmo celular no mesmo dia atualiza a espera', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d1')::date, '[{"servico_id": 5, "variacao_id": null}]', '1', 'qualquer')));
select pg_temp.confere('continua uma espera só, com o período novo',
  (select count(*) = 1 and bool_and(periodo = 'qualquer') from privado.lista_de_espera where telefone = '00900000951'));
select pg_temp.igual('o código antigo deixa de valer', 'anon', null,
  format($c$select public.minhas_esperas(array[%L])$c$, pg_temp.codigo('e1')), '[]');
select pg_temp.aceita('o mesmo celular entra num segundo dia', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d2')::date, '[{"servico_id": 1, "variacao_id": null}]', 'null', 'qualquer'));
select pg_temp.aceita('e num terceiro dia', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d3')::date, '[{"servico_id": 1, "variacao_id": null}]', 'null', 'qualquer'));
select pg_temp.recusa('o quarto dia é recusado', 'service_role', null,
  pg_temp.entrar('00900000951', pg_temp.lido('d4')::date, '[{"servico_id": 1, "variacao_id": null}]', 'null', 'qualquer'), 'limite_da_lista');
insert into privado.lista_de_espera (salao_id, data, itens, periodo, nome, telefone, codigo_hash)
select '00000000-0000-4000-8000-000000000001', pg_temp.lido('d5')::date, '[{"servico_id": 1}]', 'qualquer', 'Cliente Exemplo', '0090000' || lpad(n::text, 4, '0'), extensions.gen_random_bytes(32)
from generate_series(1, 30) n;
select pg_temp.recusa('com 30 pessoas no dia, a lista está cheia', 'service_role', null,
  pg_temp.entrar('00900000958', pg_temp.lido('d5')::date, '[{"servico_id": 1, "variacao_id": null}]', 'null', 'qualquer'), 'lista_cheia');
delete from privado.lista_de_espera where data = pg_temp.lido('d5')::date;


select pg_temp.confere('--- O CLIENTE VÊ E SAI', true);

select pg_temp.guarde('minhas', pg_temp.aceita('o cliente lê as próprias esperas pelo código', 'anon', null,
  format($c$select public.minhas_esperas(array[%L])$c$, pg_temp.codigo('e1b'))));
select pg_temp.confere('vem só a espera do código, com os campos do cliente',
  jsonb_array_length((select valor from pg_temp.guardado where chave = 'minhas')) = 1
  and (select array_agg(k order by k) from jsonb_object_keys((select valor -> 0 from pg_temp.guardado where chave = 'minhas')) k)
    = array['data', 'id', 'itens', 'notificacao', 'periodo', 'profissional', 'salao_slug', 'servicos', 'tem_vaga']);
select pg_temp.igual('código errado não traz nada', 'anon', null,
  $c$select public.minhas_esperas(array['nao-e-um-codigo'])$c$, '[]');
select pg_temp.recusa('mais de 20 códigos é recusado', 'anon', null,
  'select public.minhas_esperas(array_fill(''x''::text, array[21]))', 'codigos_demais');
select pg_temp.recusa('sair com o código errado', 'anon', null,
  format($c$select to_jsonb(public.sair_da_lista_de_espera(%s, 'errado'))$c$, pg_temp.id_da('e1b')), 'nao_encontrado');
select pg_temp.igual('sair com o código certo', 'anon', null,
  format($c$select to_jsonb(public.sair_da_lista_de_espera(%s, %L))$c$, pg_temp.id_da('e1b'), pg_temp.codigo('e1b')), 'true');
select pg_temp.confere('a espera saiu do banco', not exists (select 1 from privado.lista_de_espera where id = pg_temp.id_da('e1b')));


select pg_temp.confere('--- O SALÃO VÊ', true);

select pg_temp.guarde('so_roberto', pg_temp.aceita('espera de Mechas com o Roberto', 'service_role', null,
  pg_temp.entrar('00900000961', pg_temp.lido('d1')::date, '[{"servico_id": 5}]', '1', 'qualquer')));
select pg_temp.guarde('da_ana', pg_temp.aceita('espera de corte com a Ana', 'service_role', null,
  pg_temp.entrar('00900000962', pg_temp.lido('d1')::date, '[{"servico_id": 1}]', '2', 'tarde')));
select pg_temp.guarde('qualquer_corte', pg_temp.aceita('espera de corte sem preferência', 'service_role', null,
  pg_temp.entrar('00900000963', pg_temp.lido('d1')::date, '[{"servico_id": 1}]', 'null', 'qualquer')));
select pg_temp.guarde('qualquer_mechas', pg_temp.aceita('espera de Mechas sem preferência (só o Roberto faz)', 'service_role', null,
  pg_temp.entrar('00900000964', pg_temp.lido('d1')::date, '[{"servico_id": 5}]', 'null', 'qualquer')));
select pg_temp.recusa('o visitante não lê a lista do salão', 'anon', null,
  format($c$select public.lista_de_espera_do_dia(%L::date)$c$, pg_temp.lido('d1')));
select pg_temp.recusa('ninguém lê a tabela direto', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select to_jsonb(count(*)) from privado.lista_de_espera');
select pg_temp.igual('o dono vê as 4 esperas do dia, na ordem de chegada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(array_agg(e ->> 'telefone')) from jsonb_array_elements(public.lista_de_espera_do_dia(%L::date)) e$c$, pg_temp.lido('d1')),
  '["00900000961", "00900000962", "00900000963", "00900000964"]');
select pg_temp.igual('a Ana vê a dela e a sem preferência de um serviço que ela faz', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(array_agg(e ->> 'telefone')) from jsonb_array_elements(public.lista_de_espera_do_dia(%L::date)) e$c$, pg_temp.lido('d1')),
  '["00900000962", "00900000963"]');
select pg_temp.igual('a lista do salão traz nome, celular, período e serviços', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(e ->> 'nome' = 'Cliente Espera Exemplo' and e ->> 'periodo' = 'tarde' and e ->> 'servicos' = 'Corte masculino' and e ? 'tem_vaga') from jsonb_array_elements(public.lista_de_espera_do_dia(%L::date)) e where e ->> 'telefone' = '00900000962'$c$, pg_temp.lido('d1')),
  'true');
select pg_temp.recusa('a Ana não marca como avisada a espera do Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.marcar_avisado_na_espera(%s))$c$, pg_temp.id_da('so_roberto')), 'nao_encontrado');
select pg_temp.igual('a Ana marca a dela como avisada pelo WhatsApp', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.marcar_avisado_na_espera(%s))$c$, pg_temp.id_da('da_ana')), 'true');
select pg_temp.confere('o banco guardou quando ela avisou',
  (select avisado_whatsapp_em is not null from privado.lista_de_espera where id = pg_temp.id_da('da_ana')));


select pg_temp.confere('--- AVISO AUTOMÁTICO', true);

select pg_temp.guarde('bloqueio_d2', to_jsonb(pg_temp.bloquear(pg_temp.lido('d2')::date, '08:00', '20:00')));
select pg_temp.guarde('push', pg_temp.aceita('entra com notificação num dia lotado', 'service_role', null,
  pg_temp.entrar('00900000971', pg_temp.lido('d2')::date, '[{"servico_id": 5}]', '1', 'qualquer', true)));
select pg_temp.confere('a espera nasce sem vaga e com notificação',
  ((select valor from pg_temp.guardado where chave = 'push') ->> 'tem_vaga')::boolean = false
  and ((select valor from pg_temp.guardado where chave = 'push') ->> 'notificacao')::boolean
  and (select not tinha_vaga from privado.lista_de_espera where id = pg_temp.id_da('push')));
select pg_temp.confere('sem vaga, não avisa', not pg_temp.avisa(pg_temp.id_da('push')));
delete from public.bloqueios where id = pg_temp.lido('bloqueio_d2')::bigint;
select pg_temp.guarde('aviso', (select a from jsonb_array_elements(pg_temp.avisos()) a where (a ->> 'id')::bigint = pg_temp.id_da('push')));
select pg_temp.confere('quando abre vaga, avisa', pg_temp.lido('aviso') is not null);
select pg_temp.confere('o aviso traz o dia escrito e o salão, sem nome nem celular',
  (select valor from pg_temp.guardado where chave = 'aviso') ->> 'dia' ~ '^(domingo|segunda|terça|quarta|quinta|sexta|sábado), [0-9]{2}/[0-9]{2}$'
  and (select valor from pg_temp.guardado where chave = 'aviso') ->> 'salao' = (select nome from public.salao where id = '00000000-0000-4000-8000-000000000001')
  and (select array_agg(k order by k) from jsonb_object_keys((select valor from pg_temp.guardado where chave = 'aviso')) k)
    = array['auth', 'dia', 'endpoint', 'id', 'p256dh', 'salao', 'slug']);
select pg_temp.confere('na rodada seguinte não repete', not pg_temp.avisa(pg_temp.id_da('push')));
select pg_temp.aceita('o servidor marca o aviso enviado', 'service_role', null,
  format($c$select public.marcar_esperas_avisadas(array[%s]::bigint[], null)$c$, pg_temp.id_da('push')));
select pg_temp.confere('conta 1 aviso', (select avisos_enviados = 1 from privado.lista_de_espera where id = pg_temp.id_da('push')));
select pg_temp.guarde('bloqueio_d2', to_jsonb(pg_temp.bloquear(pg_temp.lido('d2')::date, '08:00', '20:00')));
select pg_temp.confere('lotou de novo, não avisa', not pg_temp.avisa(pg_temp.id_da('push')));
delete from public.bloqueios where id = pg_temp.lido('bloqueio_d2')::bigint;
select pg_temp.confere('abriu de novo, avisa de novo', pg_temp.avisa(pg_temp.id_da('push')));
update privado.lista_de_espera set avisos_enviados = 3, tinha_vaga = false where id = pg_temp.id_da('push');
select pg_temp.confere('depois de 3 avisos, para de avisar', not pg_temp.avisa(pg_temp.id_da('push')));
select pg_temp.aceita('notificação recusada pelo celular é desligada', 'service_role', null,
  format($c$select public.marcar_esperas_avisadas(null, array[%s]::bigint[])$c$, pg_temp.id_da('push')));
select pg_temp.confere('a espera continua, sem a notificação',
  (select endpoint is null and p256dh is null and auth is null from privado.lista_de_espera where id = pg_temp.id_da('push')));

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total)
values ('00000000-0000-4000-8000-000000000001', 3, 1, (pg_temp.lido('d3')::date + time '09:00') at time zone 'America/Sao_Paulo',
  (pg_temp.lido('d3')::date + time '12:00') at time zone 'America/Sao_Paulo', 'agendado', 45)
returning pg_temp.guarde('manha_ocupada', to_jsonb(id));
select pg_temp.guarde('manha', pg_temp.aceita('espera de Mechas só de manhã, com a manhã ocupada e a tarde livre', 'service_role', null,
  pg_temp.entrar('00900000972', pg_temp.lido('d3')::date, '[{"servico_id": 5}]', '1', 'manha', true)));
select pg_temp.confere('a tarde livre não conta para quem quer manhã',
  ((select valor from pg_temp.guardado where chave = 'manha') ->> 'tem_vaga')::boolean = false and not pg_temp.avisa(pg_temp.id_da('manha')));
update public.agendamentos set status = 'cancelado' where id = pg_temp.lido('manha_ocupada')::bigint;
select pg_temp.confere('o cancelamento da manhã avisa quem espera de manhã', pg_temp.avisa(pg_temp.id_da('manha')));
select pg_temp.igual('e o cliente vê a vaga em Meus agendamentos', 'anon', null,
  format($c$select (public.minhas_esperas(array[%L]) -> 0 -> 'tem_vaga')$c$, pg_temp.codigo('manha')), 'true');

insert into privado.lista_de_espera (salao_id, data, itens, periodo, nome, telefone, codigo_hash)
values ('00000000-0000-4000-8000-000000000001', (now() at time zone 'America/Sao_Paulo')::date - 1, '[{"servico_id": 1}]', 'qualquer', 'Cliente Exemplo', '00900000979', extensions.gen_random_bytes(32));
select pg_temp.avisos();
select pg_temp.confere('a rodada apaga as esperas de dias que passaram',
  not exists (select 1 from privado.lista_de_espera where telefone = '00900000979'));
select pg_temp.recusa('o visitante não roda os avisos', 'anon', null, 'select public.esperas_para_avisar()');
select pg_temp.recusa('a equipe não roda os avisos', 'authenticated', 'a0000000-0000-4000-8000-000000000001', 'select public.esperas_para_avisar()');
select pg_temp.recusa('a equipe não marca avisos do servidor', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select public.marcar_esperas_avisadas(null, null)');


select pg_temp.confere('--- SAI DA LISTA AO AGENDAR', true);

select pg_temp.guarde('vai_agendar', pg_temp.aceita('espera de corte', 'service_role', null,
  pg_temp.entrar('00900000981', pg_temp.lido('d4')::date, '[{"servico_id": 1}]', 'null', 'qualquer')));
select pg_temp.aceita('a mesma pessoa espera em outro dia', 'service_role', null,
  pg_temp.entrar('00900000981', pg_temp.lido('d6')::date, '[{"servico_id": 1}]', 'null', 'qualquer'));
select pg_temp.aceita('ela agenda naquele dia', 'service_role', null,
  format($c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L::timestamptz, 'Cliente Espera Exemplo', '00900000981')$c$,
    (pg_temp.lido('d4')::date + time '15:00') at time zone 'America/Sao_Paulo'));
select pg_temp.confere('e sai da lista daquele dia', not exists (select 1 from privado.lista_de_espera where id = pg_temp.id_da('vai_agendar')));
select pg_temp.confere('a espera do outro dia continua',
  exists (select 1 from privado.lista_de_espera where telefone = '00900000981' and data = pg_temp.lido('d6')::date));


select pg_temp.confere('--- REMOVER DADOS DO CLIENTE', true);

insert into public.clientes (salao_id, nome, telefone) values ('00000000-0000-4000-8000-000000000001', 'Cliente Que Sai Exemplo', '00900000991');
update public.agendamentos a set status = 'cancelado', forma_recebida = null
where a.profissional_id = 1 and a.status <> 'cancelado'
  and tstzrange(a.inicio, a.fim) && tstzrange(now() - interval '20 days', now() - interval '20 days' + interval '30 minutes');
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_recebida)
select '00000000-0000-4000-8000-000000000001', id, 1, now() - interval '20 days', now() - interval '20 days' + interval '30 minutes', 'concluido', 45, 'dinheiro'
from public.clientes where telefone = '00900000991';
select pg_temp.aceita('o cliente que vai sair entra na lista', 'service_role', null,
  pg_temp.entrar('00900000991', pg_temp.lido('d6')::date, '[{"servico_id": 1}]', 'null', 'qualquer'));
select pg_temp.igual('remover os dados do cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_dados_do_cliente(%s))$c$, (select id from public.clientes where telefone = '00900000991')), '"anonimizado"');
select pg_temp.confere('apaga as esperas dele', not exists (select 1 from privado.lista_de_espera where telefone = '00900000991'));
select pg_temp.confere('e não mexe nas esperas de outros',
  exists (select 1 from privado.lista_de_espera where telefone = '00900000981'));


select pg_temp.confere('--- SEGURANÇA', true);

select pg_temp.confere('RLS ligado e nenhuma permissão na tabela',
  (select relrowsecurity from pg_class where oid = 'privado.lista_de_espera'::regclass)
  and not has_table_privilege('anon', 'privado.lista_de_espera', 'select, insert, update, delete')
  and not has_table_privilege('authenticated', 'privado.lista_de_espera', 'select, insert, update, delete'));
select pg_temp.confere('as funções são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""'])
   from pg_proc p where p.proname in ('entrar_na_lista_de_espera', 'minhas_esperas', 'sair_da_lista_de_espera', 'lista_de_espera_do_dia',
     'marcar_avisado_na_espera', 'esperas_para_avisar', 'marcar_esperas_avisadas', 'faz_tudo_da_espera', 'vaga_na_espera',
     'servicos_da_espera', 'espera_para_o_cliente', 'vejo_a_espera', 'sair_da_espera_ao_agendar')));
select pg_temp.confere('o cliente entra, lê e sai; a equipe lê e marca; o servidor avisa',
  has_function_privilege('service_role', 'public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text)', 'execute')
  and has_function_privilege('anon', 'public.minhas_esperas(text[])', 'execute')
  and has_function_privilege('anon', 'public.sair_da_lista_de_espera(bigint, text)', 'execute')
  and not has_function_privilege('anon', 'public.lista_de_espera_do_dia(date)', 'execute')
  and has_function_privilege('authenticated', 'public.lista_de_espera_do_dia(date)', 'execute')
  and has_function_privilege('authenticated', 'public.marcar_avisado_na_espera(bigint)', 'execute')
  and has_function_privilege('service_role', 'public.esperas_para_avisar()', 'execute')
  and not has_function_privilege('authenticated', 'public.esperas_para_avisar()', 'execute'));
select pg_temp.confere('as funções de apoio não ficam liberadas para ninguém',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute'))
   from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in
     ('faz_tudo_da_espera', 'vaga_na_espera', 'servicos_da_espera', 'dia_da_espera', 'espera_para_o_cliente', 'vejo_a_espera', 'sair_da_espera_ao_agendar')));
select pg_temp.confere('os gatilhos de sair ao agendar e do tempo real existem',
  exists (select 1 from pg_trigger where tgname = 'sair_da_espera_ao_agendar' and tgrelid = 'public.agendamentos'::regclass)
  and exists (select 1 from pg_trigger where tgname = 'avisar_mudanca' and tgrelid = 'privado.lista_de_espera'::regclass));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
