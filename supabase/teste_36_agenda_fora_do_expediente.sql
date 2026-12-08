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



insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000361', 'dono36@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000362', 'ana36@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000363', 'donob36@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000361', 'a0000000-0000-4000-8000-000000000362');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000361', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000362', papel = 'profissional', ativo = true where id = 2;
update public.salao set intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 90,
  agenda_desde = null, agenda_ate = null
where id = '00000000-0000-4000-8000-000000000001';

select pg_temp.guarde('dono', 'a0000000-0000-4000-8000-000000000361');
select pg_temp.guarde('ana', 'a0000000-0000-4000-8000-000000000362');
select pg_temp.guarde('dono_b', 'a0000000-0000-4000-8000-000000000363');

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000036', 'salao-b36-exemplo', 'Salão B Exemplo');
insert into public.profissionais (salao_id, user_id, nome, papel)
values ('00000000-0000-4000-8000-000000000036', 'a0000000-0000-4000-8000-000000000363', 'Dona B Exemplo', 'dono');

select pg_temp.guarde('dia', (
  select d::date::text from generate_series((now() at time zone 'America/Sao_Paulo')::date + 10,
    (now() at time zone 'America/Sao_Paulo')::date + 16, interval '1 day') d
  where extract(dow from d)::integer between 2 and 6 order by d limit 1
));
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001'
  and (inicio at time zone 'America/Sao_Paulo')::date = pg_temp.lido('dia')::date;
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001'
  and tstzrange(inicio, fim) && tstzrange((pg_temp.lido('dia')::date - 1)::timestamptz, (pg_temp.lido('dia')::date + 2)::timestamptz);
delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001' and data = pg_temp.lido('dia')::date;

select pg_temp.guarde('itens', (
  select jsonb_build_array(jsonb_build_object('servico_id', s.id))::text
  from public.servicos s
  join public.profissional_servicos ps1 on ps1.servico_id = s.id and ps1.profissional_id = 1
  join public.profissional_servicos ps2 on ps2.servico_id = s.id and ps2.profissional_id = 2
  where s.salao_id = '00000000-0000-4000-8000-000000000001' and s.ativo and coalesce(s.duracao_min, 0) between 5 and 60
    and not exists (select 1 from public.servico_variacoes v where v.servico_id = s.id and v.ativa)
  order by s.id limit 1
));

create function pg_temp.as(p_hora text) returns timestamptz
language sql as $$
  select (pg_temp.lido('dia')::date + p_hora::time) at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.livres_da_vitrine() returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.horarios_livres('salao-exemplo', %L, null, %L)$c$, pg_temp.lido('itens'), pg_temp.lido('dia')
  )) -> 'resultado'
$$;

create function pg_temp.dias_da_vitrine() returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.dias_abertos('salao-exemplo', %L, null, %L, %L)$c$, pg_temp.lido('itens'), pg_temp.lido('dia'), pg_temp.lido('dia')::date + 6
  )) -> 'resultado'
$$;

create function pg_temp.livres_do_balcao() returns jsonb
language sql as $$
  select pg_temp.rodar('authenticated', pg_temp.lido('dono')::uuid, format(
    $c$select public.salao_horarios_livres(%L, 1, %L)$c$, pg_temp.lido('itens'), pg_temp.lido('dia')
  )) -> 'resultado'
$$;

create function pg_temp.mudar(p_desde text, p_ate text) returns text
language sql as $$
  select format($c$with u as (update public.salao set agenda_desde = %L, agenda_ate = %L where id = '00000000-0000-4000-8000-000000000001' returning 1) select to_jsonb(count(*)) from u$c$,
    p_desde, p_ate)
$$;

create function pg_temp.faixa() returns text
language sql as $$
  select coalesce(agenda_desde::text, 'vazio') || '-' || coalesce(agenda_ate::text, 'vazio')
  from public.salao where id = '00000000-0000-4000-8000-000000000001'
$$;

select pg_temp.confere('--- preparo: achou um dia útil e um serviço que os dois fazem',
  pg_temp.lido('dia') is not null and pg_temp.lido('itens') is not null);


select pg_temp.confere('as duas colunas novas são do tipo time e aceitam vazio, sem valor padrão',
  (select count(*) = 2 and bool_and(data_type = 'time without time zone' and is_nullable = 'YES' and column_default is null)
   from information_schema.columns
   where table_schema = 'public' and table_name = 'salao' and column_name in ('agenda_desde', 'agenda_ate')));
select pg_temp.confere('a regra salao_horas_da_agenda existe',
  exists (select 1 from pg_constraint where conname = 'salao_horas_da_agenda' and conrelid = 'public.salao'::regclass));
select pg_temp.confere('a equipe pode alterar só as duas colunas novas, o anon não',
  has_column_privilege('authenticated', 'public.salao', 'agenda_desde', 'update')
  and has_column_privilege('authenticated', 'public.salao', 'agenda_ate', 'update')
  and not has_column_privilege('anon', 'public.salao', 'agenda_desde', 'update')
  and not has_column_privilege('anon', 'public.salao', 'agenda_ate', 'update')
  and not has_column_privilege('anon', 'public.salao', 'agenda_desde', 'select'));
select pg_temp.confere('sem mexer, a faixa fica vazia (vale o expediente)', pg_temp.faixa() = 'vazio-vazio');


select pg_temp.guarde('livres_antes', pg_temp.livres_da_vitrine()::text);
select pg_temp.guarde('dias_antes', pg_temp.dias_da_vitrine()::text);
select pg_temp.guarde('balcao_antes', pg_temp.livres_do_balcao()::text);
select pg_temp.confere('--- preparo: a vitrine tem horários livres no dia',
  jsonb_array_length(pg_temp.lido('livres_antes')::jsonb -> 'horarios') > 0);


select pg_temp.recusa('recusa só o "Das" preenchido', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar('06:00', null), 'salao_horas_da_agenda');
select pg_temp.recusa('recusa só o "Às" preenchido', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar(null, '23:00'), 'salao_horas_da_agenda');
select pg_temp.recusa('recusa "Das" igual ao "Às"', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar('10:00', '10:00'), 'salao_horas_da_agenda');
select pg_temp.recusa('recusa "Das" depois do "Às"', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar('20:00', '08:00'), 'salao_horas_da_agenda');
select pg_temp.recusa('recusa horário fora da meia hora (10:15)', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar('10:15', '20:00'), 'salao_horas_da_agenda');
select pg_temp.recusa('recusa horário com segundos (20:00:30)', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar('06:00', '20:00:30'), 'salao_horas_da_agenda');
select pg_temp.confere('depois das recusas, a faixa continua vazia', pg_temp.faixa() = 'vazio-vazio');

select pg_temp.igual('o dono grava 00:00 às 24:00', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar('00:00', '24:00'), '1');
select pg_temp.confere('ficou 00:00 às 24:00', pg_temp.faixa() = '00:00:00-24:00:00');
select pg_temp.igual('o dono volta para o expediente (os dois vazios)', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar(null, null), '1');
select pg_temp.igual('o dono grava 06:00 às 23:00', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar('06:00', '23:00'), '1');
select pg_temp.confere('ficou 06:00 às 23:00', pg_temp.faixa() = '06:00:00-23:00:00');

select pg_temp.igual('a profissional não altera a faixa (nenhuma linha)', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.mudar('07:00', '22:00'), '0');
select pg_temp.igual('o dono de outro salão não altera a faixa (nenhuma linha)', 'authenticated', pg_temp.lido('dono_b')::uuid,
  pg_temp.mudar('07:00', '22:00'), '0');
select pg_temp.recusa('o anon não altera a faixa', 'anon', null, pg_temp.mudar('07:00', '22:00'), 'permission denied');
select pg_temp.recusa('o anon não lê a faixa', 'anon', null,
  $c$select to_jsonb(agenda_desde) from public.salao limit 1$c$, 'permission denied');
select pg_temp.confere('depois das tentativas, a faixa continua 06:00 às 23:00', pg_temp.faixa() = '06:00:00-23:00:00');

select pg_temp.igual('a profissional lê a faixa do próprio salão', 'authenticated', pg_temp.lido('ana')::uuid,
  $c$select jsonb_build_array(agenda_desde, agenda_ate) from public.salao$c$, '["06:00:00", "23:00:00"]');
select pg_temp.igual('o dono de outro salão não vê a faixa deste', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select to_jsonb(count(*)) from public.salao where agenda_desde is not null$c$, '0');


select pg_temp.confere('a vitrine não traz a faixa',
  not (pg_temp.rodar('anon', null, $c$select public.vitrine('salao-exemplo')$c$) -> 'resultado' -> 'salao') ?| array['agenda_desde', 'agenda_ate']
  and (pg_temp.rodar('anon', null, $c$select public.vitrine('salao-exemplo')$c$) -> 'resultado')::text not like '%agenda_desde%');
select pg_temp.confere('com a faixa ligada, os horários livres da vitrine são os mesmos',
  pg_temp.livres_da_vitrine() = pg_temp.lido('livres_antes')::jsonb);
select pg_temp.confere('com a faixa ligada, os dias abertos da vitrine são os mesmos',
  pg_temp.dias_da_vitrine() = pg_temp.lido('dias_antes')::jsonb);
select pg_temp.confere('com a faixa ligada, os horários livres do balcão são os mesmos',
  pg_temp.livres_do_balcao() = pg_temp.lido('balcao_antes')::jsonb);
select pg_temp.confere('a vitrine não mostra 07:00 nem 21:00',
  not exists (select 1 from jsonb_array_elements(pg_temp.livres_da_vitrine() -> 'horarios') h where h ->> 'hora' in ('07:00', '21:00')));

select pg_temp.recusa('pela vitrine, 07:00 continua recusado (fora do expediente)', 'service_role', null,
  format($c$select public.criar_agendamento('salao-exemplo', %L, 1, %L, 'Cliente Faixa Exemplo', '00900000361')$c$,
    pg_temp.lido('itens'), pg_temp.as('07:00')), 'fora_do_expediente');
select pg_temp.recusa('pela vitrine, 12:00 (intervalo) continua recusado', 'service_role', null,
  format($c$select public.criar_agendamento('salao-exemplo', %L, 1, %L, 'Cliente Faixa Exemplo', '00900000362')$c$,
    pg_temp.lido('itens'), pg_temp.as('12:00')), 'fora_do_expediente');
select pg_temp.recusa('pela vitrine, 21:00 continua recusado', 'service_role', null,
  format($c$select public.criar_agendamento('salao-exemplo', %L, 1, %L, 'Cliente Faixa Exemplo', '00900000363')$c$,
    pg_temp.lido('itens'), pg_temp.as('21:00')), 'fora_do_expediente');

select pg_temp.igual('o encaixe das 07:00 está livre e fora do expediente', 'authenticated', pg_temp.lido('dono')::uuid,
  format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as('07:00')), '{"livre": true, "fora_do_expediente": true}');
select pg_temp.aceita('pelo balcão, o dono marca às 07:00 para o Roberto', 'authenticated', pg_temp.lido('dono')::uuid,
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, 1, %L, null, 'Cliente Cedo Exemplo', '00900000364'))$c$,
    pg_temp.lido('itens'), pg_temp.as('07:00')));
select pg_temp.aceita('pelo balcão, o dono marca às 12:00 (intervalo) para a Ana', 'authenticated', pg_temp.lido('dono')::uuid,
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, 2, %L, null, 'Cliente Almoço Exemplo', '00900000365'))$c$,
    pg_temp.lido('itens'), pg_temp.as('12:00')));
select pg_temp.aceita('pelo balcão, a Ana marca às 21:00 na própria agenda', 'authenticated', pg_temp.lido('ana')::uuid,
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, 2, %L, null, 'Cliente Noite Exemplo', '00900000366'))$c$,
    pg_temp.lido('itens'), pg_temp.as('21:00')));
select pg_temp.recusa('a Ana não marca fora do expediente na agenda do Roberto', 'authenticated', pg_temp.lido('ana')::uuid,
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, 1, %L, null, 'Cliente Outro Exemplo', '00900000367'))$c$,
    pg_temp.lido('itens'), pg_temp.as('21:30')), 'sem_permissao');
select pg_temp.recusa('em cima do agendamento das 07:00, o balcão continua recusando', 'authenticated', pg_temp.lido('dono')::uuid,
  format($c$select to_jsonb(public.salao_criar_agendamento(%L, 1, %L, null, 'Cliente Repetido Exemplo', '00900000368'))$c$,
    pg_temp.lido('itens'), pg_temp.as('07:00')), 'horario_ocupado');
select pg_temp.confere('o encaixe das 07:00 agora aparece ocupado',
  pg_temp.rodar('authenticated', pg_temp.lido('dono')::uuid,
    format($c$select public.conferir_encaixe(1, %L, 30)$c$, pg_temp.as('07:00'))) -> 'resultado' ->> 'erro' = 'conflito');
select pg_temp.confere('os agendamentos de fora do expediente não mudam os horários livres da vitrine',
  pg_temp.livres_da_vitrine() = pg_temp.lido('livres_antes')::jsonb);


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
