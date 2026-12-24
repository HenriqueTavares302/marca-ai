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

create function pg_temp.recusa(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_erro text) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, not (r ->> 'ok')::boolean and r ->> 'erro' like '%' || p_erro || '%',
    coalesce(r ->> 'erro', 'foi aceito: ' || (r -> 'resultado')::text));
end;
$$;

create function pg_temp.igual(p_nome text, p_papel text, p_claims jsonb, p_comando text, p_esperado jsonb) returns void
language plpgsql as $$
declare
  r jsonb := pg_temp.rodar(p_papel, p_claims, p_comando);
begin
  perform pg_temp.confere(p_nome, (r ->> 'ok')::boolean and r -> 'resultado' = p_esperado,
    coalesce(r ->> 'erro', 'veio ' || (r -> 'resultado')::text || ', esperado ' || p_esperado::text));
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

do $g$
begin
  if exists (select 1 from public.salao where slug in ('exemplo-a61-teste', 'exemplo-b61-teste'))
     or exists (select 1 from auth.users where id::text like 'a6100000-0000-4000-8000-%'
                or email like '%.a61@exemplo.com' or email like '%.b61@exemplo.com') then
    raise exception 'O teste_61 só roda num banco sem os salões e as contas de exemplo dele.';
  end if;
end;
$g$;

create function pg_temp.marca_de_fora(p_saloes uuid[]) returns text
language sql as $$
  select md5(coalesce(string_agg(linha, '|' order by linha), '')) from (
    select 'salao' || to_jsonb(x)::text as linha from public.salao x where x.id = any (p_saloes)
    union all select 'agendamento' || to_jsonb(x)::text from public.agendamentos x where x.salao_id = any (p_saloes)
    union all select 'item' || to_jsonb(x)::text from public.agendamento_servicos x where x.salao_id = any (p_saloes)
    union all select 'bloqueio' || to_jsonb(x)::text from public.bloqueios x where x.salao_id = any (p_saloes)
    union all select 'cliente' || to_jsonb(x)::text from public.clientes x where x.salao_id = any (p_saloes)
    union all select 'comissao' || to_jsonb(x)::text from public.comissoes x where x.salao_id = any (p_saloes)
    union all select 'lembrete' || to_jsonb(x)::text from privado.lembretes x where x.salao_id = any (p_saloes)
    union all select 'espera' || to_jsonb(x)::text from privado.lista_de_espera x where x.salao_id = any (p_saloes)
  ) y
$$;

create function pg_temp.avisos() returns text
language sql as $$
  select (select count(*) from privado.avisos_da_equipe) || '|' || (select count(*) from privado.avisos_do_cliente)
    || '|' || (select count(*) from privado.clientes_avisados_do_balcao) || '|' || (select count(*) from privado.lembretes)
    || '|' || (select count(*) from privado.lista_de_espera)
$$;

select pg_temp.guarde('saloes_de_fora', (select coalesce(array_agg(id), '{}')::text from public.salao));
select pg_temp.guarde('marca_de_fora', pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]));

insert into auth.users (id, email, last_sign_in_at, email_confirmed_at, created_at, invited_at) values
  ('a6100000-0000-4000-8000-000000000001', 'dono.a61@exemplo.com', now(), now(), now(), now()),
  ('a6100000-0000-4000-8000-000000000002', 'ana.a61@exemplo.com', now(), now(), now(), now()),
  ('a6100000-0000-4000-8000-000000000003', 'dono.b61@exemplo.com', now(), now(), now(), now()),
  ('a6100000-0000-4000-8000-000000000004', 'cliente.a61@exemplo.com', now(), now(), now(), null);

create function pg_temp.montar_salao(p_letra text, p_nome text, p_slug text, p_dono text, p_email text) returns void
language plpgsql as $$
declare
  v_criado jsonb := privado.criar_salao(p_nome, p_slug, p_dono, p_email);
  v_salao uuid := (v_criado ->> 'salao_id')::uuid;
  v_categoria bigint;
  v_servico bigint;
  v_cliente bigint;
begin
  update public.salao set fuso_horario = 'America/Sao_Paulo', intervalo_minutos = 30 where id = v_salao;
  insert into public.categorias (salao_id, nome) values (v_salao, 'Cabelo ' || upper(p_letra) || '61exemplo')
  returning id into v_categoria;
  insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values (v_salao, v_categoria, 'Corte ' || upper(p_letra) || '61exemplo', 30, 50)
  returning id into v_servico;
  insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
  values (v_salao, (v_criado ->> 'dono_id')::bigint, v_servico);
  insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
  select v_salao, (v_criado ->> 'dono_id')::bigint, d, time '00:00', time '23:30' from generate_series(0, 6) d;
  insert into public.clientes (salao_id, nome, telefone)
  values (v_salao, 'Cliente Exemplo ' || upper(p_letra) || '61', '0091234' || case when p_letra = 'a' then '6101' else '6102' end)
  returning id into v_cliente;
  perform pg_temp.guarde(p_letra || '_salao', v_salao::text);
  perform pg_temp.guarde(p_letra || '_dono', v_criado ->> 'dono_id');
  perform pg_temp.guarde(p_letra || '_servico', v_servico::text);
  perform pg_temp.guarde(p_letra || '_cliente', v_cliente::text);
end;
$$;

select pg_temp.montar_salao('a', 'Salão Exemplo A 61', 'exemplo-a61-teste', 'Dono Exemplo A 61', 'dono.a61@exemplo.com');
select pg_temp.montar_salao('b', 'Salão Exemplo B 61', 'exemplo-b61-teste', 'Dono Exemplo B 61', 'dono.b61@exemplo.com');

with x as (
  insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
  values (pg_temp.g('a_salao')::uuid, 'a6100000-0000-4000-8000-000000000002', 'Ana Exemplo 61', 'profissional', true)
  returning id
)
select pg_temp.guarde('a_ana', id::text) from x;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id)
values (pg_temp.g('a_salao')::uuid, pg_temp.g('a_ana')::bigint, pg_temp.g('a_servico')::bigint);

create temp table contas (nome text primary key, claims jsonb);
insert into contas values
  ('dono_a', pg_temp.claims('a6100000-0000-4000-8000-000000000001')),
  ('ana_a', pg_temp.claims('a6100000-0000-4000-8000-000000000002')),
  ('dono_b', pg_temp.claims('a6100000-0000-4000-8000-000000000003')),
  ('cliente', pg_temp.claims('a6100000-0000-4000-8000-000000000004'));

create function pg_temp.conta(p_nome text) returns jsonb
language sql as $$
  select claims from pg_temp.contas where nome = p_nome
$$;

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.momento(p_dias integer, p_hora time) returns timestamptz
language sql as $$
  select ((pg_temp.hoje() + p_dias) + p_hora) at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.fechar(p_chave text, p_letra text, p_profissional text, p_inicio timestamptz, p_fim timestamptz,
  p_motivo_para_cliente text default 'ocupado') returns void
language plpgsql as $$
declare
  v_id bigint;
begin
  insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values (pg_temp.g(p_letra || '_salao')::uuid, pg_temp.g(p_profissional)::bigint, p_inicio, p_fim,
    case when p_motivo_para_cliente = 'ocupado' then 'Fechado pela agenda' else 'Folga de exemplo' end, p_motivo_para_cliente)
  returning id into v_id;
  perform pg_temp.guarde(p_chave, v_id::text);
end;
$$;

create function pg_temp.abrir(p_chave text) returns text
language sql as $$
  select format('with d as (delete from public.bloqueios where id = %s returning id) select to_jsonb(count(*)) from d', pg_temp.g(p_chave))
$$;

create function pg_temp.existe(p_chave text) returns boolean
language sql as $$
  select exists (select 1 from public.bloqueios where id = pg_temp.g(p_chave)::bigint)
$$;

create function pg_temp.registrar(p_bloqueio text, p_inicio timestamptz, p_com_servico boolean, p_status text,
  p_valor numeric default 50, p_forma text default 'dinheiro', p_letra text default 'a', p_nome text default null) returns text
language sql as $$
  select format(
    'select to_jsonb(public.salao_registrar_no_fechado(%s, %s, %L, %s, %L, null, null, %s, %L, %s, %L))',
    coalesce(pg_temp.g(p_bloqueio), '-1'),
    case when p_com_servico then format('jsonb_build_array(jsonb_build_object(''servico_id'', %s))', pg_temp.g(p_letra || '_servico')) else 'null' end,
    p_inicio,
    case when p_nome is null then pg_temp.g(p_letra || '_cliente') else 'null' end,
    p_nome,
    case when p_com_servico then 'null' else '30' end,
    p_status,
    case when p_valor is null then 'null' else p_valor::text end,
    p_forma)
$$;

create function pg_temp.pedacos(p_salao text, p_profissional text, p_de timestamptz, p_ate timestamptz) returns jsonb
language sql as $$
  select coalesce(jsonb_agg(jsonb_build_array(
      to_char(b.inicio at time zone 'America/Sao_Paulo', 'HH24:MI'),
      to_char(b.fim at time zone 'America/Sao_Paulo', 'HH24:MI'),
      b.motivo, b.motivo_para_cliente) order by b.inicio), '[]'::jsonb)
  from public.bloqueios b
  where b.salao_id = pg_temp.g(p_salao)::uuid and b.profissional_id = pg_temp.g(p_profissional)::bigint
    and b.inicio < p_ate and b.fim > p_de
$$;

create function pg_temp.atendimento(p_id jsonb) returns jsonb
language sql as $$
  select jsonb_build_object(
    'status', a.status,
    'inicio', to_char(a.inicio at time zone 'America/Sao_Paulo', 'HH24:MI'),
    'fim', to_char(a.fim at time zone 'America/Sao_Paulo', 'HH24:MI'),
    'profissional', a.profissional_id,
    'forma_recebida', a.forma_recebida)
  from public.agendamentos a where a.id = (p_id #>> '{}')::bigint
$$;

select pg_temp.confere('--- O 61 RODOU', true);

select pg_temp.confere('salao_registrar_no_fechado é security definer com search_path vazio',
  exists (select 1 from pg_proc p
    where p.oid = to_regprocedure('public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)')
      and p.prosecdef and p.proconfig = array['search_path=""']));
select pg_temp.confere('salao_registrar_no_fechado só para authenticated',
  has_function_privilege('authenticated', 'public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)', 'execute')
  and not has_function_privilege('anon', 'public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)', 'execute')
  and not has_function_privilege('service_role', 'public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)', 'execute'));
select pg_temp.confere('o gatilho dos 30 dias existe antes de apagar, e a função dele não é liberada para ninguém nem é security definer',
  exists (select 1 from pg_trigger t where t.tgrelid = 'public.bloqueios'::regclass and t.tgname = 'conferir_abertura_do_fechamento' and not t.tgisinternal)
  and not has_function_privilege('authenticated', 'privado.conferir_abertura_do_fechamento()', 'execute')
  and not has_function_privilege('anon', 'privado.conferir_abertura_do_fechamento()', 'execute')
  and not (select p.prosecdef from pg_proc p where p.oid = 'privado.conferir_abertura_do_fechamento()'::regprocedure));


select pg_temp.confere('--- ABRIR DE NOVO', true);

select pg_temp.fechar('ontem', 'a', 'a_dono', pg_temp.momento(-1, '10:00'), pg_temp.momento(-1, '11:00'));
select pg_temp.fechar('trinta', 'a', 'a_dono', pg_temp.momento(-30, '10:00'), pg_temp.momento(-30, '11:00'));
select pg_temp.fechar('trinta_e_um', 'a', 'a_dono', pg_temp.momento(-31, '10:00'), pg_temp.momento(-31, '11:00'));
select pg_temp.fechar('virada', 'a', 'a_dono', pg_temp.momento(-31, '23:00'), pg_temp.momento(-30, '01:00'));
select pg_temp.fechar('ate_meia_noite', 'a', 'a_dono', pg_temp.momento(-31, '22:00'), pg_temp.momento(-30, '00:00'));
select pg_temp.fechar('folga_antiga', 'a', 'a_dono', pg_temp.momento(-200, '00:00'), pg_temp.momento(-199, '00:00'), 'folga');
select pg_temp.fechar('ferias_antigas', 'a', 'a_ana', pg_temp.momento(-120, '00:00'), pg_temp.momento(-110, '00:00'), 'ferias');
select pg_temp.fechar('da_ana', 'a', 'a_ana', pg_temp.momento(-2, '10:00'), pg_temp.momento(-2, '11:00'));
select pg_temp.fechar('do_dono', 'a', 'a_dono', pg_temp.momento(-2, '15:00'), pg_temp.momento(-2, '16:00'));
select pg_temp.fechar('do_b', 'b', 'b_dono', pg_temp.momento(-1, '10:00'), pg_temp.momento(-1, '11:00'));
select pg_temp.fechar('do_editor', 'a', 'a_dono', pg_temp.momento(-100, '10:00'), pg_temp.momento(-100, '11:00'));

select pg_temp.recusa('visitante não apaga fechamento', 'anon', null, pg_temp.abrir('ontem'), 'permission denied');
select pg_temp.confere('o fechamento continua depois da tentativa do visitante', pg_temp.existe('ontem'));
select pg_temp.igual('conta de cliente não apaga fechamento (nada sai)', 'authenticated', pg_temp.conta('cliente'), pg_temp.abrir('ontem'), '0');
select pg_temp.igual('dono de outro salão não apaga fechamento (nada sai)', 'authenticated', pg_temp.conta('dono_b'), pg_temp.abrir('ontem'), '0');
select pg_temp.igual('profissional não apaga o fechamento de outro profissional (nada sai)', 'authenticated', pg_temp.conta('ana_a'), pg_temp.abrir('do_dono'), '0');
select pg_temp.confere('os fechamentos continuam depois das tentativas de quem não pode', pg_temp.existe('ontem') and pg_temp.existe('do_dono'));

select pg_temp.igual('o dono abre de novo o fechamento de ontem', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('ontem'), '1');
select pg_temp.igual('o dono abre de novo o fechamento de 30 dias atrás', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('trinta'), '1');
select pg_temp.recusa('o fechamento de 31 dias atrás não abre de novo', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('trinta_e_um'), 'muito_antigo');
select pg_temp.confere('o fechamento de 31 dias atrás continua', pg_temp.existe('trinta_e_um'));
select pg_temp.igual('o fechamento que começou há 31 dias e terminou há 30 abre de novo', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('virada'), '1');
select pg_temp.recusa('o fechamento que terminou à meia-noite de 30 dias atrás conta como 31 dias', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('ate_meia_noite'), 'muito_antigo');
select pg_temp.igual('a profissional abre de novo o próprio fechamento', 'authenticated', pg_temp.conta('ana_a'), pg_temp.abrir('da_ana'), '1');
select pg_temp.igual('o dono apaga a folga de 200 dias atrás, como hoje', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('folga_antiga'), '1');
select pg_temp.igual('o dono apaga as férias antigas da profissional, como hoje', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('ferias_antigas'), '1');
delete from public.bloqueios where id = pg_temp.g('do_editor')::bigint;
select pg_temp.confere('sem login (SQL Editor) apaga um fechamento antigo, como hoje', not pg_temp.existe('do_editor'));

update privado.assinaturas
set status = 'ativa', vencimento = pg_temp.hoje() - 8, dia_do_vencimento = extract(day from pg_temp.hoje() - 8)::smallint,
  teste_inicio = coalesce(teste_inicio, pg_temp.hoje() - 60)
where salao_id = pg_temp.g('a_salao')::uuid;
update privado.bloqueio_das_assinaturas set bloqueio_ligado = true;
select pg_temp.confere('o painel do salão A está bloqueado', privado.painel_bloqueado(pg_temp.g('a_salao')::uuid, now()));
select pg_temp.igual('com o painel bloqueado o dono não apaga fechamento (nada sai)', 'authenticated', pg_temp.conta('dono_a'), pg_temp.abrir('do_dono'), '0');
select pg_temp.recusa('com o painel bloqueado o dono não registra no fechamento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('do_dono', pg_temp.momento(-2, '15:00'), true, 'concluido'), 'sem_permissao');
select pg_temp.confere('o fechamento continua depois das tentativas com o painel bloqueado', pg_temp.existe('do_dono'));
update privado.bloqueio_das_assinaturas set bloqueio_ligado = false;
update privado.assinaturas set vencimento = pg_temp.hoje() + 20, dia_do_vencimento = extract(day from pg_temp.hoje() + 20)::smallint
where salao_id = pg_temp.g('a_salao')::uuid;


select pg_temp.confere('--- QUEM NÃO PODE REGISTRAR NO FECHADO', true);

select pg_temp.recusa('visitante não chama salao_registrar_no_fechado', 'anon', null,
  pg_temp.registrar('do_dono', pg_temp.momento(-2, '15:00'), true, 'concluido'), 'permission denied');
select pg_temp.recusa('a chave do servidor não chama salao_registrar_no_fechado', 'service_role', null,
  pg_temp.registrar('do_dono', pg_temp.momento(-2, '15:00'), true, 'concluido'), 'permission denied');
select pg_temp.recusa('conta de cliente não registra no fechamento', 'authenticated', pg_temp.conta('cliente'),
  pg_temp.registrar('do_dono', pg_temp.momento(-2, '15:00'), true, 'concluido'), 'sem_permissao');
select pg_temp.recusa('dono de outro salão não registra no fechamento do salão A', 'authenticated', pg_temp.conta('dono_b'),
  pg_temp.registrar('do_dono', pg_temp.momento(-2, '15:00'), true, 'concluido', 50, 'dinheiro', 'b'), 'nao_encontrado');
select pg_temp.recusa('profissional não registra no fechamento de outro profissional', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.registrar('do_dono', pg_temp.momento(-2, '15:00'), true, 'concluido'), 'nao_encontrado');
select pg_temp.fechar('folga_de_ontem', 'a', 'a_dono', pg_temp.momento(-1, '18:00'), pg_temp.momento(-1, '19:00'), 'compromisso');
select pg_temp.recusa('folga, férias ou compromisso não aceitam registro no fechado', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('folga_de_ontem', pg_temp.momento(-1, '18:00'), true, 'concluido'), 'nao_encontrado');
select pg_temp.recusa('fechamento que não existe', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('nao_existe', pg_temp.momento(-1, '18:00'), true, 'concluido'), 'nao_encontrado');
select pg_temp.confere('nada saiu nem entrou depois das recusas',
  pg_temp.existe('do_dono') and pg_temp.existe('folga_de_ontem')
  and not exists (select 1 from public.agendamentos where salao_id in (pg_temp.g('a_salao')::uuid, pg_temp.g('b_salao')::uuid)));


select pg_temp.confere('--- REGISTRAR NO FECHADO', true);

select pg_temp.guarde('avisos_antes', pg_temp.avisos());
select pg_temp.guarde('dias_antes', (pg_temp.rodar('anon', null, format(
  $c$select public.dias_abertos('exemplo-a61-teste', jsonb_build_array(jsonb_build_object('servico_id', %s)), null, %L, %L, null, null)$c$,
  pg_temp.g('a_servico'), pg_temp.hoje() + 1, pg_temp.hoje() + 20)) -> 'resultado')::text);

select pg_temp.fechar('f_comeco', 'a', 'a_dono', pg_temp.momento(-1, '10:00'), pg_temp.momento(-1, '12:00'));
select pg_temp.guarde('r_comeco', (pg_temp.aceita('o dono registra concluído no começo do fechamento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_comeco', pg_temp.momento(-1, '10:00'), true, 'concluido', 50, 'dinheiro')))::text);
select pg_temp.confere('o atendimento ficou concluído das 10:00 às 10:30, com o dinheiro',
  pg_temp.atendimento(pg_temp.g('r_comeco')::jsonb) = jsonb_build_object('status', 'concluido', 'inicio', '10:00', 'fim', '10:30',
    'profissional', pg_temp.g('a_dono')::bigint, 'forma_recebida', 'dinheiro'),
  pg_temp.atendimento(pg_temp.g('r_comeco')::jsonb)::text);
select pg_temp.confere('o fechamento ficou só das 10:30 às 12:00, com o mesmo motivo',
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-1, '09:00'), pg_temp.momento(-1, '13:00'))
    = '[["10:30", "12:00", "Fechado pela agenda", "ocupado"]]'::jsonb,
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-1, '09:00'), pg_temp.momento(-1, '13:00'))::text);

select pg_temp.fechar('f_meio', 'a', 'a_dono', pg_temp.momento(-1, '14:00'), pg_temp.momento(-1, '16:00'));
select pg_temp.guarde('r_meio', (pg_temp.aceita('o dono registra falta no meio do fechamento, sem serviço', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_meio', pg_temp.momento(-1, '14:30'), false, 'faltou', null, null)))::text);
select pg_temp.confere('a falta ficou das 14:30 às 15:00',
  pg_temp.atendimento(pg_temp.g('r_meio')::jsonb) ->> 'status' = 'faltou'
  and pg_temp.atendimento(pg_temp.g('r_meio')::jsonb) ->> 'inicio' = '14:30'
  and pg_temp.atendimento(pg_temp.g('r_meio')::jsonb) ->> 'fim' = '15:00',
  pg_temp.atendimento(pg_temp.g('r_meio')::jsonb)::text);
select pg_temp.confere('o fechamento virou dois pedaços, antes e depois do atendimento, e o primeiro manteve o id',
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-1, '13:00'), pg_temp.momento(-1, '17:00'))
    = '[["14:00", "14:30", "Fechado pela agenda", "ocupado"], ["15:00", "16:00", "Fechado pela agenda", "ocupado"]]'::jsonb
  and (select b.fim = pg_temp.momento(-1, '14:30') from public.bloqueios b where b.id = pg_temp.g('f_meio')::bigint),
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-1, '13:00'), pg_temp.momento(-1, '17:00'))::text);

select pg_temp.fechar('f_inteiro', 'a', 'a_dono', pg_temp.momento(-1, '17:00'), pg_temp.momento(-1, '17:30'));
select pg_temp.aceita('o dono registra um atendimento do tamanho do fechamento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_inteiro', pg_temp.momento(-1, '17:00'), true, 'concluido', 40, 'pix'));
select pg_temp.confere('o fechamento saiu inteiro',
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-1, '17:00'), pg_temp.momento(-1, '17:30')) = '[]'::jsonb);

select pg_temp.fechar('f_passa', 'a', 'a_dono', pg_temp.momento(-1, '20:00'), pg_temp.momento(-1, '20:30'));
select pg_temp.guarde('r_passa', (pg_temp.aceita('o atendimento pode passar do fim do fechamento quando o horário depois está livre', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_passa', pg_temp.momento(-1, '20:15'), true, 'concluido', 50, 'credito')))::text);
select pg_temp.confere('sobrou só o pedaço antes do atendimento (20:00 às 20:15), e o atendimento vai até 20:45',
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-1, '19:30'), pg_temp.momento(-1, '21:30'))
    = '[["20:00", "20:15", "Fechado pela agenda", "ocupado"]]'::jsonb
  and pg_temp.atendimento(pg_temp.g('r_passa')::jsonb) ->> 'fim' = '20:45',
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-1, '19:30'), pg_temp.momento(-1, '21:30'))::text);

select pg_temp.fechar('f_da_ana', 'a', 'a_ana', pg_temp.momento(-3, '09:00'), pg_temp.momento(-3, '10:00'));
select pg_temp.guarde('r_ana', (pg_temp.aceita('a profissional registra no próprio fechamento', 'authenticated', pg_temp.conta('ana_a'),
  pg_temp.registrar('f_da_ana', pg_temp.momento(-3, '09:00'), true, 'concluido', 50, 'debito', 'a', 'Cliente da Ana 61')))::text);
select pg_temp.confere('o atendimento ficou com a profissional',
  (pg_temp.atendimento(pg_temp.g('r_ana')::jsonb) ->> 'profissional')::bigint = pg_temp.g('a_ana')::bigint);
select pg_temp.fechar('f_da_ana_2', 'a', 'a_ana', pg_temp.momento(-3, '14:00'), pg_temp.momento(-3, '15:00'));
select pg_temp.guarde('r_ana_2', (pg_temp.aceita('o dono registra no fechamento da profissional', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_da_ana_2', pg_temp.momento(-3, '14:30'), true, 'concluido', 50, 'dinheiro')))::text);
select pg_temp.confere('o atendimento registrado pelo dono ficou com a profissional do fechamento',
  (pg_temp.atendimento(pg_temp.g('r_ana_2')::jsonb) ->> 'profissional')::bigint = pg_temp.g('a_ana')::bigint
  and pg_temp.pedacos('a_salao', 'a_ana', pg_temp.momento(-3, '13:00'), pg_temp.momento(-3, '16:00'))
    = '[["14:00", "14:30", "Fechado pela agenda", "ocupado"]]'::jsonb);


select pg_temp.confere('--- ERROS DESFAZEM TUDO', true);

select pg_temp.fechar('f_erro', 'a', 'a_dono', pg_temp.momento(-4, '10:00'), pg_temp.momento(-4, '12:00'));
select pg_temp.guarde('agendamentos_antes', (select count(*) from public.agendamentos where salao_id = pg_temp.g('a_salao')::uuid)::text);
select pg_temp.recusa('antes do início do fechamento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_erro', pg_temp.momento(-4, '09:30'), true, 'concluido'), 'fora_do_fechamento');
select pg_temp.recusa('no fim do fechamento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_erro', pg_temp.momento(-4, '12:00'), true, 'concluido'), 'fora_do_fechamento');
select pg_temp.recusa('concluído sem valor', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_erro', pg_temp.momento(-4, '10:30'), true, 'concluido', null), 'recebimento_invalido');
select pg_temp.recusa('concluído com forma desconhecida', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_erro', pg_temp.momento(-4, '10:30'), true, 'concluido', 50, 'cheque'), 'recebimento_invalido');
select pg_temp.recusa('status que não é concluído nem faltou', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_erro', pg_temp.momento(-4, '10:30'), true, 'agendado'), 'status_invalido');
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, forma_pagamento, valor_total)
values (pg_temp.g('a_salao')::uuid, pg_temp.g('a_cliente')::bigint, pg_temp.g('a_dono')::bigint,
  pg_temp.momento(-4, '12:00'), pg_temp.momento(-4, '12:30'), 'concluido', 'salao', 50);
select pg_temp.guarde('agendamentos_antes', (select count(*) from public.agendamentos where salao_id = pg_temp.g('a_salao')::uuid)::text);
select pg_temp.recusa('atendimento que bate com outro depois do fechamento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_erro', pg_temp.momento(-4, '11:45'), true, 'concluido'), 'horario_ocupado');
select pg_temp.confere('depois dos erros o fechamento está inteiro, com o mesmo id, e nenhum atendimento entrou',
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-4, '09:00'), pg_temp.momento(-4, '12:00'))
    = '[["10:00", "12:00", "Fechado pela agenda", "ocupado"]]'::jsonb
  and pg_temp.existe('f_erro')
  and (select count(*) from public.agendamentos where salao_id = pg_temp.g('a_salao')::uuid) = pg_temp.g('agendamentos_antes')::bigint);

select pg_temp.fechar('f_antes_da_folga', 'a', 'a_dono', pg_temp.momento(-5, '15:00'), pg_temp.momento(-5, '16:00'));
select pg_temp.fechar('folga_depois', 'a', 'a_dono', pg_temp.momento(-5, '16:00'), pg_temp.momento(-5, '17:00'), 'compromisso');
select pg_temp.fechar('f_antes_de_outro', 'a', 'a_dono', pg_temp.momento(-6, '15:00'), pg_temp.momento(-6, '16:00'));
select pg_temp.fechar('outro_fechamento', 'a', 'a_dono', pg_temp.momento(-6, '16:00'), pg_temp.momento(-6, '17:00'));
select pg_temp.guarde('agendamentos_antes', (select count(*) from public.agendamentos where salao_id = pg_temp.g('a_salao')::uuid)::text);
select pg_temp.recusa('atendimento que passa do fim do fechamento e bate numa folga', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_antes_da_folga', pg_temp.momento(-5, '15:45'), true, 'concluido'), 'horario_bloqueado');
select pg_temp.recusa('falta sem serviço de 1 hora às 15:30 que bate na folga das 16:00', 'authenticated', pg_temp.conta('dono_a'),
  format('select to_jsonb(public.salao_registrar_no_fechado(%s, null, %L, %s, null, null, null, 60, %L, null, null))',
    pg_temp.g('f_antes_da_folga'), pg_temp.momento(-5, '15:30'), pg_temp.g('a_cliente'), 'faltou'), 'horario_bloqueado');
select pg_temp.recusa('atendimento que passa do fim do fechamento e bate em outro fechamento', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_antes_de_outro', pg_temp.momento(-6, '15:45'), true, 'concluido'), 'horario_bloqueado');
select pg_temp.confere('depois das recusas os fechamentos e a folga estão inteiros e nenhum atendimento entrou',
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-5, '14:00'), pg_temp.momento(-5, '18:00'))
    = '[["15:00", "16:00", "Fechado pela agenda", "ocupado"], ["16:00", "17:00", "Folga de exemplo", "compromisso"]]'::jsonb
  and pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-6, '14:00'), pg_temp.momento(-6, '18:00'))
    = '[["15:00", "16:00", "Fechado pela agenda", "ocupado"], ["16:00", "17:00", "Fechado pela agenda", "ocupado"]]'::jsonb
  and pg_temp.existe('f_antes_da_folga') and pg_temp.existe('f_antes_de_outro')
  and (select count(*) from public.agendamentos where salao_id = pg_temp.g('a_salao')::uuid) = pg_temp.g('agendamentos_antes')::bigint);

select pg_temp.fechar('f_ate_16', 'a', 'a_dono', pg_temp.momento(-7, '15:00'), pg_temp.momento(-7, '16:00'));
select pg_temp.guarde('r_ate_16', (pg_temp.aceita('falta sem serviço de 1 hora às 15:30 passa do fim do fechamento pelo horário livre', 'authenticated', pg_temp.conta('dono_a'),
  format('select to_jsonb(public.salao_registrar_no_fechado(%s, null, %L, %s, null, null, null, 60, %L, null, null))',
    pg_temp.g('f_ate_16'), pg_temp.momento(-7, '15:30'), pg_temp.g('a_cliente'), 'faltou')))::text);
select pg_temp.confere('a falta vai das 15:30 às 16:30 e sobrou só o fechamento das 15:00 às 15:30',
  pg_temp.atendimento(pg_temp.g('r_ate_16')::jsonb) ->> 'inicio' = '15:30'
  and pg_temp.atendimento(pg_temp.g('r_ate_16')::jsonb) ->> 'fim' = '16:30'
  and pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-7, '14:00'), pg_temp.momento(-7, '18:00'))
    = '[["15:00", "15:30", "Fechado pela agenda", "ocupado"]]'::jsonb,
  pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-7, '14:00'), pg_temp.momento(-7, '18:00'))::text);

select pg_temp.fechar('f_antigo', 'a', 'a_dono', pg_temp.momento(-31, '14:00'), pg_temp.momento(-31, '15:00'));
select pg_temp.recusa('fechamento de 31 dias atrás não aceita registro', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_antigo', pg_temp.momento(-31, '14:00'), true, 'concluido'), 'muito_antigo');
select pg_temp.confere('o fechamento de 31 dias atrás ficou inteiro', pg_temp.existe('f_antigo')
  and pg_temp.pedacos('a_salao', 'a_dono', pg_temp.momento(-31, '13:00'), pg_temp.momento(-31, '16:00'))
    = '[["14:00", "15:00", "Fechado pela agenda", "ocupado"]]'::jsonb);

select pg_temp.fechar('f_agora', 'a', 'a_dono', date_trunc('minute', now()) - interval '40 minutes', date_trunc('minute', now()) + interval '60 minutes');
select pg_temp.recusa('o pedaço do fechamento que ainda não chegou não aceita registro', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_agora', date_trunc('minute', now()) + interval '10 minutes', true, 'concluido'), 'nao_passou');
select pg_temp.confere('o fechamento de agora continua inteiro depois do nao_passou', pg_temp.existe('f_agora')
  and (select b.inicio = date_trunc('minute', now()) - interval '40 minutes' and b.fim = date_trunc('minute', now()) + interval '60 minutes'
       from public.bloqueios b where b.id = pg_temp.g('f_agora')::bigint));
select pg_temp.aceita('no fechamento que ainda não terminou, o começo que já passou aceita registro', 'authenticated', pg_temp.conta('dono_a'),
  pg_temp.registrar('f_agora', date_trunc('minute', now()) - interval '40 minutes', true, 'concluido'));
select pg_temp.confere('o resto do fechamento de agora continua fechado até o fim',
  exists (select 1 from public.bloqueios b where b.salao_id = pg_temp.g('a_salao')::uuid and b.motivo_para_cliente = 'ocupado'
    and b.inicio = date_trunc('minute', now()) - interval '10 minutes' and b.fim = date_trunc('minute', now()) + interval '60 minutes'));


select pg_temp.confere('--- VITRINE, AVISOS E DIA FECHADO', true);

select pg_temp.confere('a vitrine de hoje só mostra horários de agora em diante',
  (select bool_and((h ->> 'inicio')::timestamptz >= now()) and count(*) > 0
   from jsonb_array_elements((pg_temp.rodar('anon', null, format(
     $c$select public.horarios_livres('exemplo-a61-teste', jsonb_build_array(jsonb_build_object('servico_id', %s)), null, %L, null, null)$c$,
     pg_temp.g('a_servico'), pg_temp.hoje())) -> 'resultado') -> 'horarios') h),
  (pg_temp.rodar('anon', null, format(
     $c$select public.horarios_livres('exemplo-a61-teste', jsonb_build_array(jsonb_build_object('servico_id', %s)), null, %L, null, null)$c$,
     pg_temp.g('a_servico'), pg_temp.hoje())))::text);
select pg_temp.confere('a vitrine de hoje não mostra nada dentro do fechamento que continua',
  not exists (select 1 from jsonb_array_elements((pg_temp.rodar('anon', null, format(
     $c$select public.horarios_livres('exemplo-a61-teste', jsonb_build_array(jsonb_build_object('servico_id', %s)), null, %L, null, null)$c$,
     pg_temp.g('a_servico'), pg_temp.hoje())) -> 'resultado') -> 'horarios') h
    where tstzrange((h ->> 'inicio')::timestamptz, (h ->> 'inicio')::timestamptz + interval '30 minutes')
      && tstzrange(date_trunc('minute', now()) - interval '10 minutes', date_trunc('minute', now()) + interval '60 minutes')));
select pg_temp.confere('ontem, depois de abrir e registrar, não tem nenhum horário para o cliente',
  (select coalesce(jsonb_array_length(r -> 'resultado' -> 'horarios'), 0) = 0 or not (r ->> 'ok')::boolean
   from (select pg_temp.rodar('anon', null, format(
     $c$select public.horarios_livres('exemplo-a61-teste', jsonb_build_array(jsonb_build_object('servico_id', %s)), null, %L, null, null)$c$,
     pg_temp.g('a_servico'), pg_temp.hoje() - 1)) as r) x));
select pg_temp.recusa('o cliente não agenda num horário de ontem que saiu do fechamento', 'service_role', null,
  format($c$select public.criar_agendamento('exemplo-a61-teste', jsonb_build_array(jsonb_build_object('servico_id', %s)), %s, %L, 'Cliente Novo 61', '00912346199')$c$,
    pg_temp.g('a_servico'), pg_temp.g('a_dono'), pg_temp.momento(-1, '11:00')),
  'antecedencia_minima');
select pg_temp.confere('nenhum aviso, lembrete ou lista de espera mudou', pg_temp.avisos() = pg_temp.g('avisos_antes'),
  pg_temp.avisos() || ' antes ' || pg_temp.g('avisos_antes'));
select pg_temp.confere('os dias da vitrine e o motivo do dia fechado dos próximos 20 dias ficaram iguais',
  (pg_temp.rodar('anon', null, format(
    $c$select public.dias_abertos('exemplo-a61-teste', jsonb_build_array(jsonb_build_object('servico_id', %s)), null, %L, %L, null, null)$c$,
    pg_temp.g('a_servico'), pg_temp.hoje() + 1, pg_temp.hoje() + 20)) -> 'resultado')::text = pg_temp.g('dias_antes'));


select pg_temp.confere('os salões que já existiam antes do teste ficaram iguais (salão, agendamentos, itens, bloqueios, clientes, comissões, lembretes e espera)',
  pg_temp.marca_de_fora(pg_temp.g('saloes_de_fora')::uuid[]) = pg_temp.g('marca_de_fora'));
select pg_temp.confere('além dos salões que já existiam, só entraram o A e o B do teste',
  (select count(*) from public.salao) = cardinality(pg_temp.g('saloes_de_fora')::uuid[]) + 2);

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
