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
    execute p_comando into v_resultado;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.sem_login(p_comando text) returns jsonb
language plpgsql as $$
begin
  begin
    execute p_comando;
    return jsonb_build_object('ok', true);
  exception when others then
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.dia(p_dow integer) returns date
language sql as $$
  select d::date
  from generate_series(pg_temp.hoje() + 3, pg_temp.hoje() + 9, interval '1 day') d
  where extract(dow from d) = p_dow
$$;

create function pg_temp.momento(p_dia date, p_hora text) returns timestamptz
language sql as $$
  select (p_dia::timestamp at time zone 'America/Sao_Paulo') + p_hora::interval
$$;

create function pg_temp.fechar(p_usuario uuid, p_prof bigint, p_inicio timestamptz, p_fim timestamptz,
  p_categoria text default 'ocupado') returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, format(
    $c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
       values ('00000000-0000-4000-8000-000000000001', %s, %L, %L, 'Fechado pela agenda', %L)
       returning jsonb_build_object('id', id)$c$,
    p_prof, p_inicio, p_fim, p_categoria))
$$;

create function pg_temp.bloquear(p_prof bigint, p_dia date, p_de text, p_ate text, p_categoria text) returns void
language sql as $$
  insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values ('00000000-0000-4000-8000-000000000001', p_prof, pg_temp.momento(p_dia, p_de),
    pg_temp.momento(p_dia, p_ate), 'Texto secreto da equipe', p_categoria)
$$;

create function pg_temp.aceitou(p_resposta jsonb) returns boolean
language sql as $$
  select coalesce((p_resposta ->> 'ok')::boolean, false)
$$;

create function pg_temp.recusou(p_resposta jsonb, p_erro text) returns boolean
language sql as $$
  select not pg_temp.aceitou(p_resposta) and p_resposta ->> 'erro' like '%' || p_erro || '%'
$$;

create function pg_temp.bloqueios_de(p_prof bigint) returns bigint
language sql as $$
  select count(*) from public.bloqueios
  where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = p_prof
    and inicio < pg_temp.momento(pg_temp.dia(3) + 2, '00:00') and fim > pg_temp.momento(pg_temp.dia(3), '00:00')
$$;

create function pg_temp.livres(p_prof text, p_dia date) returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.horarios_livres('salao-exemplo', '[{"servico_id": 1}]', %s, %L)$c$, p_prof, p_dia)) -> 'resultado'
$$;

create function pg_temp.dia_na_vitrine(p_prof text, p_dia date) returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.dias_abertos('salao-exemplo', '[{"servico_id": 1}]', %s, %L, %L)$c$, p_prof, p_dia, p_dia))
    -> 'resultado' -> 0
$$;

create function pg_temp.lotado(p_dia date) returns jsonb
language sql as $$
  select jsonb_build_object('data', p_dia, 'aberto', true, 'tem_horario_livre', false)
$$;

insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000002', 'ana@exemplo.com');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002' where id = 2;

delete from public.bloqueios
where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id in (1, 2)
  and inicio < pg_temp.momento(pg_temp.hoje() + 18, '00:00') and fim > pg_temp.momento(pg_temp.hoje() + 3, '00:00');
update public.agendamentos set status = 'cancelado', forma_recebida = null
where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id in (1, 2) and status <> 'cancelado'
  and inicio < pg_temp.momento(pg_temp.hoje() + 18, '00:00') and fim > pg_temp.momento(pg_temp.hoje() + 3, '00:00');

insert into public.clientes (salao_id, nome, telefone)
values ('00000000-0000-4000-8000-000000000001', 'Cliente Fechar Exemplo', '00900000430')
on conflict do nothing;

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_pagamento, forma_recebida)
select '00000000-0000-4000-8000-000000000001',
  (select id from public.clientes where salao_id = '00000000-0000-4000-8000-000000000001' and telefone = '00900000430'),
  x.prof, pg_temp.momento(pg_temp.dia(3), x.de), pg_temp.momento(pg_temp.dia(3), x.ate),
  x.status, 45, 'salao', x.forma
from (values
  (1, '14:00', '14:30', 'agendado', null),
  (1, '15:30', '16:00', 'agendado', null),
  (1, '09:00', '09:30', 'cancelado', null),
  (1, '10:00', '10:30', 'concluido', 'dinheiro'),
  (1, '11:00', '11:30', 'faltou', null),
  (2, '17:00', '17:30', 'agendado', null)
) x (prof, de, ate, status, forma);

select pg_temp.confere('dono não fecha das 13:30 às 19:00 com clientes às 14:00 e 15:30',
  pg_temp.recusou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3), '13:30'), pg_temp.momento(pg_temp.dia(3), '19:00')), 'tem_agendamento_no_periodo'));
select pg_temp.confere('a recusa não grava nada', pg_temp.bloqueios_de(1) = 0);
select pg_temp.confere('o Novo bloqueio também é recusado por cima de cliente marcado',
  pg_temp.recusou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3), '13:30'), pg_temp.momento(pg_temp.dia(3), '19:00'), 'compromisso'), 'tem_agendamento_no_periodo'));
select pg_temp.confere('profissional também não fecha a própria agenda com cliente marcado',
  pg_temp.recusou(pg_temp.fechar('a0000000-0000-4000-8000-000000000002', 2,
    pg_temp.momento(pg_temp.dia(3), '16:30'), pg_temp.momento(pg_temp.dia(3), '18:00')), 'tem_agendamento_no_periodo'));
select pg_temp.confere('folga de vários dias com cliente marcado é recusada',
  pg_temp.recusou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3), '00:00'), pg_temp.momento(pg_temp.dia(3) + 2, '00:00'), 'folga'), 'tem_agendamento_no_periodo'));
select pg_temp.confere('cancelado, concluído e faltou não contam (09:00 às 12:00)',
  pg_temp.aceitou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3), '09:00'), pg_temp.momento(pg_temp.dia(3), '12:00'))));
select pg_temp.confere('encostar no cliente marcado pode (14:30 às 15:30)',
  pg_temp.aceitou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3), '14:30'), pg_temp.momento(pg_temp.dia(3), '15:30'))));
select pg_temp.confere('cliente de outro profissional não atrapalha (dono fecha a Ana das 13:30 às 16:00)',
  pg_temp.aceitou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 2,
    pg_temp.momento(pg_temp.dia(3), '13:30'), pg_temp.momento(pg_temp.dia(3), '16:00'))));
select pg_temp.confere('atalho passa da meia-noite até 20 horas (Ana das 18:00 às 14:00 do dia seguinte)',
  pg_temp.aceitou(pg_temp.fechar('a0000000-0000-4000-8000-000000000002', 2,
    pg_temp.momento(pg_temp.dia(3), '18:00'), pg_temp.momento(pg_temp.dia(3) + 1, '14:00'))));
select pg_temp.confere('atalho com mais de 20 horas é recusado',
  pg_temp.recusou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3), '20:00'), pg_temp.momento(pg_temp.dia(3) + 1, '16:05')), 'bloqueio_longo_demais'));
select pg_temp.confere('bloqueio normal pode passar de 20 horas (folga da Ana no dia inteiro)',
  pg_temp.aceitou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 2,
    pg_temp.momento(pg_temp.dia(4), '00:00'), pg_temp.momento(pg_temp.dia(4) + 1, '00:00'), 'folga')));
select pg_temp.confere('virar atalho um bloqueio de mais de 20 horas é recusado',
  pg_temp.recusou(pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001', format(
    $c$update public.bloqueios set motivo_para_cliente = 'ocupado'
       where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 2 and inicio = %L
       returning jsonb_build_object('id', id)$c$,
    pg_temp.momento(pg_temp.dia(4), '00:00'))), 'bloqueio_longo_demais'));
select pg_temp.confere('mudar um bloqueio para cima de um cliente marcado é recusado',
  pg_temp.recusou(pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001', format(
    $c$update public.bloqueios set inicio = %L
       where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1 and inicio = %L
       returning jsonb_build_object('id', id)$c$,
    pg_temp.momento(pg_temp.dia(3), '14:00'), pg_temp.momento(pg_temp.dia(3), '14:30'))), 'tem_agendamento_no_periodo'));

insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
values ('00000000-0000-4000-8000-000000000001', 1,
  pg_temp.momento(pg_temp.dia(3), '15:00'), pg_temp.momento(pg_temp.dia(3), '16:30'), 'Bloqueio antigo', 'outro');
select pg_temp.confere('sem login (SQL Editor) passa, como os bloqueios que já existem',
  exists (select 1 from public.bloqueios where motivo = 'Bloqueio antigo' and profissional_id = 1));
select pg_temp.confere('bloqueio antigo por cima de cliente continua, e o texto e a categoria ainda podem mudar',
  pg_temp.aceitou(pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001',
    $c$update public.bloqueios set motivo = 'Bloqueio antigo editado', motivo_para_cliente = 'curso'
       where motivo = 'Bloqueio antigo' returning jsonb_build_object('id', id)$c$)));
select pg_temp.confere('a mudança do bloqueio antigo ficou gravada',
  exists (select 1 from public.bloqueios where motivo = 'Bloqueio antigo editado' and motivo_para_cliente = 'curso'));

select pg_temp.confere('fim antes do início continua recusado',
  not pg_temp.aceitou(pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3) + 1, '18:00'), pg_temp.momento(pg_temp.dia(3) + 1, '17:00'))));
select pg_temp.confere('mais de 365 dias é recusado, também sem login; 365 dias pode',
  pg_temp.recusou(pg_temp.sem_login(format(
    $c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
       values ('00000000-0000-4000-8000-000000000001', 2, %L, %L, 'Longo')$c$,
    pg_temp.momento(pg_temp.dia(3), '00:00'), pg_temp.momento(pg_temp.dia(3), '00:00') + interval '366 days')), 'bloqueio_longo_demais')
  and pg_temp.aceitou(pg_temp.sem_login(format(
    $c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
       values ('00000000-0000-4000-8000-000000000001', 2, %L, %L, 'Longo')$c$,
    pg_temp.momento(pg_temp.dia(3), '00:00'), pg_temp.momento(pg_temp.dia(3), '00:00') + interval '365 days'))));
delete from public.bloqueios where motivo = 'Longo';
select pg_temp.confere('a categoria ocupado entra na lista, e outra palavra continua recusada',
  pg_temp.recusou(pg_temp.sem_login(format(
    $c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
       values ('00000000-0000-4000-8000-000000000001', 1, %L, %L, 'Teste', 'lotado')$c$,
    pg_temp.momento(pg_temp.dia(3) + 1, '20:00'), pg_temp.momento(pg_temp.dia(3) + 1, '21:00'))), 'bloqueios_motivo_para_cliente'));
select pg_temp.confere('profissional continua sem fechar a agenda de outro',
  not pg_temp.aceitou(pg_temp.fechar('a0000000-0000-4000-8000-000000000002', 1,
    pg_temp.momento(pg_temp.dia(3) + 1, '13:00'), pg_temp.momento(pg_temp.dia(3) + 1, '14:00'))));
select pg_temp.confere('visitante continua sem gravar bloqueio',
  not pg_temp.aceitou(pg_temp.rodar('anon', null, format(
    $c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo) values
       ('00000000-0000-4000-8000-000000000001', 1, %L, %L, 'Teste') returning jsonb_build_object('id', id)$c$,
    pg_temp.momento(pg_temp.dia(3) + 1, '13:00'), pg_temp.momento(pg_temp.dia(3) + 1, '14:00')))));
select pg_temp.confere('o erro não traz dados do cliente',
  pg_temp.fechar('a0000000-0000-4000-8000-000000000001', 1,
    pg_temp.momento(pg_temp.dia(3), '13:30'), pg_temp.momento(pg_temp.dia(3), '19:00')) ->> 'erro' = 'tem_agendamento_no_periodo');

select pg_temp.bloquear(1, pg_temp.dia(4), '07:00', '21:00', 'ocupado');
select pg_temp.bloquear(1, pg_temp.dia(5), '07:00', '21:00', 'compromisso');
select pg_temp.bloquear(1, pg_temp.dia(5), '12:00', '14:00', 'ocupado');
select pg_temp.bloquear(1, pg_temp.dia(6), '07:00', '13:00', 'compromisso');
select pg_temp.bloquear(1, pg_temp.dia(6), '13:00', '21:00', 'ocupado');
select pg_temp.bloquear(1, pg_temp.dia(2), '13:30', '19:00', 'ocupado');
select pg_temp.bloquear(2, pg_temp.dia(2), '13:30', '19:00', 'compromisso');
select pg_temp.bloquear(1, pg_temp.dia(3) + 7, '00:00', '20:00', 'ocupado');
select pg_temp.bloquear(1, pg_temp.dia(3) + 7, '20:00', '24:00', 'ocupado');
select pg_temp.bloquear(1, pg_temp.dia(4) + 7, '00:00', '13:00', 'folga');
select pg_temp.bloquear(1, pg_temp.dia(4) + 7, '13:00', '24:00', 'ocupado');

select pg_temp.confere('atalho no expediente todo: Lotado, igual ao dia cheio de clientes',
  pg_temp.dia_na_vitrine('1', pg_temp.dia(4)) = pg_temp.lotado(pg_temp.dia(4)),
  pg_temp.dia_na_vitrine('1', pg_temp.dia(4))::text);
select pg_temp.confere('atalho no expediente todo: sem horários e sem pausa',
  jsonb_array_length(pg_temp.livres('1', pg_temp.dia(4)) -> 'horarios') = 0
  and pg_temp.livres('1', pg_temp.dia(4)) -> 'pausas' = '[]'::jsonb,
  pg_temp.livres('1', pg_temp.dia(4))::text);
select pg_temp.confere('sem preferência: Ana de folga e Roberto com o atalho é Lotado, nunca Fechado',
  pg_temp.dia_na_vitrine('null', pg_temp.dia(4)) = pg_temp.lotado(pg_temp.dia(4)),
  pg_temp.dia_na_vitrine('null', pg_temp.dia(4))::text);
select pg_temp.confere('Ana de folga continua Fechado com o motivo',
  pg_temp.dia_na_vitrine('2', pg_temp.dia(4)) ->> 'motivo' = 'folga',
  pg_temp.dia_na_vitrine('2', pg_temp.dia(4))::text);
select pg_temp.confere('bloqueio normal no expediente todo: Fechado com o motivo, mesmo com um atalho junto',
  pg_temp.dia_na_vitrine('1', pg_temp.dia(5)) ->> 'aberto' = 'false'
  and pg_temp.dia_na_vitrine('1', pg_temp.dia(5)) ->> 'motivo' = 'compromisso',
  pg_temp.dia_na_vitrine('1', pg_temp.dia(5))::text);
select pg_temp.confere('bloqueio normal de parte do dia e atalho no resto: Lotado, sem motivo',
  pg_temp.dia_na_vitrine('1', pg_temp.dia(6)) = pg_temp.lotado(pg_temp.dia(6)),
  pg_temp.dia_na_vitrine('1', pg_temp.dia(6))::text);
select pg_temp.confere('nesse dia a pausa é só a do bloqueio normal, sem o pedaço do atalho',
  jsonb_array_length(pg_temp.livres('1', pg_temp.dia(6)) -> 'horarios') = 0
  and jsonb_array_length(pg_temp.livres('1', pg_temp.dia(6)) -> 'pausas') = 1
  and pg_temp.livres('1', pg_temp.dia(6)) -> 'pausas' -> 0 ->> 'motivo' = 'compromisso'
  and pg_temp.livres('1', pg_temp.dia(6)) -> 'pausas' -> 0 ->> 'inicio' = '09:00',
  pg_temp.livres('1', pg_temp.dia(6)) ->> 'pausas');
select pg_temp.confere('atalho de parte do dia, sobrando horário: horários e nenhuma pausa',
  jsonb_array_length(pg_temp.livres('1', pg_temp.dia(2)) -> 'horarios') > 0
  and pg_temp.livres('1', pg_temp.dia(2)) -> 'pausas' = '[]'::jsonb,
  pg_temp.livres('1', pg_temp.dia(2))::text);
select pg_temp.confere('sem preferência: atalho de um e bloqueio do outro no mesmo período não viram pausa',
  pg_temp.livres('null', pg_temp.dia(2)) -> 'pausas' = '[]'::jsonb,
  pg_temp.livres('null', pg_temp.dia(2)) ->> 'pausas');
select pg_temp.confere('dois atalhos encostados cobrindo as 24 horas: Lotado, nunca Fechado',
  pg_temp.dia_na_vitrine('1', pg_temp.dia(3) + 7) = pg_temp.lotado(pg_temp.dia(3) + 7)
  and pg_temp.livres('1', pg_temp.dia(3) + 7) -> 'pausas' = '[]'::jsonb,
  pg_temp.dia_na_vitrine('1', pg_temp.dia(3) + 7)::text);
select pg_temp.confere('dia_inteiro_bloqueado olha um bloqueio só: dois atalhos encostados não fecham o dia',
  not privado.dia_inteiro_bloqueado('00000000-0000-4000-8000-000000000001', 1, pg_temp.dia(3) + 7)
  and not privado.fechado_para_o_cliente('00000000-0000-4000-8000-000000000001', 1, pg_temp.dia(3) + 7));
select pg_temp.confere('atalho e folga normal que só juntos cobrem o dia: Lotado, sem virar Fechado pela folga',
  pg_temp.dia_na_vitrine('1', pg_temp.dia(4) + 7) = pg_temp.lotado(pg_temp.dia(4) + 7)
  and not privado.fechado_para_o_cliente('00000000-0000-4000-8000-000000000001', 1, pg_temp.dia(4) + 7),
  pg_temp.dia_na_vitrine('1', pg_temp.dia(4) + 7)::text);
select pg_temp.confere('a vitrine nunca recebe ocupado nem o texto da equipe',
  not exists (
    select 1 from (values ('1'), ('2'), ('null')) p (prof),
      (select pg_temp.dia(dow) as d from generate_series(2, 6) dow
       union all select pg_temp.dia(3) + 7 union all select pg_temp.dia(4) + 7) x
    where pg_temp.livres(p.prof, x.d)::text ~ 'ocupado|Fechado pela agenda|secreto'
       or pg_temp.dia_na_vitrine(p.prof, x.d)::text ~ 'ocupado|Fechado pela agenda|secreto'
  ));

select pg_temp.confere('gatilho em bloqueios, função fechada e com search_path vazio',
  exists (select 1 from pg_trigger where tgrelid = 'public.bloqueios'::regclass and tgname = 'conferir_bloqueio' and not tgisinternal)
  and not has_function_privilege('anon', 'privado.conferir_bloqueio()', 'execute')
  and not has_function_privilege('authenticated', 'privado.conferir_bloqueio()', 'execute')
  and (select proconfig @> array['search_path=""'] from pg_proc where oid = 'privado.conferir_bloqueio()'::regprocedure));
select pg_temp.confere('o gatilho pega a mesma tranca do salão que o agendar da vitrine antes de procurar os clientes',
  position('from public.salao s where s.id = new.salao_id for update' in pg_get_functiondef('privado.conferir_bloqueio()'::regprocedure))
    between 1 and position('tem_agendamento_no_periodo' in pg_get_functiondef('privado.conferir_bloqueio()'::regprocedure))
  and position('from public.salao s where s.id = p_salao_id for update' in pg_get_functiondef(
    'privado.conferir_limites_da_vitrine(uuid, text, bytea)'::regprocedure)) > 0);
select pg_temp.confere('as funções do 41 e do 42 continuam fechadas e com search_path vazio',
  (select bool_and(not has_function_privilege('anon', f, 'execute')
     and not has_function_privilege('authenticated', f, 'execute')
     and (select proconfig @> array['search_path=""'] from pg_proc where oid = f))
   from unnest(array[
     'privado.expediente_todo_bloqueado(uuid, bigint, date)'::regprocedure,
     'privado.motivos_do_bloqueio(uuid, bigint, date)'::regprocedure,
     'privado.pausas_do_dia(uuid, bigint[], date, timestamptz)'::regprocedure]) f));

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
