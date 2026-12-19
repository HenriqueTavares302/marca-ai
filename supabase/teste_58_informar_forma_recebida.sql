begin;

create temp table resultados (n serial, resultado text);
create temp table guardados (nome text primary key, valor text);

create function pg_temp.confere(p_nome text, p_ok boolean, p_detalhe text default null) returns void
language sql as $$
  insert into pg_temp.resultados (resultado)
  values (case when coalesce(p_ok, false) then 'OK       ' else 'FALHOU   ' end || p_nome
    || case when not coalesce(p_ok, false) and p_detalhe is not null then '  →  ' || p_detalhe else '' end)
$$;

create function pg_temp.claims(p_conta uuid) returns jsonb
language sql as $$
  select case when p_conta is null then null
    else jsonb_build_object('sub', p_conta, 'role', 'authenticated', 'aal', 'aal1') end
$$;

create function pg_temp.rodar(p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  v_resultado jsonb;
begin
  begin
    perform set_config('request.jwt.claims', coalesce(p_claims::text,
      case when p_papel in ('anon', 'service_role') then jsonb_build_object('role', p_papel)::text else '' end), true);
    execute format('set local role %I', p_papel);
    execute p_comando into v_resultado;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.igual(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_esperado jsonb) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r -> 'resultado' = p_esperado,
    coalesce(r ->> 'erro', (r -> 'resultado')::text));
end;
$$;

create function pg_temp.aceita(p_nome text, p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean, r ->> 'erro');
  return r -> 'resultado';
end;
$$;

create function pg_temp.recusa(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_erro text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, not (r ->> 'ok')::boolean and r ->> 'erro' like '%' || p_erro || '%',
    coalesce(r ->> 'erro', 'foi aceito: ' || (r -> 'resultado')::text));
end;
$$;

create function pg_temp.guarde(p_nome text, p_valor text) returns void
language sql as $$
  insert into pg_temp.guardados values (p_nome, p_valor) on conflict (nome) do update set valor = excluded.valor
$$;

create function pg_temp.g(p_nome text) returns text
language sql as $$
  select valor from pg_temp.guardados where nome = p_nome
$$;

create function pg_temp.salao(p_slug text) returns uuid
language sql as $$
  select id from public.salao where slug = p_slug
$$;

create function pg_temp.informar(p_chave text, p_forma text) returns text
language sql as $$
  select format($c$select public.informar_forma_recebida(%s, %L)$c$, pg_temp.g(p_chave), p_forma)
$$;

create function pg_temp.forma(p_chave text) returns text
language sql as $$
  select forma_recebida from public.agendamentos where id = pg_temp.g(p_chave)::bigint
$$;

do $g$
begin
  if exists (select 1 from public.salao where slug in ('exemplo-a58-teste', 'exemplo-b58-teste'))
     or exists (select 1 from auth.users where id::text like 'a5800000-0000-4000-8000-%'
                or email like '%.a58@exemplo.com' or email like '%.b58@exemplo.com') then
    raise exception 'O teste_58 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
end;
$g$;

create function pg_temp.marca_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = any (p_saloes)
    union all select 'agendamento' || to_jsonb(x)::text from public.agendamentos x where x.salao_id = any (p_saloes)
    union all select 'comissao' || to_jsonb(x)::text from public.comissoes x where x.salao_id = any (p_saloes)
    union all select 'pagamento' || to_jsonb(x)::text from public.pagamentos_de_comissao x where x.salao_id = any (p_saloes)
    union all select 'despesa' || to_jsonb(x)::text from public.despesas x where x.salao_id = any (p_saloes)
  ) y
$$;

create function pg_temp.estado_do_salao(p_salao uuid) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'agendamento' || (to_jsonb(x) - 'forma_recebida')::text as linha from public.agendamentos x where x.salao_id = p_salao
    union all select 'comissao' || to_jsonb(x)::text from public.comissoes x where x.salao_id = p_salao
    union all select 'pagamento' || to_jsonb(x)::text from public.pagamentos_de_comissao x where x.salao_id = p_salao
    union all select 'despesa' || to_jsonb(x)::text from public.despesas x where x.salao_id = p_salao
  ) y
$$;

select pg_temp.guarde('saloes_de_fora', (select coalesce(array_agg(id), '{}')::text from public.salao));
select pg_temp.guarde('marca_de_fora', pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]));

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a5800000-0000-4000-8000-000000000001', 'dono.a58@exemplo.com', now(), now(), now(), now()),
  ('a5800000-0000-4000-8000-000000000002', 'ana.a58@exemplo.com', now(), now(), now(), now()),
  ('a5800000-0000-4000-8000-000000000003', 'dono.b58@exemplo.com', now(), now(), now(), now()),
  ('a5800000-0000-4000-8000-000000000004', 'cliente.a58@exemplo.com', now(), now(), now(), null);

create function pg_temp.montar_salao(p_letra text, p_nome text, p_slug text, p_dono text, p_email text) returns void
language plpgsql as $$
declare
  v_criado jsonb := privado.criar_salao(p_nome, p_slug, p_dono, p_email);
  v_salao uuid := (v_criado ->> 'salao_id')::uuid;
  v_categoria bigint;
  v_servico bigint;
  v_cliente bigint;
begin
  update public.salao set fuso_horario = 'America/Sao_Paulo' where id = v_salao;
  insert into public.categorias (salao_id, nome) values (v_salao, 'Cabelo ' || upper(p_letra) || '58exemplo')
  returning id into v_categoria;
  insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values (v_salao, v_categoria, 'Corte ' || upper(p_letra) || '58exemplo', 30, 50)
  returning id into v_servico;
  insert into public.clientes (salao_id, nome) values (v_salao, 'Cliente Exemplo ' || upper(p_letra) || '58')
  returning id into v_cliente;
  perform pg_temp.guarde(p_letra || '_salao', v_salao::text);
  perform pg_temp.guarde(p_letra || '_dono', v_criado ->> 'dono_id');
  perform pg_temp.guarde(p_letra || '_servico', v_servico::text);
  perform pg_temp.guarde(p_letra || '_cliente', v_cliente::text);
end;
$$;

select pg_temp.montar_salao('a', 'Salão Exemplo A 58', 'exemplo-a58-teste', 'Dono Exemplo A 58', 'dono.a58@exemplo.com');
select pg_temp.montar_salao('b', 'Salão Exemplo B 58', 'exemplo-b58-teste', 'Dono Exemplo B 58', 'dono.b58@exemplo.com');

with x as (
  insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
  values (pg_temp.g('a_salao')::uuid, 'a5800000-0000-4000-8000-000000000002', 'Ana Exemplo 58', 'profissional', true)
  returning id
)
select pg_temp.guarde('a_ana', id::text) from x;

select pg_temp.guarde('dia', ((now() at time zone 'America/Sao_Paulo')::date - 3)::text);

create function pg_temp.criar_atendimento(p_chave text, p_letra text, p_profissional text, p_hora time) returns void
language plpgsql as $$
declare
  v_salao uuid := pg_temp.g(p_letra || '_salao')::uuid;
  v_inicio timestamptz := (pg_temp.g('dia')::date + p_hora) at time zone 'America/Sao_Paulo';
  v_id bigint;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, valor_total)
  values (v_salao, pg_temp.g(p_letra || '_cliente')::bigint, pg_temp.g(p_profissional)::bigint,
    v_inicio, v_inicio + interval '30 minutes', 'agendado', 'salao', 50)
  returning id into v_id;
  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
  values (v_salao, v_id, pg_temp.g(p_letra || '_servico')::bigint, 50, 30);
  perform pg_temp.guarde(p_chave, v_id::text);
end;
$$;

select pg_temp.criar_atendimento('da_ana', 'a', 'a_ana', time '10:00');
select pg_temp.criar_atendimento('sozinho', 'a', 'a_dono', time '10:00');
select pg_temp.criar_atendimento('agendado', 'a', 'a_ana', time '11:00');
select pg_temp.criar_atendimento('faltou', 'a', 'a_dono', time '11:00');
select pg_temp.criar_atendimento('do_b', 'b', 'b_dono', time '10:00');

update public.agendamentos set status = 'faltou' where id = pg_temp.g('faltou')::bigint;
update public.agendamentos set status = 'concluido', valor_total = 50, concluido_sozinho_em = now() - interval '2 days'
where id = pg_temp.g('sozinho')::bigint;

create temp table contas (nome text primary key, claims jsonb);
insert into contas values
  ('dono_a', pg_temp.claims('a5800000-0000-4000-8000-000000000001')),
  ('ana_a', pg_temp.claims('a5800000-0000-4000-8000-000000000002')),
  ('dono_b', pg_temp.claims('a5800000-0000-4000-8000-000000000003')),
  ('cliente', pg_temp.claims('a5800000-0000-4000-8000-000000000004'));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

select pg_temp.confere('o 58 rodou: informar_forma_recebida existe, security definer com search_path vazio',
  exists (select 1 from pg_proc p where p.oid = to_regprocedure('public.informar_forma_recebida(bigint, text)')
    and p.prosecdef and p.proconfig = array['search_path=""']));
select pg_temp.confere('informar_forma_recebida só para authenticated',
  has_function_privilege('authenticated', 'public.informar_forma_recebida(bigint, text)', 'execute')
  and not has_function_privilege('anon', 'public.informar_forma_recebida(bigint, text)', 'execute')
  and not has_function_privilege('service_role', 'public.informar_forma_recebida(bigint, text)', 'execute'));
select pg_temp.confere('ninguém da API atualiza a coluna forma_recebida direto',
  not has_column_privilege('authenticated', 'public.agendamentos', 'forma_recebida', 'update')
  and not has_column_privilege('anon', 'public.agendamentos', 'forma_recebida', 'update'));

select pg_temp.aceita('o dono A define a comissão de 40% da Ana', 'authenticated', pg_temp.conta('dono_a'),
  format($c$select public.salvar_comissao_do_profissional(%s, 40, '[]'::jsonb)$c$, pg_temp.g('a_ana')));
select pg_temp.aceita('a Ana conclui o próprio atendimento em dinheiro', 'authenticated', pg_temp.conta('ana_a'),
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'concluido', 80, 'dinheiro')$c$, pg_temp.g('da_ana')));
select pg_temp.confere('a comissão da Ana foi calculada sobre os R$ 80,00 cobrados',
  (select valor from public.comissoes where agendamento_id = pg_temp.g('da_ana')::bigint) = 32.00);
select pg_temp.aceita('o dono A paga a comissão da Ana do dia', 'authenticated', pg_temp.conta('dono_a'),
  format($c$select public.pagar_comissao(%s, %L::date, %L::date, false, null)$c$, pg_temp.g('a_ana'), pg_temp.g('dia'), pg_temp.g('dia')));
select pg_temp.confere('a comissão da Ana ficou paga',
  (select pagamento_id is not null from public.comissoes where agendamento_id = pg_temp.g('da_ana')::bigint));
select pg_temp.recusa('com a comissão paga, a Ana não consegue voltar o atendimento para agendado', 'authenticated', pg_temp.conta('ana_a'),
  format($c$select null::jsonb from public.mudar_status_agendamento(%s, 'agendado')$c$, pg_temp.g('da_ana')), 'comissao_paga');

select pg_temp.guarde('estado_a', pg_temp.estado_do_salao(pg_temp.g('a_salao')::uuid));
select pg_temp.guarde('caixa_a', (pg_temp.aceita('o dono A lê o caixa do dia antes', 'authenticated', pg_temp.conta('dono_a'),
  format($c$select public.resumo_do_caixa(%L::date, %L::date)$c$, pg_temp.g('dia'), pg_temp.g('dia'))))::text);
select pg_temp.guarde('comissoes_a', (pg_temp.aceita('o dono A lê as comissões do dia antes', 'authenticated', pg_temp.conta('dono_a'),
  format($c$select public.comissoes_do_periodo(%L::date, %L::date)$c$, pg_temp.g('dia'), pg_temp.g('dia'))))::text);
select pg_temp.confere('o caixa do dia tem as entradas dos dois concluídos (R$ 130,00)',
  (pg_temp.g('caixa_a')::jsonb ->> 'entradas')::numeric = 130, pg_temp.g('caixa_a'));

select pg_temp.recusa('visitante não chama informar_forma_recebida', 'anon', null,
  pg_temp.informar('da_ana', 'pix'), 'permission denied');
select pg_temp.recusa('a chave secreta não chama informar_forma_recebida', 'service_role', null,
  pg_temp.informar('da_ana', 'pix'), 'permission denied');
select pg_temp.recusa('conta de cliente não informa a forma', 'authenticated', pg_temp.conta('cliente'),
  pg_temp.informar('da_ana', 'pix'), 'nao_encontrado');
select pg_temp.recusa('forma fora das quatro é recusada (boleto)', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.informar('da_ana', 'boleto'), 'forma_invalida');
select pg_temp.recusa('forma vazia é recusada', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.informar('da_ana', ''), 'forma_invalida');
select pg_temp.recusa('forma nula é recusada', 'authenticated', pg_temp.conta('ana_a'),
  format($c$select public.informar_forma_recebida(%s, null)$c$, pg_temp.g('da_ana')), 'forma_invalida');
select pg_temp.recusa('a Ana não informa a forma no atendimento do dono', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.informar('sozinho', 'pix'), 'nao_encontrado');
select pg_temp.recusa('o dono B não informa a forma num atendimento do salão A', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.informar('da_ana', 'pix'), 'nao_encontrado');
select pg_temp.recusa('atendimento que não existe dá nao_encontrado', 'authenticated', pg_temp.conta('dono_a'),
  'select public.informar_forma_recebida(-1, ''pix'')', 'nao_encontrado');
select pg_temp.recusa('agendado não recebe forma', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.informar('agendado', 'pix'), 'mudanca_invalida');
select pg_temp.recusa('falta não recebe forma', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.informar('faltou', 'pix'), 'mudanca_invalida');
select pg_temp.confere('as recusas não mudaram nenhuma forma',
  pg_temp.forma('da_ana') = 'dinheiro' and pg_temp.forma('sozinho') is null
  and pg_temp.forma('agendado') is null and pg_temp.forma('faltou') is null);

select pg_temp.igual('com a comissão paga, a Ana corrige a forma do próprio atendimento para Pix', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.informar('da_ana', 'pix'),
  jsonb_build_object('id', pg_temp.g('da_ana')::bigint, 'forma_recebida', 'pix'));
select pg_temp.confere('a forma do atendimento da Ana virou Pix', pg_temp.forma('da_ana') = 'pix');
select pg_temp.igual('o dono A informa a forma do concluído sozinho', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.informar('sozinho', 'credito'),
  jsonb_build_object('id', pg_temp.g('sozinho')::bigint, 'forma_recebida', 'credito'));
select pg_temp.confere('o concluído sozinho ficou com Crédito e continua concluído automaticamente',
  pg_temp.forma('sozinho') = 'credito'
  and (select concluido_sozinho_em is not null and status = 'concluido' from public.agendamentos where id = pg_temp.g('sozinho')::bigint));
select pg_temp.igual('o dono A corrige a forma do atendimento da Ana', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.informar('da_ana', 'debito'),
  jsonb_build_object('id', pg_temp.g('da_ana')::bigint, 'forma_recebida', 'debito'));
select pg_temp.igual('informar a mesma forma de novo não dá erro', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.informar('da_ana', 'debito'),
  jsonb_build_object('id', pg_temp.g('da_ana')::bigint, 'forma_recebida', 'debito'));

select pg_temp.confere('no salão A, nada além da forma mudou (valor, status, concluído automaticamente, comissões, pagamento e despesas)',
  pg_temp.estado_do_salao(pg_temp.g('a_salao')::uuid) = pg_temp.g('estado_a'));
select pg_temp.igual('o caixa do dia continua igual', 'authenticated', pg_temp.conta('dono_a'),
  format($c$select public.resumo_do_caixa(%L::date, %L::date)$c$, pg_temp.g('dia'), pg_temp.g('dia')),
  pg_temp.g('caixa_a')::jsonb);
select pg_temp.igual('as comissões do dia continuam iguais', 'authenticated', pg_temp.conta('dono_a'),
  format($c$select public.comissoes_do_periodo(%L::date, %L::date)$c$, pg_temp.g('dia'), pg_temp.g('dia')),
  pg_temp.g('comissoes_a')::jsonb);

update public.agendamentos set status = 'concluido', valor_total = 50, forma_recebida = 'dinheiro'
where id = pg_temp.g('do_b')::bigint;
select pg_temp.igual('o dono B informa a forma no próprio salão', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.informar('do_b', 'pix'),
  jsonb_build_object('id', pg_temp.g('do_b')::bigint, 'forma_recebida', 'pix'));
update privado.assinaturas
set status = 'ativa', vencimento = current_date - 3, dia_do_vencimento = extract(day from current_date - 3)::smallint,
  cancelada_em = now() - interval '10 days', cancelada_por = 'a5800000-0000-4000-8000-000000000003'
where salao_id = pg_temp.g('b_salao')::uuid;
select pg_temp.confere('o painel do salão B ficou bloqueado para o teste', privado.painel_bloqueado(pg_temp.g('b_salao')::uuid, now()));
select pg_temp.recusa('com o painel bloqueado, o dono B não informa a forma', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.informar('do_b', 'credito'), 'nao_encontrado');
select pg_temp.confere('com o painel bloqueado, a forma do salão B continua Pix', pg_temp.forma('do_b') = 'pix');

update public.profissionais set ativo = false where id = pg_temp.g('a_ana')::bigint;
select pg_temp.recusa('profissional desativada não informa a forma', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.informar('da_ana', 'pix'), 'nao_encontrado');

select pg_temp.confere('os salões que já existiam antes do teste ficaram iguais (salão, agendamentos, comissões, pagamentos e despesas)',
  pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]) = pg_temp.g('marca_de_fora'));
select pg_temp.confere('além dos salões que já existiam, só entraram o A e o B do teste',
  (select count(*) from public.salao) = cardinality(pg_temp.g('saloes_de_fora')::uuid[]) + 2);

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
