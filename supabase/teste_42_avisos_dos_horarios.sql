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

create function pg_temp.inicio_do_dia(p_dia date) returns timestamptz
language sql as $$
  select p_dia::timestamp at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.bloquear(p_prof bigint, p_dia date, p_de text, p_ate text, p_categoria text)
returns void
language sql as $$
  insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values ('00000000-0000-4000-8000-000000000001', p_prof, pg_temp.inicio_do_dia(p_dia) + p_de::interval,
    pg_temp.inicio_do_dia(p_dia) + p_ate::interval, 'Texto secreto da equipe', p_categoria)
$$;

create function pg_temp.livres(p_prof text, p_dia date, p_remarcar text default 'null', p_codigo text default 'null',
  p_itens text default '[{"servico_id": 1}]')
returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.horarios_livres('salao-exemplo', %L, %s, %L, %s, %s)$c$,
    p_itens, p_prof, p_dia, p_remarcar, p_codigo)) -> 'resultado'
$$;

create function pg_temp.pausa(p_inicio text, p_fim text, p_motivo text, p_desde boolean, p_ate boolean) returns jsonb
language sql as $$
  select jsonb_build_object('inicio', p_inicio, 'fim', p_fim, 'motivo', p_motivo, 'desde_o_inicio', p_desde, 'ate_o_fim', p_ate)
$$;

create function pg_temp.dia_util(p_de date) returns date
language sql as $$
  select min(d)::date from generate_series(p_de, p_de + 6, interval '1 day') d where extract(dow from d) between 2 and 6
$$;

delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001';
update public.agendamentos set status = 'cancelado'
where salao_id = '00000000-0000-4000-8000-000000000001' and profissional_id = 1 and status <> 'cancelado'
  and inicio >= pg_temp.inicio_do_dia(pg_temp.dia(3)) and inicio < pg_temp.inicio_do_dia(pg_temp.dia(3) + 1);

select pg_temp.bloquear(1, pg_temp.dia(3), '13:30', '19:00', 'compromisso');
select pg_temp.bloquear(1, pg_temp.dia(4), '11:00', '15:00', 'curso');
select pg_temp.bloquear(1, pg_temp.dia(5), '07:00', '10:30', 'outro');
select pg_temp.bloquear(1, pg_temp.dia(5), '15:00', '15:45', 'folga');
select pg_temp.bloquear(1, pg_temp.dia(6), '09:00', '10:00', 'folga');
select pg_temp.bloquear(1, pg_temp.dia(6), '10:00', '11:00', 'compromisso');
select pg_temp.bloquear(1, pg_temp.dia(6), '14:00', '15:00', 'feriado');
select pg_temp.bloquear(1, pg_temp.dia(6), '16:00', '17:00', 'curso');
select pg_temp.bloquear(1, pg_temp.dia(6), '18:00', '19:30', 'ferias');
select pg_temp.bloquear(2, pg_temp.dia(3), '15:00', '19:00', 'curso');
select pg_temp.bloquear(2, pg_temp.dia(4), '00:00', '24:00', 'folga');
select pg_temp.bloquear(1, pg_temp.dia_util(pg_temp.hoje() + 92), '13:30', '19:00', 'compromisso');
select pg_temp.bloquear(1, pg_temp.dia_util(pg_temp.hoje() - 9), '13:30', '19:00', 'compromisso');

select pg_temp.confere('bloqueio até o fim do expediente: a partir de, com a categoria',
  pg_temp.livres('1', pg_temp.dia(3)) -> 'pausas' = jsonb_build_array(pg_temp.pausa('13:30', '19:00', 'compromisso', false, true)),
  pg_temp.livres('1', pg_temp.dia(3)) ->> 'pausas');
select pg_temp.confere('bloqueio que passa pelo almoço é um pedaço só',
  pg_temp.livres('1', pg_temp.dia(4)) -> 'pausas' = jsonb_build_array(pg_temp.pausa('11:00', '15:00', 'curso', false, false)),
  pg_temp.livres('1', pg_temp.dia(4)) ->> 'pausas');
select pg_temp.confere('bloqueio que começa antes do expediente é cortado no início; menos de 1 hora não aparece',
  pg_temp.livres('1', pg_temp.dia(5)) -> 'pausas' = jsonb_build_array(pg_temp.pausa('09:00', '10:30', 'outro', true, false)),
  pg_temp.livres('1', pg_temp.dia(5)) ->> 'pausas');
select pg_temp.confere('nunca o horário real do bloqueio fora do expediente',
  pg_temp.livres('1', pg_temp.dia(5))::text not like '%07:00%'
  and pg_temp.livres('1', pg_temp.dia(6))::text not like '%19:30%');
select pg_temp.confere('bloqueios que se encostam se juntam (categorias diferentes viram outro) e no máximo 3',
  pg_temp.livres('1', pg_temp.dia(6)) -> 'pausas' = jsonb_build_array(
    pg_temp.pausa('09:00', '11:00', 'outro', true, false),
    pg_temp.pausa('14:00', '15:00', 'feriado', false, false),
    pg_temp.pausa('16:00', '17:00', 'curso', false, false)),
  pg_temp.livres('1', pg_temp.dia(6)) ->> 'pausas');
select pg_temp.confere('Ana escolhida: vale o bloqueio dela',
  pg_temp.livres('2', pg_temp.dia(3)) -> 'pausas' = jsonb_build_array(pg_temp.pausa('15:00', '19:00', 'curso', false, true)),
  pg_temp.livres('2', pg_temp.dia(3)) ->> 'pausas');
select pg_temp.confere('sem preferência: só o pedaço em que ninguém atende',
  pg_temp.livres('null', pg_temp.dia(3)) -> 'pausas' = jsonb_build_array(pg_temp.pausa('15:00', '19:00', 'outro', false, true)),
  pg_temp.livres('null', pg_temp.dia(3)) ->> 'pausas');
select pg_temp.confere('sem preferência: com a Ana livre, nenhuma pausa',
  pg_temp.livres('null', pg_temp.dia(5)) -> 'pausas' = '[]'::jsonb);
select pg_temp.confere('sem preferência: Ana de folga e Roberto bloqueado viram outro',
  pg_temp.livres('null', pg_temp.dia(4)) -> 'pausas' = jsonb_build_array(pg_temp.pausa('11:00', '15:00', 'outro', false, false)),
  pg_temp.livres('null', pg_temp.dia(4)) ->> 'pausas');
select pg_temp.confere('dia fechado do profissional: nenhuma pausa',
  pg_temp.livres('2', pg_temp.dia(4)) -> 'pausas' = '[]'::jsonb);
select pg_temp.confere('depois do prazo e no passado: nenhuma pausa',
  pg_temp.livres('1', pg_temp.dia_util(pg_temp.hoje() + 92)) -> 'pausas' = '[]'::jsonb
  and pg_temp.livres('1', pg_temp.dia_util(pg_temp.hoje() - 9)) -> 'pausas' = '[]'::jsonb);
select pg_temp.confere('candidatos: só o número (1 com o profissional, 2 sem preferência, 1 quando só um faz o serviço)',
  pg_temp.livres('1', pg_temp.dia(3)) -> 'candidatos' = '1'::jsonb
  and pg_temp.livres('null', pg_temp.dia(3)) -> 'candidatos' = '2'::jsonb
  and pg_temp.livres('null', pg_temp.dia(3), 'null', 'null', '[{"servico_id": 4, "variacao_id": 1}]') -> 'candidatos' = '1'::jsonb);
select pg_temp.confere('um candidato só em sem preferência: a pausa é a dele',
  pg_temp.livres('null', pg_temp.dia(3), 'null', 'null', '[{"servico_id": 4, "variacao_id": 1}]') -> 'pausas'
    = jsonb_build_array(pg_temp.pausa('13:30', '19:00', 'compromisso', false, true)),
  pg_temp.livres('null', pg_temp.dia(3), 'null', 'null', '[{"servico_id": 4, "variacao_id": 1}]') ->> 'pausas');

insert into public.clientes (salao_id, nome, telefone)
values ('00000000-0000-4000-8000-000000000001', 'Cliente Avisos Exemplo', '00900000420')
on conflict do nothing;
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_pagamento, codigo_hash)
select '00000000-0000-4000-8000-000000000001',
  (select id from public.clientes where telefone = '00900000420' and salao_id = '00000000-0000-4000-8000-000000000001'),
  1, pg_temp.inicio_do_dia(pg_temp.dia(3)) + x.de, pg_temp.inicio_do_dia(pg_temp.dia(3)) + x.ate,
  'agendado', 45, 'salao', x.codigo
from (values
  (interval '9 hours', interval '9 hours 30 minutes', extensions.digest('codigo-do-teste-42', 'sha256')),
  (interval '9 hours 30 minutes', interval '12 hours', null),
  (interval '13 hours', interval '13 hours 30 minutes', null)
) x (de, ate, codigo);
insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
select '00000000-0000-4000-8000-000000000001', a.id, 1, 45, 30
from public.agendamentos a where a.codigo_hash = extensions.digest('codigo-do-teste-42', 'sha256');

select pg_temp.confere('dia ocupado por agendamentos: sem horário, com a pausa, e continua aberto',
  jsonb_array_length(pg_temp.livres('1', pg_temp.dia(3)) -> 'horarios') = 0
  and pg_temp.livres('1', pg_temp.dia(3)) -> 'pausas' = jsonb_build_array(pg_temp.pausa('13:30', '19:00', 'compromisso', false, true))
  and (pg_temp.rodar('anon', null, format(
    $c$select public.dias_abertos('salao-exemplo', '[{"servico_id": 1}]', 1, %L, %L)$c$, pg_temp.dia(3), pg_temp.dia(3)))
    -> 'resultado' -> 0) = jsonb_build_object('data', pg_temp.dia(3), 'aberto', true, 'tem_horario_livre', false));
select pg_temp.confere('remarcação: mesma pausa, e o próprio horário volta a aparecer',
  (select r -> 'pausas' = jsonb_build_array(pg_temp.pausa('13:30', '19:00', 'compromisso', false, true))
     and (r -> 'horarios') @> '[{"hora": "09:00"}]'
   from pg_temp.livres('1', pg_temp.dia(3),
     (select a.id::text from public.agendamentos a where a.codigo_hash = extensions.digest('codigo-do-teste-42', 'sha256')),
     quote_literal('codigo-do-teste-42')) r));
select pg_temp.confere('remarcação com código errado é recusada',
  pg_temp.rodar('anon', null, format(
    $c$select public.horarios_livres('salao-exemplo', '[{"servico_id": 1}]', 1, %L, %s, 'outro-codigo')$c$, pg_temp.dia(3),
    (select a.id from public.agendamentos a where a.codigo_hash = extensions.digest('codigo-do-teste-42', 'sha256'))))
    ->> 'erro' like '%nao_encontrado%');
select pg_temp.confere('nada de agendamentos na resposta',
  pg_temp.livres('1', pg_temp.dia(3))::text not like '%00900000420%'
  and pg_temp.livres('1', pg_temp.dia(3))::text not like '%Cliente%'
  and pg_temp.livres('1', pg_temp.dia(3))::text not like '%status%');
select pg_temp.confere('a vitrine nunca recebe o texto do bloqueio',
  not exists (
    select 1 from (values ('1'), ('2'), ('null')) p (prof), generate_series(3, 6) d (dow)
    where pg_temp.livres(p.prof, pg_temp.dia(d.dow))::text like '%secreto%'
  ));
select pg_temp.confere('chaves: antecedencia, candidatos, duracao_min, horarios e pausas; a pausa só com as 5 chaves',
  (select array_agg(k order by k) from jsonb_object_keys(pg_temp.livres('1', pg_temp.dia(6))) k)
    = array['antecedencia', 'candidatos', 'duracao_min', 'horarios', 'pausas']
  and (select bool_and((select array_agg(k order by k) from jsonb_object_keys(p) k)
         = array['ate_o_fim', 'desde_o_inicio', 'fim', 'inicio', 'motivo'])
       from jsonb_array_elements(pg_temp.livres('1', pg_temp.dia(6)) -> 'pausas') p));
select pg_temp.confere('motivo sempre da lista fixa',
  not exists (
    select 1 from (values ('1'), ('2'), ('null')) p (prof), generate_series(3, 6) d (dow),
      jsonb_array_elements(pg_temp.livres(p.prof, pg_temp.dia(d.dow)) -> 'pausas') x
    where x ->> 'motivo' not in ('folga', 'ferias', 'feriado', 'compromisso', 'curso', 'outro')
  ));
insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001' where id = 1;

select pg_temp.confere('a agenda da equipe não muda',
  (select array_agg(k order by k) from jsonb_object_keys(
    pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001', format(
      $c$select public.salao_horarios_livres('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.dia(6))) -> 'resultado') k)
  = array['duracao_min', 'horarios']);

delete from public.horarios_especiais
where salao_id = '00000000-0000-4000-8000-000000000001' and data = pg_temp.hoje();
insert into public.horarios_especiais (salao_id, profissional_id, data, inicio, fim)
values ('00000000-0000-4000-8000-000000000001', 1, pg_temp.hoje(), '00:00', '23:59');

create function pg_temp.antecedencia_esperada(p_minutos integer) returns jsonb
language sql as $$
  with grade as (
    select g from generate_series(pg_temp.inicio_do_dia(pg_temp.hoje()),
      pg_temp.inicio_do_dia(pg_temp.hoje()) + interval '23 hours', interval '30 minutes') g
  )
  select case
    when exists (select 1 from grade where g >= now() and g < now() + make_interval(mins => p_minutos)) then
      jsonb_build_object(
        'a_partir', (select to_char(min(g) at time zone 'America/Sao_Paulo', 'HH24:MI')
                     from grade where g >= now() + make_interval(mins => p_minutos)),
        'minutos', p_minutos)
    else 'null'::jsonb
  end
$$;

update public.salao set antecedencia_minima_minutos = 120 where id = '00000000-0000-4000-8000-000000000001';
select pg_temp.confere('hoje, 2 h: a partir do primeiro horário depois da antecedência',
  pg_temp.livres('1', pg_temp.hoje()) -> 'antecedencia' = pg_temp.antecedencia_esperada(120),
  pg_temp.livres('1', pg_temp.hoje()) ->> 'antecedencia');
select pg_temp.confere('outro dia: sem antecedência',
  pg_temp.livres('1', pg_temp.dia(6)) -> 'antecedencia' = 'null'::jsonb);
update public.salao set antecedencia_minima_minutos = 1440 where id = '00000000-0000-4000-8000-000000000001';
select pg_temp.confere('hoje, 1 dia: esconde o resto do dia (a_partir vazio)',
  pg_temp.livres('1', pg_temp.hoje()) -> 'antecedencia' = pg_temp.antecedencia_esperada(1440),
  pg_temp.livres('1', pg_temp.hoje()) ->> 'antecedencia');
update public.salao set antecedencia_minima_minutos = 0 where id = '00000000-0000-4000-8000-000000000001';
select pg_temp.confere('hoje, sem antecedência: nada',
  pg_temp.livres('1', pg_temp.hoje()) -> 'antecedencia' = 'null'::jsonb);
update public.salao set antecedencia_minima_minutos = 60 where id = '00000000-0000-4000-8000-000000000001';

select pg_temp.confere('funções novas fechadas para anon e authenticated',
  not has_function_privilege('anon', 'privado.pausas_do_dia(uuid, bigint[], date, timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'privado.pausas_do_dia(uuid, bigint[], date, timestamptz)', 'execute')
  and not has_function_privilege('anon', 'privado.antecedencia_de_hoje(uuid, bigint[], date, integer, timestamptz, timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'privado.antecedencia_de_hoje(uuid, bigint[], date, integer, timestamptz, timestamptz)', 'execute'));
select pg_temp.confere('horarios_livres continua aberta para a vitrine e com search_path vazio',
  has_function_privilege('anon', 'public.horarios_livres(text, jsonb, bigint, date, bigint, text)', 'execute')
  and (select proconfig @> array['search_path=""'] from pg_proc where oid = 'public.horarios_livres(text, jsonb, bigint, date, bigint, text)'::regprocedure));

create function pg_temp.tempo_de_30_dias() returns interval
language plpgsql as $$
declare
  v_inicio timestamptz := clock_timestamp();
begin
  perform public.horarios_livres('salao-exemplo', '[{"servico_id": 1}]', null, pg_temp.hoje() + n) from generate_series(0, 29) n;
  return clock_timestamp() - v_inicio;
end;
$$;
select pg_temp.confere('30 dias seguidos em menos de 3 s (menos de 0,1 s por dia)', pg_temp.tempo_de_30_dias() < interval '3 seconds',
  pg_temp.tempo_de_30_dias()::text);

select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
