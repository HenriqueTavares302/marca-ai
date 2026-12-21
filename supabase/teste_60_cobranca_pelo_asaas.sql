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

create function pg_temp.aceita(p_nome text, p_papel text, p_claims jsonb, p_comando text) returns jsonb
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean, r ->> 'erro');
  return r -> 'resultado';
end;
$$;

create function pg_temp.faz(p_nome text, p_papel text, p_claims jsonb, p_comando text) returns void
language plpgsql as $$
begin
  perform pg_temp.aceita(p_nome, p_papel, p_claims, p_comando);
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

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.vezes_no_banco(p_texto text) returns bigint
language plpgsql as $$
declare
  v_tabela record;
  v_total bigint := 0;
  v_parcial bigint;
begin
  for v_tabela in
    select n.nspname, c.relname
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where c.relkind = 'r' and n.nspname in ('public', 'privado')
  loop
    execute format('select count(*) from %I.%I t where t::text like %L', v_tabela.nspname, v_tabela.relname, '%' || p_texto || '%')
    into v_parcial;
    v_total := v_total + v_parcial;
  end loop;
  return v_total;
end;
$$;

do $g$
begin
  if exists (select 1 from public.salao where slug in ('exemplo-a60-teste', 'exemplo-b60-teste'))
     or exists (select 1 from auth.users where id::text like 'a6000000-0000-4000-8000-%'
                or email like '%.a60@exemplo.com' or email like '%.b60@exemplo.com') then
    raise exception 'O teste_60 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
  if exists (select 1 from privado.cobrancas_do_asaas) or (select ligada from privado.cobranca_pelo_asaas) then
    raise exception 'O teste_60 só roda com a cobrança desligada e sem nenhuma cobrança do Asaas no banco.';
  end if;
end;
$g$;

select pg_temp.guarde('saloes_de_fora', (select coalesce(array_agg(id), '{}')::text from public.salao));
select pg_temp.guarde('assinaturas_de_fora', (
  select md5(coalesce(string_agg(to_jsonb(a)::text, '|' order by a.salao_id), ''))
  from privado.assinaturas a where a.salao_id = any (pg_temp.g('saloes_de_fora')::uuid[])));

create function pg_temp.tabela_fechada(p_tabela text) returns boolean
language sql as $$
  select c.relrowsecurity
    and not has_table_privilege('anon', c.oid, 'select, insert, update, delete')
    and not has_table_privilege('authenticated', c.oid, 'select, insert, update, delete')
    and not has_table_privilege('service_role', c.oid, 'select, insert, update, delete')
  from pg_class c where c.oid = p_tabela::regclass
$$;

select pg_temp.confere('interruptor com RLS e sem acesso direto', pg_temp.tabela_fechada('privado.cobranca_pelo_asaas'));
select pg_temp.confere('dados de cobrança com RLS e sem acesso direto', pg_temp.tabela_fechada('privado.dados_de_cobranca'));
select pg_temp.confere('cobranças com RLS e sem acesso direto', pg_temp.tabela_fechada('privado.cobrancas_do_asaas'));
select pg_temp.confere('eventos com RLS e sem acesso direto', pg_temp.tabela_fechada('privado.eventos_do_asaas'));
select pg_temp.confere('avisos com RLS e sem acesso direto', pg_temp.tabela_fechada('privado.avisos_do_asaas'));
select pg_temp.confere('pendências com RLS e sem acesso direto', pg_temp.tabela_fechada('privado.pendencias_do_asaas'));

select pg_temp.confere('as funções asaas_* só o service_role executa',
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'asaas\_%'
      and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')
        or not has_function_privilege('service_role', p.oid, 'execute'))));
select pg_temp.confere('minha_cobranca e salvar_dados_de_cobranca não ficam com anon nem service_role',
  not has_function_privilege('anon', 'public.minha_cobranca()', 'execute')
  and not has_function_privilege('service_role', 'public.minha_cobranca()', 'execute')
  and not has_function_privilege('anon', 'public.salvar_dados_de_cobranca(text, text)', 'execute')
  and not has_function_privilege('service_role', 'public.salvar_dados_de_cobranca(text, text)', 'execute'));
select pg_temp.confere('nenhuma função nova do 60 em public fica sem search_path vazio',
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'privado')
      and (p.proname like 'asaas\_%' or p.proname in ('minha_cobranca', 'salvar_dados_de_cobranca', 'admin_avisos_do_asaas',
        'admin_resolver_aviso_do_asaas', 'documento_valido', 'cancelar_cobranca_aberta', 'aplicar_pagamento_do_asaas',
        'estornar_do_asaas', 'pedir_cobrancas', 'chamar_cobrancas'))
      and not coalesce(p.proconfig @> array['search_path=""'], false)));

select pg_temp.confere('o vetor fixo da assinatura das cobranças é o mesmo do npm test',
  privado.assinatura_das_cobrancas('chave-de-teste-das-cobrancas-0000000', 1800000000, '0123456789abcdef0123456789abcdef',
    '{"salao": "00000000-0000-4000-8000-000000000001"}') = '856f39ae7129a13105be8959394e3b003af5ba77c4fae6df0b26b82f054e432d');
select pg_temp.confere('o corpo que o pg_net manda é o mesmo texto que foi assinado',
  jsonb_build_object('salao', '00000000-0000-4000-8000-000000000001')::text = '{"salao": "00000000-0000-4000-8000-000000000001"}');
select pg_temp.confere('a assinatura das cobranças não é a dos lembretes (domínio separado)',
  privado.assinatura_das_cobrancas('chave-de-teste-das-cobrancas-0000000', 1800000000, '0123456789abcdef0123456789abcdef', '{}')
    <> privado.assinatura_dos_lembretes('chave-de-teste-das-cobrancas-0000000', 1800000000, '0123456789abcdef0123456789abcdef', '{}'));
select pg_temp.confere('CPF válido (000.000.001-91) é aceito', privado.documento_valido('00000000191'));
select pg_temp.confere('CPF com o dígito errado é recusado', not privado.documento_valido('00000000192'));
select pg_temp.confere('CPF com todos os números iguais é recusado', not privado.documento_valido('11111111111'));
select pg_temp.confere('CNPJ alfanumérico do exemplo da Receita (12.ABC.345/01DE-35) é aceito', privado.documento_valido('12ABC34501DE35'));
select pg_temp.confere('CNPJ alfanumérico com o dígito errado é recusado', not privado.documento_valido('12ABC34501DE36'));
select pg_temp.confere('CNPJ com letra minúscula é recusado (a função salvar passa para maiúscula antes)', not privado.documento_valido('12abc34501de35'));
select pg_temp.confere('texto qualquer é recusado', not privado.documento_valido('ABC'));
select pg_temp.confere('CPF mascarado mostra só os 6 do meio', privado.documento_mascarado('cpf', '00000000191') = '***.000.001-**');
select pg_temp.confere('CNPJ mascarado esconde os dois primeiros e os dígitos', privado.documento_mascarado('cnpj', '12ABC34501DE35') = '**.ABC.345/01DE-**');

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a6000000-0000-4000-8000-000000000001', 'dono.a60@exemplo.com', now(), now(), now(), now()),
  ('a6000000-0000-4000-8000-000000000002', 'ana.a60@exemplo.com', now(), now(), now(), now()),
  ('a6000000-0000-4000-8000-000000000003', 'dono.b60@exemplo.com', now(), now(), now(), now());

create function pg_temp.montar_salao(p_letra text, p_nome text, p_slug text, p_dono text, p_email text) returns void
language plpgsql as $$
declare
  v_criado jsonb := privado.criar_salao(p_nome, p_slug, p_dono, p_email);
begin
  update public.salao set fuso_horario = 'America/Sao_Paulo' where id = (v_criado ->> 'salao_id')::uuid;
  perform pg_temp.guarde(p_letra || '_salao', v_criado ->> 'salao_id');
  perform pg_temp.guarde(p_letra || '_dono', v_criado ->> 'dono_id');
end;
$$;

select pg_temp.montar_salao('a', 'Salão Exemplo A 60', 'exemplo-a60-teste', 'Dono Exemplo A 60', 'dono.a60@exemplo.com');
select pg_temp.montar_salao('b', 'Salão Exemplo B 60', 'exemplo-b60-teste', 'Dono Exemplo B 60', 'dono.b60@exemplo.com');
insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
values (pg_temp.g('a_salao')::uuid, 'a6000000-0000-4000-8000-000000000002', 'Ana Exemplo 60', 'profissional', true);

create temp table contas (nome text primary key, claims jsonb);
insert into contas values
  ('dono_a', pg_temp.claims('a6000000-0000-4000-8000-000000000001')),
  ('ana_a', pg_temp.claims('a6000000-0000-4000-8000-000000000002')),
  ('dono_b', pg_temp.claims('a6000000-0000-4000-8000-000000000003'));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

create function pg_temp.salvar(p_documento text, p_nome text) returns text
language sql as $$
  select format('select public.salvar_dados_de_cobranca(%L, %L)', p_documento, p_nome)
$$;

create function pg_temp.reservar(p_ambiente text, p_salao text default null) returns text
language sql as $$
  select format('select public.asaas_reservar_cobrancas(%L, %s, 20)', p_ambiente,
    case when p_salao is null then 'null' else quote_literal(p_salao) || '::uuid' end)
$$;

create function pg_temp.guardar(p_cobranca text, p_asaas_id text, p_boleto text default 'https://sandbox.asaas.com/b/pdf/exemplo60',
  p_cliente text default 'cus_exemplo60a') returns text
language sql as $$
  select format('select public.asaas_guardar_cobranca(%L::uuid, %L, %L, %L, %L::timestamptz, %L, %L, %L)', p_cobranca, p_asaas_id,
    p_cliente, '00020101021226820014br.gov.bcb.pix2560exemplo60', (pg_temp.hoje() + 400)::text || ' 23:59:59-03',
    p_boleto, 'https://sandbox.asaas.com/i/exemplo60', repeat('0', 47))
$$;

create function pg_temp.evento(p_evento text, p_tipo text, p_asaas_id text, p_status text, p_valor numeric,
  p_forma text default 'pix', p_referencia text default '', p_cliente text default 'cus_exemplo60a') returns text
language sql as $$
  select format('select public.asaas_aplicar(%L, %L, %L, %L::jsonb)', p_evento, p_tipo, 'sandbox',
    jsonb_build_object('id', p_asaas_id, 'status', p_status, 'value', p_valor, 'forma', p_forma,
      'paymentDate', pg_temp.hoje(), 'customer', p_cliente, 'deleted', p_status = 'DELETED',
      'externalReference', case when p_referencia = '' then (
        select c.id::text from privado.cobrancas_do_asaas c where c.asaas_id = p_asaas_id) else nullif(p_referencia, '-') end)::text)
$$;

create function pg_temp.resultado(p_nome text, p_comando text, p_esperado text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar('service_role', null, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r #>> '{resultado,resultado}' = p_esperado,
    coalesce(r ->> 'erro', r #>> '{resultado,resultado}'));
end;
$$;

create function pg_temp.preparar_vencimento(p_letra text, p_dias integer) returns void
language plpgsql as $$
begin
  update privado.assinaturas
  set vencimento = pg_temp.hoje() + p_dias, dia_do_vencimento = extract(day from pg_temp.hoje() + p_dias)::smallint
  where salao_id = pg_temp.g(p_letra || '_salao')::uuid;
  perform privado.definir_planos(now());
end;
$$;

create function pg_temp.cobranca_aberta(p_letra text) returns uuid
language sql as $$
  select id from privado.cobrancas_do_asaas
  where salao_id = pg_temp.g(p_letra || '_salao')::uuid and status in ('criando', 'pendente', 'vencida')
$$;

select pg_temp.recusa('com a cobrança desligada, o dono não informa CPF', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar('000.000.001-91', 'Dono Exemplo A 60'), 'cobranca_desligada');
select pg_temp.confere('com a cobrança desligada, a reserva não devolve nada',
  (pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox')) #>> '{resultado,ligada}') = 'false');

update privado.cobranca_pelo_asaas set ligada = true;
select pg_temp.confere('ligar a cobrança pelo SQL Editor fica no registro do admin',
  exists (select 1 from privado.registro_do_admin where acao = 'ligar_cobranca' and origem = 'sql_editor'
    and feito_em >= now()));
select pg_temp.recusa('o interruptor não aceita outra linha', 'postgres', null,
  'insert into privado.cobranca_pelo_asaas (id) values (true) returning null::jsonb', 'interruptor_unico');
select pg_temp.recusa('o interruptor não pode ser apagado', 'postgres', null,
  'delete from privado.cobranca_pelo_asaas returning null::jsonb', 'interruptor_unico');
select pg_temp.confere('com o ambiente sandbox ligado, a reserva para produção não devolve nada',
  (pg_temp.rodar('service_role', null, pg_temp.reservar('producao')) #>> '{resultado,ligada}') = 'false');

select pg_temp.recusa('profissional que não é dono não informa CPF', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.salvar('000.000.001-91', 'Ana Exemplo 60'), 'sem_permissao');
select pg_temp.recusa('anônimo não informa CPF', 'anon', null, pg_temp.salvar('000.000.001-91', 'Anônimo'), 'permission denied');
select pg_temp.recusa('CPF com dígito errado dá documento_invalido', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar('000.000.001-92', 'Dono Exemplo A 60'), 'documento_invalido');
select pg_temp.recusa('nome com uma letra dá nome_invalido', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar('000.000.001-91', 'D'), 'nome_invalido');
select pg_temp.faz('dono do A informa o CPF com pontos e traço', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar('000.000.001-91', '  Dono   Exemplo A 60 '));
select pg_temp.confere('o CPF ficou só com números e o nome sem espaços sobrando',
  exists (select 1 from privado.dados_de_cobranca where salao_id = pg_temp.g('a_salao')::uuid
    and tipo = 'cpf' and documento = '00000000191' and nome = 'Dono Exemplo A 60' and versao = 1));
select pg_temp.confere('o CPF completo só existe na tabela dos dados de cobrança (o registro guarda o mascarado)',
  pg_temp.vezes_no_banco('00000000191') = 1);
select pg_temp.confere('a minha_cobranca devolve o CPF mascarado',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_a'), 'select public.minha_cobranca()')
    #>> '{resultado,dados,documento}') = '***.000.001-**');
select pg_temp.recusa('os mesmos dados de novo dão sem_mudanca', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar('00000000191', 'Dono Exemplo A 60'), 'sem_mudanca');
select pg_temp.confere('o dono do B não vê os dados do A',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_b'), 'select public.minha_cobranca()') #> '{resultado,dados}')
    = 'null'::jsonb);

update privado.assinaturas set status = 'isenta' where salao_id = pg_temp.g('b_salao')::uuid;
select pg_temp.recusa('salão isento não informa CPF', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.salvar('12.ABC.345/01DE-35', 'Empresa Exemplo B 60'), 'salao_isento');
update privado.assinaturas set status = 'teste' where salao_id = pg_temp.g('b_salao')::uuid;
select pg_temp.faz('dono do B informa um CNPJ alfanumérico em minúsculas', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.salvar('12.abc.345/01de-35', 'Empresa Exemplo B 60'));
select pg_temp.confere('o CNPJ ficou em maiúsculas e com o tipo cnpj',
  exists (select 1 from privado.dados_de_cobranca where salao_id = pg_temp.g('b_salao')::uuid
    and tipo = 'cnpj' and documento = '12ABC34501DE35'));

insert into privado.registro_do_admin (conta, acao, salao_id)
select 'a6000000-0000-4000-8000-000000000003', 'dono_salvou_dados_de_cobranca', pg_temp.g('b_salao')::uuid
from generate_series(1, 9);
select pg_temp.recusa('a 11ª mudança no mesmo dia dá mudancas_demais', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.salvar('000.000.001-91', 'Empresa Exemplo B 60'), 'mudancas_demais');

select pg_temp.confere('com o vencimento a 30 dias, a reserva não cria cobrança',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox')) #> '{resultado,cobrancas}') = 0);

select pg_temp.preparar_vencimento('a', 5);
select pg_temp.guarde('vencimento_a', (pg_temp.hoje() + 5)::text);
select pg_temp.guarde('reserva', (pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao'))) -> 'resultado')::text);
select pg_temp.confere('a 5 dias do vencimento, com o plano definido, a reserva cria uma cobrança do A',
  jsonb_array_length(pg_temp.g('reserva')::jsonb -> 'cobrancas') = 1);
select pg_temp.guarde('c1', pg_temp.g('reserva')::jsonb #>> '{cobrancas,0,cobranca}');
select pg_temp.confere('a cobrança vale o preço do plano Individual mensal e vence no vencimento da assinatura',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c1')::uuid
    and valor = privado.preco_do_plano('individual', 'mensal') and vence_em = pg_temp.g('vencimento_a')::date
    and vencimento_referente = pg_temp.g('vencimento_a')::date and status = 'criando'));
select pg_temp.confere('a reserva manda o CPF para criar o cliente no Asaas (ainda não enviado)',
  pg_temp.g('reserva')::jsonb #>> '{cobrancas,0,cliente,documento}' = '00000000191'
  and (pg_temp.g('reserva')::jsonb #>> '{cobrancas,0,cliente,atualizar}')::boolean);
select pg_temp.confere('rodar a reserva de novo não cria outra cobrança',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao'))) #> '{resultado,cobrancas}') = 0
  and (select count(*) from privado.cobrancas_do_asaas where salao_id = pg_temp.g('a_salao')::uuid) = 1);
select pg_temp.confere('a minha_cobranca mostra que a cobrança está sendo gerada',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_a'), 'select public.minha_cobranca()') #>> '{resultado,gerando}') = 'true');

select pg_temp.faz('o service_role guarda o cliente do Asaas', 'service_role', null,
  format('select to_jsonb(public.asaas_guardar_cliente(%L::uuid, %L, %L, 1))', pg_temp.g('a_salao'), 'sandbox', 'cus_exemplo60a'));
select pg_temp.confere('depois de guardado, o CPF não vai de novo na próxima reserva',
  exists (select 1 from privado.dados_de_cobranca where salao_id = pg_temp.g('a_salao')::uuid
    and asaas_cliente = 'cus_exemplo60a' and enviada_a_versao = versao));
select pg_temp.recusa('id de cliente fora do formato é recusado', 'service_role', null,
  format('select to_jsonb(public.asaas_guardar_cliente(%L::uuid, %L, %L, 1))', pg_temp.g('a_salao'), 'sandbox', 'outra-coisa'),
  'cliente_invalido');
select pg_temp.recusa('link de boleto fora do asaas.com é recusado', 'service_role', null,
  pg_temp.guardar(pg_temp.g('c1'), 'pay_exemplo60c1', 'https://exemplo.com/boleto'), 'dados_invalidos');
select pg_temp.recusa('id de cobrança fora do formato é recusado', 'service_role', null,
  pg_temp.guardar(pg_temp.g('c1'), 'cobranca1'), 'cobranca_invalida');
select pg_temp.resultado('o service_role guarda a cobrança criada no Asaas', pg_temp.guardar(pg_temp.g('c1'), 'pay_exemplo60c1'), 'ok');
select pg_temp.confere('a cobrança ficou pendente, com Pix, boleto e linha digitável',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c1')::uuid and status = 'pendente'
    and asaas_id = 'pay_exemplo60c1' and pix_copia_e_cola is not null and boleto_url is not null and linha_digitavel is not null));
select pg_temp.confere('a cobrança recém guardada não entra na conferência da mesma rodada',
  (pg_temp.rodar('service_role', null, $c$select public.asaas_cobrancas_para_conferir('sandbox', 50)$c$)
    #> '{resultado,cobrancas}') = '[]'::jsonb);
update privado.cobrancas_do_asaas set conferida_em = now() - interval '20 minutes' where id = pg_temp.g('c1')::uuid;
select pg_temp.confere('conferida há 20 minutos, ela ainda não volta (não confere duas vezes na mesma hora)',
  (pg_temp.rodar('service_role', null, $c$select public.asaas_cobrancas_para_conferir('sandbox', 50)$c$)
    #> '{resultado,cobrancas}') = '[]'::jsonb);
update privado.cobrancas_do_asaas set conferida_em = now() - interval '61 minutes' where id = pg_temp.g('c1')::uuid;
select pg_temp.confere('na rodada da hora seguinte ela volta para a conferência com o id e o cliente do Asaas',
  (pg_temp.rodar('service_role', null, $c$select public.asaas_cobrancas_para_conferir('sandbox', 50)$c$)
    #> '{resultado,cobrancas}') = jsonb_build_array(jsonb_build_object('cobranca', pg_temp.g('c1')::uuid,
      'asaas_id', 'pay_exemplo60c1', 'cliente', 'cus_exemplo60a', 'status', 'pendente')));
select pg_temp.confere('e não volta de novo na mesma rodada',
  (pg_temp.rodar('service_role', null, $c$select public.asaas_cobrancas_para_conferir('sandbox', 50)$c$)
    #> '{resultado,cobrancas}') = '[]'::jsonb);
select pg_temp.confere('a conferência da produção não traz cobranças do sandbox',
  (pg_temp.rodar('service_role', null, $c$select public.asaas_cobrancas_para_conferir('producao', 50)$c$)
    #> '{resultado,cobrancas}') = '[]'::jsonb);
select pg_temp.confere('o dono do A vê o copia e cola e o link do boleto',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_a'), 'select public.minha_cobranca()')
    #>> '{resultado,cobranca,boleto_url}') = 'https://sandbox.asaas.com/b/pdf/exemplo60');
select pg_temp.confere('o dono do B não vê a cobrança do A',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_b'), 'select public.minha_cobranca()') #> '{resultado,cobranca}')
    = 'null'::jsonb);
select pg_temp.recusa('a profissional do A não vê a cobrança', 'authenticated', pg_temp.conta('ana_a'),
  'select public.minha_cobranca()', 'sem_permissao');
select pg_temp.recusa('trocar de ambiente com cobrança aberta é recusado', 'postgres', null,
  'update privado.cobranca_pelo_asaas set ambiente = ''producao'' returning null::jsonb', 'cobrancas_abertas');

select pg_temp.resultado('PAYMENT_OVERDUE deixa a cobrança vencida',
  pg_temp.evento('evt_60_01', 'PAYMENT_OVERDUE', 'pay_exemplo60c1', 'OVERDUE', 29.90), 'vencida');
select pg_temp.resultado('PAYMENT_RECEIVED com valor certo aplica o pagamento',
  pg_temp.evento('evt_60_02', 'PAYMENT_RECEIVED', 'pay_exemplo60c1', 'RECEIVED',
    privado.preco_do_plano('individual', 'mensal')), 'aplicado');
select pg_temp.confere('a assinatura do A avançou um mês e ficou ativa',
  exists (select 1 from privado.assinaturas a where a.salao_id = pg_temp.g('a_salao')::uuid and a.status = 'ativa'
    and a.vencimento = privado.proximo_vencimento(pg_temp.g('vencimento_a')::date, 'mensal', a.dia_do_vencimento)));
select pg_temp.confere('o pagamento entrou com origem asaas e ligado à cobrança',
  exists (select 1 from privado.pagamentos_da_assinatura where salao_id = pg_temp.g('a_salao')::uuid
    and origem = 'asaas' and cobranca_id = pg_temp.g('c1')::uuid and forma = 'pix' and registrado_por is null));
select pg_temp.confere('o pagamento está no registro do admin com origem asaas',
  exists (select 1 from privado.registro_do_admin where acao = 'asaas_pagamento' and origem = 'asaas'
    and salao_id = pg_temp.g('a_salao')::uuid));
select pg_temp.resultado('o mesmo aviso repetido pelo Asaas dá repetido',
  pg_temp.evento('evt_60_02', 'PAYMENT_RECEIVED', 'pay_exemplo60c1', 'RECEIVED', 29.90), 'repetido');
select pg_temp.resultado('outro evento do mesmo pagamento (CONFIRMED) também dá repetido',
  pg_temp.evento('evt_60_03', 'PAYMENT_CONFIRMED', 'pay_exemplo60c1', 'CONFIRMED', 29.90), 'repetido');
select pg_temp.confere('o pagamento foi registrado uma vez só',
  (select count(*) from privado.pagamentos_da_assinatura where cobranca_id = pg_temp.g('c1')::uuid) = 1);
select pg_temp.confere('pagamento do Asaas não se cancela pelo /admin (estorno é pelo Asaas)',
  privado.erro_ao_cancelar_pagamento((select id from privado.pagamentos_da_assinatura
    where cobranca_id = pg_temp.g('c1')::uuid)) = 'pagamento_do_asaas');
select pg_temp.confere('a reserva não cria cobrança para o vencimento novo enquanto ele está longe',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao'))) #> '{resultado,cobrancas}') = 0);

select pg_temp.resultado('PAYMENT_REFUNDED do último pagamento desfaz o avanço',
  pg_temp.evento('evt_60_04', 'PAYMENT_REFUNDED', 'pay_exemplo60c1', 'REFUNDED', 29.90), 'estorno_desfeito');
select pg_temp.confere('depois do estorno, o vencimento voltou e o pagamento ficou cancelado',
  exists (select 1 from privado.assinaturas where salao_id = pg_temp.g('a_salao')::uuid
    and vencimento = pg_temp.g('vencimento_a')::date and status = 'teste')
  and exists (select 1 from privado.pagamentos_da_assinatura where cobranca_id = pg_temp.g('c1')::uuid
    and cancelado_em is not null and cancelado_por is null));
select pg_temp.confere('o estorno gerou aviso no /admin', exists (select 1 from privado.avisos_do_asaas
  where tipo = 'estorno' and cobranca_id = pg_temp.g('c1')::uuid and (detalhe ->> 'vencimento_desfeito')::boolean));
select pg_temp.resultado('o estorno repetido dá repetido',
  pg_temp.evento('evt_60_05', 'PAYMENT_REFUNDED', 'pay_exemplo60c1', 'REFUNDED', 29.90), 'repetido');
select pg_temp.confere('depois do estorno, a reserva não cobra de novo o mesmo vencimento sozinha',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao'))) #> '{resultado,cobrancas}') = 0);

select pg_temp.preparar_vencimento('a', 6);
select pg_temp.guarde('c2', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.confere('com o vencimento novo, a reserva cria a segunda cobrança', pg_temp.g('c2') is not null);
select pg_temp.confere('a segunda reserva já não manda o CPF (cliente guardado)',
  pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao'))) is not null
  and (select count(*) from privado.cobrancas_do_asaas where salao_id = pg_temp.g('a_salao')::uuid and status = 'criando') = 1);
select pg_temp.resultado('a segunda cobrança é guardada', pg_temp.guardar(pg_temp.g('c2'), 'pay_exemplo60c2'), 'ok');
update privado.assinaturas set preco_personalizado = 19.90 where salao_id = pg_temp.g('a_salao')::uuid;
select pg_temp.confere('mudar o preço cancela a cobrança aberta',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c2')::uuid and status = 'cancelando'));
select pg_temp.confere('e cria a pendência de remover a cobrança no Asaas',
  exists (select 1 from privado.pendencias_do_asaas where tipo = 'cancelar_cobranca' and asaas_id = 'pay_exemplo60c2'
    and feita_em is null));
select pg_temp.confere('a lista de pendências do sandbox traz a remoção',
  (pg_temp.rodar('service_role', null, 'select public.asaas_pendencias(''sandbox'', 50)') #> '{resultado,pendencias}')::text
    like '%pay_exemplo60c2%');
select pg_temp.faz('o service_role marca a pendência como feita', 'service_role', null,
  format('select to_jsonb(public.asaas_pendencia_feita(%s, true, null))',
    (select id from privado.pendencias_do_asaas where asaas_id = 'pay_exemplo60c2')));
select pg_temp.confere('com a pendência feita, a cobrança fica cancelada',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c2')::uuid and status = 'cancelada'));
select pg_temp.resultado('PAYMENT_RESTORED de uma cobrança cancelada a cancela de novo e avisa o admin',
  pg_temp.evento('evt_60_06', 'PAYMENT_RESTORED', 'pay_exemplo60c2', 'PENDING', 29.90), 'restaurada_e_cancelada_de_novo');
select pg_temp.confere('o aviso de cobrança restaurada foi criado', exists (select 1 from privado.avisos_do_asaas
  where tipo = 'cobranca_restaurada' and cobranca_id = pg_temp.g('c2')::uuid));
select pg_temp.resultado('PAYMENT_DELETED da cobrança em cancelamento a deixa cancelada',
  pg_temp.evento('evt_60_07', 'PAYMENT_DELETED', 'pay_exemplo60c2', 'DELETED', 29.90), 'cancelada');

select pg_temp.guarde('c3', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.confere('a terceira cobrança já vem com o preço personalizado',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c3')::uuid and valor = 19.90));
select pg_temp.resultado('o aviso de pagamento que chega antes de guardar a cobrança acha pela referência',
  pg_temp.evento('evt_60_08', 'PAYMENT_RECEIVED', 'pay_exemplo60c3', 'RECEIVED', 19.90, 'boleto', pg_temp.g('c3')), 'aplicado');
select pg_temp.confere('a cobrança ganhou o id do Asaas e a forma boleto',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c3')::uuid and asaas_id = 'pay_exemplo60c3'
    and status = 'paga' and forma = 'boleto' and aplicada));
select pg_temp.resultado('guardar depois do pagamento não volta a cobrança para pendente',
  pg_temp.guardar(pg_temp.g('c3'), 'pay_exemplo60c3'), 'ok');
select pg_temp.confere('a cobrança continua paga',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c3')::uuid and status = 'paga'));

select pg_temp.preparar_vencimento('a', 4);
select pg_temp.guarde('c4', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.resultado('a quarta cobrança é guardada', pg_temp.guardar(pg_temp.g('c4'), 'pay_exemplo60c4'), 'ok');
select pg_temp.resultado('pagamento com valor diferente não avança a assinatura',
  pg_temp.evento('evt_60_09', 'PAYMENT_RECEIVED', 'pay_exemplo60c4', 'RECEIVED', 5.00), 'valor_diferente');
select pg_temp.confere('o vencimento ficou onde estava e o admin recebeu aviso',
  exists (select 1 from privado.assinaturas where salao_id = pg_temp.g('a_salao')::uuid and vencimento = pg_temp.hoje() + 4)
  and exists (select 1 from privado.avisos_do_asaas where tipo = 'valor_diferente' and cobranca_id = pg_temp.g('c4')::uuid)
  and not exists (select 1 from privado.pagamentos_da_assinatura where cobranca_id = pg_temp.g('c4')::uuid));

update privado.assinaturas set vencimento = pg_temp.hoje() + 3, dia_do_vencimento = extract(day from pg_temp.hoje() + 3)::smallint
where salao_id = pg_temp.g('a_salao')::uuid;
select privado.definir_planos(now());
select pg_temp.guarde('c5', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.resultado('a quinta cobrança é guardada', pg_temp.guardar(pg_temp.g('c5'), 'pay_exemplo60c5'), 'ok');
update privado.assinaturas set vencimento = vencimento + 30 where salao_id = pg_temp.g('a_salao')::uuid;
select pg_temp.confere('o vencimento mudar por fora (como no registro à mão) cancela a cobrança aberta',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c5')::uuid and status = 'cancelando'));
select pg_temp.resultado('se o dono paga essa cobrança antes de ela sumir do Asaas, o pagamento não é aplicado duas vezes',
  pg_temp.evento('evt_60_10', 'PAYMENT_RECEIVED', 'pay_exemplo60c5', 'RECEIVED', 19.90), 'pagamento_sem_uso');
select pg_temp.confere('o pagamento sem uso vira aviso no /admin, sem mexer no vencimento',
  exists (select 1 from privado.avisos_do_asaas where tipo = 'pagamento_sem_uso' and cobranca_id = pg_temp.g('c5')::uuid)
  and exists (select 1 from privado.assinaturas where salao_id = pg_temp.g('a_salao')::uuid and vencimento = pg_temp.hoje() + 33));

select pg_temp.preparar_vencimento('a', 2);
select pg_temp.guarde('c6', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.resultado('a sexta cobrança é guardada', pg_temp.guardar(pg_temp.g('c6'), 'pay_exemplo60c6'), 'ok');
select pg_temp.resultado('baixa manual feita no painel do Asaas não avança a assinatura',
  pg_temp.evento('evt_60_11', 'PAYMENT_RECEIVED', 'pay_exemplo60c6', 'RECEIVED_IN_CASH', 19.90), 'baixa_manual');
select pg_temp.confere('a baixa manual vira aviso e a cobrança continua aberta',
  exists (select 1 from privado.avisos_do_asaas where tipo = 'baixa_manual_no_asaas' and cobranca_id = pg_temp.g('c6')::uuid)
  and exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c6')::uuid and status = 'pendente'));
with x as (
  insert into privado.cobrancas_do_asaas (salao_id, ambiente, vencimento_referente, periodo, plano, valor, vence_em, status)
  values (pg_temp.g('b_salao')::uuid, 'sandbox', pg_temp.hoje() + 90, 'mensal', 'individual', 29.90, pg_temp.hoje() + 90, 'cancelada')
  returning id
)
select pg_temp.guarde('do_b', id::text) from x;
select pg_temp.guarde('assinatura_a_antes', (select to_jsonb(a)::text from privado.assinaturas a
  where a.salao_id = pg_temp.g('a_salao')::uuid));
select pg_temp.guarde('pagamentos_antes', (select count(*)::text from privado.pagamentos_da_assinatura));
select pg_temp.resultado('cobrança criada à mão no painel do Asaas (id que não está na nossa tabela) dá desconhecida',
  pg_temp.evento('evt_60_12', 'PAYMENT_RECEIVED', 'pay_feitaamao60', 'RECEIVED', 19.90, 'pix', '-'), 'desconhecida');
select pg_temp.confere('a cobrança feita à mão vira aviso no /admin, com o id do Asaas',
  exists (select 1 from privado.avisos_do_asaas where tipo = 'cobranca_desconhecida' and detalhe ->> 'asaas_id' = 'pay_feitaamao60'
    and salao_id is null));
select pg_temp.resultado('a mesma cobrança feita à mão, mesmo com o externalReference de uma cobrança nossa, continua desconhecida',
  pg_temp.evento('evt_60_12b', 'PAYMENT_RECEIVED', 'pay_feitaamao60', 'RECEIVED', 19.90, 'pix', pg_temp.g('c6')), 'desconhecida');
select pg_temp.confere('o segundo aviso da mesma cobrança feita à mão não duplica o aviso',
  (select count(*) from privado.avisos_do_asaas where tipo = 'cobranca_desconhecida' and detalhe ->> 'asaas_id' = 'pay_feitaamao60') = 1);
select pg_temp.resultado('cobrança nossa com o externalReference de uma cobrança do outro salão não confere',
  pg_temp.evento('evt_60_12c', 'PAYMENT_RECEIVED', 'pay_exemplo60c6', 'RECEIVED', 19.90, 'pix',
    pg_temp.g('do_b')), 'nao_confere');
select pg_temp.resultado('cobrança nossa sem externalReference não confere',
  pg_temp.evento('evt_60_12d', 'PAYMENT_RECEIVED', 'pay_exemplo60c6', 'RECEIVED', 19.90, 'pix', '-'), 'nao_confere');
select pg_temp.resultado('cobrança nossa com o cliente de outro salão no Asaas não confere',
  pg_temp.evento('evt_60_12e', 'PAYMENT_RECEIVED', 'pay_exemplo60c6', 'RECEIVED', 19.90, 'pix', '', 'cus_outrosalao60'), 'nao_confere');
select pg_temp.confere('a cobrança que não confere vira um aviso só no /admin, ligado ao salão',
  (select count(*) from privado.avisos_do_asaas where tipo = 'cobranca_nao_confere' and cobranca_id = pg_temp.g('c6')::uuid
    and salao_id = pg_temp.g('a_salao')::uuid) = 1);
select pg_temp.confere('nenhum desses avisos mudou a assinatura, a cobrança ou os pagamentos',
  (select to_jsonb(a)::text from privado.assinaturas a where a.salao_id = pg_temp.g('a_salao')::uuid) = pg_temp.g('assinatura_a_antes')
  and (select count(*)::text from privado.pagamentos_da_assinatura) = pg_temp.g('pagamentos_antes')
  and exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c6')::uuid and status = 'pendente'));
select pg_temp.recusa('guardar uma cobrança com o cliente de outro salão é recusado sem gravar', 'service_role', null,
  pg_temp.guardar(pg_temp.g('c6'), 'pay_exemplo60c6', 'https://sandbox.asaas.com/b/pdf/exemplo60', 'cliente-errado'), 'cliente_invalido');
select pg_temp.resultado('guardar uma cobrança com um cliente que não é o do salão manda apagar no Asaas',
  pg_temp.guardar(pg_temp.g('c6'), 'pay_exemplo60c6', 'https://sandbox.asaas.com/b/pdf/exemplo60', 'cus_outrosalao60'), 'apagar');
select pg_temp.confere('a cobrança do A continua com o cliente do A',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c6')::uuid and asaas_cliente = 'cus_exemplo60a'));
select pg_temp.resultado('a mesma cobrança vista no sandbox não vale com o ambiente produção',
  replace(pg_temp.evento('evt_60_13', 'PAYMENT_RECEIVED', 'pay_exemplo60c6', 'RECEIVED', 19.90), '''sandbox''', '''producao'''),
  'desconhecida');
select pg_temp.recusa('evento com tipo fora do formato é recusado', 'service_role', null,
  replace(pg_temp.evento('evt_60_14', 'PAYMENT_RECEIVED', 'pay_exemplo60c6', 'RECEIVED', 19.90), 'PAYMENT_RECEIVED', 'qualquer'),
  'tipo_invalido');
select pg_temp.recusa('o dono não chama asaas_aplicar', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.evento('evt_60_15', 'PAYMENT_RECEIVED', 'pay_exemplo60c6', 'RECEIVED', 19.90), 'permission denied');

select pg_temp.faz('o dono do A cancela a assinatura', 'authenticated', pg_temp.conta('dono_a'),
  'select public.cancelar_assinatura()');
select pg_temp.confere('cancelar a assinatura cancela a cobrança aberta',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c6')::uuid and status = 'cancelando'));
select pg_temp.confere('com a assinatura cancelada, a reserva não cria cobrança',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao'))) #> '{resultado,cobrancas}') = 0);
select pg_temp.faz('o dono do A reativa a assinatura', 'authenticated', pg_temp.conta('dono_a'),
  'select public.reativar_assinatura()');

select pg_temp.preparar_vencimento('b', 3);
select pg_temp.guarde('b1', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('b_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.faz('falha 1 ao gerar a cobrança do B, depois do POST', 'service_role', null,
  format('select to_jsonb(public.asaas_falhou(%L::uuid, %L))', pg_temp.g('b1'), 'POST /payments 200 id_fora_do_formato'));
select pg_temp.confere('o último erro guarda a chamada, o status e o motivo, com a barra',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid and status = 'falhou' and falhas = 1
    and ultimo_erro = 'POST /payments 200 id_fora_do_formato'));
select pg_temp.faz('erro com caracteres estranhos', 'service_role', null,
  format('select to_jsonb(public.asaas_falhou(%L::uuid, %L))', pg_temp.g('b1'), 'nada <script>'));
select pg_temp.confere('o asaas_falhou só vale para cobrança em criação (a que já falhou fica como estava)',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid and falhas = 1
    and ultimo_erro = 'POST /payments 200 id_fora_do_formato'));
select pg_temp.confere('depois de uma falha, a reserva espera uma hora para tentar de novo',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('b_salao'))) #> '{resultado,cobrancas}') = 0);
update privado.cobrancas_do_asaas set atualizada_em = now() - interval '2 hours' where id = pg_temp.g('b1')::uuid;
select pg_temp.guarde('b2', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('b_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.confere('a nova tentativa reabre a mesma cobrança (mesmo id, o mesmo externalReference no Asaas)',
  pg_temp.g('b2') = pg_temp.g('b1'));
select pg_temp.confere('e não cria outra linha para o mesmo vencimento',
  (select count(*) from privado.cobrancas_do_asaas c where c.salao_id = pg_temp.g('b_salao')::uuid
    and c.vencimento_referente = (select x.vencimento_referente from privado.cobrancas_do_asaas x where x.id = pg_temp.g('b1')::uuid)) = 1
  and exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid and status = 'criando' and falhas = 1));
select pg_temp.confere('a reabertura fica no registro do admin',
  exists (select 1 from privado.registro_do_admin where acao = 'asaas_reabrir_cobranca' and depois ->> 'cobranca' = pg_temp.g('b1')));
select pg_temp.confere('reaberta e em criação, ela não é reservada duas vezes',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('b_salao'))) #> '{resultado,cobrancas}') = 0);
select pg_temp.faz('falha 2', 'service_role', null,
  format('select to_jsonb(public.asaas_falhou(%L::uuid, %L))', pg_temp.g('b1'), 'GET /payments 503 erro'));
update privado.cobrancas_do_asaas set atualizada_em = now() - interval '2 hours' where id = pg_temp.g('b1')::uuid;
select pg_temp.confere('a terceira tentativa ainda é a mesma cobrança',
  (pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('b_salao'))) #>> '{resultado,cobrancas,0,cobranca}') = pg_temp.g('b1'));
select pg_temp.faz('falha 3', 'service_role', null,
  format('select to_jsonb(public.asaas_falhou(%L::uuid, %L))', pg_temp.g('b1'), 'POST /payments sem_resposta'));
select pg_temp.confere('na terceira falha o admin recebe o aviso falha_ao_gerar (uma vez), com o último erro',
  (select count(*) from privado.avisos_do_asaas where tipo = 'falha_ao_gerar' and salao_id = pg_temp.g('b_salao')::uuid) = 1
  and exists (select 1 from privado.avisos_do_asaas where tipo = 'falha_ao_gerar' and salao_id = pg_temp.g('b_salao')::uuid
    and (detalhe ->> 'falhas')::int = 3 and detalhe ->> 'ultimo_erro' = 'POST /payments sem_resposta'));
update privado.cobrancas_do_asaas set falhas = 5, atualizada_em = now() - interval '2 hours' where id = pg_temp.g('b1')::uuid;
select pg_temp.confere('com 5 falhas a reserva para de tentar',
  jsonb_array_length(pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('b_salao'))) #> '{resultado,cobrancas}') = 0);
update privado.cobrancas_do_asaas set falhas = 3 where id = pg_temp.g('b1')::uuid;
select pg_temp.confere('abaixo de 5 falhas, a mesma cobrança volta a ser reservada',
  (pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('b_salao'))) #>> '{resultado,cobrancas,0,cobranca}') = pg_temp.g('b1'));
select pg_temp.faz('o cliente do B no Asaas, com sublinhado e hífen no id', 'service_role', null,
  format('select to_jsonb(public.asaas_guardar_cliente(%L::uuid, %L, %L, %s))',
    pg_temp.g('b_salao'), 'sandbox', 'cus_0_exemplo-60b', (select versao from privado.dados_de_cobranca where salao_id = pg_temp.g('b_salao')::uuid)));
select pg_temp.recusa('id de cobrança com mais de 60 letras depois do pay_ é recusado', 'service_role', null,
  pg_temp.guardar(pg_temp.g('b1'), 'pay_' || repeat('a', 61), 'https://sandbox.asaas.com/b/pdf/0_exemplo60b1', 'cus_0_exemplo-60b'), 'cobranca_invalida');
select pg_temp.recusa('id de cobrança com barra é recusado', 'service_role', null,
  pg_temp.guardar(pg_temp.g('b1'), 'pay_0/exemplo', 'https://sandbox.asaas.com/b/pdf/0_exemplo60b1', 'cus_0_exemplo-60b'), 'cobranca_invalida');
select pg_temp.recusa('link de boleto da produção numa cobrança do sandbox é recusado', 'service_role', null,
  pg_temp.guardar(pg_temp.g('b1'), 'pay_0_exemplo60b1', 'https://www.asaas.com/b/pdf/0_exemplo60b1', 'cus_0_exemplo-60b'), 'dados_invalidos');
select pg_temp.recusa('link de boleto de subdomínio desconhecido é recusado', 'service_role', null,
  pg_temp.guardar(pg_temp.g('b1'), 'pay_0_exemplo60b1', 'https://outro.asaas.com/b/pdf/0_exemplo60b1', 'cus_0_exemplo-60b'), 'dados_invalidos');
select pg_temp.recusa('link de boleto sem https é recusado', 'service_role', null,
  pg_temp.guardar(pg_temp.g('b1'), 'pay_0_exemplo60b1', 'http://sandbox.asaas.com/b/pdf/0_exemplo60b1', 'cus_0_exemplo-60b'), 'dados_invalidos');
select pg_temp.resultado('a cobrança reaberta é guardada com o id que tem sublinhado e os links do sandbox',
  pg_temp.guardar(pg_temp.g('b1'), 'pay_0_exemplo60b1', 'https://sandbox.asaas.com/b/pdf/0_exemplo60b1', 'cus_0_exemplo-60b'), 'ok');
select pg_temp.confere('ficou pendente na mesma linha, com Pix, boleto e fatura, e o último erro saiu',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid and status = 'pendente'
    and asaas_id = 'pay_0_exemplo60b1' and asaas_cliente = 'cus_0_exemplo-60b' and ultimo_erro is null
    and boleto_url = 'https://sandbox.asaas.com/b/pdf/0_exemplo60b1' and fatura_url = 'https://sandbox.asaas.com/i/exemplo60'
    and pix_copia_e_cola is not null)
  and (select count(*) from privado.cobrancas_do_asaas c where c.salao_id = pg_temp.g('b_salao')::uuid
    and c.vencimento_referente = (select x.vencimento_referente from privado.cobrancas_do_asaas x where x.id = pg_temp.g('b1')::uuid)) = 1);
select pg_temp.confere('nenhuma cobrança do B foi mandada cancelar no Asaas',
  not exists (select 1 from privado.pendencias_do_asaas where asaas_id = 'pay_0_exemplo60b1'));
select pg_temp.guarde('b_vencimento', (select vencimento::text from privado.assinaturas where salao_id = pg_temp.g('b_salao')::uuid));
update privado.cobrancas_do_asaas set conferida_em = now() - interval '61 minutes' where id = pg_temp.g('b1')::uuid;
select pg_temp.confere('pago no Asaas sem nenhum aviso: a conferência da hora seguinte traz a cobrança',
  (pg_temp.rodar('service_role', null, $c$select public.asaas_cobrancas_para_conferir('sandbox', 50)$c$)
    #> '{resultado,cobrancas}') @> jsonb_build_array(jsonb_build_object('cobranca', pg_temp.g('b1')::uuid,
      'asaas_id', 'pay_0_exemplo60b1', 'cliente', 'cus_0_exemplo-60b', 'status', 'pendente')));
select pg_temp.resultado('a conferência manda o que o Asaas diz (RECEIVED) e o pagamento é aplicado',
  format('select public.asaas_aplicar(null, %L, %L, %L::jsonb)', 'PAYMENT_CONFERIDO', 'sandbox',
    jsonb_build_object('id', 'pay_0_exemplo60b1', 'status', 'RECEIVED',
      'value', (select valor from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid),
      'forma', 'pix', 'paymentDate', pg_temp.hoje(), 'customer', 'cus_0_exemplo-60b', 'deleted', false,
      'externalReference', pg_temp.g('b1'))::text), 'aplicado');
select pg_temp.confere('a cobrança do B ficou paga e o vencimento avançou, sem nenhum evento do webhook',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid and status = 'paga' and aplicada)
  and exists (select 1 from privado.pagamentos_da_assinatura where cobranca_id = pg_temp.g('b1')::uuid and origem = 'asaas'
    and vencimento_anterior = pg_temp.g('b_vencimento')::date)
  and (select vencimento from privado.assinaturas where salao_id = pg_temp.g('b_salao')::uuid) > pg_temp.g('b_vencimento')::date
  and not exists (select 1 from privado.eventos_do_asaas where asaas_id = 'pay_0_exemplo60b1'));
select pg_temp.confere('paga, ela sai da conferência',
  not ((pg_temp.rodar('service_role', null, $c$select public.asaas_cobrancas_para_conferir('sandbox', 50)$c$) #> '{resultado,cobrancas}') @> jsonb_build_array(jsonb_build_object('cobranca', pg_temp.g('b1')::uuid))));
select pg_temp.resultado('o aviso do webhook que chega depois não aplica de novo',
  pg_temp.evento('evt_60_b1', 'PAYMENT_RECEIVED', 'pay_0_exemplo60b1', 'RECEIVED',
    (select valor from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid), 'pix', '', 'cus_0_exemplo-60b'), 'repetido');
select pg_temp.confere('um pagamento só para a cobrança do B',
  (select count(*) from privado.pagamentos_da_assinatura where cobranca_id = pg_temp.g('b1')::uuid) = 1);
with nova as (
  insert into privado.cobrancas_do_asaas (salao_id, ambiente, vencimento_referente, periodo, plano, valor, vence_em, status, falhas)
  select salao_id, ambiente, vencimento_referente - 30, periodo, plano, valor, vence_em - 30, 'falhou', 1
  from privado.cobrancas_do_asaas where id = pg_temp.g('b1')::uuid
  returning id)
select pg_temp.guarde('bx', id::text) from nova;
select pg_temp.resultado('guardar uma cobrança que falhou manda apagar no Asaas',
  pg_temp.guardar(pg_temp.g('bx'), 'pay_exemplo60bx', 'https://sandbox.asaas.com/b/pdf/exemplo60', 'cus_0_exemplo-60b'), 'apagar');
select pg_temp.confere('e ela vira pendência de cancelar',
  exists (select 1 from privado.pendencias_do_asaas where asaas_id = 'pay_exemplo60bx' and tipo = 'cancelar_cobranca'));
select pg_temp.resultado('guardar uma cobrança que não existe manda apagar no Asaas',
  pg_temp.guardar(gen_random_uuid()::text, 'pay_exemplo60xx'), 'apagar');

select pg_temp.resultado('ACCESS_TOKEN_EXPIRING_SOON vira aviso de chave para vencer',
  format('select public.asaas_evento_da_chave(%L, %L, %L, %L::jsonb)', 'evt_60_20', 'ACCESS_TOKEN_EXPIRING_SOON', 'sandbox',
    '{"id": "chave-exemplo-60", "name": "Marca Ai exemplo", "projectedExpirationDateByLackOfUse": "2027-06-01"}'), 'registrado');
select pg_temp.confere('o aviso guarda o nome e a data, sem nenhuma chave',
  exists (select 1 from privado.avisos_do_asaas where tipo = 'chave_vai_vencer'
    and detalhe ->> 'chave_id' = 'chave-exemplo-60' and detalhe ->> 'expira_por_falta_de_uso' = '2027-06-01'));
select pg_temp.resultado('o mesmo evento da chave repetido dá repetido',
  format('select public.asaas_evento_da_chave(%L, %L, %L, %L::jsonb)', 'evt_60_20', 'ACCESS_TOKEN_EXPIRING_SOON', 'sandbox',
    '{"id": "chave-exemplo-60"}'), 'repetido');
select pg_temp.resultado('ACCESS_TOKEN_DISABLED vira aviso de chave parada',
  format('select public.asaas_evento_da_chave(%L, %L, %L, %L::jsonb)', 'evt_60_21', 'ACCESS_TOKEN_DISABLED', 'sandbox',
    '{"id": "chave-exemplo-60", "disableReason": "MANUAL"}'), 'registrado');
select pg_temp.confere('o aviso de chave parada foi criado', exists (select 1 from privado.avisos_do_asaas where tipo = 'chave_parou'));
select pg_temp.faz('chave recusada (401) avisa o admin', 'service_role', null,
  'select to_jsonb(public.asaas_chave_recusada(''sandbox''))');
select pg_temp.faz('chave recusada de novo no mesmo dia', 'service_role', null,
  'select to_jsonb(public.asaas_chave_recusada(''sandbox''))');
select pg_temp.confere('a chave recusada gera um aviso só por dia',
  (select count(*) from privado.avisos_do_asaas where tipo = 'chave_recusada') = 1);
select pg_temp.confere('quem não é admin não lê os avisos do Asaas',
  (pg_temp.rodar('authenticated', pg_temp.conta('dono_a'), 'select public.admin_avisos_do_asaas()') #>> '{resultado,erro}')
    = 'acesso_negado');

update privado.bloqueio_das_assinaturas set bloqueio_ligado = true;
update privado.assinaturas set vencimento = pg_temp.hoje() - 10, dia_do_vencimento = extract(day from pg_temp.hoje() - 10)::smallint
where salao_id = pg_temp.g('a_salao')::uuid;
select pg_temp.confere('com 10 dias de atraso e o bloqueio ligado, o painel do A está bloqueado',
  privado.painel_bloqueado(pg_temp.g('a_salao')::uuid, now()));
select pg_temp.faz('com o painel bloqueado, o dono ainda vê a cobrança', 'authenticated', pg_temp.conta('dono_a'),
  'select public.minha_cobranca()');
select pg_temp.faz('com o painel bloqueado, o dono ainda troca o CPF', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.salvar('12.ABC.345/01DE-35', 'Empresa Exemplo A 60'));
select privado.definir_planos(now());
select pg_temp.guarde('c7', pg_temp.rodar('service_role', null, pg_temp.reservar('sandbox', pg_temp.g('a_salao')))
  #>> '{resultado,cobrancas,0,cobranca}');
select pg_temp.confere('com atraso, a cobrança vence hoje (o Asaas não aceita vencimento no passado)',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c7')::uuid
    and vence_em = pg_temp.hoje() and vencimento_referente = pg_temp.hoje() - 10));
select pg_temp.resultado('aviso com a referência da cobrança do A mas o cliente de outro salão, antes de guardar, dá desconhecida',
  pg_temp.evento('evt_60_29', 'PAYMENT_RECEIVED', 'pay_exemplo60c7', 'RECEIVED', 19.90, 'pix', pg_temp.g('c7'), 'cus_outrosalao60'),
  'desconhecida');
select pg_temp.confere('a cobrança do atraso continua sem id do Asaas e sem pagamento',
  exists (select 1 from privado.cobrancas_do_asaas where id = pg_temp.g('c7')::uuid and asaas_id is null and status = 'criando'));
select pg_temp.resultado('a cobrança do atraso é guardada', pg_temp.guardar(pg_temp.g('c7'), 'pay_exemplo60c7'), 'ok');
select pg_temp.resultado('pagar a cobrança do atraso aplica o pagamento',
  pg_temp.evento('evt_60_30', 'PAYMENT_RECEIVED', 'pay_exemplo60c7', 'RECEIVED', 19.90), 'aplicado');
select pg_temp.confere('depois de pagar, o painel do A desbloqueia', not privado.painel_bloqueado(pg_temp.g('a_salao')::uuid, now()));
update privado.bloqueio_das_assinaturas set bloqueio_ligado = false;

select pg_temp.guarde('exportacao', (pg_temp.rodar('authenticated', pg_temp.conta('dono_a'), 'select public.exportar_dados_do_salao()')
  -> 'resultado')::text);
select pg_temp.confere('a exportação do dono não traz os dados de cobrança',
  not (pg_temp.g('exportacao')::jsonb ? 'dados_de_cobranca') and pg_temp.g('exportacao') not like '%12ABC34501DE35%');

update privado.assinaturas
set exclusao_pedida_em = now() - interval '31 days', exclusao_pedida_por = 'a6000000-0000-4000-8000-000000000001',
  exclusao_em = now() - interval '1 day'
where salao_id = pg_temp.g('a_salao')::uuid;
select pg_temp.confere('a exclusão do salão A rodou', privado.excluir_saloes_vencidos(now(), array[pg_temp.g('a_salao')::uuid]) = 1);
select pg_temp.confere('o histórico guardado da exclusão diz quais pagamentos vieram do Asaas',
  exists (select 1 from privado.saloes_excluidos e where e.salao_id = pg_temp.g('a_salao')::uuid
    and e.pagamentos::text like '%pay_exemplo60c7%' and e.pagamentos::text like '%"origem": "asaas"%'));
select pg_temp.confere('depois da exclusão, o CNPJ do A não existe em lugar nenhum do banco',
  pg_temp.vezes_no_banco('12ABC34501DE35') = (select count(*) from privado.dados_de_cobranca where documento = '12ABC34501DE35'));
select pg_temp.confere('a exclusão deixou a pendência de apagar o cliente no Asaas',
  exists (select 1 from privado.pendencias_do_asaas where tipo = 'apagar_cliente' and asaas_id = 'cus_exemplo60a'));

select pg_temp.confere('as assinaturas dos salões que já existiam ficaram iguais',
  (select md5(coalesce(string_agg(to_jsonb(a)::text, '|' order by a.salao_id), ''))
   from privado.assinaturas a where a.salao_id = any (pg_temp.g('saloes_de_fora')::uuid[])) = pg_temp.g('assinaturas_de_fora'));
select pg_temp.confere('nenhuma cobrança foi criada para os salões que já existiam',
  not exists (select 1 from privado.cobrancas_do_asaas where salao_id = any (pg_temp.g('saloes_de_fora')::uuid[])));

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
