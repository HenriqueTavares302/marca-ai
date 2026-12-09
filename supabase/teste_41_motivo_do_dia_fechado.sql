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

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.dia(p_dow integer, p_semana integer default 0) returns date
language sql as $$
  select d::date + 7 * p_semana
  from generate_series(pg_temp.hoje() + 3, pg_temp.hoje() + 9, interval '1 day') d
  where extract(dow from d) = p_dow
$$;

create function pg_temp.inicio_do_dia(p_dia date) returns timestamptz
language sql as $$
  select p_dia::timestamp at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.bloquear(p_prof bigint, p_de date, p_ate date, p_categoria text, p_texto text default 'Bloqueio do teste')
returns void
language sql as $$
  insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values ('00000000-0000-4000-8000-000000000001', p_prof, pg_temp.inicio_do_dia(p_de), pg_temp.inicio_do_dia(p_ate + 1),
    p_texto, p_categoria)
$$;

create function pg_temp.bloquear_horas(p_prof bigint, p_dia date, p_de interval, p_ate interval, p_categoria text, p_texto text)
returns void
language sql as $$
  insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values ('00000000-0000-4000-8000-000000000001', p_prof, pg_temp.inicio_do_dia(p_dia) + p_de,
    pg_temp.inicio_do_dia(p_dia) + p_ate, p_texto, p_categoria)
$$;

create function pg_temp.dias(p_prof text, p_de date, p_ate date, p_remarcar text default 'null', p_codigo text default 'null')
returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.dias_abertos('salao-exemplo', '[{"servico_id": 1}]', %s, %L, %L, %s, %s)$c$,
    p_prof, p_de, p_ate, p_remarcar, p_codigo)) -> 'resultado'
$$;

create function pg_temp.um_dia(p_prof text, p_dia date) returns jsonb
language sql as $$
  select pg_temp.dias(p_prof, p_dia, p_dia) -> 0
$$;

create function pg_temp.medir(p_prof text, p_de date, p_ate date) returns numeric
language plpgsql as $$
declare
  v_inicio timestamptz := clock_timestamp();
begin
  perform pg_temp.dias(p_prof, p_de, p_ate);
  return round((extract(epoch from clock_timestamp() - v_inicio) * 1000)::numeric);
end;
$$;

create function pg_temp.vitrine_agenda(p_prof integer, p_inicio timestamptz) returns text
language sql as $$
  select format(
    $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', %s, %L, 'Cliente Exemplo', '00900000411')$c$,
    p_prof, p_inicio)
$$;


update public.profissionais set ativo = (id in (1, 2))
where salao_id = '00000000-0000-4000-8000-000000000001';
update public.servicos set ativo = true where id = 1;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id, preco)
select '00000000-0000-4000-8000-000000000001', p.id, 1, null
from (values (1::bigint), (2::bigint)) p (id)
where not exists (select 1 from public.profissional_servicos x where x.profissional_id = p.id and x.servico_id = 1);
update public.salao set antecedencia_minima_minutos = 60, prazo_para_agendar_dias = 90, fuso_horario = 'America/Sao_Paulo'
where id = '00000000-0000-4000-8000-000000000001';
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and inicio >= now();
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001';
delete from public.horarios_trabalho where salao_id = '00000000-0000-4000-8000-000000000001';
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


select pg_temp.confere('a coluna motivo_para_cliente existe com padrão "outro"',
  (select column_default like '%outro%' and is_nullable = 'NO'
   from information_schema.columns
   where table_schema = 'public' and table_name = 'bloqueios' and column_name = 'motivo_para_cliente'));

insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values ('00000000-0000-4000-8000-000000000001', 1, pg_temp.inicio_do_dia(pg_temp.dia(3, 5)) + interval '10 hours',
  pg_temp.inicio_do_dia(pg_temp.dia(3, 5)) + interval '11 hours', 'Sem categoria');
select pg_temp.confere('bloqueio sem categoria fica como "outro"',
  (select motivo_para_cliente = 'outro' from public.bloqueios where motivo = 'Sem categoria'));
delete from public.bloqueios where motivo = 'Sem categoria';

select pg_temp.recusa('categoria fora da lista é recusada', 'postgres', null,
  format($c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
    values ('00000000-0000-4000-8000-000000000001', 1, %L, %L, 'x', 'doente')$c$,
    pg_temp.inicio_do_dia(pg_temp.dia(3, 5)), pg_temp.inicio_do_dia(pg_temp.dia(3, 5) + 1)),
  'bloqueios_motivo_para_cliente');
select pg_temp.recusa('categoria vazia é recusada', 'postgres', null,
  format($c$insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
    values ('00000000-0000-4000-8000-000000000001', 1, %L, %L, 'x', null)$c$,
    pg_temp.inicio_do_dia(pg_temp.dia(3, 5)), pg_temp.inicio_do_dia(pg_temp.dia(3, 5) + 1)));

insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
select '00000000-0000-4000-8000-000000000001', 1,
  pg_temp.inicio_do_dia(pg_temp.dia(3, 6)) + make_interval(hours => 8 + n),
  pg_temp.inicio_do_dia(pg_temp.dia(3, 6)) + make_interval(hours => 8 + n, mins => 30),
  texto
from (values (1, 'Folga'), (2, ' FÉRIAS '), (3, 'ferias'), (4, 'Feriado'), (5, ' feriado'), (6, 'CURSO'),
  (7, 'Curso '), (8, 'Compromisso'), (9, 'Médico'), (10, 'Curso de barba'), (11, 'Férias')) as v (n, texto);
insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values ('00000000-0000-4000-8000-000000000001', 1, now() - interval '3 days', now() - interval '2 days', 'Feriado');

update public.bloqueios b
set motivo_para_cliente = privado.texto_para_busca(btrim(b.motivo))
where privado.texto_para_busca(btrim(b.motivo)) in ('folga', 'ferias', 'feriado', 'compromisso', 'curso');

select pg_temp.confere('bloqueios que já existem ganham a categoria pelo texto da equipe (com feriado e curso)',
  (select jsonb_object_agg(motivo, motivo_para_cliente order by motivo) from public.bloqueios
   where salao_id = '00000000-0000-4000-8000-000000000001' and fim > now())
  = '{"Folga": "folga", " FÉRIAS ": "ferias", "ferias": "ferias", "Feriado": "feriado", " feriado": "feriado",
      "CURSO": "curso", "Curso ": "curso", "Compromisso": "compromisso", "Médico": "outro", "Curso de barba": "outro", "Férias": "ferias"}',
  (select jsonb_object_agg(motivo, motivo_para_cliente) from public.bloqueios
   where salao_id = '00000000-0000-4000-8000-000000000001')::text);
select pg_temp.confere('bloqueio que já terminou também ganha a categoria',
  (select motivo_para_cliente = 'feriado' from public.bloqueios
   where salao_id = '00000000-0000-4000-8000-000000000001' and fim < now()));
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001';


select pg_temp.confere('domingo, ninguém trabalha na semana: "qualquer" fecha com sem_expediente',
  pg_temp.um_dia('null', pg_temp.dia(0)) - 'data' = '{"aberto": false, "tem_horario_livre": false, "motivo": "sem_expediente"}',
  (pg_temp.um_dia('null', pg_temp.dia(0)))::text);
select pg_temp.confere('domingo com o Roberto escolhido: sem_expediente e ninguém mais atende',
  pg_temp.um_dia('1', pg_temp.dia(0)) - 'data'
    = '{"aberto": false, "tem_horario_livre": false, "motivo": "sem_expediente", "outros_atendem": false}',
  (pg_temp.um_dia('1', pg_temp.dia(0)))::text);

select pg_temp.confere('segunda com a Ana escolhida: ela não atende e o Roberto tem horário',
  pg_temp.um_dia('2', pg_temp.dia(1)) - 'data'
    = '{"aberto": false, "tem_horario_livre": false, "motivo": "profissional_sem_expediente", "outros_atendem": true}',
  (pg_temp.um_dia('2', pg_temp.dia(1)))::text);
select pg_temp.confere('segunda com "qualquer": aberta, sem motivo',
  pg_temp.um_dia('null', pg_temp.dia(1)) - 'data' = '{"aberto": true, "tem_horario_livre": true}',
  (pg_temp.um_dia('null', pg_temp.dia(1)))::text);

select pg_temp.bloquear(1, pg_temp.dia(3), pg_temp.dia(3), 'folga', 'Texto secreto da equipe');
select pg_temp.confere('folga do Roberto com ele escolhido: folga e a Ana atende',
  pg_temp.um_dia('1', pg_temp.dia(3)) - 'data'
    = '{"aberto": false, "tem_horario_livre": false, "motivo": "folga", "outros_atendem": true}',
  (pg_temp.um_dia('1', pg_temp.dia(3)))::text);
select pg_temp.confere('folga só do Roberto não fecha o dia em "qualquer"',
  pg_temp.um_dia('null', pg_temp.dia(3)) - 'data' = '{"aberto": true, "tem_horario_livre": true}',
  (pg_temp.um_dia('null', pg_temp.dia(3)))::text);

select pg_temp.bloquear(1, pg_temp.dia(4), pg_temp.dia(4), 'ferias');
select pg_temp.bloquear(2, pg_temp.dia(4), pg_temp.dia(4), 'ferias');
select pg_temp.confere('os dois de férias: "qualquer" fecha com férias',
  pg_temp.um_dia('null', pg_temp.dia(4)) - 'data' = '{"aberto": false, "tem_horario_livre": false, "motivo": "ferias"}',
  (pg_temp.um_dia('null', pg_temp.dia(4)))::text);
select pg_temp.confere('os dois de férias: com a Ana escolhida, ninguém mais atende',
  (pg_temp.um_dia('2', pg_temp.dia(4)) ->> 'outros_atendem')::boolean = false);

select pg_temp.bloquear(1, pg_temp.dia(5), pg_temp.dia(5), 'feriado');
select pg_temp.bloquear(2, pg_temp.dia(5), pg_temp.dia(5), 'curso');
select pg_temp.confere('motivos diferentes no mesmo dia: "qualquer" fica como outro',
  pg_temp.um_dia('null', pg_temp.dia(5)) ->> 'motivo' = 'outro');
select pg_temp.confere('motivos diferentes: cada profissional escolhido mostra o seu',
  pg_temp.um_dia('1', pg_temp.dia(5)) ->> 'motivo' = 'feriado' and pg_temp.um_dia('2', pg_temp.dia(5)) ->> 'motivo' = 'curso');

select pg_temp.bloquear(1, pg_temp.dia(2, 1), pg_temp.dia(2, 1), 'compromisso');
select pg_temp.bloquear(2, pg_temp.dia(2, 1), pg_temp.dia(2, 1), 'compromisso');
select pg_temp.confere('compromisso passa como compromisso',
  pg_temp.um_dia('null', pg_temp.dia(2, 1)) ->> 'motivo' = 'compromisso');

select pg_temp.bloquear(1, pg_temp.dia(3, 1), pg_temp.dia(3, 1), 'folga');
select pg_temp.bloquear(1, pg_temp.dia(3, 1), pg_temp.dia(3, 1), 'curso');
select pg_temp.confere('dois bloqueios de dia inteiro com motivos diferentes no mesmo profissional: outro',
  pg_temp.um_dia('1', pg_temp.dia(3, 1)) ->> 'motivo' = 'outro');

select pg_temp.bloquear_horas(1, pg_temp.dia(4, 1), interval '9 hours', interval '12 hours', 'feriado', 'Algumas horas');
select pg_temp.confere('bloqueio de algumas horas não fecha o dia nem manda motivo',
  pg_temp.um_dia('1', pg_temp.dia(4, 1)) - 'data' = '{"aberto": true, "tem_horario_livre": true}',
  (pg_temp.um_dia('1', pg_temp.dia(4, 1)))::text);

select pg_temp.bloquear_horas(1, pg_temp.dia(5, 1), interval '8 hours', interval '20 hours', 'ferias', 'O expediente todo');
select pg_temp.confere('bloqueio do expediente todo, mas não do dia inteiro: fechado com o motivo dele',
  pg_temp.um_dia('1', pg_temp.dia(5, 1)) - 'data'
    = '{"aberto": false, "tem_horario_livre": false, "motivo": "ferias", "outros_atendem": true}',
  (pg_temp.um_dia('1', pg_temp.dia(5, 1)))::text);
select pg_temp.confere('expediente todo bloqueado só do Roberto não fecha o dia em "qualquer"',
  pg_temp.um_dia('null', pg_temp.dia(5, 1)) - 'data' = '{"aberto": true, "tem_horario_livre": true}',
  (pg_temp.um_dia('null', pg_temp.dia(5, 1)))::text);

select pg_temp.bloquear_horas(1, pg_temp.dia(6, 1), interval '9 hours', interval '12 hours', 'compromisso', 'Manhã');
select pg_temp.bloquear_horas(1, pg_temp.dia(6, 1), interval '13 hours', interval '19 hours', 'compromisso', 'Tarde');
select pg_temp.confere('dois bloqueios que juntos cobrem os dois turnos fecham o dia com o motivo deles',
  pg_temp.um_dia('1', pg_temp.dia(6, 1)) - 'data'
    = '{"aberto": false, "tem_horario_livre": false, "motivo": "compromisso", "outros_atendem": true}',
  (pg_temp.um_dia('1', pg_temp.dia(6, 1)))::text);

select pg_temp.bloquear_horas(1, pg_temp.dia(2, 3), interval '9 hours', interval '12 hours', 'curso', 'Só a manhã');
select pg_temp.confere('bloqueio de um turno só (a tarde continua): aberto, sem motivo',
  pg_temp.um_dia('1', pg_temp.dia(2, 3)) - 'data' = '{"aberto": true, "tem_horario_livre": true}',
  (pg_temp.um_dia('1', pg_temp.dia(2, 3)))::text);

insert into public.clientes (salao_id, nome, telefone)
values ('00000000-0000-4000-8000-000000000001', 'Cliente Cheio Exemplo', '00900000410')
on conflict do nothing;
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_pagamento)
select '00000000-0000-4000-8000-000000000001',
  (select id from public.clientes where telefone = '00900000410' and salao_id = '00000000-0000-4000-8000-000000000001'),
  2, pg_temp.inicio_do_dia(pg_temp.dia(6, 1)) + t.inicio, pg_temp.inicio_do_dia(pg_temp.dia(6, 1)) + t.fim, 'agendado', 45, 'salao'
from (values (interval '9 hours', interval '12 hours'), (interval '13 hours', interval '19 hours')) t (inicio, fim);
select pg_temp.confere('dia cheio da Ana por agendamentos: só aberto e sem horário, sem motivo nem contagem',
  pg_temp.um_dia('2', pg_temp.dia(6, 1)) - 'data' = '{"aberto": true, "tem_horario_livre": false}',
  (pg_temp.um_dia('2', pg_temp.dia(6, 1)))::text);
select pg_temp.confere('Roberto com o expediente bloqueado e a Ana cheia: "qualquer" mostra dia cheio, não fechado',
  pg_temp.um_dia('null', pg_temp.dia(6, 1)) - 'data' = '{"aberto": true, "tem_horario_livre": false}',
  (pg_temp.um_dia('null', pg_temp.dia(6, 1)))::text);
select pg_temp.confere('com o Roberto escolhido nesse dia, outros_atendem é falso (a Ana está cheia)',
  (pg_temp.um_dia('1', pg_temp.dia(6, 1)) ->> 'outros_atendem')::boolean = false);

select pg_temp.bloquear(1, pg_temp.dia(2, 2), pg_temp.dia(2, 2) + 2, 'ferias');
select pg_temp.confere('o fim gravado do dia inteiro é a meia-noite depois do último dia (como a tela grava)',
  (select b.fim = pg_temp.inicio_do_dia(pg_temp.dia(2, 2) + 3)
   from public.bloqueios b where b.profissional_id = 1 and b.inicio = pg_temp.inicio_do_dia(pg_temp.dia(2, 2))));
select pg_temp.confere('férias de 3 dias: os 3 dias fechados com férias',
  (select count(*) = 3 and bool_and(d ->> 'motivo' = 'ferias' and not (d ->> 'aberto')::boolean)
   from jsonb_array_elements(pg_temp.dias('1', pg_temp.dia(2, 2), pg_temp.dia(2, 2) + 2)) d));
select pg_temp.confere('o último dia das férias dá férias',
  pg_temp.um_dia('1', pg_temp.dia(2, 2) + 2) - 'data'
    = '{"aberto": false, "tem_horario_livre": false, "motivo": "ferias", "outros_atendem": true}',
  (pg_temp.um_dia('1', pg_temp.dia(2, 2) + 2))::text);
select pg_temp.confere('o dia seguinte às férias volta a abrir',
  pg_temp.um_dia('1', pg_temp.dia(2, 2) + 3) - 'data' = '{"aberto": true, "tem_horario_livre": true}',
  (pg_temp.um_dia('1', pg_temp.dia(2, 2) + 3))::text);

insert into public.horarios_especiais (salao_id, profissional_id, data, inicio, fim)
values ('00000000-0000-4000-8000-000000000001', 1, pg_temp.dia(0, 2), '09:00', '12:00');
select pg_temp.confere('sem_expediente olha só a semana fixa, nunca o horário especial',
  privado.motivo_do_dia_fechado('00000000-0000-4000-8000-000000000001', array[1, 2]::bigint[], pg_temp.dia(0, 2)) = 'sem_expediente');
select pg_temp.confere('domingo com horário especial do Roberto abre',
  pg_temp.um_dia('null', pg_temp.dia(0, 2)) - 'data' = '{"aberto": true, "tem_horario_livre": true}',
  (pg_temp.um_dia('null', pg_temp.dia(0, 2)))::text);
select pg_temp.bloquear(1, pg_temp.dia(0, 2), pg_temp.dia(0, 2), 'folga');
select pg_temp.confere('domingo com horário especial e folga: folga, não sem_expediente',
  pg_temp.um_dia('null', pg_temp.dia(0, 2)) - 'data' = '{"aberto": false, "tem_horario_livre": false, "motivo": "folga"}',
  (pg_temp.um_dia('null', pg_temp.dia(0, 2)))::text);

insert into public.horarios_especiais (salao_id, profissional_id, data, inicio, fim)
values
  ('00000000-0000-4000-8000-000000000001', 1, pg_temp.dia(3, 3), '09:00', '10:00'),
  ('00000000-0000-4000-8000-000000000001', 2, pg_temp.dia(3, 3), '09:00', '10:00');
select pg_temp.confere('quarta (o salão abre às quartas) fechada pelo horário especial: outro, nunca sem_expediente',
  privado.motivo_do_dia_fechado('00000000-0000-4000-8000-000000000001', array[1, 2]::bigint[], pg_temp.dia(3, 3)) = 'outro'
  and privado.motivo_do_dia_fechado('00000000-0000-4000-8000-000000000001', array[2]::bigint[], pg_temp.dia(3, 3)) = 'outro');
select pg_temp.bloquear_horas(1, pg_temp.dia(3, 3), interval '9 hours', interval '10 hours', 'outro', 'Especial bloqueado');
select pg_temp.bloquear_horas(2, pg_temp.dia(3, 3), interval '9 hours', interval '10 hours', 'outro', 'Especial bloqueado');
select pg_temp.confere('quarta com o horário especial todo bloqueado: fechada como outro',
  pg_temp.um_dia('null', pg_temp.dia(3, 3)) - 'data' = '{"aberto": false, "tem_horario_livre": false, "motivo": "outro"}',
  (pg_temp.um_dia('null', pg_temp.dia(3, 3)))::text);
select pg_temp.confere('a semana fixa decide sem_expediente: segunda e domingo continuam pela semana',
  privado.motivo_do_dia_fechado('00000000-0000-4000-8000-000000000001', array[1, 2]::bigint[], pg_temp.dia(0)) = 'sem_expediente'
  and privado.motivo_do_dia_fechado('00000000-0000-4000-8000-000000000001', array[2]::bigint[], pg_temp.dia(1)) = 'profissional_sem_expediente');

select pg_temp.confere('os bloqueios de dia inteiro do motivo seguem o dia_inteiro_bloqueado',
  not exists (
    select 1
    from (values (1::bigint), (2::bigint)) p (id),
      generate_series(pg_temp.hoje(), pg_temp.hoje() + 30, interval '1 day') g (dia)
    where not privado.expediente_todo_bloqueado('00000000-0000-4000-8000-000000000001', p.id, g.dia::date)
      and exists (select 1 from privado.turnos_do_dia('00000000-0000-4000-8000-000000000001', p.id, g.dia::date))
      and privado.dia_inteiro_bloqueado('00000000-0000-4000-8000-000000000001', p.id, g.dia::date)
        is distinct from exists (select 1 from privado.motivos_do_bloqueio('00000000-0000-4000-8000-000000000001', p.id, g.dia::date))
  ));


select pg_temp.recusa('a vitrine continua recusando agendar no dia de folga', 'service_role', null,
  pg_temp.vitrine_agenda(1, pg_temp.inicio_do_dia(pg_temp.dia(3)) + interval '10 hours'), 'horario_bloqueado');
select pg_temp.recusa('a vitrine continua recusando agendar no último dia das férias', 'service_role', null,
  pg_temp.vitrine_agenda(1, pg_temp.inicio_do_dia(pg_temp.dia(2, 2) + 2) + interval '10 hours'), 'horario_bloqueado');
select pg_temp.recusa('a vitrine continua recusando agendar no dia com o expediente todo bloqueado', 'service_role', null,
  pg_temp.vitrine_agenda(1, pg_temp.inicio_do_dia(pg_temp.dia(5, 1)) + interval '10 hours'), 'horario_bloqueado');
select pg_temp.recusa('a vitrine continua recusando agendar no dia sem expediente', 'service_role', null,
  pg_temp.vitrine_agenda(1, pg_temp.inicio_do_dia(pg_temp.dia(0)) + interval '10 hours'), 'fora_do_expediente');
select pg_temp.recusa('a vitrine continua recusando agendar com a Ana na segunda', 'service_role', null,
  pg_temp.vitrine_agenda(2, pg_temp.inicio_do_dia(pg_temp.dia(1)) + interval '10 hours'), 'fora_do_expediente');
select pg_temp.recusa('"qualquer" no dia dos dois de férias também é recusado', 'service_role', null,
  replace(pg_temp.vitrine_agenda(1, pg_temp.inicio_do_dia(pg_temp.dia(4)) + interval '10 hours'), ', 1, ', ', null, '));


select pg_temp.confere('fora do prazo do salão: fechado sem motivo',
  (select bool_and(not (d ? 'motivo') and not (d ? 'outros_atendem'))
   from jsonb_array_elements(pg_temp.dias('1', pg_temp.hoje() + 91, pg_temp.hoje() + 100)) d));

select pg_temp.confere('cada dia só traz data, aberto, tem_horario_livre, motivo e outros_atendem',
  not exists (
    select 1
    from (values ('1'), ('2'), ('null')) p (prof),
      jsonb_array_elements(pg_temp.dias(p.prof, pg_temp.hoje(), pg_temp.hoje() + 30)) d,
      jsonb_object_keys(d) k
    where k not in ('data', 'aberto', 'tem_horario_livre', 'motivo', 'outros_atendem')
  ));
select pg_temp.confere('motivo só aparece em dia fechado',
  not exists (
    select 1
    from (values ('1'), ('2'), ('null')) p (prof),
      jsonb_array_elements(pg_temp.dias(p.prof, pg_temp.hoje(), pg_temp.hoje() + 30)) d
    where (d ->> 'aberto')::boolean and (d ? 'motivo' or d ? 'outros_atendem')
  ));
select pg_temp.confere('motivo sempre da lista fixa',
  not exists (
    select 1
    from (values ('1'), ('2'), ('null')) p (prof),
      jsonb_array_elements(pg_temp.dias(p.prof, pg_temp.hoje(), pg_temp.hoje() + 30)) d
    where d ? 'motivo' and d ->> 'motivo' not in
      ('folga', 'ferias', 'feriado', 'compromisso', 'curso', 'outro', 'sem_expediente', 'profissional_sem_expediente')
  ));
select pg_temp.confere('a vitrine nunca recebe o texto do bloqueio',
  pg_temp.dias('1', pg_temp.hoje(), pg_temp.hoje() + 30)::text not like '%secreto%'
  and pg_temp.dias('null', pg_temp.hoje(), pg_temp.hoje() + 30)::text not like '%secreto%');
select pg_temp.confere('"qualquer" nunca traz outros_atendem',
  not exists (
    select 1 from jsonb_array_elements(pg_temp.dias('null', pg_temp.hoje(), pg_temp.hoje() + 30)) d where d ? 'outros_atendem'
  ));
select pg_temp.confere('igual ao montar_dias, menos o dia com o expediente todo bloqueado, que passa a fechado',
  not exists (
    select 1
    from (values (1::bigint), (2::bigint), (null::bigint)) p (id),
      jsonb_array_elements(pg_temp.dias(coalesce(p.id::text, 'null'), pg_temp.hoje(), pg_temp.hoje() + 30)) with ordinality n (d, i)
      join jsonb_array_elements(privado.montar_dias(
        '00000000-0000-4000-8000-000000000001', p.id, '[{"servico_id": 1}]', pg_temp.hoje(), pg_temp.hoje() + 30, null, null,
        now() + interval '60 minutes', now() + interval '90 days')) with ordinality m (d, i) on m.i = n.i
    where n.d -> 'data' is distinct from m.d -> 'data'
      or n.d -> 'tem_horario_livre' is distinct from m.d -> 'tem_horario_livre'
      or (n.d -> 'aberto' is distinct from m.d -> 'aberto' and not (
        (m.d ->> 'aberto')::boolean and not (m.d ->> 'tem_horario_livre')::boolean and n.d ? 'motivo'
        and not exists (
          select 1
          from privado.candidatos('00000000-0000-4000-8000-000000000001', p.id, '[{"servico_id": 1}]') c
          where not privado.fechado_para_o_cliente('00000000-0000-4000-8000-000000000001', c.profissional_id, (n.d ->> 'data')::date)
        )
      ))
  ));

insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_pagamento, codigo_hash)
select '00000000-0000-4000-8000-000000000001',
  (select id from public.clientes where telefone = '00900000410' and salao_id = '00000000-0000-4000-8000-000000000001'),
  1, pg_temp.inicio_do_dia(pg_temp.dia(2)) + interval '10 hours', pg_temp.inicio_do_dia(pg_temp.dia(2)) + interval '10 hours 30 minutes',
  'agendado', 45, 'salao', extensions.digest('codigo-do-teste-41', 'sha256');
insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
select '00000000-0000-4000-8000-000000000001', a.id, 1, 45, 30
from public.agendamentos a where a.codigo_hash = extensions.digest('codigo-do-teste-41', 'sha256');
select pg_temp.confere('remarcação traz o motivo, mas nunca outros_atendem',
  (select bool_or(d ? 'motivo') and not bool_or(d ? 'outros_atendem')
   from jsonb_array_elements(pg_temp.dias('1', pg_temp.hoje(), pg_temp.hoje() + 30,
      (select a.id::text from public.agendamentos a where a.codigo_hash = extensions.digest('codigo-do-teste-41', 'sha256')),
      quote_literal('codigo-do-teste-41'))) d));

select pg_temp.confere('o balcão (montar_dias) não mudou: nenhum dia com motivo',
  not exists (
    select 1
    from jsonb_array_elements(privado.montar_dias(
      '00000000-0000-4000-8000-000000000001', null, '[{"servico_id": 1}]', pg_temp.hoje(), pg_temp.hoje() + 30, null, null,
      now(), now() + interval '1 year')) d
    where d ? 'motivo'
  ));


select pg_temp.bloquear(1, pg_temp.hoje() + 40, pg_temp.hoje() + 69, 'ferias');
select pg_temp.confere('férias de 30 dias com o Roberto escolhido: o mês inteiro fechado com férias',
  (select count(*) = 30 and bool_and(d ->> 'motivo' = 'ferias')
   from jsonb_array_elements(pg_temp.dias('1', pg_temp.hoje() + 40, pg_temp.hoje() + 70)) d
   where (d ->> 'data')::date <= pg_temp.hoje() + 69));
select pg_temp.confere('tempo do dias_abertos com 30 dias de férias e o mês na tela, abaixo de 1 s: '
    || greatest(pg_temp.medir('1', pg_temp.hoje() + 40, pg_temp.hoje() + 70), pg_temp.medir('1', pg_temp.hoje() + 40, pg_temp.hoje() + 70)) || ' ms',
  greatest(pg_temp.medir('1', pg_temp.hoje() + 40, pg_temp.hoje() + 70), pg_temp.medir('1', pg_temp.hoje() + 40, pg_temp.hoje() + 70)) < 1000);
select pg_temp.confere('tempo do mês de hoje com "qualquer", abaixo de 1 s: ' || pg_temp.medir('null', pg_temp.hoje(), pg_temp.hoje() + 30) || ' ms',
  pg_temp.medir('null', pg_temp.hoje(), pg_temp.hoje() + 30) < 1000);


select pg_temp.confere('anon continua podendo chamar dias_abertos',
  has_function_privilege('anon', 'public.dias_abertos(text, jsonb, bigint, date, date, bigint, text)', 'execute'));
select pg_temp.confere('as funções novas não são liberadas para ninguém da API',
  not exists (
    select 1
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace,
      (values ('anon'), ('authenticated')) r (papel)
    where n.nspname = 'privado'
      and p.proname in ('expediente_todo_bloqueado', 'fechado_para_o_cliente', 'motivos_do_bloqueio', 'motivo_do_dia_fechado', 'outros_atendem')
      and has_function_privilege(r.papel, p.oid, 'execute')
  )
  and (select count(*) = 5 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
       where n.nspname = 'privado'
         and p.proname in ('expediente_todo_bloqueado', 'fechado_para_o_cliente', 'motivos_do_bloqueio', 'motivo_do_dia_fechado', 'outros_atendem')));
select pg_temp.confere('as funções novas e a trocada continuam com search_path vazio',
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname, p.proname) in (('privado', 'expediente_todo_bloqueado'), ('privado', 'fechado_para_o_cliente'),
        ('privado', 'motivos_do_bloqueio'), ('privado', 'motivo_do_dia_fechado'), ('privado', 'outros_atendem'),
        ('public', 'dias_abertos'))
      and not coalesce(p.proconfig @> array['search_path=""'], false)
  ));
select pg_temp.confere('a vitrine continua sem bloqueios',
  (pg_temp.rodar('anon', null, $c$select public.vitrine('salao-exemplo')$c$) -> 'resultado')::text not like '%motivo%');
select pg_temp.confere('anon continua sem ler a tabela de bloqueios',
  not has_table_privilege('anon', 'public.bloqueios', 'select'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
