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
  ('a0000000-0000-4000-8000-000000000002', 'ana@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000003', 'carla@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000005', 'outro@exemplo.com');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002' where id = 2;
insert into public.profissionais (salao_id, user_id, nome, telefone, papel, ativo)
values ('00000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000003', 'Carla Dias', '00900000012', 'profissional', false);

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000002', 'outro-salao', 'Outro Salão');
insert into public.profissionais (salao_id, user_id, nome, papel)
values ('00000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000005', 'Pessoa do Outro', 'dono');
insert into public.clientes (salao_id, nome, telefone) values ('00000000-0000-4000-8000-000000000002', 'Cliente do Outro', '00900000001');
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status)
select '00000000-0000-4000-8000-000000000002', c.id, p.id, pg_temp.momento(3, '10:00'), pg_temp.momento(3, '10:30'), 'cancelado'
from public.clientes c, public.profissionais p
where c.salao_id = '00000000-0000-4000-8000-000000000002' and p.salao_id = '00000000-0000-4000-8000-000000000002';
select pg_temp.guarde('do_outro', to_jsonb(max(id))) from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000002';

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status) values
  ('00000000-0000-4000-8000-000000000001', 5, 1, pg_temp.momento(4, '10:00'), pg_temp.momento(4, '10:30'), 'cancelado'),
  ('00000000-0000-4000-8000-000000000001', 6, 1, pg_temp.momento(4, '11:00'), pg_temp.momento(4, '11:30'), 'cancelado'),
  ('00000000-0000-4000-8000-000000000001', 7, 2, pg_temp.momento(4, '14:00'), pg_temp.momento(4, '14:30'), 'cancelado');
select pg_temp.guarde('roberto_a', to_jsonb(id)) from public.agendamentos where cliente_id = 5 and inicio = pg_temp.momento(4, '10:00');
select pg_temp.guarde('roberto_b', to_jsonb(id)) from public.agendamentos where cliente_id = 6 and inicio = pg_temp.momento(4, '11:00');
select pg_temp.guarde('ana_c', to_jsonb(id)) from public.agendamentos where cliente_id = 7 and inicio = pg_temp.momento(4, '14:00');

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

select pg_temp.confere('coluna agendamentos.removido_da_agenda_em (timestamptz, vazia por padrão)',
  exists (select 1 from information_schema.columns c
          where c.table_schema = 'public' and c.table_name = 'agendamentos' and c.column_name = 'removido_da_agenda_em'
            and c.data_type = 'timestamp with time zone' and c.is_nullable = 'YES' and c.column_default is null));
select pg_temp.confere('nenhum agendamento começa removido da agenda',
  not exists (select 1 from public.agendamentos where removido_da_agenda_em is not null));
select pg_temp.confere('a equipe lê a coluna nova, o visitante não',
  has_column_privilege('authenticated', 'public.agendamentos', 'removido_da_agenda_em', 'select')
  and not has_column_privilege('anon', 'public.agendamentos', 'removido_da_agenda_em', 'select'));
select pg_temp.confere('a equipe continua sem ler o codigo_hash',
  not has_column_privilege('authenticated', 'public.agendamentos', 'codigo_hash', 'select'));
select pg_temp.confere('ninguém da API grava a coluna nova direto',
  not has_column_privilege('authenticated', 'public.agendamentos', 'removido_da_agenda_em', 'update')
  and not has_column_privilege('anon', 'public.agendamentos', 'removido_da_agenda_em', 'update'));
select pg_temp.confere('remover_da_agenda é security definer com search_path vazio',
  (select p.prosecdef and p.proconfig = array['search_path=""'] from pg_proc p where p.oid = 'public.remover_da_agenda(bigint[])'::regprocedure));
select pg_temp.confere('remover_da_agenda liberada só para authenticated',
  has_function_privilege('authenticated', 'public.remover_da_agenda(bigint[])', 'execute')
  and not has_function_privilege('anon', 'public.remover_da_agenda(bigint[])', 'execute')
  and not exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = 'public.remover_da_agenda(bigint[])'::regprocedure and a.grantee = 0));
select pg_temp.confere('o banco recusa marcar como removido um agendamento que não está cancelado',
  (select (pg_temp.rodar('postgres', null, 'update public.agendamentos set removido_da_agenda_em = now() where id = 10') ->> 'erro') like '%removido_da_agenda_so_cancelado%'));


select pg_temp.confere('--- QUEM PODE REMOVER', true);

select pg_temp.recusa('visitante não chama remover_da_agenda', 'anon', null,
  $c$select to_jsonb(public.remover_da_agenda(array[7]::bigint[]))$c$, 'permission denied');
select pg_temp.recusa('Ana não grava a coluna direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$update public.agendamentos set removido_da_agenda_em = now() where id = 13$c$, 'permission denied');
select pg_temp.recusa('Ana não remove o cancelado do Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.remover_da_agenda(array[%s]::bigint[]))$c$, pg_temp.lido('roberto_a')), 'nao_encontrado');
select pg_temp.recusa('Ana não remove o próprio agendamento que não está cancelado (12)', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.remover_da_agenda(array[12]::bigint[]))$c$, 'nao_cancelado');
select pg_temp.recusa('dono não remove agendamento do outro salão', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_da_agenda(array[%s]::bigint[]))$c$, pg_temp.lido('do_outro')), 'nao_encontrado');
select pg_temp.recusa('dono do outro salão não remove cancelado deste salão', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  $c$select to_jsonb(public.remover_da_agenda(array[13]::bigint[]))$c$, 'nao_encontrado');
select pg_temp.recusa('profissional desativada não remove nada', 'authenticated', 'a0000000-0000-4000-8000-000000000003',
  $c$select to_jsonb(public.remover_da_agenda(array[13]::bigint[]))$c$, 'sem_permissao');
select pg_temp.recusa('id que não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_da_agenda(array[999999]::bigint[]))$c$, 'nao_encontrado');
select pg_temp.recusa('lista vazia', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_da_agenda(array[]::bigint[]))$c$, 'pedido_invalido');
select pg_temp.recusa('lista nula', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_da_agenda(null))$c$, 'pedido_invalido');
select pg_temp.recusa('lista com id nulo', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_da_agenda(array[13, null]::bigint[]))$c$, 'pedido_invalido');
select pg_temp.recusa('mais de 200 ids', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_da_agenda(array(select 13::bigint from generate_series(1, 201))))$c$, 'pedido_invalido');
select pg_temp.recusa('lote com um agendamento não cancelado não remove nenhum', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_da_agenda(array[%s, 10]::bigint[]))$c$, pg_temp.lido('roberto_a')), 'nao_cancelado');
select pg_temp.confere('... e o cancelado do lote recusado continua na agenda',
  (select removido_da_agenda_em is null from public.agendamentos where id = pg_temp.lido('roberto_a')::bigint));
select pg_temp.recusa('Ana num lote com o dela e um do Roberto não remove nenhum', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.remover_da_agenda(array[13, %s]::bigint[]))$c$, pg_temp.lido('roberto_a')), 'nao_encontrado');
select pg_temp.confere('... e o 13 continua na agenda',
  (select removido_da_agenda_em is null from public.agendamentos where id = 13));
select pg_temp.confere('as recusas não mandaram aviso', pg_temp.avisos() = '');


select pg_temp.confere('--- REMOVER', true);

select pg_temp.igual('Ana remove o próprio cancelado (13)', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.remover_da_agenda(array[13]::bigint[]))$c$, '1');
select pg_temp.confere('o 13 continua no banco, cancelado, com a data de remoção',
  (select status = 'cancelado' and removido_da_agenda_em is not null from public.agendamentos where id = 13));
select pg_temp.confere('remover avisa "agendamentos" no canal do salão (a outra Agenda recarrega)', pg_temp.avisos() = 'agendamentos');
select pg_temp.igual('Ana lê a data de remoção pela API', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(removido_da_agenda_em is not null) from public.agendamentos where id = 13$c$, 'true');
select pg_temp.igual('remover de novo não muda nada (devolve 0)', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.remover_da_agenda(array[13]::bigint[]))$c$, '0');
select pg_temp.igual('dono remove os cancelados do dia de uma vez (dois do Roberto e um da Ana)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_da_agenda(array[%s, %s, %s]::bigint[]))$c$,
    pg_temp.lido('roberto_a'), pg_temp.lido('roberto_b'), pg_temp.lido('ana_c')), '3');
select pg_temp.confere('... com um aviso só', pg_temp.avisos() = 'agendamentos');
select pg_temp.igual('ids repetidos contam uma vez', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_da_agenda(array[7, 7]::bigint[]))$c$, '1');
select pg_temp.recusa('o removido continua sem poder voltar para agendado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.mudar_status_agendamento(13, 'agendado'))$c$, 'mudanca_invalida');


select pg_temp.confere('--- O HISTÓRICO CONTINUA', true);

select pg_temp.igual('o dono continua vendo os removidos pela API (Resumo e ficha leem a tabela)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(count(*)) from public.agendamentos where status = 'cancelado' and id in (7, 13, %s, %s, %s)$c$,
    pg_temp.lido('roberto_a'), pg_temp.lido('roberto_b'), pg_temp.lido('ana_c')), '5');
select pg_temp.igual('a Ana continua vendo o histórico da Camila, com o cancelado removido', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from public.agendamentos where cliente_id = 7 and status = 'cancelado'$c$, '2');
select pg_temp.confere('nada foi apagado: 18 agendamentos do 02 e os 3 do teste',
  (select count(*) from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001') = 21);
select pg_temp.confere('os 5 cancelados removidos continuam no banco (o Resumo conta por status)',
  (select count(*) from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and status = 'cancelado'
     and removido_da_agenda_em is not null) = 5);


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
