begin;

create temp table resultados (n serial, resultado text);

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

create temp table valores (chave text primary key, valor text);

create function pg_temp.guarde(p_chave text, p_valor text) returns void
language sql as $$
  insert into pg_temp.valores values (p_chave, p_valor) on conflict (chave) do update set valor = excluded.valor
$$;

create function pg_temp.lido(p_chave text) returns text
language sql as $$
  select valor from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.novo(p_chave text, p_prof bigint, p_inicio text, p_itens jsonb) returns void
language plpgsql as $$
declare
  v_id bigint;
  v_item jsonb;
begin
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total)
  values ('00000000-0000-4000-8000-000000000001', 3, p_prof,
    p_inicio::timestamp at time zone 'America/Sao_Paulo',
    (p_inicio::timestamp + interval '30 minutes') at time zone 'America/Sao_Paulo', 'agendado', 0)
  returning id into v_id;
  for v_item in select value from jsonb_array_elements(p_itens) loop
    insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
    values ('00000000-0000-4000-8000-000000000001', v_id, (v_item ->> 0)::bigint, (v_item ->> 1)::numeric, 30);
  end loop;
  perform pg_temp.guarde(p_chave, v_id::text);
end;
$$;

create function pg_temp.concluir(p_chave text, p_valor numeric) returns text
language sql as $$
  select format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'concluido', %s, 'pix')::text)$c$, pg_temp.lido(p_chave), p_valor)
$$;

create function pg_temp.status(p_chave text, p_status text) returns text
language sql as $$
  select format($c$select to_jsonb(public.mudar_status_agendamento(%s, %L)::text)$c$, pg_temp.lido(p_chave), p_status)
$$;

create function pg_temp.comissao(p_chave text) returns numeric
language sql as $$
  select c.valor from public.comissoes c where c.agendamento_id = pg_temp.lido(p_chave)::bigint
$$;

create function pg_temp.regras(p_prof text, p_padrao text, p_por_servico text) returns text
language sql as $$
  select format('select public.salvar_comissao_do_profissional(%s, %s, %L::jsonb)', p_prof, p_padrao, p_por_servico)
$$;

create function pg_temp.relatorio(p_de text, p_ate text) returns text
language sql as $$
  select format('select public.comissoes_do_periodo(%L, %L)', p_de, p_ate)
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000331', 'dono33@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000332', 'ana33@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000333', 'donob33@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000334', 'semsalao33@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000331', 'a0000000-0000-4000-8000-000000000332');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000331', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000332', papel = 'profissional', ativo = true, nome = 'Ana Souza' where id = 2;

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000033', 'salao-b33-exemplo', 'Salão B Exemplo');
with x as (insert into public.profissionais (salao_id, user_id, nome, papel)
  values ('00000000-0000-4000-8000-000000000033', 'a0000000-0000-4000-8000-000000000333', 'Dona B Exemplo', 'dono') returning id)
select pg_temp.guarde('prof_b', id::text) from x;
with c as (insert into public.categorias (salao_id, nome) values ('00000000-0000-4000-8000-000000000033', 'Cabelo B') returning id),
  s as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco) select '00000000-0000-4000-8000-000000000033', c.id, 'Corte B', 30, 40 from c returning id)
select pg_temp.guarde('servico_b', id::text) from s;

select pg_temp.guarde('dono', 'a0000000-0000-4000-8000-000000000331');
select pg_temp.guarde('ana', 'a0000000-0000-4000-8000-000000000332');
select pg_temp.guarde('dono_b', 'a0000000-0000-4000-8000-000000000333');
select pg_temp.guarde('sem_salao', 'a0000000-0000-4000-8000-000000000334');

update public.comissoes set pagamento_id = null where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.comissoes where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.pagamentos_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001';


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('anon não tem permissão nas três tabelas novas',
  (select bool_and(not has_table_privilege('anon', t, 'select, insert, update, delete'))
   from unnest(array['public.regras_de_comissao', 'public.comissoes', 'public.pagamentos_de_comissao']) t));
select pg_temp.confere('a equipe só lê as três tabelas novas, sem gravar',
  (select bool_and(has_table_privilege('authenticated', t, 'select')
     and not has_table_privilege('authenticated', t, 'insert, update, delete'))
   from unnest(array['public.regras_de_comissao', 'public.comissoes', 'public.pagamentos_de_comissao']) t));
select pg_temp.confere('RLS ligado nas três tabelas novas',
  (select bool_and(c.relrowsecurity) and count(*) = 3 from pg_class c
   where c.oid in ('public.regras_de_comissao'::regclass, 'public.comissoes'::regclass, 'public.pagamentos_de_comissao'::regclass)));
select pg_temp.confere('as 4 funções novas só para authenticated',
  (select bool_and(has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')) and count(*) = 4
   from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('salvar_comissao_do_profissional', 'comissoes_do_periodo', 'pagar_comissao', 'desfazer_pagamento_de_comissao')));
select pg_temp.confere('ninguém da API executa o gatilho da comissão',
  not has_function_privilege('authenticated', 'privado.registrar_comissao()', 'execute')
  and not has_function_privilege('anon', 'privado.registrar_comissao()', 'execute'));
select pg_temp.confere('funções novas security definer com search_path vazio',
  (select bool_and(p.proconfig = array['search_path=""'] and p.prosecdef) and count(*) = 5 from pg_proc p
   where p.proname in ('salvar_comissao_do_profissional', 'comissoes_do_periodo', 'pagar_comissao',
     'desfazer_pagamento_de_comissao', 'registrar_comissao')));
select pg_temp.recusa('anon não lê as comissões', 'anon', null, 'select to_jsonb(count(*)) from public.comissoes', 'permission denied');
select pg_temp.recusa('anon não pede o relatório', 'anon', null, pg_temp.relatorio('2025-03-01', '2025-03-31'), 'permission denied');
select pg_temp.recusa('conta sem salão não pede o relatório', 'authenticated', pg_temp.lido('sem_salao')::uuid,
  pg_temp.relatorio('2025-03-01', '2025-03-31'), 'sem_permissao');
select pg_temp.recusa('a equipe não grava regra direto na tabela', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$insert into public.regras_de_comissao (salao_id, profissional_id, percentual) values ('00000000-0000-4000-8000-000000000001', 2, 90)$c$,
  'permission denied');
select pg_temp.recusa('a equipe não muda comissão direto na tabela', 'authenticated', pg_temp.lido('dono')::uuid,
  'update public.comissoes set valor = 0', 'permission denied');


select pg_temp.confere('--- REGRAS', true);

select pg_temp.recusa('a profissional não configura a comissão', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.regras('2', '90', '[]'), 'sem_permissao');
select pg_temp.recusa('conta sem salão não configura', 'authenticated', pg_temp.lido('sem_salao')::uuid,
  pg_temp.regras('2', '40', '[]'), 'sem_permissao');
select pg_temp.recusa('padrão ' || v || ' é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('2', v, '[]'), 'percentual_invalido')
from unnest(array['100.01', '-0.01', '12.345', '101']) v;
select pg_temp.recusa('por serviço ' || v || ' é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('2', '40', v), e)
from (values
  ('[{"servico_id": 1, "percentual": 100.5}]', 'percentual_invalido'),
  ('[{"servico_id": 1, "percentual": 33.333}]', 'percentual_invalido'),
  ('[{"servico_id": 1, "percentual": "50"}]', 'percentual_invalido'),
  ('[{"servico_id": "1", "percentual": 50}]', 'comissao_invalida'),
  ('[{"servico_id": 1.5, "percentual": 50}]', 'comissao_invalida'),
  ('[{"servico_id": 1, "percentual": 50}, {"servico_id": 1, "percentual": 30}]', 'comissao_invalida'),
  ('{"servico_id": 1}', 'comissao_invalida'),
  ('[{"servico_id": 999999, "percentual": 50}]', 'servico_invalido')) x(v, e);
select pg_temp.recusa('serviço do outro salão é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('2', '40', '[{"servico_id": ' || pg_temp.lido('servico_b') || ', "percentual": 50}]'), 'servico_invalido');
select pg_temp.recusa('profissional do outro salão é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras(pg_temp.lido('prof_b'), '40', '[]'), 'profissional_invalido');
select pg_temp.recusa('a dona B não configura a Ana', 'authenticated', pg_temp.lido('dono_b')::uuid,
  pg_temp.regras('2', '90', '[]'), 'profissional_invalido');
select pg_temp.confere('nenhuma recusa gravou regra',
  not exists (select 1 from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001'));

select pg_temp.igual('0% e 100% são aceitos', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('2', '0', '[{"servico_id": 1, "percentual": 100}]'),
  '{"padrao": 0, "por_servico": [{"servico_id": 1, "percentual": 100.00}]}');
select pg_temp.igual('a Ana fica com 40% e 50% no corte, 30% na escova', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('2', '40', '[{"servico_id": 7, "percentual": 30}, {"servico_id": 1, "percentual": 50}]'),
  '{"padrao": 40, "por_servico": [{"servico_id": 1, "percentual": 50.00}, {"servico_id": 7, "percentual": 30.00}]}');
select pg_temp.igual('o dono sem padrão e com 12,5% na escova', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('1', 'null', '[{"servico_id": 7, "percentual": 12.5}]'),
  '{"padrao": null, "por_servico": [{"servico_id": 7, "percentual": 12.50}]}');
select pg_temp.igual('a Ana lê só as próprias regras', 'authenticated', pg_temp.lido('ana')::uuid,
  'select jsonb_agg(distinct profissional_id) from public.regras_de_comissao', '[2]');
select pg_temp.igual('o dono lê as regras de todos', 'authenticated', pg_temp.lido('dono')::uuid,
  'select jsonb_agg(distinct profissional_id order by profissional_id) from public.regras_de_comissao', '[1, 2]');
select pg_temp.igual('a dona B não lê as regras do salão A', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select to_jsonb(count(*)) from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001'$c$, '0');
select pg_temp.igual('o dono volta a ficar sem comissão', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('1', 'null', '[]'), '{"padrao": null, "por_servico": []}');


select pg_temp.confere('--- CÁLCULO', true);

select pg_temp.novo('c1', 2, '2025-03-03 06:00', '[[1, 45]]');
select pg_temp.novo('c2', 2, '2025-03-04 06:00', '[[1, 40], [7, 60]]');
select pg_temp.novo('c3', 2, '2025-03-05 06:00', '[[5, null]]');
select pg_temp.novo('c4', 2, '2025-03-06 06:00', '[]');
select pg_temp.novo('c5', 1, '2025-03-06 06:00', '[[1, 45]]');
select pg_temp.novo('c6', 2, '2025-03-07 06:00', '[[1, 45]]');
select pg_temp.novo('c7', 2, '2025-03-08 06:00', '[[1, 45]]');
select pg_temp.novo('c8', 2, '2025-04-02 06:00', '[[1, 45]]');
select pg_temp.novo('c9', 2, '2025-03-10 06:00', '[[1, 10], [7, 10], [12, 10]]');
select pg_temp.novo('c10', 2, '2025-03-11 06:00', '[[12, 70]]');
update public.agendamentos set status = 'concluido', valor_total = 70, forma_recebida = 'dinheiro' where id = pg_temp.lido('c10')::bigint;
delete from public.comissoes where agendamento_id = pg_temp.lido('c10')::bigint;

select pg_temp.aceita('a Ana conclui ' || k, 'authenticated', pg_temp.lido('ana')::uuid, pg_temp.concluir(k, v))
from (values ('c1', 60), ('c2', 120), ('c3', 200), ('c4', 100), ('c8', 50), ('c9', 10)) x(k, v);
select pg_temp.aceita('o dono conclui o próprio atendimento', 'authenticated', pg_temp.lido('dono')::uuid, pg_temp.concluir('c5', 45));
select pg_temp.aceita('a Ana marca falta', 'authenticated', pg_temp.lido('ana')::uuid, pg_temp.status('c6', 'faltou'));
select pg_temp.aceita('a Ana cancela', 'authenticated', pg_temp.lido('ana')::uuid, pg_temp.status('c7', 'cancelado'));

select pg_temp.confere('um serviço com regra própria: 50% de R$ 60,00 = R$ 30,00', pg_temp.comissao('c1') = 30);
select pg_temp.confere('dois serviços dividem o valor pelos preços: 48 × 50% + 72 × 30% = R$ 45,60', pg_temp.comissao('c2') = 45.60);
select pg_temp.confere('as partes do c2 guardam serviço, percentual e base',
  (select itens = '[{"base": 48.00, "servico": "Corte masculino", "comissao": 24.00, "percentual": 50.00, "servico_id": 1},
    {"base": 72.00, "servico": "Escova", "comissao": 21.60, "percentual": 30.00, "servico_id": 7}]'::jsonb
   from public.comissoes where agendamento_id = pg_temp.lido('c2')::bigint),
  (select itens::text from public.comissoes where agendamento_id = pg_temp.lido('c2')::bigint));
select pg_temp.confere('serviço sob consulta usa o padrão: 40% de R$ 200,00 = R$ 80,00', pg_temp.comissao('c3') = 80);
select pg_temp.confere('atendimento sem serviço usa o padrão: 40% de R$ 100,00 = R$ 40,00', pg_temp.comissao('c4') = 40);
select pg_temp.confere('o dono sem regra fica com R$ 0,00', pg_temp.comissao('c5') = 0);
select pg_temp.confere('falta e cancelado não geram comissão',
  not exists (select 1 from public.comissoes where agendamento_id in (pg_temp.lido('c6')::bigint, pg_temp.lido('c7')::bigint)));
select pg_temp.confere('três serviços: as bases somam R$ 10,00 e a comissão dá R$ 4,00',
  (select sum((i ->> 'base')::numeric) = 10 and c.valor = 4.00
   from public.comissoes c, jsonb_array_elements(c.itens) i
   where c.agendamento_id = pg_temp.lido('c9')::bigint group by c.valor),
  (select itens::text from public.comissoes where agendamento_id = pg_temp.lido('c9')::bigint));
select pg_temp.confere('o valor cobrado guardado é o do Concluir',
  (select valor_cobrado = 120 and atendimento_em = (timestamp '2025-03-04 06:00' at time zone 'America/Sao_Paulo')
   from public.comissoes where agendamento_id = pg_temp.lido('c2')::bigint));

select pg_temp.aceita('o dono baixa a Ana para 10%', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('2', '10', '[{"servico_id": 1, "percentual": 10}]'));
select pg_temp.confere('mudar o percentual não altera o que já foi concluído', pg_temp.comissao('c1') = 30 and pg_temp.comissao('c2') = 45.60);
select pg_temp.aceita('a Ana volta o c1 para agendado', 'authenticated', pg_temp.lido('ana')::uuid, pg_temp.status('c1', 'agendado'));
select pg_temp.confere('voltar para agendado apaga a comissão', pg_temp.comissao('c1') is null);
select pg_temp.aceita('a Ana conclui o c1 de novo', 'authenticated', pg_temp.lido('ana')::uuid, pg_temp.concluir('c1', 60));
select pg_temp.confere('concluir de novo usa o percentual do dia: 10% de R$ 60,00 = R$ 6,00', pg_temp.comissao('c1') = 6);
select pg_temp.aceita('o dono volta a Ana para 40% e 50% no corte', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.regras('2', '40', '[{"servico_id": 7, "percentual": 30}, {"servico_id": 1, "percentual": 50}]'));


select pg_temp.confere('--- RELATÓRIO', true);

select pg_temp.guarde('rel_dono', (pg_temp.aceita('o dono pede o relatório de março', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.relatorio('2025-03-01', '2025-03-31')))::text);
select pg_temp.confere('o dono vê a Ana: 6 atendimentos, R$ 560,00 cobrados e R$ 175,60 de comissão',
  (select p @> '{"atendimentos": 6, "total_cobrado": 560.00, "comissao": 175.60, "paga": 0, "a_pagar": 175.60, "padrao": 40.00, "tem_por_servico": true}'
   from jsonb_array_elements(pg_temp.lido('rel_dono')::jsonb -> 'profissionais') p where (p ->> 'id')::int = 2),
  pg_temp.lido('rel_dono'));
select pg_temp.confere('o dono vê a si mesmo com 1 atendimento e R$ 0,00',
  (select p @> '{"atendimentos": 1, "total_cobrado": 45.00, "comissao": 0}'
   from jsonb_array_elements(pg_temp.lido('rel_dono')::jsonb -> 'profissionais') p where (p ->> 'id')::int = 1));
select pg_temp.confere('abril, falta e cancelado ficam fora do relatório de março',
  not exists (select 1 from jsonb_array_elements(pg_temp.lido('rel_dono')::jsonb -> 'atendimentos') a
    where (a ->> 'id')::bigint in (pg_temp.lido('c6')::bigint, pg_temp.lido('c7')::bigint, pg_temp.lido('c8')::bigint)));
select pg_temp.confere('o concluído antes das comissões aparece com R$ 0,00 e sem cálculo',
  (select a @> '{"valor_cobrado": 70.00, "comissao": 0, "calculada": false}'
   from jsonb_array_elements(pg_temp.lido('rel_dono')::jsonb -> 'atendimentos') a where (a ->> 'id')::bigint = pg_temp.lido('c10')::bigint));
select pg_temp.confere('o detalhe traz cliente e serviços',
  (select a ->> 'servicos' = 'Corte masculino, Escova' and a ->> 'cliente' is not null
   from jsonb_array_elements(pg_temp.lido('rel_dono')::jsonb -> 'atendimentos') a where (a ->> 'id')::bigint = pg_temp.lido('c2')::bigint));

select pg_temp.guarde('rel_ana', (pg_temp.aceita('a Ana pede o relatório de março', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.relatorio('2025-03-01', '2025-03-31')))::text);
select pg_temp.confere('a Ana vê só ela mesma',
  (select jsonb_agg(p ->> 'id') = '["2"]' from jsonb_array_elements(pg_temp.lido('rel_ana')::jsonb -> 'profissionais') p),
  pg_temp.lido('rel_ana'));
select pg_temp.confere('a Ana vê só os próprios atendimentos',
  (select bool_and((a ->> 'profissional_id')::int = 2) and count(*) = 6 from jsonb_array_elements(pg_temp.lido('rel_ana')::jsonb -> 'atendimentos') a));
select pg_temp.confere('o relatório da Ana não tem caixa do salão',
  (select array_agg(k order by k) = array['atendimentos', 'pagamentos', 'profissionais'] from jsonb_object_keys(pg_temp.lido('rel_ana')::jsonb) k));
select pg_temp.igual('a Ana lê pela tabela só as próprias comissões', 'authenticated', pg_temp.lido('ana')::uuid,
  'select jsonb_agg(distinct profissional_id) from public.comissoes', '[2]');
select pg_temp.igual('a dona B não vê nada do salão A', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select jsonb_build_array(jsonb_array_length(r -> 'atendimentos'), jsonb_array_length(r -> 'pagamentos'),
    (select jsonb_agg(p ->> 'nome') from jsonb_array_elements(r -> 'profissionais') p))
    from public.comissoes_do_periodo('2025-03-01', '2025-03-31') r$c$, '[0, 0, ["Dona B Exemplo"]]');
select pg_temp.igual('a dona B lê 0 comissões do salão A pela tabela', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select to_jsonb(count(*)) from public.comissoes where salao_id = '00000000-0000-4000-8000-000000000001'$c$, '0');
select pg_temp.recusa('período invertido é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.relatorio('2025-03-31', '2025-03-01'), 'periodo_invalido');
select pg_temp.recusa('período de mais de 366 dias é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.relatorio('2024-01-01', '2025-03-01'), 'periodo_invalido');


select pg_temp.confere('--- PAGAMENTO', true);

select pg_temp.recusa('a Ana não marca a própria comissão como paga', 'authenticated', pg_temp.lido('ana')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-01', '2025-03-31', false, null)$c$, 'sem_permissao');
select pg_temp.recusa('forma inválida na despesa é recusada', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-01', '2025-03-31', true, 'cheque')$c$, 'forma_invalida');
select pg_temp.recusa('período invertido no pagamento é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-31', '2025-03-01', false, null)$c$, 'periodo_invalido');
select pg_temp.recusa('sem dizer se lança a despesa é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-01', '2025-03-31', null, null)$c$, 'pedido_invalido');
select pg_temp.recusa('o dono A não paga profissional do salão B', 'authenticated', pg_temp.lido('dono')::uuid,
  format($c$select public.pagar_comissao(%s, '2025-03-01', '2025-03-31', false, null)$c$, pg_temp.lido('prof_b')), 'profissional_invalido');
select pg_temp.recusa('a dona B não paga a Ana', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-01', '2025-03-31', false, null)$c$, 'profissional_invalido');
select pg_temp.recusa('comissão de R$ 0,00 não tem o que pagar', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(1, '2025-03-01', '2025-03-31', false, null)$c$, 'nada_a_pagar');
select pg_temp.confere('nenhuma recusa criou pagamento',
  not exists (select 1 from public.pagamentos_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001'));

select pg_temp.guarde('pg_marco', (pg_temp.aceita('o dono paga março da Ana e lança a despesa', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-01', '2025-03-31', true, 'pix')$c$))::text);
select pg_temp.confere('o pagamento é de R$ 175,60 por 5 atendimentos',
  (pg_temp.lido('pg_marco')::jsonb) @> '{"valor": 175.60, "quantidade": 5}', pg_temp.lido('pg_marco'));
select pg_temp.confere('a despesa entrou em Salários com o valor e a forma',
  (select d.valor = 175.60 and d.categoria = 'salarios' and d.forma_pagamento = 'pix'
     and d.descricao = 'Comissão de Ana Souza (01/03 a 31/03)'
   from public.despesas d where d.id = (pg_temp.lido('pg_marco')::jsonb ->> 'despesa_id')::bigint));
select pg_temp.confere('os 5 atendimentos ficaram pagos',
  (select count(*) = 5 from public.comissoes where pagamento_id = (pg_temp.lido('pg_marco')::jsonb ->> 'id')::bigint));
select pg_temp.recusa('pagar março de novo não tem o que pagar', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-01', '2025-03-31', true, 'pix')$c$, 'nada_a_pagar');
select pg_temp.igual('o relatório mostra tudo pago', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select (select jsonb_build_array(p -> 'paga', p -> 'a_pagar') from jsonb_array_elements(r -> 'profissionais') p where (p ->> 'id')::int = 2)
    from public.comissoes_do_periodo('2025-03-01', '2025-03-31') r$c$, '[175.60, 0.00]');
select pg_temp.igual('a Ana vê o pagamento, sem a despesa', 'authenticated', pg_temp.lido('ana')::uuid,
  $c$select jsonb_build_array(r -> 'pagamentos' -> 0 -> 'valor', r -> 'pagamentos' -> 0 -> 'despesa_id')
    from public.comissoes_do_periodo('2025-03-01', '2025-03-31') r$c$, '[175.60, null]');
select pg_temp.recusa('a Ana não volta atendimento pago para agendado', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.status('c2', 'agendado'), 'comissao_paga');
select pg_temp.recusa('o dono também não, sem desfazer o pagamento', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.status('c2', 'agendado'), 'comissao_paga');
select pg_temp.confere('o c2 continua concluído e pago',
  (select a.status = 'concluido' from public.agendamentos a where a.id = pg_temp.lido('c2')::bigint)
  and (select pagamento_id is not null from public.comissoes where agendamento_id = pg_temp.lido('c2')::bigint));

select pg_temp.guarde('pg_abril', (pg_temp.aceita('o dono paga abril sem lançar despesa', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(2, '2025-04-01', '2025-04-30', false, null)$c$))::text);
select pg_temp.confere('abril: R$ 25,00, 1 atendimento, sem despesa',
  (pg_temp.lido('pg_abril')::jsonb) @> '{"valor": 25.00, "quantidade": 1, "despesa_id": null}', pg_temp.lido('pg_abril'));

select pg_temp.recusa('a Ana não desfaz pagamento', 'authenticated', pg_temp.lido('ana')::uuid,
  format('select public.desfazer_pagamento_de_comissao(%s, true)', pg_temp.lido('pg_marco')::jsonb ->> 'id'), 'sem_permissao');
select pg_temp.recusa('a dona B não desfaz pagamento do salão A', 'authenticated', pg_temp.lido('dono_b')::uuid,
  format('select public.desfazer_pagamento_de_comissao(%s, true)', pg_temp.lido('pg_marco')::jsonb ->> 'id'), 'nao_encontrado');
select pg_temp.igual('o dono desfaz março e apaga a despesa', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select public.desfazer_pagamento_de_comissao(%s, true)', pg_temp.lido('pg_marco')::jsonb ->> 'id'), '{"despesa_apagada": true}');
select pg_temp.confere('a despesa saiu e os atendimentos voltaram a ficar a pagar',
  not exists (select 1 from public.despesas where id = (pg_temp.lido('pg_marco')::jsonb ->> 'despesa_id')::bigint)
  and not exists (select 1 from public.comissoes where pagamento_id = (pg_temp.lido('pg_marco')::jsonb ->> 'id')::bigint)
  and not exists (select 1 from public.pagamentos_de_comissao where id = (pg_temp.lido('pg_marco')::jsonb ->> 'id')::bigint));
select pg_temp.aceita('depois de desfazer, a Ana volta o c2 para agendado', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.status('c2', 'agendado'));
select pg_temp.igual('desfazer abril sem apagar despesa', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select public.desfazer_pagamento_de_comissao(%s, false)', pg_temp.lido('pg_abril')::jsonb ->> 'id'), '{"despesa_apagada": false}');
select pg_temp.recusa('desfazer de novo não acha o pagamento', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select public.desfazer_pagamento_de_comissao(%s, false)', pg_temp.lido('pg_abril')::jsonb ->> 'id'), 'nao_encontrado');

select pg_temp.aceita('o dono paga março de novo', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.pagar_comissao(2, '2025-03-01', '2025-03-31', false, null)$c$);
update public.agendamentos set status = 'agendado', valor_total = 45, forma_recebida = null where id = pg_temp.lido('c1')::bigint;
select pg_temp.confere('pelo SQL Editor o status muda e o pagamento fica como estava',
  (select pagamento_id is not null from public.comissoes where agendamento_id = pg_temp.lido('c1')::bigint));


select pg_temp.confere('--- APAGAR SALÃO NOVO', true);

select pg_temp.aceita('a dona B configura a própria comissão', 'authenticated', pg_temp.lido('dono_b')::uuid,
  pg_temp.regras(pg_temp.lido('prof_b'), '30', '[{"servico_id": ' || pg_temp.lido('servico_b') || ', "percentual": 45}]'));
with d as (insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data)
  values ('00000000-0000-4000-8000-000000000033', 'Comissão de Dona B Exemplo (01/03 a 31/03)', 10, 'pix', 'salarios', current_date) returning id)
insert into public.pagamentos_de_comissao (salao_id, profissional_id, de, ate, valor, quantidade, despesa_id, pago_por)
select '00000000-0000-4000-8000-000000000033', pg_temp.lido('prof_b')::bigint, '2025-03-01', '2025-03-31', 10, 1, d.id, pg_temp.lido('prof_b')::bigint from d;
select pg_temp.confere('o salão B tem regras e pagamento antes de apagar',
  (select count(*) from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000033') = 2
  and (select count(*) from public.pagamentos_de_comissao where salao_id = '00000000-0000-4000-8000-000000000033') = 1);
select pg_temp.guarde('apagou_b', privado.apagar_salao_novo('salao-b33-exemplo')::text);
select pg_temp.confere('apagar_salao_novo apaga o salão B com as regras e o pagamento',
  pg_temp.lido('apagou_b') is not null
  and not exists (select 1 from public.salao where id = '00000000-0000-4000-8000-000000000033')
  and not exists (select 1 from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000033')
  and not exists (select 1 from public.pagamentos_de_comissao where salao_id = '00000000-0000-4000-8000-000000000033')
  and not exists (select 1 from public.comissoes where salao_id = '00000000-0000-4000-8000-000000000033')
  and not exists (select 1 from public.despesas where salao_id = '00000000-0000-4000-8000-000000000033'));
select pg_temp.confere('o salão A, com comissões, continua recusado como em uso',
  (select pg_temp.rodar('postgres', null, $c$select privado.apagar_salao_novo('salao-exemplo')$c$) ->> 'erro') like '%salao_em_uso%');



select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
