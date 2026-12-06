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

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.chamada(p_id bigint, p_dados jsonb) returns text
language sql as $$
  select format($c$public.salvar_despesa(%s, %L)$c$, coalesce(p_id::text, 'null'), p_dados)
$$;

create function pg_temp.salvar(p_id bigint, p_dados jsonb) returns text
language sql as $$
  select 'select ' || pg_temp.chamada(p_id, p_dados)
$$;

create function pg_temp.dados(p_valor jsonb default '120.50', p_data date default null, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select jsonb_build_object('descricao', 'Produtos de exemplo', 'valor', p_valor,
    'data', coalesce(p_data, pg_temp.hoje())::text, 'forma_pagamento', 'pix', 'categoria', 'produtos') || p_extra
$$;

create function pg_temp.as_hora(p_dia date, p_hora time) returns timestamptz
language sql as $$
  select (p_dia + p_hora) at time zone 'America/Sao_Paulo'
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000301', 'dono30@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000302', 'ana30@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000303', 'donob30@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000304', 'semsalao30@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000301', 'a0000000-0000-4000-8000-000000000302');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000301', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000302', papel = 'profissional', ativo = true where id = 2;

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000030', 'salao-b30-exemplo', 'Salão B Exemplo');
insert into public.profissionais (salao_id, user_id, nome, papel)
values ('00000000-0000-4000-8000-000000000030', 'a0000000-0000-4000-8000-000000000303', 'Dona B Exemplo', 'dono');

delete from public.despesas;
delete from public.despesas_fixas;

select pg_temp.guarde('dono', 'a0000000-0000-4000-8000-000000000301');
select pg_temp.guarde('ana', 'a0000000-0000-4000-8000-000000000302');
select pg_temp.guarde('dono_b', 'a0000000-0000-4000-8000-000000000303');
select pg_temp.guarde('sem_salao', 'a0000000-0000-4000-8000-000000000304');


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('as duas tabelas têm RLS ligado',
  (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.despesas'::regclass, 'public.despesas_fixas'::regclass)));
select pg_temp.confere('anon não lê nem escreve nas tabelas',
  not has_table_privilege('anon', 'public.despesas', 'select, insert, update, delete')
  and not has_table_privilege('anon', 'public.despesas_fixas', 'select, insert, update, delete'));
select pg_temp.confere('equipe só tem leitura nas tabelas (escrita só pelas funções)',
  has_table_privilege('authenticated', 'public.despesas', 'select')
  and not has_table_privilege('authenticated', 'public.despesas', 'insert, update, delete, truncate')
  and not has_table_privilege('authenticated', 'public.despesas_fixas', 'insert, update, delete, truncate'));
select pg_temp.confere('anon não chama nenhuma função de despesas',
  not has_function_privilege('anon', 'public.salvar_despesa(bigint, jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.apagar_despesa(bigint)', 'execute')
  and not has_function_privilege('anon', 'public.parar_despesa_fixa(bigint)', 'execute')
  and not has_function_privilege('anon', 'public.resumo_do_caixa(date, date)', 'execute'));
select pg_temp.confere('funções do esquema privado não ficam liberadas para ninguém da API',
  not has_function_privilege('authenticated', 'privado.lancar_despesas_fixas(uuid, date)', 'execute')
  and not has_function_privilege('service_role', 'privado.lancar_despesas_fixas(uuid, date)', 'execute')
  and not has_function_privilege('anon', 'privado.despesa_dos_dados(jsonb, date)', 'execute')
  and not has_function_privilege('authenticated', 'privado.despesa_dos_dados(jsonb, date)', 'execute'));
select pg_temp.confere('o cron das despesas fixas está agendado todo dia às 00:05 de Brasília',
  (select count(*) from cron.job where jobname = 'despesas-fixas' and schedule = '5 3 * * *') = 1);


select pg_temp.confere('--- LANÇAR', true);

select pg_temp.guarde('d1', (pg_temp.aceita('o dono lança uma despesa', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados())) ->> 'id'));
select pg_temp.igual('a despesa volta sem o id do salão', 'authenticated', pg_temp.lido('dono')::uuid,
  'select to_jsonb(' || pg_temp.chamada(pg_temp.lido('d1')::bigint, pg_temp.dados()) || ' ? ''salao_id'')', 'false');
select pg_temp.igual('o dono vê a despesa do salão', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select to_jsonb(count(*)) from public.despesas$c$, '1');
select pg_temp.igual('a profissional não vê nenhuma despesa', 'authenticated', pg_temp.lido('ana')::uuid,
  $c$select to_jsonb(count(*)) from public.despesas$c$, '0');
select pg_temp.recusa('a profissional não lança despesa', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.salvar(null, pg_temp.dados()), 'sem_permissao');
select pg_temp.recusa('a profissional não edita despesa', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.salvar(pg_temp.lido('d1')::bigint, pg_temp.dados('1')), 'sem_permissao');
select pg_temp.recusa('a profissional não apaga despesa', 'authenticated', pg_temp.lido('ana')::uuid,
  format('select public.apagar_despesa(%s)', pg_temp.lido('d1')), 'sem_permissao');
select pg_temp.recusa('a profissional não vê o caixa do salão', 'authenticated', pg_temp.lido('ana')::uuid,
  format('select public.resumo_do_caixa(%L, %L)', pg_temp.hoje(), pg_temp.hoje()), 'sem_permissao');
select pg_temp.recusa('conta sem salão não lança despesa', 'authenticated', pg_temp.lido('sem_salao')::uuid,
  pg_temp.salvar(null, pg_temp.dados()), 'sem_permissao');
select pg_temp.recusa('conta sem salão não vê o caixa', 'authenticated', pg_temp.lido('sem_salao')::uuid,
  format('select public.resumo_do_caixa(%L, %L)', pg_temp.hoje(), pg_temp.hoje()), 'sem_permissao');
select pg_temp.recusa('anon não lança despesa', 'anon', null, pg_temp.salvar(null, pg_temp.dados()), 'permission denied');
select pg_temp.recusa('o dono não grava direto na tabela', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data)
     values ('00000000-0000-4000-8000-000000000001', 'Direto exemplo', 1, 'pix', 'outros', current_date)$c$, 'permission denied');
select pg_temp.recusa('o dono não muda o valor direto na tabela', 'authenticated', pg_temp.lido('dono')::uuid,
  'update public.despesas set valor = 1', 'permission denied');
select pg_temp.recusa('o dono não apaga direto na tabela', 'authenticated', pg_temp.lido('dono')::uuid,
  'delete from public.despesas', 'permission denied');


select pg_temp.confere('--- VALORES CONFERIDOS NO BANCO', true);

select pg_temp.recusa('valor ' || v::text || ' é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(v)), 'valor_invalido')
from unnest(array['0', '-10', '-0.01', '100000.01', '1000000', '10.555', '"10"', 'null', 'true']::jsonb[]) v;
select pg_temp.recusa('despesa sem valor é recusada', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados() - 'valor'), 'valor_invalido');
select pg_temp.aceita('valor de 1 centavo é aceito', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados('0.01')));
select pg_temp.aceita('valor de 100 mil é aceito', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados('100000')));
select pg_temp.recusa('descrição ' || d::text || ' é recusada', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => jsonb_build_object('descricao', d))), 'descricao_invalida')
from unnest(array['"A"', '"   "', '""', to_jsonb(repeat('a', 81)), '12', 'null', '"Conta\u0007 de luz"']::jsonb[]) d;
select pg_temp.igual('a descrição é limpa (espaços e quebras de linha)', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => '{"descricao": "  Conta   de luz \n "}')) || ' -> ''descricao''', '"Conta de luz"');
select pg_temp.recusa('data ' || d::text || ' é recusada', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => jsonb_build_object('data', d))), 'data_invalida')
from unnest(array['"2026-02-30"', '"06/12/2026"', '"2026-1-5"', '20261206', 'null',
  to_jsonb((pg_temp.hoje() + 367)::text), to_jsonb((pg_temp.hoje() - interval '6 years')::date::text)]::jsonb[]) d;
select pg_temp.aceita('data de daqui a um ano é aceita', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_data => pg_temp.hoje() + 366)));
select pg_temp.recusa('forma de pagamento ' || f::text || ' é recusada', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => jsonb_build_object('forma_pagamento', f))), 'forma_invalida')
from unnest(array['"cheque"', '"PIX"', '""', 'null', '1']::jsonb[]) f;
select pg_temp.aceita('forma de pagamento ' || f || ' é aceita', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => jsonb_build_object('forma_pagamento', f))))
from unnest(array['dinheiro', 'pix', 'debito', 'credito', 'boleto']) f;
select pg_temp.recusa('categoria ' || c::text || ' é recusada', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => jsonb_build_object('categoria', c))), 'categoria_invalida')
from unnest(array['"lazer"', '"Aluguel"', 'null']::jsonb[]) c;
select pg_temp.aceita('categoria ' || c || ' é aceita', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => jsonb_build_object('categoria', c))))
from unnest(array['produtos', 'aluguel', 'contas', 'impostos', 'salarios', 'outros']) c;
select pg_temp.recusa('dados que não são objeto são recusados', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, '[]'), 'despesa_invalida');
select pg_temp.recusa('repetir com valor estranho é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_extra => '{"repetir": "sim"}')), 'despesa_invalida');
select pg_temp.recusa('repetir a partir de mais de 31 dias atrás é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados(p_data => pg_temp.hoje() - 32, p_extra => '{"repetir": true}')), 'data_da_repeticao_invalida');
select pg_temp.confere('nada recusado ficou gravado (nem despesa fixa)',
  (select count(*) from public.despesas where valor <= 0 or valor > 100000) = 0
  and (select count(*) from public.despesas_fixas) = 0);
select pg_temp.recusa('a tabela também recusa valor ' || v || ', mesmo sem passar pela função', current_user, null,
  format($c$insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data)
     values ('00000000-0000-4000-8000-000000000001', 'Direto exemplo', %s, 'pix', 'outros', current_date)$c$, v), 'check constraint')
from unnest(array['0', '-1', '100000.01']) v;
select pg_temp.recusa('a tabela também recusa forma de pagamento fora da lista', current_user, null,
  $c$insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data)
     values ('00000000-0000-4000-8000-000000000001', 'Direto exemplo', 1, 'cheque', 'outros', current_date)$c$, 'check constraint');


select pg_temp.confere('--- EDITAR E APAGAR', true);

select pg_temp.igual('o dono edita a despesa', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(pg_temp.lido('d1')::bigint, pg_temp.dados('99.90', null,
    '{"descricao": "Tinta de exemplo", "forma_pagamento": "dinheiro", "categoria": "outros"}')) || ' - ''id'' - ''criado_em'' - ''atualizado_em'' - ''data''',
  '{"descricao": "Tinta de exemplo", "valor": 99.90, "forma_pagamento": "dinheiro", "categoria": "outros", "despesa_fixa_id": null}');
select pg_temp.recusa('editar despesa que não existe dá nao_encontrado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(-1, pg_temp.dados()), 'nao_encontrado');
select pg_temp.recusa('editar com valor inválido é recusado e não muda nada', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(pg_temp.lido('d1')::bigint, pg_temp.dados('-5')), 'valor_invalido');
select pg_temp.confere('o valor continua o editado', (select valor = 99.90 from public.despesas where id = pg_temp.lido('d1')::bigint));


select pg_temp.confere('--- UM SALÃO NUNCA VÊ O OUTRO', true);

select pg_temp.guarde('b1', (pg_temp.aceita('o dono do salão B lança uma despesa', 'authenticated', pg_temp.lido('dono_b')::uuid,
  pg_temp.salvar(null, pg_temp.dados('777', '2025-03-15', '{"descricao": "Aluguel B exemplo", "categoria": "aluguel"}'))) ->> 'id'));
select pg_temp.igual('o dono B só vê a despesa dele', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select jsonb_agg(descricao) from public.despesas$c$, '["Aluguel B exemplo"]');
select pg_temp.igual('o dono A não vê a despesa do B', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select to_jsonb(count(*)) from public.despesas where id = %s', pg_temp.lido('b1')), '0');
select pg_temp.recusa('o dono B não edita despesa do A', 'authenticated', pg_temp.lido('dono_b')::uuid,
  pg_temp.salvar(pg_temp.lido('d1')::bigint, pg_temp.dados('1')), 'nao_encontrado');
select pg_temp.recusa('o dono B não apaga despesa do A', 'authenticated', pg_temp.lido('dono_b')::uuid,
  format('select public.apagar_despesa(%s)', pg_temp.lido('d1')), 'nao_encontrado');
select pg_temp.confere('a despesa do A continua igual', (select valor = 99.90 from public.despesas where id = pg_temp.lido('d1')::bigint));

select pg_temp.aceita('o dono apaga a despesa', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select to_jsonb(public.apagar_despesa(%s))', pg_temp.lido('d1')));
select pg_temp.confere('a despesa sumiu', not exists (select 1 from public.despesas where id = pg_temp.lido('d1')::bigint));
select pg_temp.recusa('apagar de novo dá nao_encontrado', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select public.apagar_despesa(%s)', pg_temp.lido('d1')), 'nao_encontrado');


select pg_temp.confere('--- DESPESA QUE SE REPETE', true);

delete from public.despesas where salao_id = '00000000-0000-4000-8000-000000000001';

select pg_temp.guarde('r1', (pg_temp.aceita('o dono lança um aluguel que se repete, com a data de hoje', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados('1500', null, '{"descricao": "Aluguel de exemplo", "categoria": "aluguel", "forma_pagamento": "boleto", "repetir": true}'))) ->> 'despesa_fixa_id'));
select pg_temp.confere('a despesa fixa guarda o dia de hoje e o mês atual como já lançado',
  (select dia = extract(day from pg_temp.hoje()) and lancada_ate = date_trunc('month', pg_temp.hoje())::date and parada_em is null
   from public.despesas_fixas where id = pg_temp.lido('r1')::bigint));
select pg_temp.confere('só a despesa de hoje foi lançada',
  (select count(*) from public.despesas where despesa_fixa_id = pg_temp.lido('r1')::bigint) = 1);
select pg_temp.igual('o dono vê a despesa fixa', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select jsonb_agg(descricao) from public.despesas_fixas$c$, '["Aluguel de exemplo"]');
select pg_temp.igual('a profissional não vê a despesa fixa', 'authenticated', pg_temp.lido('ana')::uuid,
  $c$select to_jsonb(count(*)) from public.despesas_fixas$c$, '0');
select pg_temp.igual('o dono B não vê a despesa fixa do A', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select to_jsonb(count(*)) from public.despesas_fixas$c$, '0');

select pg_temp.guarde('r2', (pg_temp.aceita('lançar repetida com data do mês passado já lança a deste mês', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.salvar(null, pg_temp.dados('80', (pg_temp.hoje() - interval '1 month')::date, '{"descricao": "Internet de exemplo", "categoria": "contas", "repetir": true}'))) ->> 'despesa_fixa_id'));
select pg_temp.confere('a internet ficou com duas despesas: a do mês passado e a deste mês',
  (select count(*) = 2 and max(data) <= pg_temp.hoje() and max(data) > pg_temp.hoje() - 31
   from public.despesas where despesa_fixa_id = pg_temp.lido('r2')::bigint));

insert into public.despesas_fixas (salao_id, descricao, valor, forma_pagamento, categoria, dia, lancada_ate)
values ('00000000-0000-4000-8000-000000000001', 'Dia 31 exemplo', 10, 'pix', 'outros', 31, '2027-01-01'),
       ('00000000-0000-4000-8000-000000000001', 'Atrasada exemplo', 20, 'pix', 'outros', 10, '2027-01-01'),
       ('00000000-0000-4000-8000-000000000030', 'Do B exemplo', 30, 'pix', 'outros', 1, '2027-01-01');
select pg_temp.guarde('f31', (select id::text from public.despesas_fixas where descricao = 'Dia 31 exemplo'));
select pg_temp.guarde('f10', (select id::text from public.despesas_fixas where descricao = 'Atrasada exemplo'));
update public.despesas_fixas set parada_em = now() where id in (pg_temp.lido('r1')::bigint, pg_temp.lido('r2')::bigint);

select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2027-02-28')::text);
select pg_temp.confere('em fevereiro, a despesa do dia 31 sai no último dia (28)',
  pg_temp.lido('lancou')::integer = 2
  and exists (select 1 from public.despesas where despesa_fixa_id = pg_temp.lido('f31')::bigint and data = '2027-02-28'));
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2027-02-28')::text);
select pg_temp.confere('rodar de novo no mesmo dia não lança nada (sem repetir)',
  pg_temp.lido('lancou')::integer = 0);
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2027-03-30')::text);
select pg_temp.confere('em 30 de março a do dia 31 ainda não saiu',
  pg_temp.lido('lancou')::integer = 1
  and not exists (select 1 from public.despesas where despesa_fixa_id = pg_temp.lido('f31')::bigint and data >= '2027-03-01'));
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2027-03-31')::text);
select pg_temp.confere('em 31 de março a do dia 31 sai',
  pg_temp.lido('lancou')::integer = 1
  and exists (select 1 from public.despesas where despesa_fixa_id = pg_temp.lido('f31')::bigint and data = '2027-03-31'));
select pg_temp.confere('a despesa lançada sozinha copia descrição, valor, forma e categoria',
  (select bool_and(descricao = 'Atrasada exemplo' and valor = 20 and forma_pagamento = 'pix' and categoria = 'outros')
   from public.despesas where despesa_fixa_id = pg_temp.lido('f10')::bigint));
select pg_temp.confere('o cron do salão A não lançou nada no salão B',
  not exists (select 1 from public.despesas where descricao = 'Do B exemplo'));

delete from public.despesas where despesa_fixa_id = pg_temp.lido('f10')::bigint and data = '2027-03-10';
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2027-03-31')::text);
select pg_temp.confere('despesa lançada que o dono apagou não volta',
  pg_temp.lido('lancou')::integer = 0
  and not exists (select 1 from public.despesas where despesa_fixa_id = pg_temp.lido('f10')::bigint and data = '2027-03-10'));
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2027-06-15')::text);
select pg_temp.confere('depois de dias sem rodar, lança os meses que faltaram (abril, maio e junho)',
  pg_temp.lido('lancou')::integer = 5
  and (select array_agg(data order by data) from public.despesas where despesa_fixa_id = pg_temp.lido('f10')::bigint and data > '2027-03-31')
    = array['2027-04-10', '2027-05-10', '2027-06-10']::date[]);
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas(null, '2027-06-15')::text);
select pg_temp.confere('sem salão escolhido, o cron passa por todos os salões',
  pg_temp.lido('lancou')::integer = 5
  and (select count(*) from public.despesas where descricao = 'Do B exemplo') = 5);

select pg_temp.recusa('a profissional não para a despesa fixa', 'authenticated', pg_temp.lido('ana')::uuid,
  format('select public.parar_despesa_fixa(%s)', pg_temp.lido('f10')), 'sem_permissao');
select pg_temp.recusa('o dono B não para a despesa fixa do A', 'authenticated', pg_temp.lido('dono_b')::uuid,
  format('select public.parar_despesa_fixa(%s)', pg_temp.lido('f10')), 'nao_encontrado');
select pg_temp.recusa('parar despesa fixa que não existe dá nao_encontrado', 'authenticated', pg_temp.lido('dono')::uuid,
  'select public.parar_despesa_fixa(-1)', 'nao_encontrado');
select pg_temp.aceita('o dono para a despesa fixa', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select to_jsonb(public.parar_despesa_fixa(%s))', pg_temp.lido('f10')));
select pg_temp.aceita('parar de novo não dá erro', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select to_jsonb(public.parar_despesa_fixa(%s))', pg_temp.lido('f10')));
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2027-09-30')::text);
select pg_temp.confere('depois de parada, não lança mais nada',
  pg_temp.lido('lancou')::integer = 4
  and not exists (select 1 from public.despesas where despesa_fixa_id = pg_temp.lido('f10')::bigint and data > '2027-06-30'));
select pg_temp.confere('as despesas já lançadas da parada continuam lá',
  (select count(*) from public.despesas where despesa_fixa_id = pg_temp.lido('f10')::bigint) = 4);
select pg_temp.guarde('lancou', privado.lancar_despesas_fixas('00000000-0000-4000-8000-000000000001', '2035-01-31')::text);
select pg_temp.confere('se o cron ficar parado muito tempo, lança no máximo 24 meses de uma vez',
  pg_temp.lido('lancou')::integer = 24);


select pg_temp.confere('--- ENTRADAS, SAÍDAS E SALDO', true);

delete from public.despesas;
insert into public.clientes (salao_id, nome, telefone) values
  ('00000000-0000-4000-8000-000000000001', 'Cliente Caixa Exemplo', '00900003001'),
  ('00000000-0000-4000-8000-000000000030', 'Cliente B Exemplo', '00900003002');
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001'
  and inicio >= '2025-02-25' and inicio < '2025-04-05';
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_recebida)
select x.salao_id, c.id, x.profissional_id, x.inicio, x.inicio + interval '30 minutes', x.status, x.valor, x.forma
from (values
  ('00000000-0000-4000-8000-000000000001'::uuid, 2::bigint, pg_temp.as_hora('2025-03-10', '14:00'), 'concluido', 80::numeric, 'pix'),
  ('00000000-0000-4000-8000-000000000001'::uuid, 1::bigint, pg_temp.as_hora('2025-03-31', '23:00'), 'concluido', 50::numeric, 'dinheiro'),
  ('00000000-0000-4000-8000-000000000001'::uuid, 1::bigint, pg_temp.as_hora('2025-03-12', '10:00'), 'cancelado', 999::numeric, null),
  ('00000000-0000-4000-8000-000000000001'::uuid, 1::bigint, pg_temp.as_hora('2025-04-01', '00:30'), 'concluido', 70::numeric, 'credito'),
  ('00000000-0000-4000-8000-000000000001'::uuid, 1::bigint, pg_temp.as_hora('2025-02-28', '23:30'), 'concluido', 60::numeric, 'debito'),
  ('00000000-0000-4000-8000-000000000030'::uuid, (select id from public.profissionais where salao_id = '00000000-0000-4000-8000-000000000030'),
    pg_temp.as_hora('2025-03-10', '14:00'), 'concluido', 1000::numeric, 'pix')
) as x (salao_id, profissional_id, inicio, status, valor, forma)
join public.clientes c on c.salao_id = x.salao_id and c.telefone in ('00900003001', '00900003002');

select pg_temp.aceita('o dono lança as despesas de março', 'authenticated', pg_temp.lido('dono')::uuid,
  'select to_jsonb(' || string_agg(pg_temp.chamada(null, d) || ' is not null', ' and ' order by d::text) || ')')
from unnest(array[
  pg_temp.dados('300', '2025-03-01', '{"categoria": "aluguel"}'),
  pg_temp.dados('45.25', '2025-03-15'),
  pg_temp.dados('4.75', '2025-03-31'),
  pg_temp.dados('100', '2025-04-01', '{"categoria": "contas"}'),
  pg_temp.dados('200', '2025-02-28', '{"categoria": "contas"}')
]) d;
select pg_temp.aceita('o dono B lança uma despesa em março', 'authenticated', pg_temp.lido('dono_b')::uuid,
  pg_temp.salvar(null, pg_temp.dados('777', '2025-03-15')));

select pg_temp.igual('caixa de março: só concluídos, no fuso de Brasília, e só as despesas do salão', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.resumo_do_caixa('2025-03-01', '2025-03-31')$c$,
  '{"entradas": 130, "saidas": 350, "saldo": -220, "saidas_por_categoria": [{"categoria": "aluguel", "total": 300, "quantidade": 1}, {"categoria": "produtos", "total": 50, "quantidade": 2}]}');
select pg_temp.igual('caixa de um dia sem nada', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.resumo_do_caixa('2025-03-20', '2025-03-20')$c$,
  '{"entradas": 0, "saidas": 0, "saldo": 0, "saidas_por_categoria": []}');
select pg_temp.igual('o dono B vê só o caixa dele', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select public.resumo_do_caixa('2025-03-01', '2025-03-31') - 'saidas_por_categoria'$c$,
  '{"entradas": 1000, "saidas": 777, "saldo": 223}');
select pg_temp.recusa('período com fim antes do início é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.resumo_do_caixa('2025-03-31', '2025-03-01')$c$, 'periodo_invalido');
select pg_temp.recusa('período maior que um ano é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.resumo_do_caixa('2024-01-01', '2025-01-02')$c$, 'periodo_invalido');
select pg_temp.recusa('período sem data é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.resumo_do_caixa(null, '2025-03-01')$c$, 'periodo_invalido');
select pg_temp.aceita('período de um ano inteiro é aceito', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select public.resumo_do_caixa('2024-01-01', '2025-01-01')$c$);


select pg_temp.confere('--- APAGAR O SALÃO LEVA AS DESPESAS', true);

delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000030';
delete from public.clientes where salao_id = '00000000-0000-4000-8000-000000000030';
select pg_temp.confere('o salão B tem despesas e despesas fixas antes de ser apagado',
  exists (select 1 from public.despesas where salao_id = '00000000-0000-4000-8000-000000000030')
  and exists (select 1 from public.despesas_fixas where salao_id = '00000000-0000-4000-8000-000000000030'));
delete from public.profissionais where salao_id = '00000000-0000-4000-8000-000000000030';
delete from public.salao where id = '00000000-0000-4000-8000-000000000030';
select pg_temp.confere('apagar o salão B apagou as despesas e as despesas fixas dele',
  not exists (select 1 from public.despesas where salao_id = '00000000-0000-4000-8000-000000000030')
  and not exists (select 1 from public.despesas_fixas where salao_id = '00000000-0000-4000-8000-000000000030'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
