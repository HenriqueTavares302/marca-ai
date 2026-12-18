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
insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000001', 'roberto@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000002', 'ana@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000001', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000002', papel = 'profissional', ativo = true where id = 2;
update public.salao set intervalo_minutos = 30, antecedencia_minima_minutos = 0, prazo_para_agendar_dias = 90
where id = '00000000-0000-4000-8000-000000000001';
delete from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001' and inicio > now() + interval '8 days';
delete from public.bloqueios where salao_id = '00000000-0000-4000-8000-000000000001' and fim > now() + interval '8 days';
delete from public.horarios_especiais where salao_id = '00000000-0000-4000-8000-000000000001' and data > current_date + 8;
delete from privado.lista_de_espera where salao_id = '00000000-0000-4000-8000-000000000001' and telefone like '0090000028%';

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

create function pg_temp.dia_de_semana(p_depois integer, p_dow integer[]) returns date
language sql as $$
  select d::date from generate_series(pg_temp.hoje() + p_depois, pg_temp.hoje() + p_depois + 6, interval '1 day') d
  where extract(dow from d)::integer = any (p_dow) order by d limit 1
$$;

create function pg_temp.dia_util(p_depois integer) returns date
language sql as $$
  select pg_temp.dia_de_semana(p_depois, array[2, 3, 4, 5, 6])
$$;

create function pg_temp.as_14(p_dia date) returns timestamptz
language sql as $$
  select (p_dia + time '14:00') at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.dias(p_profissional text, p_de date, p_ate date) returns jsonb
language sql as $$
  select pg_temp.rodar('anon', null, format(
    $c$select public.dias_abertos('salao-exemplo', %L, %s, %L, %L)$c$, pg_temp.lido('itens'), p_profissional, p_de, p_ate
  )) -> 'resultado'
$$;

create function pg_temp.dia(p_data date) returns jsonb
language sql as $$
  select d from jsonb_array_elements(pg_temp.dias('1', p_data, p_data)) d
$$;

create function pg_temp.livres(p_data date) returns integer
language sql as $$
  select jsonb_array_length(pg_temp.rodar('anon', null, format(
    $c$select public.horarios_livres('salao-exemplo', %L, 1, %L)$c$, pg_temp.lido('itens'), p_data
  )) -> 'resultado' -> 'horarios')
$$;

create function pg_temp.agendar(p_telefone text, p_inicio timestamptz) returns text
language sql as $$
  select format($c$select public.criar_agendamento('salao-exemplo', %L, 1, %L, 'Cliente Prazo Exemplo', %L)$c$,
    pg_temp.lido('itens'), p_inicio, p_telefone)
$$;

create function pg_temp.esperar(p_telefone text, p_data date) returns text
language sql as $$
  select format($c$select public.entrar_na_lista_de_espera('salao-exemplo', %L, 1, %L, 'qualquer', 'Cliente Espera Exemplo', %L)$c$,
    pg_temp.lido('itens'), p_data, p_telefone)
$$;

create function pg_temp.prazo(p_dias integer) returns void
language sql as $$
  update public.salao set prazo_para_agendar_dias = p_dias where id = '00000000-0000-4000-8000-000000000001'
$$;

create function pg_temp.prazo_atual() returns integer
language sql as $$
  select prazo_para_agendar_dias from public.salao where id = '00000000-0000-4000-8000-000000000001'
$$;

select pg_temp.guarde('itens', (
  select jsonb_build_array(jsonb_build_object('servico_id', s.id))::text
  from public.servicos s
  join public.profissional_servicos ps on ps.servico_id = s.id and ps.profissional_id = 1
  where s.salao_id = '00000000-0000-4000-8000-000000000001' and s.ativo and coalesce(s.duracao_min, 0) between 5 and 120
    and not exists (select 1 from public.servico_variacoes v where v.servico_id = s.id and v.ativa)
  order by s.id limit 1
));
select pg_temp.confere('--- preparo: achou um serviço simples do Roberto', pg_temp.lido('itens') is not null);


select pg_temp.confere('a coluna nova começa em 90 dias, não aceita vazio',
  (select column_default = '90' and is_nullable = 'NO' from information_schema.columns
   where table_schema = 'public' and table_name = 'salao' and column_name = 'prazo_para_agendar_dias'));
select pg_temp.confere('todos os salões ficaram com 90 dias, sem nada mudar',
  not exists (select 1 from public.salao where prazo_para_agendar_dias is distinct from 90));
select pg_temp.recusa('o banco recusa um prazo fora da lista (100 dias)', 'postgres', null,
  $c$update public.salao set prazo_para_agendar_dias = 100 where id = '00000000-0000-4000-8000-000000000001'$c$, 'salao_prazo_para_agendar');
select pg_temp.recusa('o banco recusa prazo zero', 'postgres', null,
  $c$update public.salao set prazo_para_agendar_dias = 0 where id = '00000000-0000-4000-8000-000000000001'$c$, 'salao_prazo_para_agendar');
select pg_temp.aceita('o banco aceita 1 semana, 15 dias, 1 a 11 meses e 1 ano', 'postgres', null,
  $c$do $d$ declare p integer; begin
    foreach p in array array[7, 15, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330, 365] loop
      update public.salao set prazo_para_agendar_dias = p where id = '00000000-0000-4000-8000-000000000001';
    end loop;
    update public.salao set prazo_para_agendar_dias = 90 where id = '00000000-0000-4000-8000-000000000001';
  end $d$$c$);
select pg_temp.confere('--- a lista das opções tem 14 valores',
  (select pg_get_constraintdef(oid) like '%7, 15, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330, 365%'
   from pg_constraint where conname = 'salao_prazo_para_agendar'));

select pg_temp.igual('a vitrine mostra o prazo do cliente', 'anon', null,
  $c$select public.vitrine('salao-exemplo') -> 'salao' -> 'prazo_para_agendar_dias'$c$, '90');
select pg_temp.igual('a vitrine não ganhou outras chaves no salão', 'anon', null,
  $c$select (select jsonb_agg(k order by k) from jsonb_object_keys(public.vitrine('salao-exemplo') -> 'salao') k)$c$,
  '["aceita_agendamentos", "antecedencia_minima_minutos", "cancelamento_minimo_minutos", "descricao", "endereco", "foto_capa_url", "fuso_horario", "id", "intervalo_minutos", "lista_de_espera", "nome", "pix_ativo", "pix_cobranca", "pix_sinal", "prazo_para_agendar_dias", "telefone", "whatsapp"]');


select pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.salao set prazo_para_agendar_dias = 180 where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('o dono muda o prazo pelo app (180 dias)', pg_temp.prazo_atual() = 180, pg_temp.prazo_atual()::text);
select pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000002',
  $c$update public.salao set prazo_para_agendar_dias = 365 where id = '00000000-0000-4000-8000-000000000001'$c$);
select pg_temp.confere('a profissional não muda o prazo', pg_temp.prazo_atual() = 180, pg_temp.prazo_atual()::text);
select pg_temp.recusa('o visitante não muda o prazo', 'anon', null,
  $c$update public.salao set prazo_para_agendar_dias = 365 where id = '00000000-0000-4000-8000-000000000001'$c$, 'permission denied');
select pg_temp.recusa('o dono não grava um prazo fora da lista', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  $c$update public.salao set prazo_para_agendar_dias = 45 where id = '00000000-0000-4000-8000-000000000001'$c$, 'salao_prazo_para_agendar');


select pg_temp.guarde('d150', pg_temp.dia_util(150)::text);
select pg_temp.guarde('d160', pg_temp.dia_util(160)::text);
select pg_temp.guarde('d165', pg_temp.dia_util(165)::text);
select pg_temp.guarde('d170', pg_temp.dia_util(170)::text);
select pg_temp.guarde('dom', pg_temp.dia_de_semana(140, array[0])::text);
select pg_temp.guarde('d182', pg_temp.dia_util(182)::text);

select pg_temp.confere('com 180 dias, um dia de trabalho daqui a 5 meses fica aberto e com horário',
  (pg_temp.dia(pg_temp.lido('d150')::date) ->> 'aberto')::boolean and (pg_temp.dia(pg_temp.lido('d150')::date) ->> 'tem_horario_livre')::boolean,
  pg_temp.dia(pg_temp.lido('d150')::date)::text);
select pg_temp.confere('com 180 dias, o mês inteiro de daqui a 5 meses vem numa chamada só',
  jsonb_array_length(pg_temp.dias('null', pg_temp.hoje() + 150, pg_temp.hoje() + 180)) = 31);
select pg_temp.confere('com 180 dias, nenhum dia depois do prazo fica aberto',
  not exists (select 1 from jsonb_array_elements(pg_temp.dias('null', pg_temp.hoje() + 181, pg_temp.hoje() + 200)) d where (d ->> 'aberto')::boolean));
select pg_temp.confere('com 180 dias, horários livres daqui a 5 meses',
  pg_temp.livres(pg_temp.lido('d150')::date) > 0, pg_temp.livres(pg_temp.lido('d150')::date)::text);
select pg_temp.confere('com 180 dias, nenhum horário livre depois do prazo',
  pg_temp.livres(pg_temp.lido('d182')::date) = 0, pg_temp.livres(pg_temp.lido('d182')::date)::text);

select pg_temp.guarde('criado', pg_temp.aceita('o cliente agenda daqui a 5 meses', 'service_role', null,
  pg_temp.agendar('00900000281', pg_temp.as_14(pg_temp.lido('d150')::date)))::text);
select pg_temp.recusa('o cliente não agenda depois do prazo, nem chamando a API direto', 'service_role', null,
  pg_temp.agendar('00900000282', pg_temp.as_14(pg_temp.lido('d182')::date)), 'muito_distante');
select pg_temp.aceita('o cliente remarca para daqui a 160 dias', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$,
    pg_temp.lido('criado')::jsonb ->> 'id', pg_temp.lido('criado')::jsonb ->> 'codigo', pg_temp.as_14(pg_temp.lido('d160')::date)));
select pg_temp.recusa('o cliente não remarca para depois do prazo', 'anon', null,
  format($c$select public.remarcar_agendamento(%s, %L, %L, 1)$c$,
    pg_temp.lido('criado')::jsonb ->> 'id', pg_temp.lido('criado')::jsonb ->> 'codigo', pg_temp.as_14(pg_temp.lido('d182')::date)), 'muito_distante');

insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values ('00000000-0000-4000-8000-000000000001', 1,
  pg_temp.lido('d165')::date::timestamp at time zone 'America/Sao_Paulo',
  (pg_temp.lido('d165')::date + 1)::timestamp at time zone 'America/Sao_Paulo', 'Folga');
select pg_temp.confere('uma folga daqui a 165 dias aparece fechada para o cliente',
  not (pg_temp.dia(pg_temp.lido('d165')::date) ->> 'aberto')::boolean, pg_temp.dia(pg_temp.lido('d165')::date)::text);

insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values ('00000000-0000-4000-8000-000000000001', 1,
  (pg_temp.lido('d170')::date + time '08:00') at time zone 'America/Sao_Paulo',
  (pg_temp.lido('d170')::date + time '20:00') at time zone 'America/Sao_Paulo', 'Compromisso');
select pg_temp.confere('um dia daqui a 170 dias com o expediente todo bloqueado aparece fechado, com o motivo (dentro do prazo)',
  not (pg_temp.dia(pg_temp.lido('d170')::date) ->> 'aberto')::boolean and not (pg_temp.dia(pg_temp.lido('d170')::date) ->> 'tem_horario_livre')::boolean
    and pg_temp.dia(pg_temp.lido('d170')::date) ->> 'motivo' = 'outro',
  pg_temp.dia(pg_temp.lido('d170')::date)::text);

select pg_temp.confere('--- o domingo escolhido não tem horário da semana',
  not (pg_temp.dia(pg_temp.lido('dom')::date) ->> 'aberto')::boolean);
insert into public.horarios_especiais (salao_id, profissional_id, data, inicio, fim)
values ('00000000-0000-4000-8000-000000000001', 1, pg_temp.lido('dom')::date, '09:00', '12:00');
select pg_temp.confere('um horário especial num domingo daqui a ~5 meses abre o dia para o cliente',
  (pg_temp.dia(pg_temp.lido('dom')::date) ->> 'aberto')::boolean and pg_temp.livres(pg_temp.lido('dom')::date) > 0,
  pg_temp.dia(pg_temp.lido('dom')::date)::text);

select pg_temp.aceita('a lista de espera aceita um dia daqui a 170 dias', 'service_role', null,
  pg_temp.esperar('00900000283', pg_temp.lido('d170')::date));
select pg_temp.recusa('a lista de espera recusa um dia depois do prazo', 'service_role', null,
  pg_temp.esperar('00900000284', pg_temp.lido('d182')::date), 'data_invalida');
select pg_temp.aceita('a lista de espera aceita um dia livre daqui a 160 dias', 'service_role', null,
  pg_temp.esperar('00900000285', pg_temp.lido('d160')::date));
select pg_temp.confere('a espera no dia livre tem vaga com o prazo de 180 dias',
  (select privado.vaga_na_espera(e) from privado.lista_de_espera e where e.telefone = '00900000285'));
select pg_temp.confere('a espera no dia lotado não tem vaga',
  (select not privado.vaga_na_espera(e) from privado.lista_de_espera e where e.telefone = '00900000283'));


select pg_temp.prazo(7);
select pg_temp.confere('com o prazo menor (1 semana), o agendamento de daqui a 160 dias continua valendo',
  (select status = 'agendado' and inicio = pg_temp.as_14(pg_temp.lido('d160')::date) from public.agendamentos
   where id = (pg_temp.lido('criado')::jsonb ->> 'id')::bigint));
select pg_temp.igual('o cliente continua vendo esse agendamento em Meus agendamentos', 'anon', null,
  format($c$select to_jsonb(jsonb_array_length(public.meus_agendamentos(array[%L])))$c$, pg_temp.lido('criado')::jsonb ->> 'codigo'), '1');
select pg_temp.confere('com 1 semana, nenhum dia depois de 7 dias fica aberto',
  not exists (select 1 from jsonb_array_elements(pg_temp.dias('null', pg_temp.hoje() + 8, pg_temp.hoje() + 30)) d where (d ->> 'aberto')::boolean));
select pg_temp.confere('com 1 semana, algum dia desta semana continua aberto',
  exists (select 1 from jsonb_array_elements(pg_temp.dias('null', pg_temp.hoje(), pg_temp.hoje() + 7)) d where (d ->> 'aberto')::boolean));
select pg_temp.recusa('com 1 semana, o cliente não agenda daqui a 10 dias', 'service_role', null,
  pg_temp.agendar('00900000286', pg_temp.as_14(pg_temp.dia_util(10))), 'muito_distante');
select pg_temp.recusa('com 1 semana, a lista de espera recusa daqui a 10 dias', 'service_role', null,
  pg_temp.esperar('00900000287', pg_temp.dia_util(10)), 'data_invalida');
select pg_temp.confere('com 1 semana, a espera de daqui a 160 dias continua na lista, sem vaga por enquanto',
  (select not privado.vaga_na_espera(e) from privado.lista_de_espera e where e.telefone = '00900000285'));
select pg_temp.confere('com 1 semana, o balcão continua vendo horários daqui a 182 dias',
  jsonb_array_length(pg_temp.aceita('o balcão lê os horários de daqui a 182 dias', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
    format($c$select public.salao_horarios_livres(%L, 1, %L)$c$, pg_temp.lido('itens'), pg_temp.lido('d182'))) -> 'horarios') > 0);
select pg_temp.aceita('com 1 semana, o balcão agenda daqui a 182 dias', 'authenticated', 'a0000000-0000-4000-8000-000000000001',
  format($c$select public.salao_criar_agendamento(%L, 1, %L, null, 'Cliente Balcão Exemplo', '00900000288')$c$,
    pg_temp.lido('itens'), pg_temp.as_14(pg_temp.lido('d182')::date)));


select pg_temp.prazo(90);
select pg_temp.recusa('de volta a 90 dias: daqui a 91 dias é recusado, como antes', 'service_role', null,
  pg_temp.agendar('00900000289', now() + interval '91 days'), 'muito_distante');
select pg_temp.confere('de volta a 90 dias: o último dia aberto é o mesmo de antes (hoje + 90)',
  (select max((d ->> 'data')::date) from jsonb_array_elements(pg_temp.dias('null', pg_temp.hoje() + 80, pg_temp.hoje() + 100)) d
   where (d ->> 'aberto')::boolean) <= pg_temp.hoje() + 90);
select pg_temp.recusa('de volta a 90 dias: a lista de espera recusa hoje + 91', 'service_role', null,
  pg_temp.esperar('00900000290', pg_temp.hoje() + 91), 'data_invalida');


select pg_temp.confere('o que olha para trás não mudou: mais pedidos dos últimos 90 dias',
  (select prosrc like '%now() - interval ''90 days''%' from pg_proc where oid = 'public.vitrine(text)'::regprocedure));
select pg_temp.confere('nenhuma função do cliente ficou com 90 dias fixos para a frente',
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'privado')
      and p.proname in ('validar_horario', 'vaga_na_espera', 'dias_abertos', 'horarios_livres', 'entrar_na_lista_de_espera')
      and (p.prosrc like '%now() + interval ''90 days''%' or p.prosrc like '%v_hoje + 90%')
  ));
select pg_temp.confere('o balcão continua com 1 ano',
  (select prosrc like '%now() + interval ''1 year''%' from pg_proc where oid = 'public.salao_horarios_livres(jsonb, bigint, date)'::regprocedure));
select pg_temp.confere('as funções trocadas continuam com search_path vazio',
  not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'privado')
      and p.proname in ('validar_horario', 'vaga_na_espera', 'dias_abertos', 'horarios_livres', 'entrar_na_lista_de_espera', 'vitrine')
      and not coalesce(p.proconfig @> array['search_path=""'], false)
  ));
select pg_temp.confere('as permissões das funções do cliente não mudaram',
  has_function_privilege('anon', 'public.dias_abertos(text, jsonb, bigint, date, date, bigint, text)', 'execute')
  and has_function_privilege('anon', 'public.horarios_livres(text, jsonb, bigint, date, bigint, text)', 'execute')
  and has_function_privilege('anon', 'public.vitrine(text)', 'execute')
  and not has_function_privilege('anon', 'public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text)', 'execute')
  and has_function_privilege('service_role', 'public.entrar_na_lista_de_espera(text, jsonb, bigint, date, text, text, text, text, text, text)', 'execute'));
select pg_temp.confere('ninguém de fora executa as funções do privado trocadas',
  not has_function_privilege('anon', 'privado.validar_horario(uuid, bigint, timestamptz, timestamptz, bigint, boolean)', 'execute')
  and not has_function_privilege('authenticated', 'privado.vaga_na_espera(privado.lista_de_espera)', 'execute'));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
