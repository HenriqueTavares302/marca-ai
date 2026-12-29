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
  ('a0000000-0000-4000-8000-000000000004', 'cliente@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000005', 'outro@exemplo.com');

update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002' where id = 2;
insert into public.profissionais (salao_id, user_id, nome, telefone, papel, ativo)
values ('00000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000003', 'Carla Dias', '00900000012', 'profissional', false);
select pg_temp.guarde('carla', to_jsonb(id)) from public.profissionais where nome = 'Carla Dias';

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000002', 'outro-salao', 'Outro Salão');
insert into public.profissionais (salao_id, user_id, nome, papel)
values ('00000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000005', 'Pessoa do Outro', 'dono');
insert into public.categorias (salao_id, nome) values ('00000000-0000-4000-8000-000000000002', 'Corte');
insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
select '00000000-0000-4000-8000-000000000002', id, 'Serviço do outro', 30, 10 from public.categorias where salao_id = '00000000-0000-4000-8000-000000000002';
insert into public.clientes (salao_id, nome, telefone) values ('00000000-0000-4000-8000-000000000002', 'Cliente do Outro', '00900000001');
select pg_temp.guarde('servico_do_outro', to_jsonb(id)) from public.servicos where nome = 'Serviço do outro';

update public.servicos set ativo = false where id = 3;
update public.servico_variacoes set ativa = false where id = 9;
update public.profissional_servicos set preco = 50 where profissional_id = 2 and servico_id = 1;

insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo) values
  ('00000000-0000-4000-8000-000000000001', 2, pg_temp.momento(4, '00:00'), pg_temp.momento(4, '00:00') + interval '1 day', 'Médico'),
  ('00000000-0000-4000-8000-000000000001', 1, pg_temp.momento(6, '00:00'), pg_temp.momento(6, '00:00') + interval '1 day', 'Curso');

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, codigo_hash)
values ('00000000-0000-4000-8000-000000000001', 8, pg_temp.lido('carla')::bigint,
  now() + interval '60 minutes', now() + interval '90 minutes', extensions.digest('codigo-dentro-de-2-horas', 'sha256'));
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim)
values ('00000000-0000-4000-8000-000000000001', 8, pg_temp.lido('carla')::bigint,
  pg_temp.momento(5, '10:00'), pg_temp.momento(5, '10:30'));

select pg_temp.guarde('total_agendamentos', to_jsonb(count(*))) from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.guarde('total_clientes', to_jsonb(count(*))) from public.clientes where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.guarde('agendamentos_da_mariana', to_jsonb(count(*))) from public.agendamentos where cliente_id = 1;


select pg_temp.confere('--- VISITANTE (anon, sem login)', true);

select pg_temp.recusa('visitante não lê a tabela ' || t, 'anon', null, format('select to_jsonb(count(*)) from public.%I', t), 'permission denied')
from unnest(array[
  'salao', 'profissionais', 'categorias', 'servicos', 'servico_variacoes', 'profissional_servicos',
  'profissional_variacoes', 'horarios_trabalho', 'bloqueios', 'clientes', 'agendamentos', 'agendamento_servicos'
]) t;

select pg_temp.recusa('visitante não altera preço direto na tabela', 'anon', null,
  $c$update public.servicos set preco = 1 where id = 1$c$, 'permission denied');

select pg_temp.guarde('vitrine', pg_temp.aceita('visitante abre a vitrine', 'anon', null, $c$select public.vitrine('salao-exemplo')$c$));

select pg_temp.confere('vitrine: profissionais só com id, nome e foto',
  (select bool_and((select array_agg(k order by k) from jsonb_object_keys(p) k) = array['foto_url', 'id', 'nome'])
   from jsonb_array_elements(pg_temp.lido('vitrine')::jsonb -> 'profissionais') p));
select pg_temp.confere('vitrine: sem user_id, papel, telefone de profissional, bloqueio ou observação',
  pg_temp.lido('vitrine') not like '%user_id%' and pg_temp.lido('vitrine') not like '%papel%'
  and pg_temp.lido('vitrine') not like '%00900000010%' and pg_temp.lido('vitrine') not like '%00900000011%'
  and pg_temp.lido('vitrine') not like '%bloqueio%' and pg_temp.lido('vitrine') not like '%Folga%'
  and pg_temp.lido('vitrine') not like '%Médico%' and pg_temp.lido('vitrine') not like '%observac%'
  and pg_temp.lido('vitrine') not like '%Alergia%');
select pg_temp.confere('vitrine: sem profissional inativo (Carla)', pg_temp.lido('vitrine') not like '%Carla%');
select pg_temp.confere('vitrine: sem serviço inativo (Corte infantil)', pg_temp.lido('vitrine') not like '%Corte infantil%');
select pg_temp.confere('vitrine: sem variação inativa (id 9)',
  not exists (select 1 from jsonb_array_elements(pg_temp.lido('vitrine')::jsonb -> 'variacoes') v where (v ->> 'id')::int = 9));
select pg_temp.confere('vitrine: traz o preço próprio da Ana (R$ 50 no corte masculino)',
  exists (select 1 from jsonb_array_elements(pg_temp.lido('vitrine')::jsonb -> 'profissional_servicos') x
          where (x ->> 'profissional_id')::int = 2 and (x ->> 'servico_id')::int = 1 and (x ->> 'preco')::numeric = 50));
select pg_temp.confere('vitrine: nada do outro salão', pg_temp.lido('vitrine') not like '%Serviço do outro%');
select pg_temp.recusa('vitrine de salão que não existe', 'anon', null, $c$select public.vitrine('nao-existe')$c$, 'salao_nao_encontrado');

select pg_temp.guarde('ag1', pg_temp.aceita('visitante agenda corte com o Roberto', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1, "preco": 1}]', 1, %L, 'Visitante Um', '00900000090', 'Primeira vez', 'salao')$c$,
  pg_temp.momento(3, '09:00'))));
select pg_temp.confere('preço vem do banco, não do aparelho (R$ 45, ignorou o 1)', (pg_temp.lido('ag1')::jsonb ->> 'valor_total')::numeric = 45);
select pg_temp.confere('devolve um código secreto de 64 caracteres', pg_temp.lido('ag1')::jsonb ->> 'codigo' ~ '^[0-9a-f]{64}$');
select pg_temp.confere('banco guarda só o hash do código',
  (select a.codigo_hash = extensions.digest(pg_temp.lido('ag1')::jsonb ->> 'codigo', 'sha256')
   from public.agendamentos a where a.id = (pg_temp.lido('ag1')::jsonb ->> 'id')::bigint)
  and not exists (select 1 from public.agendamentos a where encode(a.codigo_hash, 'hex') = pg_temp.lido('ag1')::jsonb ->> 'codigo'));
select pg_temp.confere('resposta sem observação do agendamento', pg_temp.lido('ag1') not like '%Primeira vez%');

select pg_temp.guarde('ag2', pg_temp.aceita('visitante agenda com "qualquer profissional"', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', null, %L, 'Visitante Dois', '00900000091')$c$,
  pg_temp.momento(3, '09:00'))));
select pg_temp.confere('"qualquer" pegou a Ana (Roberto ocupado) com o preço dela (R$ 50)',
  (pg_temp.lido('ag2')::jsonb #>> '{profissional,id}')::int = 2 and (pg_temp.lido('ag2')::jsonb ->> 'valor_total')::numeric = 50);

select pg_temp.guarde('ag3', pg_temp.aceita('visitante agenda tintura médio (variação)', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 4, "variacao_id": 2}]', 1, %L, 'Visitante Três', '00900000092')$c$,
  pg_temp.momento(3, '13:00'))));
select pg_temp.confere('variação: preço R$ 150 e 110 min',
  (pg_temp.lido('ag3')::jsonb ->> 'valor_total')::numeric = 150
  and (pg_temp.lido('ag3')::jsonb ->> 'fim')::timestamptz - (pg_temp.lido('ag3')::jsonb ->> 'inicio')::timestamptz = interval '110 minutes');

select pg_temp.recusa('horário ocupado', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '09:00')), 'horario_ocupado');
select pg_temp.recusa('horário no passado', 'service_role', null,
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, now() - interval '1 day', 'Outra Pessoa', '00900000093')$c$,
  'antecedencia_minima');
select pg_temp.recusa('antes da antecedência mínima (daqui a 10 min)', 'service_role', null,
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, date_trunc('minute', now()) + interval '10 minutes', 'Outra Pessoa', '00900000093')$c$,
  'antecedencia_minima');
select pg_temp.recusa('mais de 90 dias no futuro', 'service_role', null,
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, now() + interval '91 days', 'Outra Pessoa', '00900000093')$c$,
  'muito_distante');
select pg_temp.recusa('fora do expediente (20:00)', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '20:00')), 'fora_do_expediente');
select pg_temp.recusa('no almoço (12:00, entre os dois intervalos)', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '12:00')), 'fora_do_expediente');
select pg_temp.recusa('fora da grade de 30 min (09:10)', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 2, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '09:10')), 'fora_do_expediente');
select pg_temp.recusa('dentro de um bloqueio da Ana', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 2, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(4, '10:00')), 'horario_bloqueado');
select pg_temp.recusa('serviço inativo', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 3}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '15:00')), 'servicos_invalidos');
select pg_temp.recusa('serviço que a Ana não faz (tintura)', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 4, "variacao_id": 1}]', 2, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '15:00')), 'profissional_nao_faz_o_servico');
select pg_temp.recusa('variação de outro serviço', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 4, "variacao_id": 4}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '15:00')), 'tamanho_invalido');
select pg_temp.recusa('variação inativa', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 9, "variacao_id": 9}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '15:00')), 'tamanho_invalido');
select pg_temp.recusa('serviço com tamanho sem escolher o tamanho', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 4}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.momento(3, '15:00')), 'tamanho_invalido');
select pg_temp.recusa('serviço do outro salão', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": %s}]', 1, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.lido('servico_do_outro'), pg_temp.momento(3, '15:00')), 'servicos_invalidos');
select pg_temp.recusa('profissional inativo (Carla)', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', %s, %L, 'Outra Pessoa', '00900000093')$c$,
  pg_temp.lido('carla'), pg_temp.momento(3, '15:00')), 'profissional_invalido');
select pg_temp.recusa('Pix com o Pix desligado', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Outra Pessoa', '00900000093', null, 'pix')$c$,
  pg_temp.momento(3, '15:00')), 'forma_de_pagamento_invalida');
select pg_temp.recusa('celular inválido', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Outra Pessoa', '123')$c$,
  pg_temp.momento(3, '15:00')), 'telefone_invalido');

select pg_temp.guarde('ag_camila', pg_temp.aceita('visitante usa o celular de uma cliente já cadastrada', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Nome Digitado', '00900000007')$c$,
  pg_temp.momento(3, '15:00'))));
select pg_temp.confere('não revela o nome nem as observações do cadastro',
  pg_temp.lido('ag_camila') not like '%Camila%' and pg_temp.lido('ag_camila') not like '%Alergia%'
  and pg_temp.lido('ag_camila')::jsonb #>> '{cliente,nome}' = 'Nome Digitado');
select pg_temp.confere('não altera o cadastro existente',
  (select nome = 'Camila Martins' and observacoes = 'Alergia a amônia.' from public.clientes where id = 7));

select pg_temp.aceita('mesmo celular: 2º agendamento futuro', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Visitante Um', '00900000090')$c$,
  pg_temp.momento(3, '16:00')));
select pg_temp.aceita('mesmo celular: 3º agendamento futuro', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Visitante Um', '00900000090')$c$,
  pg_temp.momento(3, '16:30')));
update public.salao set limite_de_agendamentos_futuros = 3 where slug = 'salao-exemplo';
select pg_temp.recusa('mesmo celular: 4º agendamento futuro', 'service_role', null, format(
  $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', 1, %L, 'Visitante Um', '00900000090')$c$,
  pg_temp.momento(3, '17:00')), 'limite_de_agendamentos_3');
update public.salao set limite_de_agendamentos_futuros = null where slug = 'salao-exemplo';

select pg_temp.igual('meus agendamentos com o código certo', 'anon', null, format(
  $c$select to_jsonb(jsonb_array_length(public.meus_agendamentos(array[%L])))$c$, pg_temp.lido('ag1')::jsonb ->> 'codigo'), '1');
select pg_temp.igual('meus agendamentos com código errado vem vazio', 'anon', null,
  $c$select public.meus_agendamentos(array['codigo-que-nao-existe'])$c$, '[]');
select pg_temp.confere('meus agendamentos não traz observação nem dados do cadastro',
  (select r::text not like '%Primeira vez%' and r::text not like '%Alergia%' and r::text not like '%cliente%'
   from pg_temp.rodar('anon', null, format($c$select public.meus_agendamentos(array[%L, %L])$c$,
     pg_temp.lido('ag1')::jsonb ->> 'codigo', pg_temp.lido('ag_camila')::jsonb ->> 'codigo')) r));

select pg_temp.recusa('cancelar com o código de outro agendamento', 'anon', null, format(
  $c$select public.cancelar_agendamento(%s, %L)$c$,
  pg_temp.lido('ag1')::jsonb ->> 'id', pg_temp.lido('ag2')::jsonb ->> 'codigo'), 'nao_encontrado');
select pg_temp.recusa('cancelar a menos de 2 horas', 'anon', null, format(
  $c$select public.cancelar_agendamento(%s, 'codigo-dentro-de-2-horas')$c$,
  (select id from public.agendamentos where codigo_hash = extensions.digest('codigo-dentro-de-2-horas', 'sha256'))), 'fora_do_prazo');
select pg_temp.recusa('remarcar para horário ocupado', 'anon', null, format(
  $c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$,
  pg_temp.lido('ag2')::jsonb ->> 'id', pg_temp.lido('ag2')::jsonb ->> 'codigo', pg_temp.momento(3, '09:00')), 'horario_ocupado');
select pg_temp.guarde('remarcado', pg_temp.aceita('remarcar da Ana para o Roberto com o código', 'anon', null, format(
  $c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$,
  pg_temp.lido('ag2')::jsonb ->> 'id', pg_temp.lido('ag2')::jsonb ->> 'codigo', pg_temp.momento(3, '10:00'))));
select pg_temp.confere('remarcar com outro profissional recalcula o preço (R$ 50 → R$ 45)',
  (pg_temp.lido('remarcado')::jsonb ->> 'valor_total')::numeric = 45
  and (pg_temp.lido('remarcado')::jsonb #>> '{servicos,0,preco}')::numeric = 45);
select pg_temp.aceita('cancelar com o código certo', 'anon', null, format(
  $c$select public.cancelar_agendamento(%s, %L)$c$,
  pg_temp.lido('ag1')::jsonb ->> 'id', pg_temp.lido('ag1')::jsonb ->> 'codigo'));
select pg_temp.confere('agendamento ficou cancelado',
  (select status = 'cancelado' from public.agendamentos where id = (pg_temp.lido('ag1')::jsonb ->> 'id')::bigint));

select pg_temp.recusa('visitante não chama ' || f, 'anon', null, c, 'permission denied')
from (values
  ('privado.meu_salao', $c$select to_jsonb(privado.meu_salao())$c$),
  ('privado.calcular_itens', $c$select to_jsonb(count(*)) from privado.calcular_itens(null, 1, '[]')$c$),
  ('salao_criar_agendamento', $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, now() + interval '3 days', 1))$c$),
  ('mudar_status_agendamento', $c$select to_jsonb(public.mudar_status_agendamento(9, 'cancelado'))$c$),
  ('remover_dados_do_cliente', $c$select to_jsonb(public.remover_dados_do_cliente(8))$c$)
) as x (f, c);




select pg_temp.confere('--- PROFISSIONAL (Ana)', true);

select pg_temp.igual('Ana não vê agendamento do colega com cliente que não é dela (Bruno com Roberto)',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from public.agendamentos where id in (8, 16)$c$, '0');
select pg_temp.igual('Ana não vê o cliente que nunca atendeu (Bruno)',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from public.clientes where id = 8$c$, '0');
select pg_temp.igual('Ana vê a ficha inteira da Mariana, inclusive o agendamento com o Roberto',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from public.agendamentos where cliente_id = 1$c$, pg_temp.lido('agendamentos_da_mariana')::jsonb);
select pg_temp.igual('Ana vê o agendamento 10 (Mariana com o Roberto) e os itens dele',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from public.agendamento_servicos where agendamento_id = 10$c$, '1');
select pg_temp.igual('Ana lê as observações de quem ela atende (Patrícia)',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(observacoes) from public.clientes where id = 3$c$, '"Coloração 6.0 com 20 volumes."');
select pg_temp.igual('Ana não vê horários de trabalho do Roberto',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from public.horarios_trabalho where profissional_id = 1$c$, '0');
select pg_temp.igual('Ana não vê bloqueios do Roberto',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from public.bloqueios where profissional_id = 1$c$, '0');
select pg_temp.igual('Ana vê os próprios bloqueios',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*) > 0) from public.bloqueios where profissional_id = 2$c$, 'true');
select pg_temp.igual('Ana não vê nada do outro salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb((select count(*) from public.clientes where salao_id = '00000000-0000-4000-8000-000000000002')
    + (select count(*) from public.servicos where salao_id = '00000000-0000-4000-8000-000000000002'))$c$, '0');

select pg_temp.guarde('cliente_da_ana', pg_temp.aceita('Ana cadastra uma cliente nova',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$with novo as (
    insert into public.clientes (salao_id, nome, telefone, observacoes)
    values ('00000000-0000-4000-8000-000000000001', 'Cliente da Ana', '00900000050', 'Cabelo fino.')
    returning id
  ) select to_jsonb(id) from novo$c$));
select pg_temp.confere('o banco marca a Ana como quem cadastrou',
  (select criado_por_profissional_id = 2 from public.clientes where id = pg_temp.lido('cliente_da_ana')::bigint));
select pg_temp.recusa('Ana não escolhe quem cadastrou',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$insert into public.clientes (salao_id, nome, telefone, criado_por_profissional_id)
     values ('00000000-0000-4000-8000-000000000001', 'Outra', '00900000051', 1)$c$, 'permission denied');
select pg_temp.recusa('Ana não cadastra cliente no outro salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$insert into public.clientes (salao_id, nome, telefone) values ('00000000-0000-4000-8000-000000000002', 'Outra', '00900000052')$c$,
  'row-level security');
select pg_temp.igual('Ana altera observação de quem ela atende',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$with u as (update public.clientes set observacoes = 'Coloração 6.0.' where id = 3 returning 1) select to_jsonb(count(*)) from u$c$, '1');
select pg_temp.igual('Ana não altera cliente que não pode ver (Bruno)',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$with u as (update public.clientes set nome = 'Trocado' where id = 8 returning 1) select to_jsonb(count(*)) from u$c$, '0');
select pg_temp.recusa('Ana não apaga cliente direto',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$delete from public.clientes where id = 3$c$, 'permission denied');

select pg_temp.recusa('Ana não cria agendamento para o colega',
  'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 1, %L, 3))$c$, pg_temp.momento(3, '14:00')), 'sem_permissao');
select pg_temp.recusa('Ana não agenda cliente que não pode ver (Bruno)',
  'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 2, %L, 8))$c$, pg_temp.momento(3, '14:00')), 'cliente_nao_encontrado');
select pg_temp.guarde('ag_ana', pg_temp.aceita('Ana cria agendamento para ela mesma',
  'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 2, %L, 3))$c$, pg_temp.momento(3, '14:00'))));
select pg_temp.confere('agendamento pelo salão usa o preço próprio da Ana (R$ 50)',
  (select valor_total = 50 from public.agendamentos where id = pg_temp.lido('ag_ana')::bigint));
select pg_temp.recusa('Ana não muda status de agendamento do colega (10)',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.mudar_status_agendamento(10, 'faltou'))$c$, 'nao_encontrado');
select pg_temp.aceita('Ana conclui o próprio atendimento (12) com valor e forma',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.mudar_status_agendamento(12, 'concluido', 50, 'pix'))$c$);
select pg_temp.recusa('concluir sem forma recebida',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.mudar_status_agendamento(14, 'concluido', 90))$c$, 'recebimento_invalido');
select pg_temp.recusa('cancelado não volta para agendado',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.mudar_status_agendamento(13, 'agendado'))$c$, 'mudanca_invalida');
select pg_temp.recusa('Ana não remove dados de cliente',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(public.remover_dados_do_cliente(4))$c$, 'sem_permissao');
select pg_temp.recusa('Ana não escreve direto em agendamentos',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$update public.agendamentos set valor_total = 1 where id = 12$c$, 'permission denied');

select pg_temp.igual('Ana não altera preço de serviço',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$with u as (update public.servicos set preco = 1 where id = 1 returning 1) select to_jsonb(count(*)) from u$c$, '0');
select pg_temp.igual('Ana não altera o próprio preço',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$with u as (update public.profissional_servicos set preco = 1 where profissional_id = 2 returning 1) select to_jsonb(count(*)) from u$c$, '0');
select pg_temp.recusa('Ana não cria serviço',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco) values ('00000000-0000-4000-8000-000000000001', 1, 'Novo', 30, 10)$c$,
  'row-level security');
select pg_temp.igual('Ana não altera as configurações do salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$with u as (update public.salao set nome = 'Outro Nome' returning 1) select to_jsonb(count(*)) from u$c$, '0');
select pg_temp.igual('Ana não vira dona',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$with u as (update public.profissionais set papel = 'dono' where id = 2 returning 1) select to_jsonb(count(*)) from u$c$, '0');
select pg_temp.recusa('Ana não troca o user_id de ninguém',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$update public.profissionais set user_id = null where id = 2$c$, 'permission denied');
select pg_temp.recusa('Ana não cria horário para o Roberto',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim) values ('00000000-0000-4000-8000-000000000001', 1, 0, '10:00', '12:00')$c$,
  'row-level security');
select pg_temp.aceita('Ana cria o próprio horário (domingo 10–12)',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim) values ('00000000-0000-4000-8000-000000000001', 2, 0, '10:00', '12:00')$c$);
select pg_temp.aceita('Ana cria o próprio bloqueio',
  'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo) values ('00000000-0000-4000-8000-000000000001', 2, %L, %L, 'Dentista')$c$,
  pg_temp.momento(7, '09:00'), pg_temp.momento(7, '10:00')));
select pg_temp.recusa('Ana não cria bloqueio para o Roberto',
  'authenticated', 'a0000000-0000-4000-8000-000000000002', format(
  $c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo) values ('00000000-0000-4000-8000-000000000001', 1, %L, %L, 'Teste')$c$,
  pg_temp.momento(7, '09:00'), pg_temp.momento(7, '10:00')), 'row-level security');


select pg_temp.confere('--- OUTROS LOGINS', true);

select pg_temp.igual('profissional desativado (Carla) não vê nada',
  'authenticated', 'a0000000-0000-4000-8000-000000000003',
  $c$select to_jsonb((select count(*) from public.agendamentos) + (select count(*) from public.clientes)
    + (select count(*) from public.servicos) + (select count(*) from public.salao))$c$, '0');
select pg_temp.recusa('profissional desativado não agenda pelo salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000003', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 2, %L, 1))$c$, pg_temp.momento(3, '17:00')), 'sem_permissao');
select pg_temp.igual('usuário logado que não é profissional não vê nada',
  'authenticated', 'a0000000-0000-4000-8000-000000000004',
  $c$select to_jsonb((select count(*) from public.agendamentos) + (select count(*) from public.clientes)
    + (select count(*) from public.profissionais) + (select count(*) from public.salao))$c$, '0');
select pg_temp.aceita('usuário logado que não é profissional abre a vitrine',
  'authenticated', 'a0000000-0000-4000-8000-000000000004',
  $c$select public.vitrine('salao-exemplo')$c$);
select pg_temp.igual('dono do outro salão não vê o Salão Exemplo',
  'authenticated', 'a0000000-0000-4000-8000-000000000005',
  $c$select to_jsonb((select count(*) from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001')
    + (select count(*) from public.clientes where salao_id = '00000000-0000-4000-8000-000000000001'))$c$, '0');
select pg_temp.igual('dono do outro salão vê o próprio cliente',
  'authenticated', 'a0000000-0000-4000-8000-000000000005',
  $c$select to_jsonb(count(*)) from public.clientes$c$, '1');
select pg_temp.recusa('dono do outro salão não muda status no Salão Exemplo',
  'authenticated', 'a0000000-0000-4000-8000-000000000005',
  $c$select to_jsonb(public.mudar_status_agendamento(9, 'cancelado'))$c$, 'nao_encontrado');


select pg_temp.confere('--- DONO (Roberto)', true);

select pg_temp.igual('dono vê todos os agendamentos do salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(*)) from public.agendamentos$c$,
  (select to_jsonb(count(*)) from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.recusa('dono não lê o hash do código secreto (agendamentos.codigo_hash)',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(codigo_hash)) from public.agendamentos$c$, 'permission denied');
select pg_temp.recusa('Ana não lê o hash do código secreto',
  'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(codigo_hash)) from public.agendamentos$c$, 'permission denied');
select pg_temp.igual('dono lê as outras colunas dos agendamentos',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(*)) from (select id, salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total,
    forma_pagamento, pago, forma_recebida, observacoes, criado_em from public.agendamentos where id = 9) x$c$, '1');
select pg_temp.igual('dono vê todos os clientes do salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(*)) from public.clientes$c$,
  (select to_jsonb(count(*)) from public.clientes where salao_id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.igual('dono vê a cliente que a Ana cadastrou',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(nome) from public.clientes where id = %s$c$, pg_temp.lido('cliente_da_ana')), '"Cliente da Ana"');
select pg_temp.igual('dono lê as observações',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(observacoes) from public.clientes where id = 7$c$, '"Alergia a amônia."');
select pg_temp.igual('dono vê horários de todos',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(distinct profissional_id)) from public.horarios_trabalho$c$, '2');
select pg_temp.igual('dono altera preço',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$with u as (update public.servicos set preco = 48 where id = 1 returning 1) select to_jsonb(count(*)) from u$c$, '1');
select pg_temp.aceita('dono cria serviço',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco) values ('00000000-0000-4000-8000-000000000001', 1, 'Serviço novo', 30, 10)$c$);
select pg_temp.recusa('dono não cria serviço no outro salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco) values ('00000000-0000-4000-8000-000000000002', %s, 'Intruso', 30, 10)$c$,
    (select id from public.categorias where salao_id = '00000000-0000-4000-8000-000000000002')), 'row-level security');
select pg_temp.aceita('dono cria horário para a Ana',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim) values ('00000000-0000-4000-8000-000000000001', 2, 1, '09:00', '12:00')$c$);
select pg_temp.aceita('dono cria agendamento para a Ana',
  'authenticated', 'a0000000-0000-4000-8000-000000000001', format(
  $c$select to_jsonb(public.salao_criar_agendamento('[{"servico_id": 1}]', 2, %L, 1))$c$, pg_temp.momento(3, '15:00')));
select pg_temp.aceita('dono conclui atendimento da Ana (14)',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.mudar_status_agendamento(14, 'concluido', 90, 'dinheiro'))$c$);
select pg_temp.aceita('dono altera configuração do salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.salao set descricao = 'Nova descrição.'$c$);
select pg_temp.aceita('dono desativa a Ana',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.profissionais set ativo = false where id = 2$c$);
update public.profissionais set ativo = true where id = 2;
select pg_temp.recusa('dono não deixa o salão sem dono',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.profissionais set papel = 'profissional' where id = 1$c$, 'ultimo_dono');
select pg_temp.recusa('dono não troca user_id pela API',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.profissionais set user_id = null where id = 2$c$, 'permission denied');
select pg_temp.recusa('remover dados com agendamento futuro (Bruno)',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_dados_do_cliente(8))$c$, 'tem_agendamento_futuro');
select pg_temp.igual('remover dados de quem só tem histórico (Fernanda) anonimiza',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(public.remover_dados_do_cliente(6))$c$, '"anonimizado"');
select pg_temp.confere('Fernanda virou "Cliente removido" sem celular nem observações',
  (select nome = 'Cliente removido' and telefone is null and observacoes is null from public.clientes where id = 6));
select pg_temp.igual('remover dados de quem nunca agendou apaga o cadastro',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_dados_do_cliente(%s))$c$, pg_temp.lido('cliente_da_ana')), '"apagado"');
select pg_temp.recusa('dono não remove cliente do outro salão',
  'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_dados_do_cliente(%s))$c$,
    (select id from public.clientes where salao_id = '00000000-0000-4000-8000-000000000002')), 'cliente_nao_encontrado');


select pg_temp.confere('--- PERMISSÕES', true);

select pg_temp.confere('anon não tem permissão em nenhuma tabela',
  (select bool_and(not has_table_privilege('anon', c.oid, 'select, insert, update, delete'))
   from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'));
select pg_temp.confere('anon não tem permissão em nenhuma coluna do public e do privado',
  (select bool_and(not has_any_column_privilege('anon', c.oid, 'select, insert, update, references'))
   from pg_class c where c.relnamespace in ('public'::regnamespace, 'privado'::regnamespace) and c.relkind in ('r', 'p', 'v', 'm', 'f')));
select pg_temp.confere('authenticated não tem permissão em nenhuma coluna do privado',
  (select bool_and(not has_any_column_privilege('authenticated', c.oid, 'select, insert, update, references'))
   from pg_class c where c.relnamespace = 'privado'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f')));
select pg_temp.confere('authenticated lê todas as colunas do public, menos o codigo_hash dos agendamentos',
  (select string_agg(c.relname || '.' || a.attname, ',' order by c.relname, a.attname)
   from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
     and not has_column_privilege('authenticated', c.oid, a.attname, 'select'))
  = 'agendamentos.codigo_hash'
  and not has_column_privilege('authenticated', 'public.agendamentos', 'codigo_hash', 'select'));
select pg_temp.confere('authenticated não grava as colunas sensíveis',
  not has_column_privilege('authenticated', 'public.profissionais', 'user_id', 'insert, update')
  and not has_column_privilege('authenticated', 'public.profissionais', 'salao_id', 'update')
  and not has_column_privilege('authenticated', 'public.clientes', 'user_id', 'insert, update')
  and not has_column_privilege('authenticated', 'public.clientes', 'salao_id', 'update')
  and not has_column_privilege('authenticated', 'public.clientes', 'criado_por_profissional_id', 'insert, update')
  and not has_column_privilege('authenticated', 'public.clientes', 'removido_em', 'insert, update')
  and not has_column_privilege('authenticated', 'public.clientes', 'sem_retorno_em', 'insert, update')
  and not has_column_privilege('authenticated', 'public.salao', 'id', 'insert, update')
  and not has_column_privilege('authenticated', 'public.salao', 'slug', 'insert, update')
  and not has_column_privilege('authenticated', 'public.salao', 'foto_capa_url', 'insert, update')
  and not has_column_privilege('authenticated', 'public.salao', 'pix_ativo', 'insert, update')
  and not has_column_privilege('authenticated', 'public.salao', 'pix_chave', 'insert, update')
  and not has_column_privilege('authenticated', 'public.salao', 'concluir_sozinho_desde', 'insert, update')
  and not has_any_column_privilege('authenticated', 'public.agendamentos', 'insert, update')
  and not has_any_column_privilege('authenticated', 'public.agendamento_servicos', 'insert, update'));
select pg_temp.confere('authenticated grava só estas colunas',
  (select string_agg(c.relname || ':' || x.cols, ' ' order by c.relname) from pg_class c
   cross join lateral (
     select string_agg(a.attname || '(' || concat_ws('', case when has_column_privilege('authenticated', c.oid, a.attname, 'insert') then 'i' end,
       case when has_column_privilege('authenticated', c.oid, a.attname, 'update') then 'u' end) || ')', ',' order by a.attname) as cols
     from pg_attribute a
     where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
       and has_column_privilege('authenticated', c.oid, a.attname, 'insert, update')
   ) x
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and x.cols is not null)
  = 'bloqueios:fim(iu),id(iu),inicio(iu),motivo(iu),motivo_para_cliente(iu),profissional_id(iu),salao_id(iu)'
    || ' categorias:id(iu),nome(iu),ordem(iu),salao_id(iu)'
    || ' clientes:aniversario_dia(iu),aniversario_mes(iu),email(iu),nome(iu),observacoes(iu),salao_id(i),telefone(iu)'
    || ' horarios_especiais:criado_em(iu),data(iu),fim(iu),id(iu),inicio(iu),profissional_id(iu),salao_id(iu)'
    || ' horarios_trabalho:dia_semana(iu),fim(iu),id(iu),inicio(iu),profissional_id(iu),salao_id(iu)'
    || ' profissionais:ativo(iu),nome(iu),papel(iu),salao_id(i),telefone(iu)'
    || ' profissional_servicos:preco(iu),profissional_id(iu),salao_id(iu),servico_id(iu)'
    || ' profissional_variacoes:preco(iu),profissional_id(iu),salao_id(iu),variacao_id(iu)'
    || ' salao:agenda_ate(u),agenda_desde(u),antecedencia_minima_minutos(u),avisar_dono_de_todos(u),cancelamento_minimo_minutos(u),concluir_sozinho(u),descricao(u),endereco(u),intervalo_minutos(u),limite_de_agendamentos_futuros(u),mostrar_avaliacoes(u),nome(u),nome_curto(u),oferecer_lista_de_espera(u),prazo_para_agendar_dias(u),telefone(u),whatsapp(u)'
    || ' servico_variacoes:ativa(iu),duracao_min(iu),id(iu),nome(iu),ordem(iu),preco(iu),salao_id(iu),servico_id(iu)'
    || ' servicos:ativo(iu),categoria_id(iu),criado_em(iu),descricao(iu),duracao_min(iu),foto_url(iu),id(iu),nome(iu),ordem(iu),preco(iu),retorno_dias(iu),salao_id(iu),tipo_preco(iu)');
select pg_temp.confere('anon executa só as 6 funções do cliente (agendar só pela Edge Function)',
  (select string_agg(p.proname, ',' order by p.proname) from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace) and has_function_privilege('anon', p.oid, 'execute')
     and p.proname not in ('ligar_lembrete', 'desligar_lembrete', 'lembretes_ligados', 'galeria_da_vitrine',
       'entrar_na_lista_de_espera', 'minhas_esperas', 'sair_da_lista_de_espera',
       'avaliar_atendimento', 'minhas_avaliacoes', 'atendimento_do_link', 'avaliar_pelo_link', 'app_do_salao', 'minhas_fotos_do_corte'))
  = 'cancelar_agendamento,dias_abertos,horarios_livres,meus_agendamentos,remarcar_agendamento,vitrine');
select pg_temp.confere('authenticated executa só as funções liberadas',
  (select string_agg(nome, ',' order by nome) from (
     select p.pronamespace::regnamespace || '.' || p.proname as nome from pg_proc p
     where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace) and has_function_privilege('authenticated', p.oid, 'execute')
       and p.proname not in ('salvar_servico', 'apagar_servico', 'trocar_ordem_servico', 'salvar_horarios_do_profissional', 'salvar_horarios_especiais', 'remover_da_agenda', 'salvar_pix', 'marcar_pix_pago',
         'ligar_lembrete', 'desligar_lembrete', 'lembretes_ligados', 'salvar_ficha_do_atendimento', 'apagar_ficha_do_atendimento',
         'registrar_foto_da_galeria', 'apagar_foto_da_galeria', 'esconder_foto_da_galeria', 'galeria_da_vitrine', 'foto_registrada',
         'entrar_na_lista_de_espera', 'minhas_esperas', 'sair_da_lista_de_espera', 'lista_de_espera_do_dia', 'marcar_avisado_na_espera',
         'retornos_para_avisar', 'retorno_do_cliente', 'marcar_retorno_avisado', 'lembrete_de_retorno',
         'avaliar_atendimento', 'minhas_avaliacoes', 'atendimento_do_link', 'avaliar_pelo_link', 'pedir_avaliacao', 'equipe_do_salao',
         'guardar_codigos_na_conta', 'codigos_da_conta', 'esquecer_codigos_da_conta', 'avaliacoes_para_a_vitrine',
         'ligar_avisos_da_equipe', 'desligar_avisos_da_equipe', 'avisos_da_equipe_do_aparelho',
         'salvar_despesa', 'apagar_despesa', 'parar_despesa_fixa', 'resumo_do_caixa',
         'previa_da_repeticao', 'repetir_agendamento', 'salao_criar_agendamento_repetido', 'cancelar_este_e_os_proximos',
         'previa_da_remarcacao', 'salao_remarcar_agendamento',
         'salvar_comissao_do_profissional', 'comissoes_do_periodo', 'pagar_comissao', 'desfazer_pagamento_de_comissao',
         'previa_da_edicao', 'editar_agendamento', 'resumo_dos_clientes', 'servicos_usados', 'atendimentos_para_concluir',
         'salao_registrar_atendimento', 'salao_horarios_passados', 'agenda_em_lista',
         'abrir_horario', 'fechar_horario_aberto', 'aviso_do_fusivel', 'termos_pendentes', 'aceitar_termos',
         'minha_assinatura', 'admin_saloes', 'admin_registrar_pagamento', 'admin_mudar_preco', 'admin_isentar',
         'admin_estender_teste', 'admin_mudar_periodo', 'admin_pagamentos', 'admin_cancelar_pagamento', 'app_do_salao',
         'situacao_do_painel', 'agenda_do_painel_bloqueado', 'cancelar_assinatura', 'reativar_assinatura', 'exportar_dados_do_salao', 'admin_ligar_bloqueio',
         'pedir_exclusao_do_salao', 'desistir_da_exclusao', 'salvar_foto_da_capa', 'informar_forma_recebida',
         'gerar_link_do_horario', 'situacao_do_link', 'minha_cobranca', 'salvar_dados_de_cobranca', 'admin_avisos_do_asaas', 'admin_resolver_aviso_do_asaas',
         'salao_registrar_no_fechado', 'salvar_foto_do_profissional',
         'registrar_foto_do_corte', 'tirar_foto_do_corte', 'minhas_fotos_do_corte', 'vejo_fotos_do_atendimento', 'foto_do_corte_registrada')
   ) x)
  = 'privado.atendi_cliente,privado.meu_profissional,privado.meu_salao,privado.sou_dono,privado.vejo_cliente,public.cancelar_agendamento,public.conferir_encaixe,public.dias_abertos,public.horarios_livres,public.meus_agendamentos,public.mudar_status_agendamento,public.remarcar_agendamento,public.remover_dados_do_cliente,public.salao_criar_agendamento,public.salao_dias_abertos,public.salao_horarios_livres,public.vitrine');
select pg_temp.confere('nenhuma função liberada para public',
  (select bool_and(p.proacl is not null and not exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0))
   from pg_proc p where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace)));
select pg_temp.confere('as 26 funções security definer do Marca Aí com search_path vazio',
  (select bool_and(p.proconfig = array['search_path=""']) and count(*) = 26 from pg_proc p
   where p.prosecdef and (
     (p.pronamespace = 'privado'::regnamespace and p.proname not in ('avisar_mudanca', 'valor_do_pix', 'agendamento_pelo_codigo', 'zerar_lembretes', 'foto_registrada',
       'faz_tudo_da_espera', 'vaga_na_espera', 'servicos_da_espera', 'espera_para_o_cliente', 'vejo_a_espera', 'sair_da_espera_ao_agendar',
       'servicos_do_agendamento', 'retornos_do_salao', 'retorno_em_jsonb', 'tem_horario_marcado',
       'erro_da_avaliacao', 'gravar_avaliacao', 'pedido_pelo_token', 'conta_usada', 'dono_que_pede', 'profissional_do_dono',
       'conferir_limites_da_vitrine', 'conta_do_salao', 'cliente_logado', 'arrumar_codigos_da_conta',
       'criar_salao', 'apagar_salao_novo', 'contar_avaliacoes_da_vitrine',
       'quando_do_aviso', 'chamar_avisos_da_equipe', 'avisar_equipe', 'parar_avisos_do_profissional',
       'despesa_dos_dados', 'lancar_despesas_fixas', 'registrar_comissao', 'gravar_comissao', 'itens_da_edicao', 'clientes_que_vejo',
       'avisar_equipe_da_espera', 'avisar_cliente_da_mudanca', 'quando_para_o_cliente', 'texto_do_aviso_do_cliente',
       'prazo_para_concluir', 'valor_para_concluir', 'concluir_atendimentos_sozinho', 'criar_pelo_balcao', 'conferir_bloqueio',
       'logins_para_o_backup', 'avisar_fusivel', 'avisar_dono_do_balcao', 'conta_sem_uso',
       'pedir_lembretes', 'termos_pendentes_do_salao', 'soltar_link_ao_trocar_cliente', 'pedir_cobrancas', 'chamar_cobrancas',
       'vejo_fotos_do_atendimento', 'foto_do_corte_registrada', 'fotos_dos_codigos'))
     or (p.pronamespace = 'public'::regnamespace and p.proname in (
       'vitrine', 'criar_agendamento', 'meus_agendamentos', 'cancelar_agendamento', 'remarcar_agendamento',
       'salao_criar_agendamento', 'mudar_status_agendamento', 'remover_dados_do_cliente',
       'horarios_livres', 'dias_abertos', 'salao_horarios_livres', 'salao_dias_abertos', 'conferir_encaixe', 'app_do_salao'
     ))
   )));
select pg_temp.recusa('foto do profissional: o visitante não chama salvar_foto_do_profissional', 'anon', null,
  'select public.salvar_foto_do_profissional(2, null)', 'permission denied');
select pg_temp.recusa('foto do profissional: a conta de cliente não chama salvar_foto_do_profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000004',
  'select public.salvar_foto_do_profissional(2, null)', 'sem_permissao');
select pg_temp.recusa('foto do profissional: a profissional desativada não chama salvar_foto_do_profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000003',
  format('select public.salvar_foto_do_profissional(%s, null)', pg_temp.lido('carla')), 'sem_permissao');
select pg_temp.recusa('foto do profissional: a Ana não mexe na foto do Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  'select public.salvar_foto_do_profissional(1, null)', 'sem_permissao');
select pg_temp.recusa('foto do profissional: o dono do outro salão não mexe na foto da Ana', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  'select public.salvar_foto_do_profissional(2, null)', 'sem_permissao');
select pg_temp.recusa('foto do profissional: o Roberto não grava foto_url direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'update public.profissionais set foto_url = null where id = 2', 'permission denied');
select pg_temp.recusa('foto do profissional: a conta de cliente não envia arquivo pela regra nova do Storage', 'authenticated', 'a0000000-0000-4000-8000-000000000004',
  $c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000062.webp', auth.uid()::text)$c$,
  'row-level security');
select pg_temp.recusa('foto do profissional: o visitante não envia arquivo pela regra nova do Storage', 'anon', null,
  $c$insert into storage.objects (bucket_id, name) values ('galeria', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000062.webp')$c$);
select pg_temp.recusa('foto do profissional: o dono do outro salão não envia na pasta do salão exemplo', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  $c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000062.webp', auth.uid()::text)$c$,
  'row-level security');
create temp table lidos_do_corte (chave text primary key, valor text);
do $do$
declare
  v_ag bigint;
  v_foto bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento)
  select '00000000-0000-4000-8000-000000000001', c.id, 1, now() - interval '400 days', now() - interval '400 days' + interval '30 minutes', 'concluido', 'salao'
  from public.clientes c where c.salao_id = '00000000-0000-4000-8000-000000000001' and c.removido_em is null order by c.id limit 1
  returning id into v_ag;
  insert into storage.objects (bucket_id, name, owner_id) values
    ('cortes', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000163.webp', 'a0000000-0000-4000-8000-000000000001'),
    ('cortes', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000163-mini.webp', 'a0000000-0000-4000-8000-000000000001');
  insert into public.fotos_do_corte (salao_id, agendamento_id, origem, vaga, caminho, caminho_miniatura, largura, altura, enviado_por)
  values ('00000000-0000-4000-8000-000000000001', v_ag, 'equipe', 1, '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000163.webp',
    '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000163-mini.webp', 960, 1280, 1) returning id into v_foto;
  insert into pg_temp.lidos_do_corte values ('ag_corte', v_ag::text), ('foto_corte', v_foto::text);
end;
$do$;
select pg_temp.recusa('foto do corte: o visitante não registra foto', 'anon', null,
  format($c$select public.registrar_foto_do_corte(%s, '{"caminho": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp", "caminho_miniatura": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063-mini.webp", "largura": 960, "altura": 1280}')$c$, (select valor from pg_temp.lidos_do_corte where chave = 'ag_corte')), 'permission denied');
select pg_temp.recusa('foto do corte: o visitante não tira foto', 'anon', null,
  format('select public.tirar_foto_do_corte(%s)', (select valor from pg_temp.lidos_do_corte where chave = 'foto_corte')), 'permission denied');
select pg_temp.recusa('foto do corte: a conta de cliente não registra foto', 'authenticated', 'a0000000-0000-4000-8000-000000000004',
  format($c$select public.registrar_foto_do_corte(%s, '{"caminho": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp", "caminho_miniatura": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063-mini.webp", "largura": 960, "altura": 1280}')$c$, (select valor from pg_temp.lidos_do_corte where chave = 'ag_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: a conta de cliente não tira foto', 'authenticated', 'a0000000-0000-4000-8000-000000000004',
  format('select public.tirar_foto_do_corte(%s)', (select valor from pg_temp.lidos_do_corte where chave = 'foto_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: a profissional desativada não registra foto', 'authenticated', 'a0000000-0000-4000-8000-000000000003',
  format($c$select public.registrar_foto_do_corte(%s, '{"caminho": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp", "caminho_miniatura": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063-mini.webp", "largura": 960, "altura": 1280}')$c$, (select valor from pg_temp.lidos_do_corte where chave = 'ag_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: a profissional desativada não tira foto', 'authenticated', 'a0000000-0000-4000-8000-000000000003',
  format('select public.tirar_foto_do_corte(%s)', (select valor from pg_temp.lidos_do_corte where chave = 'foto_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: a Ana não registra foto em atendimento do Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select public.registrar_foto_do_corte(%s, '{"caminho": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp", "caminho_miniatura": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063-mini.webp", "largura": 960, "altura": 1280}')$c$, (select valor from pg_temp.lidos_do_corte where chave = 'ag_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: a Ana não tira foto de atendimento do Roberto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format('select public.tirar_foto_do_corte(%s)', (select valor from pg_temp.lidos_do_corte where chave = 'foto_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: o dono do outro salão não registra foto', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  format($c$select public.registrar_foto_do_corte(%s, '{"caminho": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp", "caminho_miniatura": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063-mini.webp", "largura": 960, "altura": 1280}')$c$, (select valor from pg_temp.lidos_do_corte where chave = 'ag_corte')), 'nao_encontrado');
select pg_temp.recusa('foto do corte: o dono do outro salão não tira foto', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  format('select public.tirar_foto_do_corte(%s)', (select valor from pg_temp.lidos_do_corte where chave = 'foto_corte')), 'nao_encontrado');
select pg_temp.recusa('foto do corte: o Roberto não grava direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'delete from public.fotos_do_corte', 'permission denied');
select pg_temp.recusa('foto do corte: o visitante não lê a tabela', 'anon', null,
  'select id from public.fotos_do_corte', 'permission denied');
select pg_temp.recusa('foto do corte: o Roberto não chama a função que devolve os caminhos ao servidor', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select public.fotos_do_corte_pelos_codigos(array[repeat('a', 64)])$c$, 'permission denied');
select pg_temp.recusa('foto do corte: o visitante não chama a função que devolve os caminhos ao servidor', 'anon', null,
  $c$select public.fotos_do_corte_pelos_codigos(array[repeat('a', 64)])$c$, 'permission denied');
select pg_temp.recusa('foto do corte: o Roberto não chama a limpeza', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select public.limpar_fotos_do_corte()', 'permission denied');
select pg_temp.recusa('foto do corte: a conta de cliente não envia arquivo', 'authenticated', 'a0000000-0000-4000-8000-000000000004',
  $c$insert into storage.objects (bucket_id, name, owner_id) values ('cortes', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp', auth.uid()::text)$c$, 'row-level security');
select pg_temp.recusa('foto do corte: o dono do outro salão não envia na pasta do salão exemplo', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  $c$insert into storage.objects (bucket_id, name, owner_id) values ('cortes', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp', auth.uid()::text)$c$, 'row-level security');
select pg_temp.recusa('foto do corte: o visitante não envia arquivo', 'anon', null,
  $c$insert into storage.objects (bucket_id, name) values ('cortes', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp')$c$);
select pg_temp.confere('foto do corte: o bucket cortes existe e é privado',
  exists (select 1 from storage.buckets k where k.id = 'cortes' and not k.public));
select pg_temp.igual('foto do corte: o Roberto abre os dois arquivos', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like '%000000000163%'$c$, '2');
select pg_temp.igual('foto do corte: a conta de cliente não abre pelo Storage', 'authenticated', 'a0000000-0000-4000-8000-000000000004',
  $c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like '%000000000163%'$c$, '0');
select pg_temp.igual('foto do corte: a profissional desativada não abre', 'authenticated', 'a0000000-0000-4000-8000-000000000003',
  $c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like '%000000000163%'$c$, '0');
select pg_temp.igual('foto do corte: o dono do outro salão não abre', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  $c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like '%000000000163%'$c$, '0');
create temp table assinatura_antes_da_foto as
  select * from privado.assinaturas where salao_id = '00000000-0000-4000-8000-000000000001';
update privado.assinaturas
set status = 'ativa', vencimento = current_date - 3, dia_do_vencimento = extract(day from current_date - 3)::smallint,
  cancelada_em = now() - interval '10 days', cancelada_por = 'a0000000-0000-4000-8000-000000000001'
where salao_id = '00000000-0000-4000-8000-000000000001';
select pg_temp.confere('foto do profissional: o painel do salão exemplo ficou bloqueado para o teste',
  privado.painel_bloqueado('00000000-0000-4000-8000-000000000001', now()));
select pg_temp.recusa('foto do profissional: com o painel bloqueado, o Roberto não chama salvar_foto_do_profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select public.salvar_foto_do_profissional(2, null)', 'sem_permissao');
select pg_temp.recusa('foto do profissional: com o painel bloqueado, a Ana não chama salvar_foto_do_profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  'select public.salvar_foto_do_profissional(2, null)', 'sem_permissao');
select pg_temp.recusa('foto do profissional: com o painel bloqueado, a Ana não envia arquivo pela regra nova do Storage', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000062.webp', auth.uid()::text)$c$,
  'row-level security');
select pg_temp.recusa('foto do corte: com o painel bloqueado, o Roberto não registra foto', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select public.registrar_foto_do_corte(%s, '{"caminho": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp", "caminho_miniatura": "00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063-mini.webp", "largura": 960, "altura": 1280}')$c$, (select valor from pg_temp.lidos_do_corte where chave = 'ag_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: com o painel bloqueado, o Roberto não tira foto', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format('select public.tirar_foto_do_corte(%s)', (select valor from pg_temp.lidos_do_corte where chave = 'foto_corte')), 'sem_permissao');
select pg_temp.recusa('foto do corte: com o painel bloqueado, a Ana não envia arquivo', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$insert into storage.objects (bucket_id, name, owner_id) values ('cortes', '00000000-0000-4000-8000-000000000001/equipe-00000000-0000-4000-8000-000000000063.webp', auth.uid()::text)$c$, 'row-level security');
select pg_temp.igual('foto do corte: com o painel bloqueado, o Roberto não abre', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'cortes' and name like '%000000000163%'$c$, '0');
update privado.assinaturas a
set status = b.status, vencimento = b.vencimento, dia_do_vencimento = b.dia_do_vencimento,
  cancelada_em = b.cancelada_em, cancelada_por = b.cancelada_por
from pg_temp.assinatura_antes_da_foto b
where a.salao_id = b.salao_id;
select pg_temp.confere('foto do profissional: o painel do salão exemplo voltou como estava',
  not privado.painel_bloqueado('00000000-0000-4000-8000-000000000001', now())
  and not exists (select 1 from storage.objects where name like '%/equipe-00000000-0000-4000-8000-000000000062.webp'));
select pg_temp.confere('pgcrypto e btree_gist no esquema extensions',
  (select bool_and(e.extnamespace = 'extensions'::regnamespace) and count(*) = 2
   from pg_extension e where e.extname in ('pgcrypto', 'btree_gist')));
select pg_temp.confere('RLS ativado nas 12 tabelas',
  (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relrowsecurity
     and c.relname in ('salao', 'profissionais', 'categorias', 'servicos', 'servico_variacoes', 'profissional_servicos',
       'profissional_variacoes', 'horarios_trabalho', 'bloqueios', 'clientes', 'agendamentos', 'agendamento_servicos')) = 12);


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
