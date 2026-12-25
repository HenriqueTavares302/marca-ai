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
delete from public.fotos_da_galeria;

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

create temp table arquivos (chave text primary key, nome uuid, pasta text);

create function pg_temp.caminho(p_chave text, p_mini boolean default false, p_extensao text default 'webp') returns text
language sql as $$
  select a.pasta || '/' || a.nome || case when p_mini then '-mini' else '' end || '.' || p_extensao
  from pg_temp.arquivos a where a.chave = p_chave
$$;

create function pg_temp.novo_arquivo(p_chave text, p_pasta text default '00000000-0000-4000-8000-000000000001') returns void
language sql as $$
  insert into pg_temp.arquivos values (p_chave, gen_random_uuid(), p_pasta)
$$;

create function pg_temp.enviar(p_chave text, p_pasta text default '00000000-0000-4000-8000-000000000001', p_extensao text default 'webp') returns text
language sql as $$
  select pg_temp.novo_arquivo(p_chave, p_pasta);
  select format(
    $c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', %L, auth.uid()::text), ('galeria', %L, auth.uid()::text)$c$,
    pg_temp.caminho(p_chave, false, p_extensao), pg_temp.caminho(p_chave, true, p_extensao))
$$;

create function pg_temp.dados(p_chave text, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select jsonb_build_object(
    'caminho', pg_temp.caminho(p_chave),
    'caminho_miniatura', pg_temp.caminho(p_chave, true),
    'largura', 1200,
    'altura', 1600,
    'autorizada', true
  ) || p_extra
$$;

create function pg_temp.registrar(p_dados jsonb) returns text
language sql as $$ select format($c$select public.registrar_foto_da_galeria(%L::jsonb)$c$, p_dados) $$;

create function pg_temp.apagar_arquivos(p_chave text) returns text
language sql as $$
  select format(
    $c$with d as (delete from storage.objects where bucket_id = 'galeria' and name in (%L, %L) returning 1) select to_jsonb(count(*)) from d$c$,
    pg_temp.caminho(p_chave), pg_temp.caminho(p_chave, true))
$$;

select set_config('storage.allow_delete_query', 'true', false);

insert into public.clientes (salao_id, nome, telefone) values
  ('00000000-0000-4000-8000-000000000001', 'Cliente Da Foto Exemplo', '00900000903');

select pg_temp.marcar('ana_concluido', 1, 2, interval '-10 days 3 minutes', 'concluido');
select pg_temp.marcar('roberto_concluido', 1, 1, interval '-12 days 3 minutes', 'concluido');
select pg_temp.marcar('ana_cancelado', 2, 2, interval '-8 days 3 minutes', 'cancelado');
select pg_temp.marcar('cliente_que_sai', (select id from public.clientes where telefone = '00900000903'), 2, interval '-15 days 3 minutes', 'concluido');


select pg_temp.confere('--- BUCKET E ARQUIVOS', true);

select pg_temp.confere('o bucket galeria é público, até 1 MB e só WebP e JPEG',
  exists (select 1 from storage.buckets where id = 'galeria' and public and file_size_limit <= 1048576
    and allowed_mime_types @> array['image/webp', 'image/jpeg'] and allowed_mime_types <@ array['image/webp', 'image/jpeg']));
select pg_temp.aceita('o dono envia a foto e a miniatura na pasta do salão', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.enviar('r1'));
select pg_temp.aceita('a profissional envia na pasta do salão', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.enviar('a1'));
select pg_temp.aceita('JPEG também é aceito', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.enviar('a_jpg', '00000000-0000-4000-8000-000000000001', 'jpg'));
select pg_temp.recusa('visitante não envia arquivo', 'anon', null, pg_temp.enviar('visitante'));
select pg_temp.recusa('ninguém envia na pasta de outro salão', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.enviar('outro_salao', 'b0000000-0000-4000-8000-000000000009'));
select pg_temp.recusa('extensão PNG é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.enviar('png', '00000000-0000-4000-8000-000000000001', 'png'));
select pg_temp.recusa('nome fora do padrão é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', '00000000-0000-4000-8000-000000000001/foto.webp', auth.uid()::text)$c$);
select pg_temp.recusa('subpasta é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$insert into storage.objects (bucket_id, name, owner_id) values ('galeria', '00000000-0000-4000-8000-000000000001/x/%s.webp', auth.uid()::text)$c$, gen_random_uuid()));
insert into storage.objects (bucket_id, name, owner_id)
values ('galeria', 'b0000000-0000-4000-8000-000000000009/' || gen_random_uuid() || '.webp', 'b0000000-0000-4000-8000-000000000009');
select pg_temp.igual('visitante não lista os arquivos', 'anon', null,
  $c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'galeria'$c$, '0');
select pg_temp.igual('a equipe não vê arquivos de outro salão', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$select to_jsonb(count(*)) from storage.objects where bucket_id = 'galeria' and name like 'b0000000-%'$c$, '0');


select pg_temp.confere('--- REGISTRAR', true);

select pg_temp.guarde('r1', pg_temp.aceita('o dono registra a foto com legenda e serviço', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r1', '{"legenda": "  Degradê navalhado  ", "servico_id": 1}'))));
select pg_temp.confere('a legenda vem aparada e a foto fica com quem enviou',
  (select legenda = 'Degradê navalhado' and profissional_id = 1 and enviado_por = 1 and servico_id = 1 and cliente_id is null and not escondida
   from public.fotos_da_galeria where caminho = pg_temp.caminho('r1')));
select pg_temp.confere('a resposta não traz o salao_id',
  not ((select valor from pg_temp.guardado where chave = 'r1') ? 'salao_id') and (select valor from pg_temp.guardado where chave = 'r1') ? 'id');
select pg_temp.aceita('a profissional registra a própria foto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('a1')));
select pg_temp.confere('a foto da profissional fica com ela',
  (select profissional_id = 2 and enviado_por = 2 and legenda is null from public.fotos_da_galeria where caminho = pg_temp.caminho('a1')));
select pg_temp.aceita('foto em JPEG é registrada', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('a_jpg') || jsonb_build_object('caminho', pg_temp.caminho('a_jpg', false, 'jpg'), 'caminho_miniatura', pg_temp.caminho('a_jpg', true, 'jpg'))));
select pg_temp.recusa('a mesma foto não é registrada duas vezes', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r1')), 'duplicate key');
select pg_temp.aceita('o dono envia outra foto', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.enviar('r2'));
select pg_temp.recusa('a profissional não registra arquivo enviado pelo dono', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('r2')), 'arquivo_nao_encontrado');
select pg_temp.novo_arquivo('nunca_enviado');
select pg_temp.recusa('arquivo que não foi enviado é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('nunca_enviado')), 'arquivo_nao_encontrado');
select pg_temp.recusa('sem a autorização não registra', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2') - 'autorizada'), 'autorizacao_obrigatoria');
select pg_temp.recusa('autorização falsa não registra', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"autorizada": false}')), 'autorizacao_obrigatoria');
select pg_temp.recusa('legenda com 121 letras é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', jsonb_build_object('legenda', repeat('a', 121)))), 'foto_invalida');
select pg_temp.recusa('caminho de outro salão é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', jsonb_build_object('caminho', 'b0000000-0000-4000-8000-000000000009/' || (select nome from pg_temp.arquivos where chave = 'r2') || '.webp'))), 'foto_invalida');
select pg_temp.recusa('miniatura de outra foto é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', jsonb_build_object('caminho_miniatura', pg_temp.caminho('r1', true)))), 'foto_invalida');
select pg_temp.recusa('largura 0 é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"largura": 0}')), 'foto_invalida');
select pg_temp.recusa('altura 4001 é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"altura": 4001}')), 'foto_invalida');
select pg_temp.recusa('largura quebrada é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"largura": 12.5}')), 'foto_invalida');
select pg_temp.recusa('largura em texto é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"largura": "1200"}')), 'foto_invalida');
update public.servicos set ativo = false where id = 2;
select pg_temp.recusa('serviço desativado é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"servico_id": 2}')), 'servico_invalido');
update public.servicos set ativo = true where id = 2;
select pg_temp.recusa('serviço que não existe é recusado', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"servico_id": 999999}')), 'servico_invalido');
select pg_temp.aceita('a profissional envia mais uma', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.enviar('a2'));
select pg_temp.recusa('a profissional não registra a foto em nome do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('a2', '{"profissional_id": 1}')), 'sem_permissao');
select pg_temp.recusa('o dono não registra em nome de quem não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"profissional_id": 999999}')), 'profissional_invalido');
select pg_temp.aceita('o dono registra a foto como trabalho da profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r2', '{"profissional_id": 2}')));
select pg_temp.confere('a foto fica com a profissional e enviada pelo dono',
  (select profissional_id = 2 and enviado_por = 1 from public.fotos_da_galeria where caminho = pg_temp.caminho('r2')));
select pg_temp.recusa('visitante não registra foto', 'anon', null, pg_temp.registrar(pg_temp.dados('a2')));


select pg_temp.confere('--- PELO ATENDIMENTO', true);

select pg_temp.recusa('a profissional não liga a foto ao atendimento do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('a2', jsonb_build_object('agendamento_id', pg_temp.id('roberto_concluido')))), 'sem_permissao');
select pg_temp.recusa('atendimento cancelado não recebe foto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('a2', jsonb_build_object('agendamento_id', pg_temp.id('ana_cancelado')))), 'atendimento_cancelado');
select pg_temp.recusa('atendimento que não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('a2', '{"agendamento_id": 0}')), 'nao_encontrado');
select pg_temp.aceita('a profissional liga a foto ao próprio atendimento', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('a2', jsonb_build_object('agendamento_id', pg_temp.id('ana_concluido'), 'profissional_id', 1))));
select pg_temp.confere('a foto guarda o cliente e o atendimento, com quem atendeu',
  (select cliente_id = 1 and agendamento_id = pg_temp.id('ana_concluido') and profissional_id = 2
   from public.fotos_da_galeria where caminho = pg_temp.caminho('a2')));


select pg_temp.confere('--- QUEM VÊ', true);

select pg_temp.recusa('visitante não lê a tabela', 'anon', null, 'select to_jsonb(count(*)) from public.fotos_da_galeria');
select pg_temp.igual('a profissional vê todas as fotos do salão', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  'select to_jsonb(count(*)) from public.fotos_da_galeria', '5');
select pg_temp.recusa('ninguém grava direto na tabela (insert)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$insert into public.fotos_da_galeria (salao_id, caminho, caminho_miniatura, largura, altura, profissional_id, enviado_por) values ('00000000-0000-4000-8000-000000000001', 'x', 'y', 1, 1, 1, 1)$c$);
select pg_temp.recusa('ninguém grava direto na tabela (update)', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'update public.fotos_da_galeria set escondida = true');
select pg_temp.recusa('ninguém apaga direto na tabela', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'delete from public.fotos_da_galeria');
select pg_temp.guarde('vitrine', pg_temp.aceita('o visitante lê a galeria da vitrine', 'anon', null,
  $c$select public.galeria_da_vitrine('salao-exemplo')$c$));
select pg_temp.confere('a vitrine traz as 5 fotos, a mais nova primeiro',
  jsonb_array_length((select valor from pg_temp.guardado where chave = 'vitrine')) = 5
  and (select valor from pg_temp.guardado where chave = 'vitrine') -> 0 ->> 'caminho' = pg_temp.caminho('a2'));
select pg_temp.confere('a vitrine não traz cliente, atendimento nem quem enviou',
  (select bool_and((select array_agg(k order by k) from jsonb_object_keys(f) k)
     = array['altura', 'caminho', 'caminho_miniatura', 'id', 'largura', 'legenda', 'profissional', 'servico', 'servico_id'])
   from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'vitrine')) f));
select pg_temp.confere('a vitrine traz o nome do serviço e de quem fez',
  exists (select 1 from jsonb_array_elements((select valor from pg_temp.guardado where chave = 'vitrine')) f
    where f ->> 'caminho' = pg_temp.caminho('r1') and f ->> 'servico' = (select nome from public.servicos where id = 1)
      and f ->> 'profissional' = (select nome from public.profissionais where id = 1) and f ->> 'legenda' = 'Degradê navalhado'));
select pg_temp.recusa('salão que não existe', 'anon', null, $c$select public.galeria_da_vitrine('nao-existe')$c$, 'salao_nao_encontrado');


select pg_temp.confere('--- ESCONDER E APAGAR', true);

select pg_temp.recusa('a profissional não esconde foto', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select to_jsonb(public.esconder_foto_da_galeria(%s, true))$c$, (select id from public.fotos_da_galeria where caminho = pg_temp.caminho('a1'))), 'sem_permissao');
select pg_temp.igual('o dono esconde a foto da profissional', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.esconder_foto_da_galeria(%s, true))$c$, (select id from public.fotos_da_galeria where caminho = pg_temp.caminho('a1'))), 'true');
select pg_temp.igual('a foto escondida sai da vitrine', 'anon', null,
  format($c$select to_jsonb(count(*)) from jsonb_array_elements(public.galeria_da_vitrine('salao-exemplo')) f where f ->> 'caminho' = %L$c$, pg_temp.caminho('a1')), '0');
select pg_temp.igual('o dono mostra de novo', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.esconder_foto_da_galeria(%s, false))$c$, (select id from public.fotos_da_galeria where caminho = pg_temp.caminho('a1'))), 'false');
select pg_temp.recusa('esconder foto que não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select to_jsonb(public.esconder_foto_da_galeria(0, true))', 'nao_encontrado');
select pg_temp.recusa('a profissional não apaga a foto do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select public.apagar_foto_da_galeria(%s)$c$, (select id from public.fotos_da_galeria where caminho = pg_temp.caminho('r1'))), 'sem_permissao');
select pg_temp.igual('a profissional não apaga o arquivo de uma foto registrada', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.apagar_arquivos('a1'), '0');
select pg_temp.igual('nem o dono apaga o arquivo de uma foto registrada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.apagar_arquivos('r1'), '0');
select pg_temp.igual('a profissional apaga a própria foto e recebe os dois caminhos', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  format($c$select public.apagar_foto_da_galeria(%s)$c$, (select id from public.fotos_da_galeria where caminho = pg_temp.caminho('a1'))),
  jsonb_build_array(pg_temp.caminho('a1'), pg_temp.caminho('a1', true)));
select pg_temp.igual('depois ela apaga os dois arquivos', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.apagar_arquivos('a1'), '2');
select pg_temp.aceita('o dono envia um arquivo e não registra', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.enviar('r_solto'));
select pg_temp.igual('a profissional não apaga arquivo solto do dono', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.apagar_arquivos('r_solto'), '0');
select pg_temp.aceita('a profissional envia um arquivo e não registra', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.enviar('a_solto'));
select pg_temp.igual('o dono apaga arquivo solto de qualquer um', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.apagar_arquivos('a_solto'), '2');
select pg_temp.igual('o dono apaga a foto que a profissional enviou', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select public.apagar_foto_da_galeria(%s)$c$, (select id from public.fotos_da_galeria where caminho = pg_temp.caminho('a_jpg', false, 'jpg'))),
  jsonb_build_array(pg_temp.caminho('a_jpg', false, 'jpg'), pg_temp.caminho('a_jpg', true, 'jpg')));
select pg_temp.recusa('apagar foto que não existe', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select public.apagar_foto_da_galeria(0)', 'nao_encontrado');


select pg_temp.confere('--- LIMITE DE 60', true);

insert into public.fotos_da_galeria (salao_id, caminho, caminho_miniatura, largura, altura, profissional_id, enviado_por)
select '00000000-0000-4000-8000-000000000001', 'enchimento/' || n || '.webp', 'enchimento/' || n || '-mini.webp', 10, 10, 1, 1
from generate_series(1, 60 - 1 - (select count(*) from public.fotos_da_galeria)) n;
select pg_temp.aceita('o dono envia a foto de número 60', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.enviar('r60'));
select pg_temp.aceita('a foto de número 60 entra', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r60')));
select pg_temp.aceita('o dono envia a de número 61', 'authenticated', 'a0000000-0000-4000-8000-000000000001', pg_temp.enviar('r61'));
select pg_temp.recusa('a de número 61 é recusada', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.registrar(pg_temp.dados('r61')), 'galeria_cheia');
delete from public.fotos_da_galeria where caminho like 'enchimento/%';


select pg_temp.confere('--- ARQUIVOS SOLTOS', true);

insert into storage.objects (bucket_id, name, owner_id, created_at)
values ('galeria', '00000000-0000-4000-8000-000000000001/' || gen_random_uuid() || '.webp', 'a0000000-0000-4000-8000-000000000001', now() - interval '20 minutes')
returning pg_temp.guarde('antigo', to_jsonb(name));
select pg_temp.guarde('soltos', pg_temp.aceita('o servidor lista os arquivos soltos', 'service_role', null, 'select public.arquivos_soltos_da_galeria()'));
select pg_temp.confere('arquivo solto há mais de 15 minutos entra na lista',
  (select valor from pg_temp.guardado where chave = 'soltos') @> jsonb_build_array(pg_temp.lido('antigo')));
select pg_temp.confere('arquivo solto recém-enviado ainda não entra',
  not ((select valor from pg_temp.guardado where chave = 'soltos') @> jsonb_build_array(pg_temp.caminho('r61'))));
update storage.objects set created_at = now() - interval '1 hour' where name = pg_temp.caminho('r1');
select pg_temp.igual('arquivo de foto registrada nunca entra', 'service_role', null,
  format($c$select to_jsonb(public.arquivos_soltos_da_galeria() @> jsonb_build_array(%L))$c$, pg_temp.caminho('r1')), 'false');
select pg_temp.recusa('a equipe não lista os arquivos soltos', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  'select public.arquivos_soltos_da_galeria()');
select pg_temp.recusa('o visitante não lista os arquivos soltos', 'anon', null, 'select public.arquivos_soltos_da_galeria()');


select pg_temp.confere('--- REMOVER DADOS DO CLIENTE', true);

select pg_temp.aceita('a profissional envia a foto do cliente que vai sair', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.enviar('sai'));
select pg_temp.aceita('e liga ao atendimento dele', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('sai', jsonb_build_object('agendamento_id', pg_temp.id('cliente_que_sai')))));
select pg_temp.igual('remover dados do cliente anonimiza', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select to_jsonb(public.remover_dados_do_cliente(%s))$c$, (select id from public.clientes where telefone = '00900000903')), '"anonimizado"');
select pg_temp.confere('e apaga as fotos dele',
  not exists (select 1 from public.fotos_da_galeria where caminho = pg_temp.caminho('sai')));
select pg_temp.igual('os arquivos ficam soltos e o dono consegue apagar', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  pg_temp.apagar_arquivos('sai'), '2');
select pg_temp.aceita('a profissional envia outra foto do mesmo cliente', 'authenticated', 'a0000000-0000-4000-8000-000000000002', pg_temp.enviar('sai2'));
select pg_temp.recusa('cliente removido não recebe foto nova', 'authenticated', 'a0000000-0000-4000-8000-000000000002',
  pg_temp.registrar(pg_temp.dados('sai2', jsonb_build_object('agendamento_id', pg_temp.id('cliente_que_sai')))), 'cliente_nao_encontrado');
delete from public.agendamentos where id = pg_temp.id('ana_concluido');
select pg_temp.confere('apagar o agendamento mantém a foto, sem o atendimento',
  (select agendamento_id is null and cliente_id = 1 from public.fotos_da_galeria where caminho = pg_temp.caminho('a2')));


select pg_temp.confere('--- SEGURANÇA', true);

select pg_temp.confere('RLS ligado na tabela', (select relrowsecurity from pg_class where oid = 'public.fotos_da_galeria'::regclass));
select pg_temp.confere('as funções são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""'])
   from pg_proc p where p.oid in (
     'public.registrar_foto_da_galeria(jsonb)'::regprocedure, 'public.apagar_foto_da_galeria(bigint)'::regprocedure,
     'public.esconder_foto_da_galeria(bigint, boolean)'::regprocedure, 'public.galeria_da_vitrine(text)'::regprocedure,
     'public.arquivos_soltos_da_galeria()'::regprocedure, 'privado.foto_registrada(text)'::regprocedure)));
select pg_temp.confere('registrar, apagar e esconder só para a equipe',
  (select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'))
   from unnest(array['public.registrar_foto_da_galeria(jsonb)', 'public.apagar_foto_da_galeria(bigint)', 'public.esconder_foto_da_galeria(bigint, boolean)']) f));
select pg_temp.confere('a galeria da vitrine é liberada para o visitante',
  has_function_privilege('anon', 'public.galeria_da_vitrine(text)', 'execute'));
select pg_temp.confere('os arquivos soltos só para o servidor',
  has_function_privilege('service_role', 'public.arquivos_soltos_da_galeria()', 'execute')
  and not has_function_privilege('authenticated', 'public.arquivos_soltos_da_galeria()', 'execute')
  and not has_function_privilege('anon', 'public.arquivos_soltos_da_galeria()', 'execute'));
select pg_temp.confere('o visitante não usa a função de apoio',
  not has_function_privilege('anon', 'privado.foto_registrada(text)', 'execute'));
select pg_temp.confere('as três regras do bucket existem no storage (mais a da capa do 57 e a da foto do profissional do 62)',
  (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'galeria:%')
  = 3 + (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'galeria: dono envia a capa do salao')
    + (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'galeria: equipe envia a foto do profissional'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
