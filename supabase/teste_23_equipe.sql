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
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com', now()),
  ('a0000000-0000-4000-8000-000000000002', 'ana@exemplo.com', now()),
  ('a0000000-0000-4000-8000-000000000003', 'cliente.conta@exemplo.com', now()),
  ('a0000000-0000-4000-8000-000000000005', 'dono.outro@exemplo.com', now());
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002' where id = 2;
insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000002', 'outro-salao', 'Outro Salao');
insert into public.profissionais (salao_id, user_id, nome, papel)
values ('00000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000005', 'Pessoa do Outro', 'dono');
delete from privado.convites;

create function pg_temp.novo(p_chave text, p_nome text, p_ativo boolean default true) returns void
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.profissionais (salao_id, nome, papel, ativo)
  values ('00000000-0000-4000-8000-000000000001', p_nome, 'profissional', p_ativo)
  returning id into v_id;
  perform pg_temp.guarde(p_chave, to_jsonb(v_id));
end;
$$;
select pg_temp.novo('carla', 'Carla Exemplo');
select pg_temp.novo('diego', 'Diego Exemplo');
select pg_temp.novo('elisa', 'Elisa Exemplo');
select pg_temp.novo('fabio', 'Fabio Exemplo', false);

create function pg_temp.preparar(p_quem text, p_chave text, p_email text) returns text
language sql as $$
  select format('select public.convite_preparar(%s, %s, %L)',
    case when p_quem is null then 'null' else quote_literal(p_quem) || '::uuid' end,
    coalesce(pg_temp.lido(p_chave), p_chave), p_email)
$$;
create function pg_temp.cancelar(p_quem text, p_chave text) returns text
language sql as $$
  select format('select public.convite_cancelar(%L::uuid, %s)', p_quem, coalesce(pg_temp.lido(p_chave), p_chave))
$$;
create function pg_temp.ligar(p_convite text, p_conta text) returns text
language sql as $$
  select format('select public.convite_ligar(%s, %L::uuid)', p_convite, p_conta)
$$;
create function pg_temp.convite_de(p_chave text) returns text
language sql as $$
  select valor ->> 'convite' from pg_temp.guardado where chave = p_chave
$$;
create function pg_temp.conta(p_id text, p_email text) returns void
language sql as $$
  insert into auth.users (id, email) values (p_id::uuid, p_email)
$$;
create function pg_temp.usuario_de(p_chave text) returns uuid
language sql as $$
  select user_id from public.profissionais where id = coalesce(pg_temp.lido(p_chave), p_chave)::bigint
$$;
create function pg_temp.da_equipe(p_chave text) returns jsonb
language sql as $$
  select e from jsonb_array_elements(pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001',
    'select public.equipe_do_salao()') -> 'resultado') e
  where (e ->> 'id')::bigint = coalesce(pg_temp.lido(p_chave), p_chave)::bigint
$$;


select pg_temp.confere('--- QUEM PODE CONVIDAR', true);

select pg_temp.recusa('o visitante não chama as funções do convite', 'anon', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'carla@exemplo.com'), 'permission denied');
select pg_temp.recusa('a equipe não chama direto (só a Edge Function, com a chave secreta)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'carla@exemplo.com'), 'permission denied');
select pg_temp.recusa('profissional que não é dono é recusado', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000002', 'carla', 'carla@exemplo.com'), 'sem_permissao');
select pg_temp.recusa('sem quem pede é recusado', 'service_role', null,
  pg_temp.preparar(null, 'carla', 'carla@exemplo.com'), 'sem_permissao');
select pg_temp.recusa('conta que não é da equipe é recusada', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000003', 'carla', 'carla@exemplo.com'), 'sem_permissao');
select pg_temp.recusa('dono de outro salão não convida profissional deste', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000005', 'carla', 'carla@exemplo.com'), 'nao_encontrado');
select pg_temp.recusa('profissional que não existe', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', '999999', 'carla@exemplo.com'), 'nao_encontrado');
update public.profissionais set papel = 'dono', ativo = false where id = 2;
select pg_temp.recusa('dono desativado não convida', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000002', 'carla', 'carla@exemplo.com'), 'sem_permissao');
update public.profissionais set papel = 'profissional', ativo = true where id = 2;


select pg_temp.confere('--- VALIDAÇÕES', true);

select pg_temp.recusa('e-mail sem domínio', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'carla@'), 'email_invalido');
select pg_temp.recusa('e-mail com espaço no meio', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'carla exemplo@exemplo.com'), 'email_invalido');
select pg_temp.recusa('e-mail vazio', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', ''), 'email_invalido');
select pg_temp.recusa('profissional desativado não é convidado', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'fabio', 'fabio@exemplo.com'), 'profissional_desativado');
select pg_temp.recusa('quem já entra no app não é convidado de novo', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', '2', 'ana.nova@exemplo.com'), 'ja_tem_acesso');
select pg_temp.recusa('e-mail que já é de alguém da equipe', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'ana@exemplo.com'), 'email_da_equipe');
select pg_temp.recusa('o mesmo e-mail com maiúsculas e espaços também', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', '  ANA@Exemplo.com '), 'email_da_equipe');
select pg_temp.recusa('e-mail de alguém de outro salão também', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'dono.outro@exemplo.com'), 'email_da_equipe');
select pg_temp.recusa('e-mail com conta de cliente (não é da equipe) não recebe convite', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'cliente.conta@exemplo.com'), 'email_com_conta');
select pg_temp.confere('nenhum convite foi registrado nas recusas', (select count(*) from privado.convites) = 0);


select pg_temp.confere('--- CONVIDAR', true);

select pg_temp.guarde('preparo_carla', pg_temp.aceita('o dono prepara o convite', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', '  Carla@Exemplo.com ')));
select pg_temp.confere('devolve o e-mail em minúsculas, o nome e o salão, sem conta antiga',
  (select v ->> 'email' = 'carla@exemplo.com' and v ->> 'nome' = 'Carla Exemplo' and v ->> 'salao' is not null
     and v -> 'conta_antiga' = 'null'::jsonb and (v ->> 'convite') is not null
   from (select valor as v from pg_temp.guardado where chave = 'preparo_carla') x),
  (select valor::text from pg_temp.guardado where chave = 'preparo_carla'));
select pg_temp.confere('preparar ainda não liga ninguém', pg_temp.usuario_de('carla') is null);
select pg_temp.conta('b0000000-0000-4000-8000-000000000001', 'carla@exemplo.com');
select pg_temp.recusa('o visitante não liga a conta', 'anon', null,
  pg_temp.ligar(pg_temp.convite_de('preparo_carla'), 'b0000000-0000-4000-8000-000000000001'), 'permission denied');
select pg_temp.recusa('a equipe não liga a conta', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.ligar(pg_temp.convite_de('preparo_carla'), 'b0000000-0000-4000-8000-000000000001'), 'permission denied');
select pg_temp.recusa('não liga uma conta de outro e-mail', 'service_role', null,
  pg_temp.ligar(pg_temp.convite_de('preparo_carla'), 'a0000000-0000-4000-8000-000000000003'), 'pedido_invalido');
select pg_temp.recusa('não liga convite que não existe', 'service_role', null,
  pg_temp.ligar('999999', 'b0000000-0000-4000-8000-000000000001'), 'pedido_invalido');
select pg_temp.aceita('a Edge Function liga a conta nova ao profissional', 'service_role', null,
  pg_temp.ligar(pg_temp.convite_de('preparo_carla'), 'b0000000-0000-4000-8000-000000000001'));
select pg_temp.confere('a Carla ficou com a conta nova', pg_temp.usuario_de('carla') = 'b0000000-0000-4000-8000-000000000001');
select pg_temp.recusa('o mesmo convite não liga duas vezes', 'service_role', null,
  pg_temp.ligar(pg_temp.convite_de('preparo_carla'), 'b0000000-0000-4000-8000-000000000001'), 'pedido_invalido');

select pg_temp.guarde('preparo_diego', pg_temp.aceita('prepara o convite do Diego', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'diego', 'diego@exemplo.com')));
select pg_temp.conta('b0000000-0000-4000-8000-000000000002', 'diego@exemplo.com');
update privado.convites set criado_em = now() - interval '11 minutes' where id = pg_temp.convite_de('preparo_diego')::bigint;
select pg_temp.recusa('convite preparado há mais de 10 minutos não liga', 'service_role', null,
  pg_temp.ligar(pg_temp.convite_de('preparo_diego'), 'b0000000-0000-4000-8000-000000000002'), 'pedido_invalido');
select pg_temp.recusa('conta que já é da equipe não é ligada a outro profissional', 'service_role', null,
  pg_temp.ligar(pg_temp.convite_de('preparo_diego'), 'a0000000-0000-4000-8000-000000000002'), 'pedido_invalido');
select pg_temp.aceita('desfazer apaga o convite que não foi ligado', 'service_role', null,
  format('select public.convite_desfazer(%s)', pg_temp.convite_de('preparo_diego')));
select pg_temp.confere('o convite desfeito sumiu', not exists (select 1 from privado.convites where id = pg_temp.convite_de('preparo_diego')::bigint));
select pg_temp.aceita('desfazer convite já ligado não apaga nada', 'service_role', null,
  format('select public.convite_desfazer(%s)', pg_temp.convite_de('preparo_carla')));
select pg_temp.confere('o convite ligado continua', exists (select 1 from privado.convites where id = pg_temp.convite_de('preparo_carla')::bigint));
delete from auth.users where id = 'b0000000-0000-4000-8000-000000000002';


select pg_temp.confere('--- A EQUIPE NA TELA DO DONO', true);

select pg_temp.confere('a Carla aparece com convite pendente, e-mail e data',
  (select e ->> 'acesso' = 'convite' and e ->> 'email' = 'carla@exemplo.com' and e ->> 'convidado_em' is not null
   from pg_temp.da_equipe('carla') e), pg_temp.da_equipe('carla')::text);
select pg_temp.confere('a Ana aparece com acesso ativo',
  (select e ->> 'acesso' = 'ativo' and e ->> 'email' = 'ana@exemplo.com' from pg_temp.da_equipe('2') e));
select pg_temp.confere('o Diego aparece sem acesso',
  (select e ->> 'acesso' = 'sem_acesso' and e -> 'email' = 'null'::jsonb from pg_temp.da_equipe('diego') e));
select pg_temp.confere('o Fabio aparece desativado', (select e -> 'ativo' = 'false'::jsonb from pg_temp.da_equipe('fabio') e));
select pg_temp.recusa('a profissional não lê a equipe', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  'select public.equipe_do_salao()', 'sem_permissao');
select pg_temp.recusa('o visitante não lê a equipe', 'anon', null, 'select public.equipe_do_salao()', 'permission denied');
select pg_temp.igual('o dono de outro salão vê só a equipe dele', 'authenticated', 'a0000000-0000-4000-8000-000000000005',
  'select jsonb_build_array(jsonb_array_length(public.equipe_do_salao()), public.equipe_do_salao() -> 0 ->> ''nome'')',
  '[1, "Pessoa do Outro"]');
select pg_temp.recusa('a equipe não lê os e-mails pela tabela de contas', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select count(*) from auth.users', 'permission denied');


select pg_temp.confere('--- REENVIAR CONVITE', true);

select pg_temp.guarde('reenvio_carla', pg_temp.aceita('reenviar prepara de novo', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'carla@exemplo.com')));
select pg_temp.confere('e devolve a conta não usada para ser apagada',
  (select valor ->> 'conta_antiga' from pg_temp.guardado where chave = 'reenvio_carla') = 'b0000000-0000-4000-8000-000000000001');
delete from auth.users where id = 'b0000000-0000-4000-8000-000000000001';
select pg_temp.confere('apagar a conta não usada solta o profissional', pg_temp.usuario_de('carla') is null);
select pg_temp.conta('b0000000-0000-4000-8000-000000000003', 'carla@exemplo.com');
select pg_temp.aceita('liga a conta do novo convite', 'service_role', null,
  pg_temp.ligar(pg_temp.convite_de('reenvio_carla'), 'b0000000-0000-4000-8000-000000000003'));
select pg_temp.confere('a Carla ficou com a conta do novo convite', pg_temp.usuario_de('carla') = 'b0000000-0000-4000-8000-000000000003');

update auth.users set last_sign_in_at = now(), email_confirmed_at = now() where id = 'b0000000-0000-4000-8000-000000000003';
select pg_temp.confere('depois de criar a senha, a Carla aparece com acesso ativo', (select e ->> 'acesso' = 'ativo' from pg_temp.da_equipe('carla') e));
select pg_temp.recusa('quem aceitou não recebe outro convite', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'carla', 'carla@exemplo.com'), 'ja_tem_acesso');
select pg_temp.recusa('quem aceitou não tem convite para cancelar', 'service_role', null,
  pg_temp.cancelar('a0000000-0000-4000-8000-000000000001', 'carla'), 'ja_tem_acesso');


select pg_temp.confere('--- CANCELAR CONVITE', true);

select pg_temp.guarde('preparo_elisa', pg_temp.aceita('prepara o convite da Elisa', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'elisa', 'elisa@exemplo.com')));
select pg_temp.conta('b0000000-0000-4000-8000-000000000004', 'elisa@exemplo.com');
select pg_temp.aceita('liga a conta da Elisa', 'service_role', null,
  pg_temp.ligar(pg_temp.convite_de('preparo_elisa'), 'b0000000-0000-4000-8000-000000000004'));
select pg_temp.recusa('a profissional não cancela convite', 'service_role', null,
  pg_temp.cancelar('a0000000-0000-4000-8000-000000000002', 'elisa'), 'sem_permissao');
select pg_temp.recusa('dono de outro salão não cancela', 'service_role', null,
  pg_temp.cancelar('a0000000-0000-4000-8000-000000000005', 'elisa'), 'nao_encontrado');
select pg_temp.recusa('a equipe não chama o cancelamento direto', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.cancelar('a0000000-0000-4000-8000-000000000001', 'elisa'), 'permission denied');
select pg_temp.igual('o dono cancela e recebe a conta a apagar', 'service_role', null,
  pg_temp.cancelar('a0000000-0000-4000-8000-000000000001', 'elisa'), '{"conta": "b0000000-0000-4000-8000-000000000004"}');
select pg_temp.confere('cancelar sozinho não solta a conta (a Edge Function apaga a conta)',
  pg_temp.usuario_de('elisa') = 'b0000000-0000-4000-8000-000000000004');
delete from auth.users where id = 'b0000000-0000-4000-8000-000000000004';
select pg_temp.confere('apagada a conta, a Elisa fica sem acesso', (select e ->> 'acesso' = 'sem_acesso' from pg_temp.da_equipe('elisa') e));
select pg_temp.recusa('sem convite, não há o que cancelar', 'service_role', null,
  pg_temp.cancelar('a0000000-0000-4000-8000-000000000001', 'diego'), 'sem_convite');


select pg_temp.confere('--- LIMITES', true);

select pg_temp.aceita('Elisa: 2º convite do dia', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'elisa', 'elisa@exemplo.com'));
select pg_temp.guarde('terceiro_elisa', pg_temp.aceita('Elisa: 3º convite do dia', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'elisa', 'elisa@exemplo.com')));
select pg_temp.recusa('o 4º convite do mesmo profissional no dia é recusado', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'elisa', 'elisa@exemplo.com'), 'convites_demais');
select pg_temp.aceita('desfaz o 3º (o e-mail não saiu)', 'service_role', null,
  format('select public.convite_desfazer(%s)', pg_temp.convite_de('terceiro_elisa')));
select pg_temp.aceita('convite desfeito não conta no limite', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'elisa', 'elisa@exemplo.com'));
update privado.convites set criado_em = now() - interval '25 hours' where profissional_id = pg_temp.lido('elisa')::bigint;
select pg_temp.aceita('depois de um dia, o profissional pode ser convidado de novo', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'elisa', 'elisa@exemplo.com'));

insert into privado.convites (salao_id, profissional_id, email, criado_em)
select '00000000-0000-4000-8000-000000000001', pg_temp.lido('fabio')::bigint, 'fabio' || n || '@exemplo.com', now() - interval '1 hour'
from generate_series(1, 10 - (
  select count(*)::integer from privado.convites
  where salao_id = '00000000-0000-4000-8000-000000000001' and criado_em > now() - interval '1 day'
)) n;
select pg_temp.recusa('o 11º convite do salão no dia é recusado', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'diego', 'diego@exemplo.com'), 'convites_demais');
insert into public.profissionais (salao_id, nome, papel) values ('00000000-0000-4000-8000-000000000002', 'Gil do Outro', 'profissional');
select pg_temp.guarde('pessoa_do_outro', to_jsonb((select id from public.profissionais where nome = 'Gil do Outro')));
select pg_temp.aceita('o limite de um salão não pesa no outro', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000005', 'pessoa_do_outro', 'outro.convite@exemplo.com'));
update privado.convites set criado_em = now() - interval '25 hours' where profissional_id = pg_temp.lido('fabio')::bigint;
select pg_temp.aceita('passado um dia, o salão volta a convidar', 'service_role', null,
  pg_temp.preparar('a0000000-0000-4000-8000-000000000001', 'diego', 'diego@exemplo.com'));


select pg_temp.confere('--- SEGURANÇA', true);

select pg_temp.confere('apagar uma conta solta o profissional (on delete set null)',
  (select confdeltype = 'n' from pg_constraint where conname = 'profissionais_user_id_fkey' and conrelid = 'public.profissionais'::regclass));
select pg_temp.confere('RLS ligado nos convites', (select relrowsecurity from pg_class where oid = 'privado.convites'::regclass));
select pg_temp.recusa('ninguém da equipe lê os convites', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select count(*) from privado.convites', 'permission denied');
select pg_temp.confere('visitante e equipe sem permissão na tabela de convites',
  not has_table_privilege('authenticated', 'privado.convites', 'select, insert, update, delete')
  and not has_table_privilege('anon', 'privado.convites', 'select, insert, update, delete'));
select pg_temp.confere('as funções são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 8
   from pg_proc p where p.proname in ('conta_usada', 'dono_que_pede', 'profissional_do_dono', 'convite_preparar', 'convite_ligar',
     'convite_desfazer', 'convite_cancelar', 'equipe_do_salao')));
select pg_temp.confere('as funções do convite são só da chave secreta',
  (select bool_and(has_function_privilege('service_role', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute'))
     and count(*) = 4
   from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'convite\_%'));
select pg_temp.confere('a equipe do salão só para quem está logado',
  has_function_privilege('authenticated', 'public.equipe_do_salao()', 'execute')
  and not has_function_privilege('anon', 'public.equipe_do_salao()', 'execute'));
select pg_temp.confere('as funções de apoio não ficam liberadas para ninguém',
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('service_role', p.oid, 'execute'))
   from pg_proc p where p.pronamespace = 'privado'::regnamespace and p.proname in ('conta_usada', 'dono_que_pede', 'profissional_do_dono')));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
