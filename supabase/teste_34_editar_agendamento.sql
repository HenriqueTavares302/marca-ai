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

create temp table valores (chave text primary key, valor text);

create function pg_temp.guarde(p_chave text, p_valor text) returns void
language sql as $$
  insert into pg_temp.valores values (p_chave, p_valor) on conflict (chave) do update set valor = excluded.valor
$$;

create function pg_temp.lido(p_chave text) returns text
language sql as $$
  select valor from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.id(p_chave text) returns bigint
language sql as $$
  select valor::bigint from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.quem(p_chave text) returns uuid
language sql as $$
  select valor::uuid from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.em(p_dia text, p_hora text) returns timestamptz
language sql as $$
  select (pg_temp.lido(p_dia) || ' ' || p_hora)::timestamp at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.novo(p_chave text, p_prof bigint, p_cliente bigint, p_dia text, p_hora text, p_itens jsonb,
  p_status text default 'agendado') returns void
language plpgsql as $$
declare
  v_id bigint;
  v_item jsonb;
  v_duracao integer := 0;
begin
  select coalesce(sum((e ->> 2)::integer), 30) into v_duracao from jsonb_array_elements(p_itens) e;
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total)
  values ('00000000-0000-4000-8000-000000000001', p_cliente, p_prof, pg_temp.em(p_dia, p_hora),
    pg_temp.em(p_dia, p_hora) + make_interval(mins => v_duracao), p_status,
    (select sum((e ->> 1)::numeric) from jsonb_array_elements(p_itens) e))
  returning id into v_id;
  for v_item in select value from jsonb_array_elements(p_itens) loop
    insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
    values ('00000000-0000-4000-8000-000000000001', v_id, (v_item ->> 0)::bigint, (v_item ->> 1)::numeric, (v_item ->> 2)::integer);
  end loop;
  perform pg_temp.guarde(p_chave, v_id::text);
end;
$$;

create function pg_temp.ed(p_chave text, p_dados text, p_fora boolean default false) returns text
language sql as $$
  select format('select public.editar_agendamento(%s, %L::jsonb, %L)', pg_temp.id(p_chave), p_dados, p_fora)
$$;

create function pg_temp.pv(p_chave text, p_itens text) returns text
language sql as $$
  select format('select public.previa_da_edicao(%s, %L::jsonb)', pg_temp.id(p_chave), p_itens)
$$;

create function pg_temp.ag(p_chave text) returns public.agendamentos
language sql as $$
  select a.* from public.agendamentos a where a.id = pg_temp.id(p_chave)
$$;

create function pg_temp.itens(p_chave text) returns text
language sql as $$
  select string_agg(i.servico_id || ':' || coalesce(i.preco::text, '-'), ',' order by i.id)
  from public.agendamento_servicos i where i.agendamento_id = pg_temp.id(p_chave)
$$;

create function pg_temp.comissao(p_chave text) returns numeric
language sql as $$
  select c.valor from public.comissoes c where c.agendamento_id = pg_temp.id(p_chave)
$$;

create function pg_temp.caixa() returns numeric
language sql as $$
  select (pg_temp.rodar('authenticated', pg_temp.quem('dono'),
    format('select public.resumo_do_caixa(%L, %L)', pg_temp.lido('dia'), pg_temp.lido('dia'))) -> 'resultado' ->> 'entradas')::numeric
$$;

create function pg_temp.relatorio_da_ana() returns jsonb
language sql as $$
  select x from jsonb_array_elements(
    pg_temp.rodar('authenticated', pg_temp.quem('dono'),
      format('select public.comissoes_do_periodo(%L, %L)', pg_temp.lido('dia'), pg_temp.lido('dia'))) -> 'resultado' -> 'profissionais') x
  where (x ->> 'id')::bigint = 2
$$;


select pg_temp.guarde('dia', to_char(current_date + 7 + ((2 - extract(dow from current_date + 7)::integer + 7) % 7), 'YYYY-MM-DD'));
select pg_temp.guarde('segunda', to_char(pg_temp.lido('dia')::date - 1, 'YYYY-MM-DD'));
select pg_temp.guarde('semana_que_vem', to_char(pg_temp.lido('dia')::date + 7, 'YYYY-MM-DD'));

insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000341', 'dono34@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000342', 'ana34@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000343', 'donob34@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000344', 'semsalao34@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000345', 'cliente34@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000341', 'a0000000-0000-4000-8000-000000000342');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000341', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000342', papel = 'profissional', ativo = true where id = 2;
select pg_temp.guarde('dono', 'a0000000-0000-4000-8000-000000000341');
select pg_temp.guarde('ana', 'a0000000-0000-4000-8000-000000000342');
select pg_temp.guarde('dono_b', 'a0000000-0000-4000-8000-000000000343');
select pg_temp.guarde('sem_salao', 'a0000000-0000-4000-8000-000000000344');

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000034', 'salao-b34-exemplo', 'Salão B Exemplo');
insert into public.profissionais (salao_id, user_id, nome, papel)
values ('00000000-0000-4000-8000-000000000034', 'a0000000-0000-4000-8000-000000000343', 'Dona B Exemplo', 'dono');
with c as (insert into public.clientes (salao_id, nome, telefone)
  values ('00000000-0000-4000-8000-000000000034', 'Cliente B Exemplo', '00900000341') returning id)
select pg_temp.guarde('cliente_b', id::text) from c;
with c as (insert into public.categorias (salao_id, nome) values ('00000000-0000-4000-8000-000000000034', 'Cabelo B') returning id),
  s as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco) select '00000000-0000-4000-8000-000000000034', c.id, 'Corte B', 30, 40 from c returning id)
select pg_temp.guarde('servico_b', id::text) from s;

delete from public.agendamentos
where salao_id = '00000000-0000-4000-8000-000000000001'
  and (inicio at time zone 'America/Sao_Paulo')::date in (
    pg_temp.lido('dia')::date, pg_temp.lido('segunda')::date, pg_temp.lido('semana_que_vem')::date);
delete from public.bloqueios
where salao_id = '00000000-0000-4000-8000-000000000001'
  and (inicio at time zone 'America/Sao_Paulo')::date between pg_temp.lido('segunda')::date and pg_temp.lido('semana_que_vem')::date;
delete from public.horarios_especiais where profissional_id in (1, 2);
delete from public.regras_de_comissao where salao_id = '00000000-0000-4000-8000-000000000001';
update public.servicos set preco = 45, ativo = true where id = 1;
update public.servicos set preco = 35, ativo = true where id = 11;
update public.servicos set preco = 80, ativo = true where id = 2;
update public.profissional_servicos set preco = null where profissional_id in (1, 2);
update public.salao set pix_ativo = false, pix_tipo_chave = 'aleatoria', pix_chave = '123e4567-e89b-42d3-a456-426614174000',
  pix_nome = 'Salao Exemplo', pix_cidade = 'Sao Paulo', pix_cobranca = 'inteiro', pix_sinal = null
where id = '00000000-0000-4000-8000-000000000001';
update public.salao set pix_ativo = true where id = '00000000-0000-4000-8000-000000000001';

with c as (insert into public.clientes (salao_id, nome, telefone)
  values ('00000000-0000-4000-8000-000000000001', 'Cliente Nova Exemplo', '00900000342') returning id)
select pg_temp.guarde('cliente_nova', id::text) from c;
with c as (insert into public.clientes (salao_id, nome, telefone, removido_em)
  values ('00000000-0000-4000-8000-000000000001', 'Cliente removido', null, now()) returning id)
select pg_temp.guarde('cliente_removido', id::text) from c;

select pg_temp.novo('A', 2, 3, 'dia', '09:00', '[[1, 45, 30]]');
select pg_temp.novo('O', 2, 3, 'dia', '10:00', '[[1, 45, 30]]');
select pg_temp.novo('F', 2, 3, 'dia', '11:30', '[[1, 45, 30]]');
select pg_temp.novo('M', 2, 3, 'dia', '13:00', '[[1, 45, 30]]');
select pg_temp.novo('B', 2, 3, 'dia', '14:00', '[[1, 45, 30]]');
select pg_temp.novo('P4', 2, 3, 'dia', '15:00', '[[1, 45, 30]]');
select pg_temp.novo('C', 2, 3, 'dia', '16:00', '[[1, 45, 30]]');
select pg_temp.novo('P', 2, 3, 'dia', '17:00', '[[1, 45, 30]]');
select pg_temp.novo('K', 2, 3, 'dia', '18:00', '[[1, 45, 30]]');
select pg_temp.novo('P2', 2, 3, 'dia', '18:30', '[[1, 45, 30]]');
select pg_temp.novo('R', 1, 3, 'dia', '09:00', '[[1, 45, 30]]');
select pg_temp.novo('S', 2, 3, 'segunda', '15:00', '[[1, 45, 30]]');
select pg_temp.novo('X', 2, 3, 'segunda', '16:00', '[[1, 45, 30]]');
select pg_temp.novo('Y', 2, 3, 'segunda', '17:00', '[[1, 45, 30]]');
select pg_temp.novo('Z', 2, 4, 'segunda', '18:00', '[[1, 45, 30]]');
select pg_temp.novo('D', 2, 3, 'segunda', '19:00', '[[1, 45, 30]]', 'concluido');
update public.agendamentos set status = 'cancelado' where id = pg_temp.id('X');
update public.agendamentos set status = 'faltou' where id = pg_temp.id('Y');
update public.agendamentos set status = 'cancelado' where id = pg_temp.id('Z');
update public.agendamentos set forma_pagamento = 'pix', valor_pix = 45 where id in (pg_temp.id('P'), pg_temp.id('P2'), pg_temp.id('P4'));
update public.agendamentos set pago = true where id = pg_temp.id('P2');
insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values ('00000000-0000-4000-8000-000000000001', 2, pg_temp.em('dia', '14:30'), pg_temp.em('dia', '15:00'), 'Bloqueio de teste');


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('a equipe lê valor_combinado e valor_a_combinar, sem gravar',
  has_column_privilege('authenticated', 'public.agendamentos', 'valor_combinado', 'select')
  and has_column_privilege('authenticated', 'public.agendamentos', 'valor_a_combinar', 'select')
  and not has_column_privilege('authenticated', 'public.agendamentos', 'valor_combinado', 'update')
  and not has_column_privilege('authenticated', 'public.agendamentos', 'valor_a_combinar', 'update')
  and not has_column_privilege('anon', 'public.agendamentos', 'valor_combinado', 'select'));
select pg_temp.confere('as 2 funções novas só para authenticated',
  (select bool_and(has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('service_role', p.oid, 'execute')) and count(*) = 2
   from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('editar_agendamento', 'previa_da_edicao')));
select pg_temp.confere('ninguém da API executa as funções novas do privado',
  (select bool_and(not has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')) and count(*) = 4
   from pg_proc p where p.pronamespace = 'privado'::regnamespace
     and p.proname in ('manter_valor_combinado', 'gravar_comissao', 'itens_da_edicao', 'situacao_da_edicao')));
select pg_temp.confere('security definer com search_path vazio onde precisa',
  (select bool_and(p.proconfig = array['search_path=""'] and p.prosecdef) and count(*) = 4 from pg_proc p
   where p.proname in ('editar_agendamento', 'previa_da_edicao', 'gravar_comissao', 'itens_da_edicao'))
  and (select bool_and(p.proconfig = array['search_path=""'] and not p.prosecdef) and count(*) = 2 from pg_proc p
   where p.proname in ('manter_valor_combinado', 'situacao_da_edicao')));
select pg_temp.recusa('anon não edita', 'anon', null, pg_temp.ed('A', '{"valor": 1}'), 'permission denied');
select pg_temp.recusa('anon não pede a prévia', 'anon', null, pg_temp.pv('A', '[{"servico_id": 1}]'), 'permission denied');
select pg_temp.recusa('conta sem salão não edita', 'authenticated', pg_temp.quem('sem_salao'), pg_temp.ed('A', '{"valor": 1}'), 'nao_encontrado');
select pg_temp.recusa('a Ana não edita o agendamento do Roberto', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('R', '{"valor": 1}'), 'nao_encontrado');
select pg_temp.recusa('a Ana não pede prévia do agendamento do Roberto', 'authenticated', pg_temp.quem('ana'),
  pg_temp.pv('R', '[{"servico_id": 11}]'), 'nao_encontrado');
select pg_temp.recusa('a dona B não edita o salão A', 'authenticated', pg_temp.quem('dono_b'), pg_temp.ed('A', '{"valor": 1}'), 'nao_encontrado');
select pg_temp.recusa('a dona B não pede prévia no salão A', 'authenticated', pg_temp.quem('dono_b'),
  pg_temp.pv('A', '[{"servico_id": 1}]'), 'nao_encontrado');
select pg_temp.recusa('a equipe não grava valor_combinado direto', 'authenticated', pg_temp.quem('dono'),
  format('update public.agendamentos set valor_combinado = 1 where id = %s', pg_temp.id('A')), 'permission denied');
select pg_temp.confere('nenhuma recusa mudou o agendamento A nem o do Roberto',
  (pg_temp.ag('A')).valor_total = 45 and (pg_temp.ag('A')).valor_combinado is null
  and (pg_temp.ag('R')).valor_total = 45);


select pg_temp.confere('--- PEDIDO', true);

select pg_temp.recusa('pedido ' || v || ' é recusado', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('A', v), 'pedido_invalido')
from unnest(array['{}', '[]', '"valor"', '{"preco": 10}', '{"valor": 10, "inicio": "2030-01-01"}']) v;
select pg_temp.recusa('cancelado não se edita', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('X', '{"valor": 10}'), 'mudanca_invalida');
select pg_temp.recusa('falta não se edita', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('Y', '{"valor": 10}'), 'mudanca_invalida');
select pg_temp.recusa('cancelado não tem prévia', 'authenticated', pg_temp.quem('dono'), pg_temp.pv('X', '[{"servico_id": 1}]'), 'mudanca_invalida');


select pg_temp.confere('--- VALOR DO AGENDADO', true);

select pg_temp.recusa('valor ' || v || ' é recusado', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('A', '{"valor": ' || v || '}'), 'valor_invalido')
from unnest(array['-1', '100000.01', '12.345', '"40"', 'true', '"outro"', '{}']) v;
select pg_temp.confere('valores recusados não mudaram nada', (pg_temp.ag('A')).valor_total = 45 and not (pg_temp.ag('A')).valor_a_combinar);

select pg_temp.guarde('r', pg_temp.aceita('o dono dá desconto: R$ 40,00', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('A', '{"valor": 40}'))::text);
select pg_temp.confere('desconto grava valor_total e valor_combinado 40',
  (pg_temp.ag('A')).valor_total = 40 and (pg_temp.ag('A')).valor_combinado = 40 and not (pg_temp.ag('A')).valor_a_combinar
  and pg_temp.itens('A') = '1:45.00');
select pg_temp.confere('a resposta diz que mudou o valor', pg_temp.lido('r')::jsonb -> 'mudou' = '["valor"]', pg_temp.lido('r'));
select pg_temp.aceita('a Ana também muda o valor da própria agenda', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"valor": 50}'));
select pg_temp.confere('cobrar a mais: R$ 50,00', (pg_temp.ag('A')).valor_total = 50 and (pg_temp.ag('A')).valor_combinado = 50);
select pg_temp.aceita('cortesia: R$ 0,00', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"valor": 0}'));
select pg_temp.confere('cortesia grava R$ 0,00, sem ficar a combinar',
  (pg_temp.ag('A')).valor_total = 0 and (pg_temp.ag('A')).valor_combinado = 0 and not (pg_temp.ag('A')).valor_a_combinar);
select pg_temp.aceita('valor 100000 é aceito', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"valor": 100000}'));
select pg_temp.guarde('r', pg_temp.aceita('valor em branco: a combinar', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"valor": null}'))::text);
select pg_temp.confere('a combinar deixa valor_total vazio',
  (pg_temp.ag('A')).valor_total is null and (pg_temp.ag('A')).valor_combinado is null and (pg_temp.ag('A')).valor_a_combinar);
select pg_temp.confere('a resposta traz valor_a_combinar', (pg_temp.lido('r')::jsonb ->> 'valor_a_combinar')::boolean, pg_temp.lido('r'));
select pg_temp.confere('o cliente vê a combinar em Meus agendamentos',
  privado.agendamento_para_o_cliente(pg_temp.id('A')) @> '{"valor_total": null, "valor_combinado": null, "valor_a_combinar": true}');
select pg_temp.recusa('a combinar: concluir sem valor é recusado', 'authenticated', pg_temp.quem('ana'),
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'concluido', null, 'dinheiro')::text)$c$, pg_temp.id('A')), 'recebimento_invalido');
select pg_temp.aceita('a combinar: concluir com o valor digitado', 'authenticated', pg_temp.quem('ana'),
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'concluido', 55, 'dinheiro')::text)$c$, pg_temp.id('A')));
select pg_temp.confere('concluído com o valor digitado', (pg_temp.ag('A')).valor_total = 55 and (pg_temp.ag('A')).status = 'concluido');
select pg_temp.aceita('voltar para agendado', 'authenticated', pg_temp.quem('ana'),
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'agendado')::text)$c$, pg_temp.id('A')));
select pg_temp.confere('voltar para agendado mantém a combinar',
  (pg_temp.ag('A')).valor_total is null and (pg_temp.ag('A')).valor_a_combinar and (pg_temp.ag('A')).forma_recebida is null);
select pg_temp.aceita('desconto de novo', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"valor": 40}'));
select pg_temp.aceita('concluir e voltar com desconto', 'authenticated', pg_temp.quem('ana'),
  format($c$select to_jsonb(public.mudar_status_agendamento(%1$s, 'concluido', 38, 'pix')::text || public.mudar_status_agendamento(%1$s, 'agendado')::text)$c$, pg_temp.id('A')));
select pg_temp.confere('voltar para agendado mantém o desconto de R$ 40,00',
  (pg_temp.ag('A')).valor_total = 40 and (pg_temp.ag('A')).valor_combinado = 40);
select pg_temp.guarde('r', pg_temp.aceita('voltar para o preço da tabela', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"valor": "tabela"}'))::text);
select pg_temp.confere('preço da tabela: R$ 45,00 e sem combinado',
  (pg_temp.ag('A')).valor_total = 45 and (pg_temp.ag('A')).valor_combinado is null and not (pg_temp.ag('A')).valor_a_combinar);
select pg_temp.confere('o banco recusa combinado e a combinar juntos',
  (pg_temp.rodar('postgres', null, format('update public.agendamentos set valor_combinado = 1, valor_a_combinar = true where id = %s', pg_temp.id('A'))) ->> 'erro')
  like '%combinado_ou_a_combinar%');

select pg_temp.aceita('M com R$ 30,00 combinado', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('M', '{"valor": 30}'));
select pg_temp.aceita('remarcar M para o Roberto', 'authenticated', pg_temp.quem('dono'),
  format('select public.salao_remarcar_agendamento(%s, %L, 1)', pg_temp.id('M'), pg_temp.em('dia', '13:00')));
select pg_temp.confere('remarcar com outro profissional mantém o combinado',
  (pg_temp.ag('M')).profissional_id = 1 and (pg_temp.ag('M')).valor_total = 30 and (pg_temp.ag('M')).valor_combinado = 30);
select pg_temp.guarde('r', pg_temp.aceita('repetir M na semana que vem', 'authenticated', pg_temp.quem('dono'),
  format($c$select public.repetir_agendamento(%s, '{"frequencia": "semanal", "vezes": 2}')$c$, pg_temp.id('M')))::text);
select pg_temp.confere('a repetição leva o valor combinado',
  (select a.valor_total = 30 and a.valor_combinado = 30 and not a.valor_a_combinar
   from public.agendamentos a where a.id = (pg_temp.lido('r')::jsonb -> 'criados' -> 0 ->> 'id')::bigint), pg_temp.lido('r'));
select pg_temp.guarde('ultimo', (select max(id) from public.agendamentos where serie_id = (pg_temp.ag('M')).serie_id)::text);
select pg_temp.aceita('o último da série fica a combinar', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('ultimo', '{"valor": null}'));
select pg_temp.guarde('r', pg_temp.aceita('repetir o último a combinar', 'authenticated', pg_temp.quem('dono'),
  format($c$select public.repetir_agendamento(%s, '{"frequencia": "semanal", "vezes": 2}')$c$, pg_temp.id('ultimo')))::text);
select pg_temp.confere('a repetição de um a combinar também fica a combinar',
  (select a.valor_total is null and a.valor_a_combinar
   from public.agendamentos a where a.id = (pg_temp.lido('r')::jsonb -> 'criados' -> 0 ->> 'id')::bigint), pg_temp.lido('r'));


select pg_temp.confere('--- SERVIÇOS', true);

select pg_temp.confere('prévia: corte + barba dá 60 min, R$ 80,00 e livre',
  (pg_temp.rodar('authenticated', pg_temp.quem('ana'), pg_temp.pv('A', '[{"servico_id": 1}, {"servico_id": 11}]')) -> 'resultado')
  @> '{"duracao_min": 60, "preco_da_tabela": 80.00, "tem_consulta": false, "situacao": "livre"}');
select pg_temp.recusa('serviço que a Ana não faz', 'authenticated', pg_temp.quem('ana'), pg_temp.pv('A', '[{"servico_id": 6}]'), 'profissional_nao_faz_o_servico');
select pg_temp.recusa('escova sem tamanho', 'authenticated', pg_temp.quem('ana'), pg_temp.pv('A', '[{"servico_id": 7}]'), 'tamanho_invalido');
select pg_temp.recusa('lista ' || v || ' é recusada', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"itens": ' || v || '}'), 'servicos_invalidos')
from unnest(array['[]', '{}', 'null', '[{"servico_id": 1}, {"servico_id": 1}]', '[{"servico_id": "1"}]', '[{"servico_id": 1.5}]',
  '[1]', '[{"servico_id": 1, "variacao_id": "4"}]',
  '[{"servico_id":1},{"servico_id":2},{"servico_id":3},{"servico_id":7},{"servico_id":8},{"servico_id":9},{"servico_id":10},{"servico_id":11},{"servico_id":12},{"servico_id":13},{"servico_id":14}]']) v;
select pg_temp.confere('o serviço do outro salão existe', (select s.salao_id = '00000000-0000-4000-8000-000000000034' from public.servicos s where s.id = pg_temp.id('servico_b')));
select pg_temp.recusa('serviço de outro salão na edição', 'authenticated', pg_temp.quem('dono'),
  pg_temp.ed('A', format('{"itens": [{"servico_id": %s}]}', pg_temp.id('servico_b'))), 'servicos_invalidos');
select pg_temp.recusa('serviço de outro salão junto com um do salão', 'authenticated', pg_temp.quem('dono'),
  pg_temp.ed('A', format('{"itens": [{"servico_id": 1}, {"servico_id": %s}]}', pg_temp.id('servico_b'))), 'servicos_invalidos');
select pg_temp.recusa('serviço de outro salão na prévia', 'authenticated', pg_temp.quem('dono'),
  pg_temp.pv('A', format('[{"servico_id": %s}]', pg_temp.id('servico_b'))), 'servicos_invalidos');
select pg_temp.confere('as recusas não mudaram os serviços', pg_temp.itens('A') = '1:45.00');

update public.servicos set preco = 50 where id = 1;
select pg_temp.guarde('r', pg_temp.aceita('acrescentar barba (itens)', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('A', '{"itens": [{"servico_id": 1}, {"servico_id": 11}]}'))::text);
select pg_temp.confere('o corte que já estava fica com o preço guardado e a barba entra com o de hoje',
  pg_temp.itens('A') = '1:45.00,11:35.00' and (pg_temp.ag('A')).valor_total = 80, pg_temp.itens('A'));
select pg_temp.confere('a duração vai para 60 min', (pg_temp.ag('A')).fim = pg_temp.em('dia', '10:00'));
select pg_temp.confere('a resposta diz serviços, duração e valor', pg_temp.lido('r')::jsonb -> 'mudou' = '["servicos", "duracao", "valor"]', pg_temp.lido('r'));
select pg_temp.confere('o cliente vê os serviços novos', jsonb_array_length(privado.agendamento_para_o_cliente(pg_temp.id('A')) -> 'servicos') = 2);

select pg_temp.confere('prévia com escova curta mostra ocupado',
  (pg_temp.rodar('authenticated', pg_temp.quem('ana'), pg_temp.pv('A', '[{"servico_id": 1}, {"servico_id": 11}, {"servico_id": 7, "variacao_id": 4}]')) -> 'resultado' ->> 'situacao') = 'ocupado');
select pg_temp.recusa('horário seguinte ocupado: não salva', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('A', '{"itens": [{"servico_id": 1}, {"servico_id": 11}, {"servico_id": 7, "variacao_id": 4}]}', true), 'horario_ocupado');
select pg_temp.confere('nada mudou com o ocupado', pg_temp.itens('A') = '1:45.00,11:35.00' and (pg_temp.ag('A')).fim = pg_temp.em('dia', '10:00'));
select pg_temp.aceita('tirar a barba', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"itens": [{"servico_id": 1}]}'));
select pg_temp.confere('diminuir sempre cabe: 30 min e R$ 45,00',
  pg_temp.itens('A') = '1:45.00' and (pg_temp.ag('A')).fim = pg_temp.em('dia', '09:30') and (pg_temp.ag('A')).valor_total = 45);
select pg_temp.aceita('trocar corte por barba', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"itens": [{"servico_id": 11}]}'));
select pg_temp.confere('trocar o serviço', pg_temp.itens('A') = '11:35.00' and (pg_temp.ag('A')).valor_total = 35);
select pg_temp.aceita('desconto e depois mais um serviço', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('A', '{"valor": 30}') || '; ' || pg_temp.ed('A', '{"itens": [{"servico_id": 11}, {"servico_id": 1}]}'));
select pg_temp.confere('o combinado continua valendo depois de mudar os serviços',
  (pg_temp.ag('A')).valor_total = 30 and (pg_temp.ag('A')).valor_combinado = 30 and pg_temp.itens('A') = '11:35.00,1:50.00', pg_temp.itens('A'));
select pg_temp.aceita('serviços e valor juntos', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('A', '{"itens": [{"servico_id": 1}], "valor": "tabela"}'));
select pg_temp.confere('serviços e valor juntos: R$ 50,00 da tabela', (pg_temp.ag('A')).valor_total = 50 and pg_temp.itens('A') = '1:50.00');

select pg_temp.recusa('bloqueio no fim: não salva', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('B', '{"itens": [{"servico_id": 1}, {"servico_id": 11}]}', true), 'horario_bloqueado');
select pg_temp.confere('prévia mostra bloqueado',
  (pg_temp.rodar('authenticated', pg_temp.quem('ana'), pg_temp.pv('B', '[{"servico_id": 1}, {"servico_id": 11}]')) -> 'resultado' ->> 'situacao') = 'bloqueado');
select pg_temp.confere('prévia mostra fora do expediente (passa do almoço)',
  (pg_temp.rodar('authenticated', pg_temp.quem('ana'), pg_temp.pv('F', '[{"servico_id": 1}, {"servico_id": 2}]')) -> 'resultado' ->> 'situacao') = 'fora_do_expediente');
select pg_temp.recusa('fora do expediente sem confirmar', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('F', '{"itens": [{"servico_id": 1}, {"servico_id": 2}]}'), 'fora_do_expediente');
select pg_temp.aceita('fora do expediente confirmado', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('F', '{"itens": [{"servico_id": 1}, {"servico_id": 2}]}', true));
select pg_temp.confere('F vai até 13:00', (pg_temp.ag('F')).fim = pg_temp.em('dia', '13:00') and (pg_temp.ag('F')).valor_total = 125);
select pg_temp.confere('prévia na segunda (folga da Ana) mostra folga',
  (pg_temp.rodar('authenticated', pg_temp.quem('ana'), pg_temp.pv('S', '[{"servico_id": 1}, {"servico_id": 11}]')) -> 'resultado' ->> 'situacao') = 'folga');
select pg_temp.recusa('folga sem confirmar', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('S', '{"itens": [{"servico_id": 1}, {"servico_id": 11}]}'), 'fora_do_expediente');
select pg_temp.aceita('folga confirmada', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('S', '{"itens": [{"servico_id": 1}, {"servico_id": 11}]}', true));


select pg_temp.confere('--- PIX', true);

select pg_temp.guarde('r', pg_temp.aceita('Pix não pago: desconto', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('P', '{"valor": 40}'))::text);
select pg_temp.confere('o valor do Pix acompanha o desconto', (pg_temp.ag('P')).valor_pix = 40 and (pg_temp.ag('P')).forma_pagamento = 'pix');
select pg_temp.guarde('r', pg_temp.aceita('Pix não pago: cortesia', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('P', '{"valor": 0}'))::text);
select pg_temp.confere('cortesia tira o Pix (vira no salão)',
  (pg_temp.ag('P')).valor_pix is null and (pg_temp.ag('P')).forma_pagamento = 'salao' and (pg_temp.lido('r')::jsonb -> 'mudou') ? 'pix_removido', pg_temp.lido('r'));
select pg_temp.guarde('r', pg_temp.aceita('Pix não pago: a combinar', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('P4', '{"valor": null}'))::text);
select pg_temp.confere('a combinar tira o Pix inteiro',
  (pg_temp.ag('P4')).valor_pix is null and (pg_temp.ag('P4')).forma_pagamento = 'salao' and (pg_temp.lido('r')::jsonb -> 'mudou') ? 'pix_removido');
select pg_temp.aceita('Pix já pago: desconto', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('P2', '{"valor": 30}'));
select pg_temp.confere('Pix pago não muda',
  (pg_temp.ag('P2')).valor_pix = 45 and (pg_temp.ag('P2')).pago and (pg_temp.ag('P2')).forma_pagamento = 'pix' and (pg_temp.ag('P2')).valor_total = 30);


select pg_temp.confere('--- CONCLUÍDO, CAIXA E COMISSÃO', true);

select pg_temp.aceita('a Ana com 40% de padrão', 'authenticated', pg_temp.quem('dono'),
  $c$select public.salvar_comissao_do_profissional(2, 40, '[]')$c$);
select pg_temp.aceita('concluir C com R$ 100,00', 'authenticated', pg_temp.quem('ana'),
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'concluido', 100, 'pix')::text)$c$, pg_temp.id('C')));
select pg_temp.confere('comissão de R$ 40,00 e caixa com R$ 100,00', pg_temp.comissao('C') = 40 and pg_temp.caixa() = 100,
  pg_temp.comissao('C') || ' / ' || pg_temp.caixa());
select pg_temp.aceita('a Ana passa para 50%', 'authenticated', pg_temp.quem('dono'),
  $c$select public.salvar_comissao_do_profissional(2, 50, '[]')$c$);
select pg_temp.aceita('desconto no concluído: R$ 80,00', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('C', '{"valor": 80}'));
select pg_temp.confere('comissão recalculada com os 40% do dia: R$ 32,00', pg_temp.comissao('C') = 32, pg_temp.comissao('C')::text);
select pg_temp.confere('caixa com R$ 80,00 e o horário não muda',
  pg_temp.caixa() = 80 and (pg_temp.ag('C')).fim = pg_temp.em('dia', '16:30') and (pg_temp.ag('C')).valor_combinado is null);
select pg_temp.confere('o relatório de comissões da Ana bate',
  pg_temp.relatorio_da_ana() @> '{"atendimentos": 1, "total_cobrado": 80, "comissao": 32}', pg_temp.relatorio_da_ana()::text);
select pg_temp.aceita('acrescentar barba no concluído', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('C', '{"itens": [{"servico_id": 1}, {"servico_id": 11}]}'));
select pg_temp.confere('o corte fica com 40% do dia e a barba nova com 50% de hoje: R$ 35,50',
  pg_temp.comissao('C') = 35.50 and (pg_temp.ag('C')).fim = pg_temp.em('dia', '16:30') and (pg_temp.ag('C')).valor_total = 80,
  pg_temp.comissao('C')::text);
select pg_temp.aceita('cortesia no concluído: R$ 0,00', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('C', '{"valor": 0}'));
select pg_temp.confere('cortesia: sem comissão e sem entrada no caixa',
  pg_temp.comissao('C') = 0 and pg_temp.caixa() = 0 and (pg_temp.ag('C')).status = 'concluido', pg_temp.comissao('C') || ' / ' || pg_temp.caixa());
select pg_temp.confere('cortesia conta como atendimento no relatório',
  pg_temp.relatorio_da_ana() @> '{"atendimentos": 1, "total_cobrado": 0, "comissao": 0}', pg_temp.relatorio_da_ana()::text);
select pg_temp.aceita('R$ 60,00 no concluído', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('C', '{"valor": 60}'));
select pg_temp.confere('R$ 60,00: comissão 13,50 + 13,13 e caixa 60',
  pg_temp.comissao('C') = 26.63 and pg_temp.caixa() = 60, pg_temp.comissao('C') || ' / ' || pg_temp.caixa());
select pg_temp.recusa('concluído não fica a combinar', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('C', '{"valor": null}'), 'valor_invalido');
select pg_temp.recusa('concluído não volta para a tabela', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('C', '{"valor": "tabela"}'), 'valor_invalido');
select pg_temp.confere('agendado a combinar não entra no caixa', pg_temp.caixa() = 60);

select pg_temp.aceita('o dono paga a comissão da Ana', 'authenticated', pg_temp.quem('dono'),
  format($c$select public.pagar_comissao(2, %L, %L, false, null)$c$, pg_temp.lido('dia'), pg_temp.lido('dia')));
select pg_temp.recusa('comissão paga: valor não muda', 'authenticated', pg_temp.quem('dono'), pg_temp.ed('C', '{"valor": 70}'), 'comissao_paga');
select pg_temp.recusa('comissão paga: serviços não mudam', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('C', '{"itens": [{"servico_id": 1}]}'), 'comissao_paga');
select pg_temp.aceita('comissão paga: o mesmo valor passa', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('C', '{"valor": 60}'));
select pg_temp.aceita('comissão paga: observação muda', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('C', '{"observacoes": "Pagou em dinheiro"}'));
select pg_temp.confere('comissão paga continua igual', pg_temp.comissao('C') = 26.63 and (pg_temp.ag('C')).valor_total = 60);

select pg_temp.aceita('concluído antes do 33 (sem comissão): muda o valor', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('D', '{"valor": 20}'));
select pg_temp.confere('concluído antes do 33 continua sem comissão calculada',
  pg_temp.comissao('D') is null and (pg_temp.ag('D')).valor_total = 20);


select pg_temp.confere('--- CLIENTE', true);

update public.agendamentos set codigo_hash = extensions.digest('codigo-de-teste-34', 'sha256') where id = pg_temp.id('K');
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em)
values ('00000000-0000-4000-8000-000000000001', pg_temp.id('K'), 'https://fcm.googleapis.com/fcm/send/teste34',
  repeat('A', 87), repeat('B', 22), now());
insert into privado.codigos_da_conta (conta, salao_id, agendamento_id, codigo)
values ('a0000000-0000-4000-8000-000000000345', '00000000-0000-4000-8000-000000000001', pg_temp.id('K'), repeat('a', 64));
insert into privado.envios_da_vitrine (salao_id, tipo, chave_hash, telefone, agendamento_id)
values ('00000000-0000-4000-8000-000000000001', 'agendamento', extensions.digest(repeat('c', 64), 'sha256'), '00900000343', pg_temp.id('K'));

create function pg_temp.reenvio_de_k() returns text
language sql as $$
  select format($c$select public.agendar_pela_vitrine(null, %L, 'salao-exemplo', '[{"servico_id": 1}]', 2, %L, 'Cliente Exemplo', '00900000343')$c$,
    repeat('c', 64), pg_temp.em('dia', '18:00'))
$$;
select pg_temp.aceita('antes da troca, a chave de envio da vitrine ainda devolve um código', 'service_role', null, pg_temp.reenvio_de_k());

select pg_temp.recusa('cliente_id ' || v || ' é recusado', 'authenticated', pg_temp.quem('dono'),
  pg_temp.ed('K', '{"cliente_id": ' || v || '}'), 'cliente_nao_encontrado')
from unnest(array['"4"', 'null', '1.5', '999999999']) v;
select pg_temp.recusa('cliente removido', 'authenticated', pg_temp.quem('dono'),
  pg_temp.ed('K', '{"cliente_id": ' || pg_temp.lido('cliente_removido') || '}'), 'cliente_nao_encontrado');
select pg_temp.recusa('cliente do outro salão', 'authenticated', pg_temp.quem('dono'),
  pg_temp.ed('K', '{"cliente_id": ' || pg_temp.lido('cliente_b') || '}'), 'cliente_nao_encontrado');
select pg_temp.recusa('a Ana não usa cliente que ela não atende', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('K', '{"cliente_id": ' || pg_temp.lido('cliente_nova') || '}'), 'cliente_nao_encontrado');
select pg_temp.guarde('r', pg_temp.aceita('o mesmo cliente não muda nada', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('K', '{"cliente_id": 3}'))::text);
select pg_temp.confere('o mesmo cliente mantém o código, o lembrete e a conta',
  pg_temp.lido('r')::jsonb -> 'mudou' = '[]' and (pg_temp.ag('K')).codigo_hash is not null
  and exists (select 1 from privado.lembretes where agendamento_id = pg_temp.id('K'))
  and exists (select 1 from privado.codigos_da_conta where agendamento_id = pg_temp.id('K')));
select pg_temp.guarde('r', pg_temp.aceita('a Ana troca para um cliente que ela já atendeu', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('K', '{"cliente_id": 4}'))::text);
select pg_temp.confere('cliente trocado, e o cliente antigo perde o acesso',
  (pg_temp.ag('K')).cliente_id = 4 and (pg_temp.ag('K')).codigo_hash is null
  and not exists (select 1 from privado.lembretes where agendamento_id = pg_temp.id('K'))
  and not exists (select 1 from privado.codigos_da_conta where agendamento_id = pg_temp.id('K'))
  and pg_temp.lido('r')::jsonb -> 'mudou' = '["cliente"]', pg_temp.lido('r'));
select pg_temp.recusa('depois da troca, a chave de envio do cliente antigo não vale mais (vira pedido novo no horário ocupado)', 'service_role', null,
  pg_temp.reenvio_de_k(), 'horario_ocupado');
select pg_temp.confere('a troca apagou a chave de envio, sem apagar o registro do envio',
  exists (select 1 from privado.envios_da_vitrine e where e.agendamento_id = pg_temp.id('K') and e.chave_hash is null));
select pg_temp.confere('a recusa não gravou código novo', (pg_temp.ag('K')).codigo_hash is null);
select pg_temp.aceita('o dono troca para qualquer cliente do salão', 'authenticated', pg_temp.quem('dono'),
  pg_temp.ed('K', '{"cliente_id": ' || pg_temp.lido('cliente_nova') || '}'));
insert into public.avaliacoes (salao_id, agendamento_id, profissional_id, atendimento_em, nota)
values ('00000000-0000-4000-8000-000000000001', pg_temp.id('C'), 2, pg_temp.em('dia', '16:00'), 5);
select pg_temp.recusa('atendimento avaliado não troca de cliente', 'authenticated', pg_temp.quem('dono'),
  pg_temp.ed('C', '{"cliente_id": 4}'), 'ja_avaliado');


select pg_temp.confere('--- OBSERVAÇÃO', true);

select pg_temp.recusa('observação com 201 letras', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('A', '{"observacoes": "' || repeat('a', 201) || '"}'), 'observacoes_invalidas');
select pg_temp.recusa('observação número', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"observacoes": 5}'), 'observacoes_invalidas');
select pg_temp.guarde('r', pg_temp.aceita('observação aparada', 'authenticated', pg_temp.quem('ana'),
  pg_temp.ed('A', '{"observacoes": "  Prefere máquina 2  "}'))::text);
select pg_temp.confere('observação gravada sem espaços', (pg_temp.ag('A')).observacoes = 'Prefere máquina 2'
  and pg_temp.lido('r')::jsonb -> 'mudou' = '["observacoes"]');
select pg_temp.aceita('200 letras passam', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"observacoes": "' || repeat('b', 200) || '"}'));
select pg_temp.aceita('observação só com espaços', 'authenticated', pg_temp.quem('ana'), pg_temp.ed('A', '{"observacoes": "   "}'));
select pg_temp.confere('observação só com espaços fica vazia', (pg_temp.ag('A')).observacoes is null);



select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
