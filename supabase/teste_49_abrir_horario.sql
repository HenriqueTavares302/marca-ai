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
    set constraints public.avisar_equipe immediate;
    set constraints public.avisar_equipe deferred;
    reset role;
    perform set_config('request.jwt.claims', '', true);
    return jsonb_build_object('ok', true, 'resultado', v_resultado);
  exception when others then
    return jsonb_build_object('ok', false, 'erro', sqlerrm);
  end;
end;
$$;

create function pg_temp.aceitou(p_resposta jsonb) returns boolean
language sql as $$
  select coalesce((p_resposta ->> 'ok')::boolean, false)
$$;

create function pg_temp.recusou(p_resposta jsonb, p_erro text) returns boolean
language sql as $$
  select not pg_temp.aceitou(p_resposta) and p_resposta ->> 'erro' like '%' || p_erro || '%'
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

create function pg_temp.dono() returns uuid language sql as $$ select 'a0000000-0000-4000-8000-000000000491'::uuid $$;
create function pg_temp.ana() returns uuid language sql as $$ select 'a0000000-0000-4000-8000-000000000492'::uuid $$;

create function pg_temp.abrir(p_usuario uuid, p_prof bigint, p_dia date, p_inicio text, p_duracao integer) returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, format(
    $c$select public.abrir_horario(%s, %L, %L, %s)$c$, p_prof, p_dia, p_inicio, p_duracao))
$$;

create function pg_temp.fechar(p_usuario uuid, p_id bigint) returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', p_usuario, format($c$select public.fechar_horario_aberto(%s)$c$, p_id))
$$;

create function pg_temp.id_do(p_resposta jsonb) returns bigint
language sql as $$
  select (p_resposta -> 'resultado' ->> 'id')::bigint
$$;

create function pg_temp.turnos(p_prof bigint, p_dia date) returns text
language sql as $$
  select coalesce(string_agg(to_char(t.inicio, 'HH24:MI') || '-' || case when t.fim = time '24:00' then '24:00' else to_char(t.fim, 'HH24:MI') end, ',' order by t.inicio), '')
  from privado.turnos_do_dia('00000000-0000-4000-8000-000000000001', p_prof, p_dia) t
$$;

create function pg_temp.turnos_do_12(p_salao_id uuid, p_profissional_id bigint, p_dia date)
returns table (inicio time, fim time)
language sql stable as $$
  select e.inicio, e.fim
  from public.horarios_especiais e
  where e.salao_id = p_salao_id and e.profissional_id = p_profissional_id and e.data = p_dia
  union all
  select h.inicio, h.fim
  from public.horarios_trabalho h
  where h.salao_id = p_salao_id and h.profissional_id = p_profissional_id
    and h.dia_semana = extract(dow from p_dia)
    and not exists (
      select 1 from public.horarios_especiais e
      where e.salao_id = p_salao_id and e.profissional_id = p_profissional_id and e.data = p_dia
    )
$$;

create function pg_temp.livres(p_prof text, p_dia date) returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.horarios_livres('salao-exemplo', '[{"servico_id": 1}]', %s, %L)$c$, p_prof, p_dia)) -> 'resultado'
$$;

create function pg_temp.horas(p_resposta jsonb) returns text
language sql as $$
  select coalesce(string_agg(h ->> 'hora', ',' order by h ->> 'hora'), '')
  from jsonb_array_elements(coalesce(p_resposta -> 'horarios', '[]'::jsonb)) h
$$;

create function pg_temp.dia_na_vitrine(p_prof text, p_dia date) returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.dias_abertos('salao-exemplo', '[{"servico_id": 1}]', %s, %L, %L)$c$, p_prof, p_dia, p_dia))
    -> 'resultado' -> 0
$$;

create function pg_temp.agendar(p_prof text, p_inicio timestamptz, p_telefone text) returns jsonb
language sql as $$
  select pg_temp.rodar('service_role', null, format(
    $c$select public.criar_agendamento('salao-exemplo', '[{"servico_id": 1}]', %s, %L, 'Cliente Abrir Exemplo', %L)$c$,
    p_prof, p_inicio, p_telefone))
$$;

create function pg_temp.bloquear(p_prof bigint, p_dia date, p_de text, p_ate text, p_motivo text, p_categoria text) returns void
language sql as $$
  insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
  values ('00000000-0000-4000-8000-000000000001', p_prof, pg_temp.momento(p_dia, p_de),
    pg_temp.momento(p_dia, p_ate), p_motivo, p_categoria)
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


insert into auth.users (id, email) values
  (pg_temp.dono(), 'dono49@exemplo.com'),
  (pg_temp.ana(), 'ana49@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000493', 'cliente49@exemplo.com');
update public.profissionais set user_id = null where user_id is not null and id in (1, 2);
update public.profissionais set user_id = pg_temp.dono() where id = 1;
update public.profissionais set user_id = pg_temp.ana() where id = 2;
update public.profissionais set ativo = (id in (1, 2))
where salao_id = '00000000-0000-4000-8000-000000000001';
update public.servicos set ativo = true where id = 1;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id, preco)
select '00000000-0000-4000-8000-000000000001', p.id, 1, null
from (values (1::bigint), (2::bigint)) p (id)
where not exists (select 1 from public.profissional_servicos x where x.profissional_id = p.id and x.servico_id = 1);
update public.salao set intervalo_minutos = 30, antecedencia_minima_minutos = 60, prazo_para_agendar_dias = 90,
  fuso_horario = 'America/Sao_Paulo', limite_de_agendamentos_futuros = null
where id = '00000000-0000-4000-8000-000000000001';
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and inicio >= now() - interval '2 days';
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
delete from privado.envios_da_vitrine;
insert into public.profissionais (salao_id, nome, papel, ativo)
values ('00000000-0000-4000-8000-000000000001', 'Profissional Desativado Exemplo', 'profissional', false);


select pg_temp.confere('--- ESTRUTURA E PERMISSÕES', true);

select pg_temp.confere('a tabela horarios_abertos existe com RLS ligado',
  (select relrowsecurity from pg_class where oid = 'public.horarios_abertos'::regclass));
select pg_temp.confere('a equipe só lê a tabela; o visitante nada',
  has_table_privilege('authenticated', 'public.horarios_abertos', 'select')
  and not has_table_privilege('authenticated', 'public.horarios_abertos', 'insert')
  and not has_table_privilege('authenticated', 'public.horarios_abertos', 'update')
  and not has_table_privilege('authenticated', 'public.horarios_abertos', 'delete')
  and not has_table_privilege('anon', 'public.horarios_abertos', 'select, insert, update, delete'));
select pg_temp.confere('só uma política, de leitura',
  (select string_agg(cmd, ',') from pg_policies where schemaname = 'public' and tablename = 'horarios_abertos') = 'SELECT');
select pg_temp.confere('o gatilho de tempo real avisa "horarios"',
  exists (select 1 from pg_trigger t where t.tgrelid = 'public.horarios_abertos'::regclass and t.tgname = 'avisar_mudanca'
    and not t.tgisinternal and position('horarios' in encode(t.tgargs, 'escape')) > 0));
select pg_temp.confere('a tabela recusa fim antes do início, passar de 12 h e horário fora de 5 em 5 minutos',
  not pg_temp.aceitou(pg_temp.rodar('postgres', null, $c$insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim)
    values ('00000000-0000-4000-8000-000000000001', 1, current_date + 5, '10:00', '09:00') returning jsonb_build_object('id', id)$c$))
  and not pg_temp.aceitou(pg_temp.rodar('postgres', null, $c$insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim)
    values ('00000000-0000-4000-8000-000000000001', 1, current_date + 5, '06:00', '18:05') returning jsonb_build_object('id', id)$c$))
  and not pg_temp.aceitou(pg_temp.rodar('postgres', null, $c$insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim)
    values ('00000000-0000-4000-8000-000000000001', 1, current_date + 5, '10:02', '11:00') returning jsonb_build_object('id', id)$c$)));
select pg_temp.confere('abrir_horario e fechar_horario_aberto: security definer, search_path vazio, só authenticated',
  (select bool_and(p.prosecdef and p.proconfig @> array['search_path=""']) from pg_proc p
   where p.oid in ('public.abrir_horario(bigint, date, time, integer)'::regprocedure, 'public.fechar_horario_aberto(bigint)'::regprocedure))
  and has_function_privilege('authenticated', 'public.abrir_horario(bigint, date, time, integer)', 'execute')
  and has_function_privilege('authenticated', 'public.fechar_horario_aberto(bigint)', 'execute')
  and not has_function_privilege('anon', 'public.abrir_horario(bigint, date, time, integer)', 'execute')
  and not has_function_privilege('anon', 'public.fechar_horario_aberto(bigint)', 'execute')
  and not exists (select 1 from pg_proc p, aclexplode(p.proacl) a
    where p.oid in ('public.abrir_horario(bigint, date, time, integer)'::regprocedure, 'public.fechar_horario_aberto(bigint)'::regprocedure)
      and a.grantee = 0));
select pg_temp.confere('turnos_do_dia e motivo_do_dia_fechado continuam sem permissão para public, anon, authenticated e service_role',
  (select bool_and(
     not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('service_role', p.oid, 'execute')
     and not exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0))
   from pg_proc p
   where p.oid in ('privado.turnos_do_dia(uuid, bigint, date)'::regprocedure, 'privado.motivo_do_dia_fechado(uuid, bigint[], date)'::regprocedure)));
select pg_temp.confere('turnos_do_dia e motivo_do_dia_fechado continuam sql, stable, sem security definer e com search_path vazio',
  (select bool_and(p.prolang = (select oid from pg_language where lanname = 'sql') and p.provolatile = 's'
     and not p.prosecdef and p.proconfig @> array['search_path=""'])
   from pg_proc p
   where p.oid in ('privado.turnos_do_dia(uuid, bigint, date)'::regprocedure, 'privado.motivo_do_dia_fechado(uuid, bigint[], date)'::regprocedure)));


select pg_temp.confere('--- SEM HORÁRIO ABERTO, O EXPEDIENTE É O MESMO DO SCRIPT 12', true);

insert into public.horarios_especiais (salao_id, profissional_id, data, inicio, fim)
values ('00000000-0000-4000-8000-000000000001', 1, pg_temp.dia(4), '14:00', '16:00'),
  ('00000000-0000-4000-8000-000000000001', 2, pg_temp.dia(0), '10:00', '11:00');

select pg_temp.confere('21 dias, Roberto e Ana, com e sem horário especial: igual à versão do 12',
  not exists (
    select 1
    from generate_series(pg_temp.hoje(), pg_temp.hoje() + 20, interval '1 day') d,
      (values (1::bigint), (2::bigint)) p (id)
    where (
      select coalesce(array_agg(t.inicio || '-' || t.fim order by t.inicio), '{}')
      from privado.turnos_do_dia('00000000-0000-4000-8000-000000000001', p.id, d::date) t
    ) is distinct from (
      select coalesce(array_agg(t.inicio || '-' || t.fim order by t.inicio), '{}')
      from pg_temp.turnos_do_12('00000000-0000-4000-8000-000000000001', p.id, d::date) t
    )
  ));
delete from public.horarios_especiais where profissional_id = 2 and data = pg_temp.dia(0);


select pg_temp.confere('--- ANTES DE ABRIR', true);

select pg_temp.confere('domingo na vitrine: fechado, "O salão não abre"',
  pg_temp.dia_na_vitrine('null', pg_temp.dia(0)) ->> 'motivo' = 'sem_expediente'
  and pg_temp.dia_na_vitrine('null', pg_temp.dia(0)) ->> 'aberto' = 'false',
  pg_temp.dia_na_vitrine('null', pg_temp.dia(0))::text);
select pg_temp.confere('domingo sem horários livres', pg_temp.horas(pg_temp.livres('1', pg_temp.dia(0))) = '');


select pg_temp.confere('--- ABRIR: RECUSAS', true);

select pg_temp.confere('visitante não abre',
  pg_temp.recusou(pg_temp.rodar('anon', null, format($c$select public.abrir_horario(1, %L, '10:00', 60)$c$, pg_temp.dia(0))), 'permission denied'));
select pg_temp.confere('conta sem salão não abre',
  pg_temp.recusou(pg_temp.abrir('a0000000-0000-4000-8000-000000000493', 1, pg_temp.dia(0), '10:00', 60), 'sem_permissao'));
select pg_temp.confere('a profissional não abre para outra pessoa',
  pg_temp.recusou(pg_temp.abrir(pg_temp.ana(), 1, pg_temp.dia(0), '10:00', 60), 'sem_permissao'));
select pg_temp.confere('profissional desativado é recusado',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(),
    (select min(id) from public.profissionais where salao_id = '00000000-0000-4000-8000-000000000001' and not ativo),
    pg_temp.dia(0), '10:00', 60), 'profissional_invalido'));
select pg_temp.confere('profissional que não existe é recusado',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 999999, pg_temp.dia(0), '10:00', 60), 'profissional_invalido'));
select pg_temp.confere('sem data é recusado',
  pg_temp.recusou(pg_temp.rodar('authenticated', pg_temp.dono(), $c$select public.abrir_horario(1, null, '10:00', 60)$c$), 'pedido_invalido'));
select pg_temp.confere('duração de 0, 3, 7 e 725 minutos é recusada',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(0), '10:00', 0), 'duracao_invalida')
  and pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(0), '10:00', 3), 'duracao_invalida')
  and pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(0), '10:00', 7), 'duracao_invalida')
  and pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(0), '06:00', 725), 'duracao_invalida'));
select pg_temp.confere('início fora de 5 em 5 minutos (19:02) é recusado',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(0), '19:02', 60), 'horario_invalido'));
select pg_temp.confere('passar das 23:55 é recusado (23:00 por 1 h)',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(0), '23:00', 60), 'passa_do_dia'));
select pg_temp.confere('horário que já passou é recusado (hoje às 00:00)',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.hoje(), '00:00', 60), 'ja_passou'));
select pg_temp.confere('dia que já passou é recusado',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.hoje() - 1, '20:00', 60), 'ja_passou'));
select pg_temp.confere('mais de 1 ano à frente é recusado',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.hoje() + 366, '10:00', 60), 'muito_distante'));
select pg_temp.confere('período todo dentro do expediente é recusado (terça 10:00 por 1 h)',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(2), '10:00', 60), 'ja_esta_aberto'));
select pg_temp.confere('as recusas não gravaram nada',
  not exists (select 1 from public.horarios_abertos where salao_id = '00000000-0000-4000-8000-000000000001'));


select pg_temp.confere('--- ABRIR E SOMAR AO EXPEDIENTE', true);

select pg_temp.bloquear(1, pg_temp.dia(0), '10:30', '11:00', 'Compromisso', 'compromisso');
select pg_temp.guarde('domingo', pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(0), '10:00', 120)::text);
select pg_temp.confere('o dono abre o domingo do Roberto das 10:00 às 12:00',
  pg_temp.aceitou(pg_temp.lido('domingo')::jsonb), pg_temp.lido('domingo'));
select pg_temp.confere('a resposta traz início, fim e o bloqueio do período (para o aviso)',
  pg_temp.lido('domingo')::jsonb -> 'resultado' ->> 'inicio' = '10:00'
  and pg_temp.lido('domingo')::jsonb -> 'resultado' ->> 'fim' = '12:00'
  and jsonb_array_length(pg_temp.lido('domingo')::jsonb -> 'resultado' -> 'bloqueios') = 1
  and pg_temp.lido('domingo')::jsonb -> 'resultado' -> 'bloqueios' -> 0 ->> 'motivo' = 'Compromisso',
  pg_temp.lido('domingo'));
select pg_temp.confere('o bloqueio continua lá', exists (select 1 from public.bloqueios where profissional_id = 1 and motivo = 'Compromisso'));
select pg_temp.confere('aberto_por é o dono',
  (select aberto_por from public.horarios_abertos where id = pg_temp.id_do(pg_temp.lido('domingo')::jsonb)) = 1);
select pg_temp.confere('domingo do Roberto: 10:00 às 12:00', pg_temp.turnos(1, pg_temp.dia(0)) = '10:00-12:00', pg_temp.turnos(1, pg_temp.dia(0)));
select pg_temp.confere('o domingo da Ana continua sem expediente', pg_temp.turnos(2, pg_temp.dia(0)) = '');

select pg_temp.guarde('ana_terca', pg_temp.abrir(pg_temp.ana(), 2, pg_temp.dia(2), '19:00', 60)::text);
select pg_temp.confere('a profissional abre o próprio horário (terça 19:00 por 1 h)',
  pg_temp.aceitou(pg_temp.lido('ana_terca')::jsonb), pg_temp.lido('ana_terca'));
select pg_temp.confere('encostado no expediente vira um bloco só: 09:00-12:00, 13:00-20:00',
  pg_temp.turnos(2, pg_temp.dia(2)) = '09:00-12:00,13:00-20:00', pg_temp.turnos(2, pg_temp.dia(2)));
select pg_temp.confere('aberto_por é a Ana',
  (select aberto_por from public.horarios_abertos where id = pg_temp.id_do(pg_temp.lido('ana_terca')::jsonb)) = 2);

select pg_temp.confere('abrir o almoço junta os dois turnos (quarta 12:00 por 1 h): 09:00-19:00',
  pg_temp.aceitou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(3), '12:00', 60))
  and pg_temp.turnos(1, pg_temp.dia(3)) = '09:00-19:00', pg_temp.turnos(1, pg_temp.dia(3)));
select pg_temp.confere('uma parte já no expediente é aceita e somada (quarta Ana 11:30 por 1 h): 09:00-12:30, 13:00-19:00',
  pg_temp.aceitou(pg_temp.abrir(pg_temp.dono(), 2, pg_temp.dia(3), '11:30', 60))
  and pg_temp.turnos(2, pg_temp.dia(3)) = '09:00-12:30,13:00-19:00', pg_temp.turnos(2, pg_temp.dia(3)));
select pg_temp.confere('num dia com horário especial, soma ao especial (quinta 14:00-16:00 + 18:00 por 1 h)',
  pg_temp.aceitou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(4), '18:00', 60))
  and pg_temp.turnos(1, pg_temp.dia(4)) = '14:00-16:00,18:00-19:00', pg_temp.turnos(1, pg_temp.dia(4)));
select pg_temp.confere('o horário especial continua igual na tabela',
  (select string_agg(inicio || '-' || fim, ',') from public.horarios_especiais where profissional_id = 1 and data = pg_temp.dia(4)) = '14:00:00-16:00:00');
select pg_temp.confere('até 23:55 pode (sexta Ana 23:00 por 55 min)',
  pg_temp.aceitou(pg_temp.abrir(pg_temp.dono(), 2, pg_temp.dia(5), '23:00', 55)));
select pg_temp.confere('o mesmo período de novo é recusado',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 2, pg_temp.dia(5), '23:00', 55), 'ja_esta_aberto'));

select count(pg_temp.abrir(pg_temp.dono(), 2, pg_temp.dia(5), h, 5)) as abertos
from unnest(array['06:00', '06:10', '06:20', '06:30', '06:40']) h;
select pg_temp.confere('a sexta da Ana tem 6 horários abertos',
  (select count(*) from public.horarios_abertos where profissional_id = 2 and data = pg_temp.dia(5)) = 6);
select pg_temp.confere('o 7º horário aberto do dia é recusado',
  pg_temp.recusou(pg_temp.abrir(pg_temp.dono(), 2, pg_temp.dia(5), '07:00', 30), 'horarios_abertos_demais'));
select pg_temp.confere('a equipe não grava direto na tabela',
  pg_temp.recusou(pg_temp.rodar('authenticated', pg_temp.dono(), format($c$insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim)
    values ('00000000-0000-4000-8000-000000000001', 1, %L, '20:00', '21:00') returning jsonb_build_object('id', id)$c$, pg_temp.dia(6))), 'permission denied')
  and pg_temp.recusou(pg_temp.rodar('authenticated', pg_temp.dono(),
    $c$delete from public.horarios_abertos returning jsonb_build_object('id', id)$c$), 'permission denied'));
select pg_temp.confere('o dono lê todos os horários abertos do salão',
  (pg_temp.rodar('authenticated', pg_temp.dono(), $c$select to_jsonb(count(*)) from public.horarios_abertos$c$) ->> 'resultado')::integer
  = (select count(*) from public.horarios_abertos where salao_id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.confere('a profissional lê só os próprios',
  (pg_temp.rodar('authenticated', pg_temp.ana(), $c$select to_jsonb(count(*)) from public.horarios_abertos where profissional_id <> 2$c$) ->> 'resultado')::integer = 0
  and (pg_temp.rodar('authenticated', pg_temp.ana(), $c$select to_jsonb(count(*)) from public.horarios_abertos$c$) ->> 'resultado')::integer
    = (select count(*) from public.horarios_abertos where profissional_id = 2));
select pg_temp.confere('o visitante não lê a tabela',
  pg_temp.recusou(pg_temp.rodar('anon', null, $c$select to_jsonb(count(*)) from public.horarios_abertos$c$), 'permission denied'));


select pg_temp.confere('--- NA VITRINE', true);

select pg_temp.confere('o domingo aparece aberto, com horário livre (Roberto e sem preferência)',
  pg_temp.dia_na_vitrine('1', pg_temp.dia(0)) = jsonb_build_object('data', pg_temp.dia(0), 'aberto', true, 'tem_horario_livre', true)
  and pg_temp.dia_na_vitrine('null', pg_temp.dia(0)) = jsonb_build_object('data', pg_temp.dia(0), 'aberto', true, 'tem_horario_livre', true),
  pg_temp.dia_na_vitrine('1', pg_temp.dia(0))::text);
select pg_temp.confere('horários do domingo: 10:00, 11:00 e 11:30 (o bloqueio das 10:30 esconde 10:30)',
  pg_temp.horas(pg_temp.livres('1', pg_temp.dia(0))) = '10:00,11:00,11:30', pg_temp.horas(pg_temp.livres('1', pg_temp.dia(0))));
select pg_temp.confere('terça da Ana: 19:00 e 19:30 aparecem, 20:00 não',
  pg_temp.horas(pg_temp.livres('2', pg_temp.dia(2))) like '%18:30,19:00,19:30'
  and pg_temp.horas(pg_temp.livres('2', pg_temp.dia(2))) not like '%20:00%', pg_temp.horas(pg_temp.livres('2', pg_temp.dia(2))));
select pg_temp.confere('com a Ana escolhida, o domingo diz que ela não atende e que outro atende',
  pg_temp.dia_na_vitrine('2', pg_temp.dia(0)) ->> 'motivo' = 'profissional_sem_expediente'
  and pg_temp.dia_na_vitrine('2', pg_temp.dia(0)) ->> 'outros_atendem' = 'true',
  pg_temp.dia_na_vitrine('2', pg_temp.dia(0))::text);
select pg_temp.guarde('vitrine_11', pg_temp.agendar('1', pg_temp.momento(pg_temp.dia(0), '11:00'), '00900000491')::text);
select pg_temp.confere('o cliente agenda dentro do horário aberto (domingo 11:00 com o Roberto)',
  pg_temp.aceitou(pg_temp.lido('vitrine_11')::jsonb), pg_temp.lido('vitrine_11'));
select pg_temp.guarde('vitrine_10', pg_temp.agendar('null', pg_temp.momento(pg_temp.dia(0), '10:00'), '00900000492')::text);
select pg_temp.confere('sem preferência também agenda no horário aberto (domingo 10:00 vai para o Roberto)',
  pg_temp.lido('vitrine_10')::jsonb -> 'resultado' -> 'profissional' ->> 'id' = '1', pg_temp.lido('vitrine_10'));
select pg_temp.confere('o bloqueio dentro do período continua recusando (domingo 10:30)',
  pg_temp.recusou(pg_temp.agendar('1', pg_temp.momento(pg_temp.dia(0), '10:30'), '00900000493'), 'horario'));
select pg_temp.confere('fora do período aberto continua recusado (domingo 12:00)',
  not pg_temp.aceitou(pg_temp.agendar('1', pg_temp.momento(pg_temp.dia(0), '12:00'), '00900000494')));
select pg_temp.confere('sobra só 11:30 no domingo', pg_temp.horas(pg_temp.livres('1', pg_temp.dia(0))) = '11:30');

select pg_temp.confere('a Ana abre o domingo das 15:00 às 15:30', pg_temp.aceitou(pg_temp.abrir(pg_temp.ana(), 2, pg_temp.dia(0), '15:00', 30)));
select pg_temp.confere('o cliente marca o único horário dela', pg_temp.aceitou(pg_temp.agendar('2', pg_temp.momento(pg_temp.dia(0), '15:00'), '00900000495')));
select pg_temp.confere('horário aberto lotado: o dia da Ana fica cheio, não fechado',
  pg_temp.dia_na_vitrine('2', pg_temp.dia(0)) = jsonb_build_object('data', pg_temp.dia(0), 'aberto', true, 'tem_horario_livre', false),
  pg_temp.dia_na_vitrine('2', pg_temp.dia(0))::text);

select pg_temp.confere('a Ana abre a segunda (que ela não atende) das 14:00 às 15:00',
  pg_temp.aceitou(pg_temp.abrir(pg_temp.ana(), 2, pg_temp.dia(1), '14:00', 60)));
select pg_temp.bloquear(2, pg_temp.dia(1), '13:00', '16:00', 'Viagem', 'ferias');
select pg_temp.confere('horário aberto todo bloqueado: dia fechado com o motivo do bloqueio (férias)',
  pg_temp.dia_na_vitrine('2', pg_temp.dia(1)) ->> 'aberto' = 'false'
  and pg_temp.dia_na_vitrine('2', pg_temp.dia(1)) ->> 'motivo' = 'ferias',
  pg_temp.dia_na_vitrine('2', pg_temp.dia(1))::text);

select pg_temp.confere('sábado do Roberto aberto das 19:00 às 22:00', pg_temp.aceitou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(6), '19:00', 180)));
select pg_temp.bloquear(1, pg_temp.dia(6), '19:00', '21:00', 'Médico', 'compromisso');
select pg_temp.confere('as pausas valem dentro do horário aberto (19:00 às 21:00, compromisso)',
  pg_temp.livres('1', pg_temp.dia(6)) -> 'pausas' @> jsonb_build_array(jsonb_build_object('inicio', '19:00', 'fim', '21:00', 'motivo', 'compromisso')),
  pg_temp.livres('1', pg_temp.dia(6)) ->> 'pausas');
select pg_temp.confere('e os horários depois da pausa aparecem (21:00 e 21:30)',
  pg_temp.horas(pg_temp.livres('1', pg_temp.dia(6))) like '%18:30,21:00,21:30', pg_temp.horas(pg_temp.livres('1', pg_temp.dia(6))));

select pg_temp.confere('o prazo do salão vale (horário aberto daqui a 120 dias não aparece para o cliente)',
  pg_temp.aceitou(pg_temp.abrir(pg_temp.dono(), 1, pg_temp.hoje() + 120, '20:00', 60))
  and pg_temp.horas(pg_temp.livres('1', pg_temp.hoje() + 120)) = '');

do $$
declare
  v_agora timestamp := now() at time zone 'America/Sao_Paulo';
  v_minutos integer := ((extract(hour from v_agora) * 60 + extract(minute from v_agora))::integer / 5 + 4) * 5;
  v_resposta jsonb;
begin
  if v_minutos + 120 > 23 * 60 + 55 then
    perform pg_temp.confere('antecedência de hoje (pulado: perto da meia-noite)', true);
    return;
  end if;
  v_resposta := pg_temp.abrir(pg_temp.dono(), 1, v_agora::date, to_char(make_time(v_minutos / 60, v_minutos % 60, 0), 'HH24:MI'),
    least(720, 23 * 60 + 55 - v_minutos));
  perform pg_temp.confere('a antecedência vale: hoje nenhum horário aberto antes de agora + 1 h',
    pg_temp.aceitou(v_resposta)
    and not exists (
      select 1 from jsonb_array_elements(coalesce(pg_temp.livres('1', v_agora::date) -> 'horarios', '[]')) h
      where (v_agora::date + (h ->> 'hora')::time) < v_agora + interval '60 minutes'
    ), v_resposta::text);
end;
$$;


select pg_temp.confere('--- NO BALCÃO', true);

select pg_temp.confere('os horários livres do balcão incluem o horário aberto (domingo 11:30)',
  (pg_temp.rodar('authenticated', pg_temp.dono(), format(
    $c$select public.salao_horarios_livres('[{"servico_id": 1}]', 1, %L)$c$, pg_temp.dia(0))) -> 'resultado' -> 'horarios') @> '[{"hora": "11:30"}]');
select pg_temp.confere('o encaixe dentro do horário aberto não é fora do expediente',
  pg_temp.rodar('authenticated', pg_temp.dono(), format(
    $c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.momento(pg_temp.dia(0), '11:30'))) -> 'resultado' ->> 'fora_do_expediente' = 'false');
select pg_temp.confere('e fora dele continua fora do expediente (domingo 13:00)',
  pg_temp.rodar('authenticated', pg_temp.dono(), format(
    $c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.momento(pg_temp.dia(0), '13:00'))) -> 'resultado' ->> 'fora_do_expediente' = 'true');


select pg_temp.confere('--- FECHAR DE NOVO', true);

select pg_temp.guarde('terca_roberto', pg_temp.abrir(pg_temp.dono(), 1, pg_temp.dia(2), '18:00', 120)::text);
select pg_temp.confere('terça do Roberto aberta das 18:00 às 20:00 (expediente até 19:00)',
  pg_temp.aceitou(pg_temp.lido('terca_roberto')::jsonb) and pg_temp.turnos(1, pg_temp.dia(2)) = '09:00-12:00,13:00-20:00');
select pg_temp.confere('cliente às 18:30 (dentro do expediente)', pg_temp.aceitou(pg_temp.agendar('1', pg_temp.momento(pg_temp.dia(2), '18:30'), '00900000496')));
select pg_temp.guarde('as_1930', (pg_temp.agendar('1', pg_temp.momento(pg_temp.dia(2), '19:30'), '00900000497') -> 'resultado' ->> 'id'));
select pg_temp.confere('cliente às 19:30 (só no horário aberto)', pg_temp.lido('as_1930') is not null);
select pg_temp.confere('com cliente às 19:30, fechar é recusado',
  pg_temp.recusou(pg_temp.fechar(pg_temp.dono(), pg_temp.id_do(pg_temp.lido('terca_roberto')::jsonb)), 'tem_agendamento_no_periodo'));
select pg_temp.confere('a recusa não apaga o horário aberto',
  exists (select 1 from public.horarios_abertos where id = pg_temp.id_do(pg_temp.lido('terca_roberto')::jsonb)));
update public.agendamentos set status = 'cancelado' where id = pg_temp.lido('as_1930')::bigint;
select pg_temp.confere('cancelado o das 19:30, fecha mesmo com o cliente das 18:30 (que continua no expediente)',
  pg_temp.aceitou(pg_temp.fechar(pg_temp.dono(), pg_temp.id_do(pg_temp.lido('terca_roberto')::jsonb))));
select pg_temp.confere('a terça do Roberto volta a 09:00-12:00, 13:00-19:00',
  pg_temp.turnos(1, pg_temp.dia(2)) = '09:00-12:00,13:00-19:00');

select pg_temp.confere('a profissional não fecha o horário aberto de outra pessoa',
  pg_temp.recusou(pg_temp.fechar(pg_temp.ana(), pg_temp.id_do(pg_temp.lido('domingo')::jsonb)), 'nao_encontrado'));
select pg_temp.confere('id que não existe dá nao_encontrado',
  pg_temp.recusou(pg_temp.fechar(pg_temp.dono(), 999999999), 'nao_encontrado'));
select pg_temp.confere('conta sem salão não fecha',
  pg_temp.recusou(pg_temp.fechar('a0000000-0000-4000-8000-000000000493', pg_temp.id_do(pg_temp.lido('domingo')::jsonb)), 'sem_permissao'));
select pg_temp.confere('visitante não fecha',
  pg_temp.recusou(pg_temp.rodar('anon', null, format($c$select public.fechar_horario_aberto(%s)$c$, pg_temp.id_do(pg_temp.lido('domingo')::jsonb))), 'permission denied'));
select pg_temp.confere('com clientes no domingo, fechar é recusado',
  pg_temp.recusou(pg_temp.fechar(pg_temp.dono(), pg_temp.id_do(pg_temp.lido('domingo')::jsonb)), 'tem_agendamento_no_periodo'));
update public.agendamentos set status = 'cancelado'
where profissional_id = 1 and inicio >= pg_temp.momento(pg_temp.dia(0), '00:00') and inicio < pg_temp.momento(pg_temp.dia(0), '23:59');
select pg_temp.confere('cancelados os clientes, o dono fecha o domingo',
  pg_temp.aceitou(pg_temp.fechar(pg_temp.dono(), pg_temp.id_do(pg_temp.lido('domingo')::jsonb))));
select pg_temp.confere('depois de fechar, o domingo do Roberto some da vitrine',
  pg_temp.horas(pg_temp.livres('1', pg_temp.dia(0))) = ''
  and pg_temp.dia_na_vitrine('1', pg_temp.dia(0)) ->> 'aberto' = 'false');
select pg_temp.confere('a profissional fecha o próprio horário aberto (segunda, com o bloqueio de férias)',
  pg_temp.aceitou(pg_temp.fechar(pg_temp.ana(),
    (select id from public.horarios_abertos where profissional_id = 2 and data = pg_temp.dia(1)))));
select pg_temp.confere('o bloqueio de férias continua',
  exists (select 1 from public.bloqueios where profissional_id = 2 and motivo = 'Viagem'));

insert into public.horarios_abertos (salao_id, profissional_id, data, inicio, fim)
values ('00000000-0000-4000-8000-000000000001', 1, pg_temp.hoje() - 1, '20:00', '21:00');
select pg_temp.confere('horário aberto que já terminou não fecha (ja_passou)',
  pg_temp.recusou(pg_temp.fechar(pg_temp.dono(),
    (select id from public.horarios_abertos where profissional_id = 1 and data = pg_temp.hoje() - 1)), 'ja_passou'));
select pg_temp.confere('apagar o profissional apaga os horários abertos dele junto (cascade)',
  (select count(*) from pg_constraint where conrelid = 'public.horarios_abertos'::regclass and contype = 'f' and confdeltype = 'c') = 1);


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
