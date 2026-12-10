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
    coalesce(r ->> 'erro', 'foi aceito: ' || left(coalesce(r -> 'resultado', 'null'::jsonb)::text, 200))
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

create function pg_temp.n(p_chave text) returns bigint
language sql as $$
  select valor::bigint from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.u(p_chave text) returns uuid
language sql as $$
  select valor::uuid from pg_temp.valores where chave = p_chave
$$;

create function pg_temp.hoje() returns date
language sql as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create function pg_temp.segunda(p_semanas integer) returns date
language sql as $$
  select date_trunc('week', pg_temp.hoje())::date + 7 * p_semanas
$$;

create function pg_temp.as(p_dia date, p_hora text) returns timestamptz
language sql as $$
  select (p_dia + p_hora::time) at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.local(p_momento timestamptz) returns text
language sql as $$
  select to_char(p_momento at time zone 'America/Sao_Paulo', 'YYYY-MM-DD HH24:MI')
$$;

create function pg_temp.lista(p_dados jsonb, p_campo text) returns jsonb
language sql as $$
  select coalesce(jsonb_agg(
    case when p_campo in ('inicio', 'de', 'para') then to_jsonb(pg_temp.local((e.valor ->> p_campo)::timestamptz)) else e.valor -> p_campo end
    order by e.ordem), '[]'::jsonb)
  from jsonb_array_elements(coalesce(p_dados, '[]'::jsonb)) with ordinality as e(valor, ordem)
$$;

create function pg_temp.horas(variadic p_horas timestamptz[]) returns jsonb
language sql as $$
  select coalesce(jsonb_agg(to_jsonb(pg_temp.local(h)) order by o), '[]'::jsonb) from unnest(p_horas) with ordinality as x(h, o)
$$;

create function pg_temp.rep(p_frequencia text, p_vezes integer) returns jsonb
language sql as $$
  select jsonb_build_object('frequencia', p_frequencia, 'vezes', p_vezes)
$$;

create function pg_temp.previa(p_profissional bigint, p_inicio timestamptz, p_duracao integer, p_repeticao jsonb) returns text
language sql as $$
  select format('select public.previa_da_repeticao(%s, %L, %s, %L)',
    coalesce(p_profissional::text, 'null'), p_inicio, coalesce(p_duracao::text, 'null'), p_repeticao)
$$;

create function pg_temp.repetir(p_id bigint, p_repeticao jsonb, p_fora boolean default false) returns text
language sql as $$
  select format('select public.repetir_agendamento(%s, %L, %L)', p_id, p_repeticao, p_fora)
$$;

create function pg_temp.cancelar(p_id bigint) returns text
language sql as $$
  select format('select to_jsonb(public.cancelar_este_e_os_proximos(%s))', p_id)
$$;

create function pg_temp.remarcar(p_id bigint, p_inicio timestamptz, p_profissional bigint, p_proximos boolean, p_fora boolean default false) returns text
language sql as $$
  select format('select public.salao_remarcar_agendamento(%s, %L, %s, %L, %L)',
    p_id, p_inicio, coalesce(p_profissional::text, 'null'), p_proximos, p_fora)
$$;

create function pg_temp.previa_remarcar(p_id bigint, p_inicio timestamptz, p_profissional bigint, p_proximos boolean) returns text
language sql as $$
  select format('select public.previa_da_remarcacao(%s, %L, %s, %L)', p_id, p_inicio, p_profissional, p_proximos)
$$;

create function pg_temp.marcar(p_profissional bigint, p_inicio timestamptz, p_servicos bigint[] default null, p_status text default 'agendado')
returns bigint
language plpgsql as $$
declare
  v_id bigint;
  v_duracao integer;
begin
  select coalesce(sum(s.duracao_min), 30) into v_duracao from public.servicos s where s.id = any (coalesce(p_servicos, '{}'));
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, observacoes)
  values ('00000000-0000-4000-8000-000000000001', pg_temp.n('cliente'), p_profissional, p_inicio,
    p_inicio + make_interval(mins => v_duracao), 'Observação série exemplo')
  returning id into v_id;
  insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
  select s.salao_id, v_id, s.id, coalesce(ps.preco, s.preco), s.duracao_min
  from public.servicos s
  join public.profissional_servicos ps on ps.servico_id = s.id and ps.profissional_id = p_profissional
  where s.id = any (coalesce(p_servicos, '{}'))
  order by s.id;
  update public.agendamentos a
  set valor_total = (select sum(i.preco) from public.agendamento_servicos i where i.agendamento_id = v_id),
      status = p_status,
      forma_recebida = case when p_status = 'concluido' then 'pix' end
  where a.id = v_id;
  return v_id;
end;
$$;

create function pg_temp.criado(p_resultado jsonb, p_ordem integer) returns bigint
language sql as $$
  select (p_resultado -> 'criados' -> p_ordem ->> 'id')::bigint
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000311', 'dono31@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000312', 'ana31@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000313', 'donob31@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000314', 'semsalao31@exemplo.com')
on conflict (id) do nothing;
select pg_temp.guarde('dono', 'a0000000-0000-4000-8000-000000000311');
select pg_temp.guarde('ana', 'a0000000-0000-4000-8000-000000000312');
select pg_temp.guarde('dono_b', 'a0000000-0000-4000-8000-000000000313');
select pg_temp.guarde('sem_salao', 'a0000000-0000-4000-8000-000000000314');

update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000311', 'a0000000-0000-4000-8000-000000000312');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000311', papel = 'dono', ativo = true where id = 1;
update public.salao set fuso_horario = 'America/Sao_Paulo', pix_ativo = false where id = '00000000-0000-4000-8000-000000000001';

with x as (insert into public.profissionais (salao_id, nome, papel)
  values ('00000000-0000-4000-8000-000000000001', 'Xavier Série Exemplo', 'profissional') returning id)
select pg_temp.guarde('x', id::text) from x;
with x as (insert into public.profissionais (salao_id, user_id, nome, papel)
  values ('00000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000312', 'Ana Série Exemplo', 'profissional') returning id)
select pg_temp.guarde('y', id::text) from x;
with x as (insert into public.profissionais (salao_id, nome, papel, ativo)
  values ('00000000-0000-4000-8000-000000000001', 'Zeca Desativado Exemplo', 'profissional', false) returning id)
select pg_temp.guarde('z', id::text) from x;

insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
select '00000000-0000-4000-8000-000000000001', p, d, '08:00', '18:00'
from unnest(array[pg_temp.n('x'), pg_temp.n('y')]) p, generate_series(1, 5) d;

with x as (insert into public.categorias (salao_id, nome) values ('00000000-0000-4000-8000-000000000001', 'Categoria Série Exemplo') returning id)
select pg_temp.guarde('categoria', id::text) from x;
with x as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values ('00000000-0000-4000-8000-000000000001', pg_temp.n('categoria'), 'Corte Série Exemplo', 30, 50) returning id)
select pg_temp.guarde('corte', id::text) from x;
with x as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  values ('00000000-0000-4000-8000-000000000001', pg_temp.n('categoria'), 'Barba Série Exemplo', 20, 30) returning id)
select pg_temp.guarde('barba', id::text) from x;
insert into public.profissional_servicos (salao_id, profissional_id, servico_id, preco) values
  ('00000000-0000-4000-8000-000000000001', pg_temp.n('x'), pg_temp.n('corte'), null),
  ('00000000-0000-4000-8000-000000000001', pg_temp.n('y'), pg_temp.n('corte'), 70),
  ('00000000-0000-4000-8000-000000000001', pg_temp.n('x'), pg_temp.n('barba'), null);

with x as (insert into public.clientes (salao_id, nome, telefone)
  values ('00000000-0000-4000-8000-000000000001', 'Cliente Série Exemplo', '00900003101') returning id)
select pg_temp.guarde('cliente', id::text) from x;

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000031', 'salao-b31-exemplo', 'Salão B Exemplo');
with x as (insert into public.profissionais (salao_id, user_id, nome, papel)
  values ('00000000-0000-4000-8000-000000000031', 'a0000000-0000-4000-8000-000000000313', 'Dona B Exemplo', 'dono') returning id)
select pg_temp.guarde('b_dono', id::text) from x;
insert into public.horarios_trabalho (salao_id, profissional_id, dia_semana, inicio, fim)
select '00000000-0000-4000-8000-000000000031', pg_temp.n('b_dono'), d, '08:00', '18:00' from generate_series(1, 5) d;
with x as (insert into public.clientes (salao_id, nome, telefone)
  values ('00000000-0000-4000-8000-000000000031', 'Cliente B Exemplo', '00900003102') returning id)
select pg_temp.guarde('b_cliente', id::text) from x;
with x as (insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim)
  values ('00000000-0000-4000-8000-000000000031', pg_temp.n('b_cliente'), pg_temp.n('b_dono'),
    pg_temp.as(pg_temp.segunda(2), '10:00'), pg_temp.as(pg_temp.segunda(2), '10:30')) returning id)
select pg_temp.guarde('b_ag', id::text) from x;

select pg_temp.guarde('s2', pg_temp.segunda(2)::text);
create function pg_temp.d(p_dias integer) returns date
language sql as $$ select pg_temp.lido('s2')::date + p_dias $$;


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('a tabela de séries tem RLS ligado',
  (select c.relrowsecurity from pg_class c where c.oid = 'public.series'::regclass));
select pg_temp.confere('anon não lê nem grava séries',
  not has_table_privilege('anon', 'public.series', 'select, insert, update, delete'));
select pg_temp.confere('a equipe só lê as séries (grava só pelas funções)',
  has_table_privilege('authenticated', 'public.series', 'select')
  and not has_table_privilege('authenticated', 'public.series', 'insert, update, delete, truncate'));
select pg_temp.confere('a equipe lê a coluna serie_id e não muda',
  has_column_privilege('authenticated', 'public.agendamentos', 'serie_id', 'select')
  and not has_column_privilege('authenticated', 'public.agendamentos', 'serie_id', 'update')
  and not has_column_privilege('anon', 'public.agendamentos', 'serie_id', 'select'));
select pg_temp.confere('anon não chama nenhuma função nova',
  not has_function_privilege('anon', 'public.previa_da_repeticao(bigint, timestamptz, integer, jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.repetir_agendamento(bigint, jsonb, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.salao_criar_agendamento_repetido(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, jsonb, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.cancelar_este_e_os_proximos(bigint)', 'execute')
  and not has_function_privilege('anon', 'public.previa_da_remarcacao(bigint, timestamptz, bigint, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.salao_remarcar_agendamento(bigint, timestamptz, bigint, boolean, boolean)', 'execute'));
select pg_temp.confere('a equipe chama as seis funções novas',
  has_function_privilege('authenticated', 'public.previa_da_repeticao(bigint, timestamptz, integer, jsonb)', 'execute')
  and has_function_privilege('authenticated', 'public.repetir_agendamento(bigint, jsonb, boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.salao_criar_agendamento_repetido(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer, jsonb, boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.cancelar_este_e_os_proximos(bigint)', 'execute')
  and has_function_privilege('authenticated', 'public.previa_da_remarcacao(bigint, timestamptz, bigint, boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.salao_remarcar_agendamento(bigint, timestamptz, bigint, boolean, boolean)', 'execute'));
select pg_temp.confere('as funções de apoio do esquema privado ficam fechadas para a API',
  not exists (
    select 1 from pg_proc p
    where p.pronamespace = 'privado'::regnamespace
      and p.proname in ('data_da_repeticao', 'horarios_da_repeticao', 'situacao_do_horario', 'pode_marcar', 'copiar_para_a_serie',
        'este_e_os_proximos', 'trocar_horario', 'agendamento_da_equipe', 'conferir_novo_profissional', 'conferir_remarcacao')
      and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
  )
  and (select count(*) from pg_proc p where p.pronamespace = 'privado'::regnamespace
       and p.proname in ('data_da_repeticao', 'horarios_da_repeticao', 'situacao_do_horario', 'pode_marcar', 'copiar_para_a_serie',
         'este_e_os_proximos', 'trocar_horario', 'agendamento_da_equipe', 'conferir_novo_profissional', 'conferir_remarcacao')) = 10);
select pg_temp.confere('as funções novas são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 6 from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('previa_da_repeticao', 'repetir_agendamento', 'salao_criar_agendamento_repetido',
       'cancelar_este_e_os_proximos', 'previa_da_remarcacao', 'salao_remarcar_agendamento')));


select pg_temp.confere('--- DATAS DA REPETIÇÃO', true);

select pg_temp.confere('toda semana, a cada 2, 3 e 4 semanas',
  privado.data_da_repeticao('2026-01-05', 'semanal', 1) = '2026-01-12'
  and privado.data_da_repeticao('2026-01-05', '2_semanas', 2) = '2026-02-02'
  and privado.data_da_repeticao('2026-01-05', '3_semanas', 1) = '2026-01-26'
  and privado.data_da_repeticao('2026-01-05', '4_semanas', 3) = '2026-03-30');
select pg_temp.confere('todo mês no dia 31 cai no último dia dos meses curtos e volta ao 31',
  privado.data_da_repeticao('2026-01-31', 'mensal', 1) = '2026-02-28'
  and privado.data_da_repeticao('2026-01-31', 'mensal', 2) = '2026-03-31'
  and privado.data_da_repeticao('2026-01-31', 'mensal', 3) = '2026-04-30'
  and privado.data_da_repeticao('2028-01-31', 'mensal', 1) = '2028-02-29');


select pg_temp.confere('--- PRÉVIA', true);

select pg_temp.guarde('r', pg_temp.aceita('o dono vê a prévia de 4 vezes, toda semana', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '10:00'), 30, pg_temp.rep('semanal', 4)))::text);
select pg_temp.confere('a prévia lista as 3 próximas datas, no mesmo horário, todas livres',
  pg_temp.lista(pg_temp.lido('r')::jsonb, 'inicio') = pg_temp.horas(pg_temp.as(pg_temp.d(7), '10:00'), pg_temp.as(pg_temp.d(14), '10:00'), pg_temp.as(pg_temp.d(21), '10:00'))
  and pg_temp.lista(pg_temp.lido('r')::jsonb, 'situacao') = '["livre", "livre", "livre"]', pg_temp.lido('r'));

select pg_temp.guarde('ocupa', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(7), '10:00'))::text);
insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo)
values ('00000000-0000-4000-8000-000000000001', pg_temp.n('x'), pg_temp.as(pg_temp.d(14), '09:00'), pg_temp.as(pg_temp.d(14), '12:00'), 'Bloqueio série exemplo');

select pg_temp.guarde('r', pg_temp.aceita('prévia com horário ocupado e bloqueio', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '10:00'), 30, pg_temp.rep('semanal', 5)))::text);
select pg_temp.confere('a prévia avisa o horário ocupado e o bloqueio',
  pg_temp.lista(pg_temp.lido('r')::jsonb, 'situacao') = '["ocupado", "bloqueado", "livre", "livre"]', pg_temp.lido('r'));
select pg_temp.guarde('r', pg_temp.aceita('prévia num sábado (dia de folga)', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(5), '10:00'), 30, pg_temp.rep('semanal', 3)))::text);
select pg_temp.confere('a prévia avisa a folga',
  pg_temp.lista(pg_temp.lido('r')::jsonb, 'situacao') = '["folga", "folga"]', pg_temp.lido('r'));
select pg_temp.guarde('r', pg_temp.aceita('prévia depois do expediente', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '17:45'), 30, pg_temp.rep('2_semanas', 3)))::text);
select pg_temp.confere('a prévia avisa o horário fora do expediente (a cada 2 semanas)',
  pg_temp.lista(pg_temp.lido('r')::jsonb, 'situacao') = '["fora_do_expediente", "fora_do_expediente"]'
  and pg_temp.lista(pg_temp.lido('r')::jsonb, 'inicio') = pg_temp.horas(pg_temp.as(pg_temp.d(14), '17:45'), pg_temp.as(pg_temp.d(28), '17:45')),
  pg_temp.lido('r'));
select pg_temp.guarde('r', pg_temp.aceita('prévia a partir de um atendimento antigo', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.hoje() - 28, '10:00'), 30, pg_temp.rep('semanal', 4)))::text);
select pg_temp.confere('as datas que já passaram aparecem como já passou',
  pg_temp.lista(pg_temp.lido('r')::jsonb, 'situacao') = '["ja_passou", "ja_passou", "ja_passou"]', pg_temp.lido('r'));
select pg_temp.guarde('r', pg_temp.aceita('prévia todo mês', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(1), '11:00'), 30, pg_temp.rep('mensal', 3)))::text);
select pg_temp.confere('todo mês repete no mesmo dia do mês',
  pg_temp.lista(pg_temp.lido('r')::jsonb, 'inicio') = pg_temp.horas(
    pg_temp.as((pg_temp.d(1) + interval '1 month')::date, '11:00'), pg_temp.as((pg_temp.d(1) + interval '2 months')::date, '11:00')),
  pg_temp.lido('r'));
select pg_temp.guarde('r', pg_temp.aceita('prévia até uma data', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30,
    jsonb_build_object('frequencia', 'semanal', 'ate', pg_temp.d(14)::text)))::text);
select pg_temp.confere('até uma data inclui a própria data',
  pg_temp.lista(pg_temp.lido('r')::jsonb, 'inicio') = pg_temp.horas(pg_temp.as(pg_temp.d(7), '15:00'), pg_temp.as(pg_temp.d(14), '15:00')),
  pg_temp.lido('r'));
select pg_temp.aceita('até exatamente 1 ano a partir de hoje é aceito', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30,
    jsonb_build_object('frequencia', 'semanal', 'ate', (pg_temp.hoje() + interval '1 year')::date::text)));
select pg_temp.recusa('até 1 ano e 1 dia é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30,
    jsonb_build_object('frequencia', 'semanal', 'ate', (pg_temp.hoje() + interval '1 year' + interval '1 day')::date::text)), 'repeticao_muito_longa');
select pg_temp.igual('52 vezes toda semana a partir de amanhã cabe em 1 ano', 'authenticated', pg_temp.u('dono'),
  'select to_jsonb(jsonb_array_length(' || substr(pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.hoje() + 1, '15:00'), 30, pg_temp.rep('semanal', 52)), 8) || '))', '51');
select pg_temp.recusa('52 vezes começando daqui a 3 semanas passa de 1 ano', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(3), '15:00'), 30, pg_temp.rep('semanal', 52)), 'repeticao_muito_longa');
select pg_temp.recusa('repetição ' || r::text || ' é recusada', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30, r), 'repeticao_invalida')
from unnest(array[
  '{"frequencia": "diaria", "vezes": 3}', '{"vezes": 3}', '{"frequencia": "semanal", "vezes": 1}',
  '{"frequencia": "semanal", "vezes": 53}', '{"frequencia": "semanal", "vezes": 2.5}', '{"frequencia": "semanal", "vezes": "3"}',
  '{"frequencia": "semanal"}', '{"frequencia": "semanal", "vezes": 3, "ate": "2030-01-01"}',
  '{"frequencia": "semanal", "ate": "2026-02-30"}', '{"frequencia": "semanal", "ate": "amanhã"}', '[]', 'null'
]::jsonb[]) r;
select pg_temp.recusa('até uma data antes da próxima vez é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30,
    jsonb_build_object('frequencia', 'semanal', 'ate', pg_temp.d(3)::text)), 'repeticao_invalida');
select pg_temp.recusa('duração ' || coalesce(m::text, 'vazia') || ' é recusada', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), m, pg_temp.rep('semanal', 3)), 'horario_invalido')
from unnest(array[0, 721, null]) m;
select pg_temp.recusa('prévia sem profissional é recusada', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(null, pg_temp.as(pg_temp.d(0), '15:00'), 30, pg_temp.rep('semanal', 3)), 'profissional_invalido');
select pg_temp.recusa('prévia com profissional desativado é recusada', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa(pg_temp.n('z'), pg_temp.as(pg_temp.d(0), '15:00'), 30, pg_temp.rep('semanal', 3)), 'profissional_invalido');
select pg_temp.recusa('a profissional não vê a prévia na agenda de outro', 'authenticated', pg_temp.u('ana'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30, pg_temp.rep('semanal', 3)), 'sem_permissao');
select pg_temp.aceita('a profissional vê a prévia na própria agenda', 'authenticated', pg_temp.u('ana'),
  pg_temp.previa(pg_temp.n('y'), pg_temp.as(pg_temp.d(0), '15:00'), 30, pg_temp.rep('semanal', 3)));
select pg_temp.recusa('conta sem salão não vê prévia', 'authenticated', pg_temp.u('sem_salao'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30, pg_temp.rep('semanal', 3)), 'sem_permissao');
select pg_temp.recusa('anon não vê prévia', 'anon', null,
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30, pg_temp.rep('semanal', 3)), 'permission denied');


select pg_temp.confere('--- REPETIR UM AGENDAMENTO', true);

select pg_temp.guarde('o1', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '10:00'), array[pg_temp.n('corte')])::text);
select pg_temp.guarde('series_antes', (select count(*)::text from public.series));
select pg_temp.guarde('r', pg_temp.aceita('o dono repete o atendimento 5 vezes, toda semana', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o1'), pg_temp.rep('semanal', 5)))::text);
select pg_temp.confere('marca as datas livres e pula a ocupada e a bloqueada',
  pg_temp.lista(pg_temp.lido('r')::jsonb -> 'criados', 'inicio') = pg_temp.horas(pg_temp.as(pg_temp.d(21), '10:00'), pg_temp.as(pg_temp.d(28), '10:00'))
  and pg_temp.lista(pg_temp.lido('r')::jsonb -> 'pulados', 'inicio') = pg_temp.horas(pg_temp.as(pg_temp.d(7), '10:00'), pg_temp.as(pg_temp.d(14), '10:00'))
  and pg_temp.lista(pg_temp.lido('r')::jsonb -> 'pulados', 'situacao') = '["ocupado", "bloqueado"]', pg_temp.lido('r'));
select pg_temp.guarde('serie1', pg_temp.lido('r')::jsonb ->> 'serie_id');
select pg_temp.guarde('o1_c1', pg_temp.criado(pg_temp.lido('r')::jsonb, 0)::text);
select pg_temp.guarde('o1_c2', pg_temp.criado(pg_temp.lido('r')::jsonb, 1)::text);
select pg_temp.confere('o atendimento de origem entra na série, e a série guarda a frequência',
  (select a.serie_id = pg_temp.n('serie1') from public.agendamentos a where a.id = pg_temp.n('o1'))
  and (select s.frequencia = 'semanal' and s.salao_id = '00000000-0000-4000-8000-000000000001' from public.series s where s.id = pg_temp.n('serie1'))
  and (select count(*) from public.series)::text = (pg_temp.lido('series_antes')::integer + 1)::text);
select pg_temp.confere('cada data vira um agendamento normal igual ao de origem',
  (select bool_and(a.cliente_id = o.cliente_id and a.profissional_id = o.profissional_id and a.observacoes = o.observacoes
     and a.fim - a.inicio = o.fim - o.inicio and a.status = 'agendado' and a.codigo_hash is null and a.forma_pagamento = 'salao'
     and a.valor_total = 50 and a.serie_id = pg_temp.n('serie1') and not a.pago and a.forma_recebida is null)
   from public.agendamentos a, public.agendamentos o
   where o.id = pg_temp.n('o1') and a.id in (pg_temp.n('o1_c1'), pg_temp.n('o1_c2'))));
select pg_temp.confere('os serviços e preços são copiados',
  (select jsonb_agg(jsonb_build_array(i.servico_id, i.preco, i.duracao_min) order by i.agendamento_id)
   from public.agendamento_servicos i where i.agendamento_id in (pg_temp.n('o1_c1'), pg_temp.n('o1_c2')))
  = jsonb_build_array(jsonb_build_array(pg_temp.n('corte'), 50.00, 30), jsonb_build_array(pg_temp.n('corte'), 50.00, 30)));
select pg_temp.igual('a equipe vê a série do agendamento', 'authenticated', pg_temp.u('dono'),
  format('select to_jsonb(s.frequencia) from public.agendamentos a join public.series s on s.id = a.serie_id where a.id = %s', pg_temp.n('o1_c1')),
  '"semanal"');
select pg_temp.recusa('repetir de novo o mesmo atendimento é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o1'), pg_temp.rep('semanal', 3)), 'ja_repete');
select pg_temp.recusa('repetir um do meio da série é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o1_c1'), pg_temp.rep('semanal', 3)), 'ja_repete');
select pg_temp.guarde('r', pg_temp.aceita('repetir o último da série continua a repetição', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o1_c2'), pg_temp.rep('semanal', 2)))::text);
select pg_temp.confere('o último passa para a série nova, com a data seguinte',
  pg_temp.lista(pg_temp.lido('r')::jsonb -> 'criados', 'inicio') = pg_temp.horas(pg_temp.as(pg_temp.d(35), '10:00'))
  and (select a.serie_id = (pg_temp.lido('r')::jsonb ->> 'serie_id')::bigint from public.agendamentos a where a.id = pg_temp.n('o1_c2')),
  pg_temp.lido('r'));

select pg_temp.guarde('o2', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(-2), '14:00'), array[pg_temp.n('corte')], 'concluido')::text);
update public.agendamentos set valor_total = 45 where id = pg_temp.n('o2');
select pg_temp.guarde('r', pg_temp.aceita('repetir um atendimento já concluído, a cada 4 semanas', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o2'), pg_temp.rep('4_semanas', 3)))::text);
select pg_temp.confere('as novas datas ficam agendadas, com o preço do serviço e não o valor recebido',
  pg_temp.lista(pg_temp.lido('r')::jsonb -> 'criados', 'inicio') = pg_temp.horas(pg_temp.as(pg_temp.segunda(2), '14:00'), pg_temp.as(pg_temp.segunda(6), '14:00'))
  and (select bool_and(a.status = 'agendado' and a.valor_total = 50 and a.forma_recebida is null) from public.agendamentos a
       where a.id in (pg_temp.criado(pg_temp.lido('r')::jsonb, 0), pg_temp.criado(pg_temp.lido('r')::jsonb, 1)))
  and (select a.status = 'concluido' and a.valor_total = 45 from public.agendamentos a where a.id = pg_temp.n('o2')),
  pg_temp.lido('r'));

select pg_temp.guarde('o3', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(-3), '09:00'))::text);
select pg_temp.guarde('series_antes', (select count(*)::text from public.series));
select pg_temp.recusa('se nenhuma data dá para marcar, nada é criado', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o3'), pg_temp.rep('semanal', 3)), 'nenhuma_data_livre');
select pg_temp.confere('a série recusada não ficou gravada',
  (select count(*) from public.series)::text = pg_temp.lido('series_antes')
  and (select serie_id is null from public.agendamentos where id = pg_temp.n('o3')));

select pg_temp.guarde('o4', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(5), '10:00'))::text);
select pg_temp.recusa('no dia de folga, sem "marcar mesmo assim", nada é marcado', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o4'), pg_temp.rep('semanal', 3)), 'nenhuma_data_livre');
select pg_temp.guarde('r', pg_temp.aceita('no dia de folga, com "marcar mesmo assim", marca', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o4'), pg_temp.rep('semanal', 3), true))::text);
select pg_temp.confere('marcou as duas datas de folga',
  pg_temp.lista(pg_temp.lido('r')::jsonb -> 'criados', 'situacao') = '["folga", "folga"]', pg_temp.lido('r'));
select pg_temp.guarde('o5', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '19:00'))::text);
select pg_temp.guarde('r', pg_temp.aceita('fora do expediente, com "marcar mesmo assim", marca', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o5'), pg_temp.rep('semanal', 3), true))::text);
select pg_temp.confere('marcou as duas datas fora do expediente',
  pg_temp.lista(pg_temp.lido('r')::jsonb -> 'criados', 'situacao') = '["fora_do_expediente", "fora_do_expediente"]', pg_temp.lido('r'));

select pg_temp.guarde('o6', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '12:00'))::text);
update public.agendamentos set status = 'cancelado' where id = pg_temp.n('o6');
select pg_temp.recusa('atendimento cancelado não se repete', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o6'), pg_temp.rep('semanal', 3)), 'mudanca_invalida');
select pg_temp.guarde('o7', pg_temp.marcar(pg_temp.n('y'), pg_temp.as(pg_temp.d(0), '11:00'), array[pg_temp.n('corte')])::text);
select pg_temp.aceita('a profissional repete um atendimento da própria agenda', 'authenticated', pg_temp.u('ana'),
  pg_temp.repetir(pg_temp.n('o7'), pg_temp.rep('semanal', 2)));
select pg_temp.confere('a cópia da profissional sai com o preço dela',
  (select a.valor_total = 70 and a.profissional_id = pg_temp.n('y') from public.agendamentos a
   where a.serie_id = (select serie_id from public.agendamentos where id = pg_temp.n('o7')) and a.id <> pg_temp.n('o7')));
select pg_temp.guarde('o8', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '16:00'))::text);
select pg_temp.recusa('a profissional não repete atendimento de outro', 'authenticated', pg_temp.u('ana'),
  pg_temp.repetir(pg_temp.n('o8'), pg_temp.rep('semanal', 3)), 'nao_encontrado');
select pg_temp.recusa('conta sem salão não repete', 'authenticated', pg_temp.u('sem_salao'),
  pg_temp.repetir(pg_temp.n('o8'), pg_temp.rep('semanal', 3)), 'nao_encontrado');
select pg_temp.recusa('anon não repete', 'anon', null, pg_temp.repetir(pg_temp.n('o8'), pg_temp.rep('semanal', 3)), 'permission denied');
select pg_temp.recusa('repetição inválida não cria nada', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o8'), '{"frequencia": "semanal", "vezes": 99}'), 'repeticao_invalida');

update public.salao set pix_ativo = true, pix_tipo_chave = 'aleatoria', pix_chave = '123e4567-e89b-42d3-a456-426614174000',
  pix_nome = 'Salao Exemplo', pix_cidade = 'Cidade Exemplo', pix_cobranca = 'inteiro', pix_sinal = null
where id = '00000000-0000-4000-8000-000000000001';
select pg_temp.guarde('o9', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), array[pg_temp.n('corte')])::text);
update public.agendamentos set forma_pagamento = 'pix', valor_pix = 50, pago = true where id = pg_temp.n('o9');
select pg_temp.guarde('r', pg_temp.aceita('repetir um atendimento com Pix', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('o9'), pg_temp.rep('semanal', 2)))::text);
select pg_temp.confere('a cópia continua no Pix, com o valor do Pix e ainda não paga',
  (select a.forma_pagamento = 'pix' and a.valor_pix = 50 and not a.pago from public.agendamentos a
   where a.id = pg_temp.criado(pg_temp.lido('r')::jsonb, 0)), pg_temp.lido('r'));
update public.salao set pix_ativo = false where id = '00000000-0000-4000-8000-000000000001';


select pg_temp.confere('--- NOVO AGENDAMENTO NO BALCÃO JÁ REPETINDO', true);

select pg_temp.guarde('r', pg_temp.aceita('o dono marca no balcão já repetindo 3 vezes', 'authenticated', pg_temp.u('dono'),
  format($c$select public.salao_criar_agendamento_repetido(%L, %s, %L, %s, null, null, null, 'salao', null, %L, false)$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.n('corte'))), pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '16:30'),
    pg_temp.n('cliente'), pg_temp.rep('semanal', 3)))::text);
select pg_temp.guarde('b1', pg_temp.lido('r')::jsonb ->> 'agendamento_id');
select pg_temp.guarde('b2', pg_temp.criado(pg_temp.lido('r')::jsonb, 0)::text);
select pg_temp.guarde('b3', pg_temp.criado(pg_temp.lido('r')::jsonb, 1)::text);
select pg_temp.confere('o primeiro e as duas repetições ficam na mesma série',
  (select count(*) = 3 and count(distinct a.serie_id) = 1 and min(a.serie_id) is not null
   from public.agendamentos a where a.id in (pg_temp.n('b1'), pg_temp.n('b2'), pg_temp.n('b3'))), pg_temp.lido('r'));
select pg_temp.guarde('clientes_antes', (select count(*)::text from public.clientes));
select pg_temp.guarde('ags_antes', (select count(*)::text from public.agendamentos));
select pg_temp.recusa('repetição inválida no balcão não marca nem o primeiro', 'authenticated', pg_temp.u('dono'),
  format($c$select public.salao_criar_agendamento_repetido(%L, %s, %L, null, 'Cliente Novo Exemplo', '00900003103', null, 'salao', null, %L, false)$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.n('corte'))), pg_temp.n('x'), pg_temp.as(pg_temp.d(1), '09:00'),
    '{"frequencia": "semanal", "vezes": 0}'), 'repeticao_invalida');
select pg_temp.confere('nem o agendamento nem o cliente novo ficaram gravados',
  (select count(*)::text from public.clientes) = pg_temp.lido('clientes_antes')
  and (select count(*)::text from public.agendamentos) = pg_temp.lido('ags_antes'));
select pg_temp.recusa('a profissional não marca série na agenda de outro', 'authenticated', pg_temp.u('ana'),
  format($c$select public.salao_criar_agendamento_repetido(%L, %s, %L, %s, null, null, null, 'salao', null, %L, false)$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.n('corte'))), pg_temp.n('x'), pg_temp.as(pg_temp.d(1), '09:00'),
    pg_temp.n('cliente'), pg_temp.rep('semanal', 3)), 'sem_permissao');


select pg_temp.confere('--- CANCELAR ESTE E OS PRÓXIMOS', true);

select pg_temp.igual('o dono cancela o segundo e os próximos', 'authenticated', pg_temp.u('dono'), pg_temp.cancelar(pg_temp.n('b2')), '2');
select pg_temp.confere('o primeiro continua agendado; o segundo e o terceiro foram cancelados',
  (select jsonb_agg(a.status order by a.inicio) from public.agendamentos a where a.id in (pg_temp.n('b1'), pg_temp.n('b2'), pg_temp.n('b3')))
  = '["agendado", "cancelado", "cancelado"]');
select pg_temp.recusa('cancelar de novo é recusado', 'authenticated', pg_temp.u('dono'), pg_temp.cancelar(pg_temp.n('b2')), 'mudanca_invalida');
select pg_temp.recusa('atendimento sem série não usa "este e os próximos"', 'authenticated', pg_temp.u('dono'),
  pg_temp.cancelar(pg_temp.n('o8')), 'nao_e_serie');

insert into public.series (salao_id, frequencia) values ('00000000-0000-4000-8000-000000000001', 'semanal');
select pg_temp.guarde('serie_p', (select max(id)::text from public.series));
select pg_temp.guarde('p1', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(-2), '08:00'))::text);
select pg_temp.guarde('p2', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(-1), '08:00'))::text);
select pg_temp.guarde('p3', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '08:00'))::text);
select pg_temp.guarde('p4', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(7), '08:00'))::text);
update public.agendamentos set serie_id = pg_temp.n('serie_p') where id in (pg_temp.n('p1'), pg_temp.n('p2'), pg_temp.n('p3'), pg_temp.n('p4'));
select pg_temp.igual('cancelar a partir de um que já passou cancela ele e os que ainda vão acontecer', 'authenticated', pg_temp.u('dono'),
  pg_temp.cancelar(pg_temp.n('p1')), '3');
select pg_temp.confere('o que já passou no meio nunca muda',
  (select jsonb_agg(a.status order by a.inicio) from public.agendamentos a where a.serie_id = pg_temp.n('serie_p'))
  = '["cancelado", "agendado", "cancelado", "cancelado"]');

select pg_temp.guarde('r', pg_temp.rodar('authenticated', pg_temp.u('ana'),
  pg_temp.repetir(pg_temp.marcar(pg_temp.n('y'), pg_temp.as(pg_temp.d(0), '12:30'), array[pg_temp.n('corte')]), pg_temp.rep('semanal', 3))) ->> 'resultado');
select pg_temp.guarde('q1', (select id::text from public.agendamentos where serie_id = (pg_temp.lido('r')::jsonb ->> 'serie_id')::bigint order by inicio limit 1));
select pg_temp.guarde('q2', pg_temp.criado(pg_temp.lido('r')::jsonb, 0)::text);
select pg_temp.guarde('q3', pg_temp.criado(pg_temp.lido('r')::jsonb, 1)::text);
update public.agendamentos set profissional_id = pg_temp.n('x') where id = pg_temp.n('q2');
select pg_temp.igual('a profissional cancela este e os próximos só da própria agenda', 'authenticated', pg_temp.u('ana'),
  pg_temp.cancelar(pg_temp.n('q1')), '2');
select pg_temp.confere('o que foi passado para outro profissional continua agendado',
  (select jsonb_agg(a.status order by a.inicio) from public.agendamentos a where a.id in (pg_temp.n('q1'), pg_temp.n('q2'), pg_temp.n('q3')))
  = '["cancelado", "agendado", "cancelado"]');
select pg_temp.recusa('a profissional não cancela a série de outro', 'authenticated', pg_temp.u('ana'),
  pg_temp.cancelar(pg_temp.n('o1_c1')), 'nao_encontrado');
select pg_temp.recusa('anon não cancela', 'anon', null, pg_temp.cancelar(pg_temp.n('o1_c1')), 'permission denied');


select pg_temp.confere('--- REMARCAR', true);

select pg_temp.guarde('r', pg_temp.rodar('authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(7), '13:00'), array[pg_temp.n('corte')]), pg_temp.rep('semanal', 4))) ->> 'resultado');
select pg_temp.guarde('serie_r', pg_temp.lido('r')::jsonb ->> 'serie_id');
select pg_temp.guarde('r1', (select id::text from public.agendamentos where serie_id = pg_temp.n('serie_r') order by inicio limit 1));
select pg_temp.guarde('r2', pg_temp.criado(pg_temp.lido('r')::jsonb, 0)::text);
select pg_temp.guarde('r3', pg_temp.criado(pg_temp.lido('r')::jsonb, 1)::text);
select pg_temp.guarde('r4', pg_temp.criado(pg_temp.lido('r')::jsonb, 2)::text);

select pg_temp.guarde('v', pg_temp.aceita('prévia de remarcar este e os próximos 2 horas depois', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa_remarcar(pg_temp.n('r2'), pg_temp.as(pg_temp.d(14), '15:00'), pg_temp.n('x'), true))::text);
select pg_temp.confere('a prévia mostra de quando para quando cada um vai',
  pg_temp.lista(pg_temp.lido('v')::jsonb, 'de') = pg_temp.horas(pg_temp.as(pg_temp.d(14), '13:00'), pg_temp.as(pg_temp.d(21), '13:00'), pg_temp.as(pg_temp.d(28), '13:00'))
  and pg_temp.lista(pg_temp.lido('v')::jsonb, 'para') = pg_temp.horas(pg_temp.as(pg_temp.d(14), '15:00'), pg_temp.as(pg_temp.d(21), '15:00'), pg_temp.as(pg_temp.d(28), '15:00'))
  and pg_temp.lista(pg_temp.lido('v')::jsonb, 'situacao') = '["livre", "livre", "livre"]', pg_temp.lido('v'));

select pg_temp.aceita('o dono remarca só este', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('r2'), pg_temp.as(pg_temp.d(14), '14:00'), pg_temp.n('x'), false));
select pg_temp.confere('só este mudou, e continua na série',
  (select jsonb_agg(pg_temp.local(a.inicio) order by a.id) from public.agendamentos a where a.serie_id = pg_temp.n('serie_r'))
  = pg_temp.horas(pg_temp.as(pg_temp.d(7), '13:00'), pg_temp.as(pg_temp.d(14), '14:00'), pg_temp.as(pg_temp.d(21), '13:00'), pg_temp.as(pg_temp.d(28), '13:00'))
  and (select a.fim - a.inicio = interval '30 minutes' from public.agendamentos a where a.id = pg_temp.n('r2')));
select pg_temp.guarde('v', pg_temp.aceita('o dono passa este e os próximos para o dia seguinte', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('r3'), pg_temp.as(pg_temp.d(22), '13:00'), pg_temp.n('x'), true))::text);
select pg_temp.confere('este e o próximo mudaram de dia; os de antes ficaram',
  (select jsonb_agg(pg_temp.local(a.inicio) order by a.id) from public.agendamentos a where a.serie_id = pg_temp.n('serie_r'))
  = pg_temp.horas(pg_temp.as(pg_temp.d(7), '13:00'), pg_temp.as(pg_temp.d(14), '14:00'), pg_temp.as(pg_temp.d(22), '13:00'), pg_temp.as(pg_temp.d(29), '13:00'))
  and jsonb_array_length(pg_temp.lido('v')::jsonb -> 'movidos') = 2, pg_temp.lido('v'));

select pg_temp.guarde('r', pg_temp.rodar('authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.d(7), '08:30'), array[pg_temp.n('corte')]), pg_temp.rep('semanal', 3))) ->> 'resultado');
select pg_temp.guarde('serie_t', pg_temp.lido('r')::jsonb ->> 'serie_id');
select pg_temp.guarde('t1', (select id::text from public.agendamentos where serie_id = pg_temp.n('serie_t') order by inicio limit 1));
select pg_temp.aceita('passar a série uma semana para a frente (cai no horário do próximo) funciona', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('t1'), pg_temp.as(pg_temp.d(14), '08:30'), pg_temp.n('x'), true));
select pg_temp.confere('a série inteira andou uma semana',
  (select jsonb_agg(pg_temp.local(a.inicio) order by a.inicio) from public.agendamentos a where a.serie_id = pg_temp.n('serie_t'))
  = pg_temp.horas(pg_temp.as(pg_temp.d(14), '08:30'), pg_temp.as(pg_temp.d(21), '08:30'), pg_temp.as(pg_temp.d(28), '08:30')));

select pg_temp.guarde('r', pg_temp.rodar('authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(4), '10:30'), array[pg_temp.n('corte')]), pg_temp.rep('semanal', 2))) ->> 'resultado');
select pg_temp.guarde('serie_u', pg_temp.lido('r')::jsonb ->> 'serie_id');
select pg_temp.guarde('u1', (select id::text from public.agendamentos where serie_id = pg_temp.n('serie_u') order by inicio limit 1));
select pg_temp.aceita('o dono passa este e os próximos para a Ana', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('u1'), pg_temp.as(pg_temp.segunda(4), '10:30'), pg_temp.n('y'), true));
select pg_temp.confere('os dois foram para a Ana, com o preço dela',
  (select bool_and(a.profissional_id = pg_temp.n('y') and a.valor_total = 70) from public.agendamentos a where a.serie_id = pg_temp.n('serie_u'))
  and (select bool_and(i.preco = 70) from public.agendamento_servicos i join public.agendamentos a on a.id = i.agendamento_id
       where a.serie_id = pg_temp.n('serie_u')));

select pg_temp.guarde('w1', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(5), '11:00'), array[pg_temp.n('barba')])::text);
select pg_temp.recusa('passar para quem não faz o serviço é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '11:00'), pg_temp.n('y'), false), 'profissional_nao_faz_o_servico');
select pg_temp.recusa('remarcar para um horário ocupado é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.d(7), '10:00'), pg_temp.n('x'), false), 'horario_ocupado');
select pg_temp.recusa('remarcar para um bloqueio é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.d(14), '11:00'), pg_temp.n('x'), false), 'horario_bloqueado');
select pg_temp.recusa('remarcar fora do expediente sem confirmar é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '19:00'), pg_temp.n('x'), false), 'fora_do_expediente');
select pg_temp.recusa('remarcar para a folga sem confirmar é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5) + 5, '11:00'), pg_temp.n('x'), false), 'fora_do_expediente');
select pg_temp.aceita('remarcar fora do expediente confirmando é aceito', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '19:00'), pg_temp.n('x'), false, true));
select pg_temp.recusa('remarcar para mais de 1 ano é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.hoje() + 400, '11:00'), pg_temp.n('x'), false), 'muito_distante');
select pg_temp.recusa('"este e os próximos" sem série é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '12:00'), pg_temp.n('x'), true), 'nao_e_serie');
select pg_temp.recusa('remarcar um que já passou é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('p2'), pg_temp.as(pg_temp.segunda(5), '12:00'), pg_temp.n('x'), false), 'ja_passou');
select pg_temp.recusa('remarcar um cancelado é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('b2'), pg_temp.as(pg_temp.segunda(5), '12:00'), pg_temp.n('x'), false), 'mudanca_invalida');
select pg_temp.recusa('remarcar sem horário é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), null, pg_temp.n('x'), false), 'horario_invalido');

select pg_temp.guarde('r', pg_temp.rodar('authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(4), '15:00'), array[pg_temp.n('corte')]), pg_temp.rep('semanal', 2))) ->> 'resultado');
select pg_temp.guarde('serie_v', pg_temp.lido('r')::jsonb ->> 'serie_id');
select pg_temp.guarde('v1', (select id::text from public.agendamentos where serie_id = pg_temp.n('serie_v') order by inicio limit 1));
select pg_temp.guarde('v2', pg_temp.criado(pg_temp.lido('r')::jsonb, 0)::text);
select pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(5), '16:00'));
select pg_temp.guarde('v', pg_temp.aceita('remarcar a série quando um dos próximos não cabe', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('v1'), pg_temp.as(pg_temp.segunda(4), '16:00'), pg_temp.n('x'), true))::text);
select pg_temp.confere('o que não cabe fica onde estava e volta na lista de pulados',
  pg_temp.lista(pg_temp.lido('v')::jsonb -> 'pulados', 'situacao') = '["ocupado"]'
  and (select pg_temp.local(a.inicio) from public.agendamentos a where a.id = pg_temp.n('v1')) = pg_temp.local(pg_temp.as(pg_temp.segunda(4), '16:00'))
  and (select pg_temp.local(a.inicio) from public.agendamentos a where a.id = pg_temp.n('v2')) = pg_temp.local(pg_temp.as(pg_temp.segunda(5), '15:00')),
  pg_temp.lido('v'));
select pg_temp.guarde('v', pg_temp.aceita('a prévia avisa o horário ocupado', 'authenticated', pg_temp.u('dono'),
  pg_temp.previa_remarcar(pg_temp.n('v2'), pg_temp.as(pg_temp.segunda(5), '16:00'), pg_temp.n('x'), false))::text);
select pg_temp.confere('a prévia de remarcar mostra "ocupado"',
  pg_temp.lista(pg_temp.lido('v')::jsonb, 'situacao') = '["ocupado"]', pg_temp.lido('v'));

select pg_temp.guarde('a1', pg_temp.marcar(pg_temp.n('y'), pg_temp.as(pg_temp.segunda(5), '09:00'), array[pg_temp.n('corte')])::text);
select pg_temp.aceita('a profissional remarca um da própria agenda', 'authenticated', pg_temp.u('ana'),
  pg_temp.remarcar(pg_temp.n('a1'), pg_temp.as(pg_temp.segunda(5), '09:30'), pg_temp.n('y'), false));
select pg_temp.recusa('a profissional não passa o próprio atendimento para outro', 'authenticated', pg_temp.u('ana'),
  pg_temp.remarcar(pg_temp.n('a1'), pg_temp.as(pg_temp.segunda(5), '09:30'), pg_temp.n('x'), false), 'sem_permissao');
select pg_temp.recusa('a profissional não remarca atendimento de outro', 'authenticated', pg_temp.u('ana'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '12:00'), pg_temp.n('y'), false), 'nao_encontrado');
select pg_temp.recusa('a profissional não vê a prévia de remarcar de outro', 'authenticated', pg_temp.u('ana'),
  pg_temp.previa_remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '12:00'), pg_temp.n('y'), false), 'nao_encontrado');
select pg_temp.recusa('passar para profissional desativado é recusado', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '12:00'), pg_temp.n('z'), false), 'profissional_invalido');
select pg_temp.recusa('anon não remarca', 'anon', null,
  pg_temp.remarcar(pg_temp.n('w1'), pg_temp.as(pg_temp.segunda(5), '12:00'), pg_temp.n('x'), false), 'permission denied');


select pg_temp.confere('--- LEMBRETES NO CELULAR DO CLIENTE', true);

select pg_temp.guarde('l1', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(6), '09:00'), array[pg_temp.n('corte')])::text);
select pg_temp.guarde('l2', pg_temp.marcar(pg_temp.n('x'), pg_temp.as(pg_temp.segunda(6), '11:00'), array[pg_temp.n('corte')])::text);
update public.agendamentos a set codigo_hash = extensions.digest('codigo-serie-exemplo-' || a.id, 'sha256')
where a.id in (pg_temp.n('l1'), pg_temp.n('l2'));
insert into privado.lembretes (salao_id, agendamento_id, endpoint, p256dh, auth, marcado_em, enviado_1d_em)
select '00000000-0000-4000-8000-000000000001', x.id, 'https://fcm.googleapis.com/fcm/send/exemplo-31-' || x.id || ':APA91b-exemplo',
  repeat('B', 87), repeat('C', 22), now() - interval '10 days', now() - interval '1 hour'
from (values (pg_temp.n('l1')), (pg_temp.n('l2'))) x (id);

select pg_temp.aceita('o dono remarca só este agendamento da vitrine', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('l1'), pg_temp.as(pg_temp.segunda(6), '09:30'), pg_temp.n('x'), false));
select pg_temp.confere('o lembrete continua ligado e passa a valer para o horário novo',
  (select count(*) = 1 and bool_and(l.enviado_1d_em is null and l.enviado_2h_em is null and l.marcado_em = now()
     and pg_temp.local(a.inicio) = pg_temp.local(pg_temp.as(pg_temp.segunda(6), '09:30')))
   from privado.lembretes l join public.agendamentos a on a.id = l.agendamento_id where l.agendamento_id = pg_temp.n('l1')));

select pg_temp.guarde('r', pg_temp.aceita('o dono repete o agendamento da vitrine', 'authenticated', pg_temp.u('dono'),
  pg_temp.repetir(pg_temp.n('l1'), pg_temp.rep('semanal', 3)))::text);
select pg_temp.confere('as cópias da série não têm código nem lembrete; o lembrete fica só no da vitrine',
  (select bool_and(a.codigo_hash is null) from public.agendamentos a
   where a.id in (pg_temp.criado(pg_temp.lido('r')::jsonb, 0), pg_temp.criado(pg_temp.lido('r')::jsonb, 1)))
  and (select count(*) = 0 from privado.lembretes l
       where l.agendamento_id in (pg_temp.criado(pg_temp.lido('r')::jsonb, 0), pg_temp.criado(pg_temp.lido('r')::jsonb, 1)))
  and (select count(*) = 1 from privado.lembretes l where l.agendamento_id = pg_temp.n('l1')));

update privado.lembretes l set enviado_1d_em = now() - interval '1 hour', marcado_em = now() - interval '10 days'
where l.agendamento_id = pg_temp.n('l1');
select pg_temp.guarde('v', pg_temp.aceita('o dono passa este e os próximos uma hora depois', 'authenticated', pg_temp.u('dono'),
  pg_temp.remarcar(pg_temp.n('l1'), pg_temp.as(pg_temp.segunda(6), '10:30'), pg_temp.n('x'), true))::text);
select pg_temp.confere('o lembrete acompanha a série remarcada',
  jsonb_array_length(pg_temp.lido('v')::jsonb -> 'movidos') = 3
  and (select count(*) = 1 and bool_and(l.enviado_1d_em is null and l.marcado_em = now()
     and pg_temp.local(a.inicio) = pg_temp.local(pg_temp.as(pg_temp.segunda(6), '10:30')))
   from privado.lembretes l join public.agendamentos a on a.id = l.agendamento_id where l.agendamento_id = pg_temp.n('l1')),
  pg_temp.lido('v'));

select pg_temp.aceita('o envio dos lembretes roda depois de remarcar', 'service_role', null, 'select public.lembretes_para_enviar()');
select pg_temp.confere('o envio não apaga o lembrete do remarcado',
  (select count(*) = 1 from privado.lembretes l where l.agendamento_id = pg_temp.n('l1')));

select pg_temp.aceita('o dono cancela só o outro agendamento da vitrine', 'authenticated', pg_temp.u('dono'),
  format($c$select to_jsonb(public.mudar_status_agendamento(%s, 'cancelado')::text)$c$, pg_temp.n('l2')));
select pg_temp.confere('o lembrete do cancelado some',
  (select count(*) = 0 from privado.lembretes l where l.agendamento_id = pg_temp.n('l2'))
  and (select count(*) = 1 from privado.lembretes l where l.agendamento_id = pg_temp.n('l1')));

select pg_temp.aceita('o dono cancela este e os próximos a partir do da vitrine', 'authenticated', pg_temp.u('dono'),
  pg_temp.cancelar(pg_temp.n('l1')));
select pg_temp.confere('a série foi cancelada e o lembrete sumiu',
  (select count(*) = 0 from privado.lembretes l where l.agendamento_id = pg_temp.n('l1'))
  and (select bool_and(a.status = 'cancelado') from public.agendamentos a
       where a.serie_id = (select b.serie_id from public.agendamentos b where b.id = pg_temp.n('l1'))));


select pg_temp.confere('--- LIMITE DE AGENDAMENTOS PELA VITRINE', true);

select pg_temp.confere('o cliente tem mais de 3 agendamentos futuros, todos de séries',
  (select count(*) from public.agendamentos a where a.cliente_id = pg_temp.n('cliente') and a.status = 'agendado'
     and a.inicio > now() and a.serie_id is not null) > 3);
update public.agendamentos a set status = 'cancelado'
where a.cliente_id = pg_temp.n('cliente') and a.status = 'agendado' and a.inicio > now() and a.serie_id is null;
update public.salao set limite_de_agendamentos_futuros = 3 where slug = 'salao-exemplo';
select pg_temp.aceita('mesmo assim ele agenda pela vitrine (as séries não contam no limite de 3)', current_user, null,
  format($c$select public.criar_agendamento('salao-exemplo', %L, %s, %L, 'Cliente Série Exemplo', '00900003101')$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.n('corte'))), pg_temp.n('x'), pg_temp.as(pg_temp.segunda(1), '17:00')));
select pg_temp.aceita('segundo pela vitrine', current_user, null,
  format($c$select public.criar_agendamento('salao-exemplo', %L, %s, %L, 'Cliente Série Exemplo', '00900003101')$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.n('corte'))), pg_temp.n('x'), pg_temp.as(pg_temp.segunda(1), '16:00')));
select pg_temp.aceita('terceiro pela vitrine', current_user, null,
  format($c$select public.criar_agendamento('salao-exemplo', %L, %s, %L, 'Cliente Série Exemplo', '00900003101')$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.n('corte'))), pg_temp.n('x'), pg_temp.as(pg_temp.segunda(1), '15:00')));
select pg_temp.recusa('o quarto pela vitrine continua barrado', current_user, null,
  format($c$select public.criar_agendamento('salao-exemplo', %L, %s, %L, 'Cliente Série Exemplo', '00900003101')$c$,
    jsonb_build_array(jsonb_build_object('servico_id', pg_temp.n('corte'))), pg_temp.n('x'), pg_temp.as(pg_temp.segunda(1), '14:00')),
  'limite_de_agendamentos_3');
update public.salao set limite_de_agendamentos_futuros = null where slug = 'salao-exemplo';


select pg_temp.confere('--- UM SALÃO NUNCA MEXE NA SÉRIE DO OUTRO', true);

select pg_temp.guarde('ags_a', (select md5(string_agg(to_jsonb(a)::text, '|' order by a.id)) from public.agendamentos a
  where a.salao_id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.igual('o dono B não vê as séries do salão A', 'authenticated', pg_temp.u('dono_b'),
  'select to_jsonb(count(*)) from public.series', '0');
select pg_temp.confere('o dono A vê as séries do salão A',
  ((pg_temp.rodar('authenticated', pg_temp.u('dono'), 'select to_jsonb(count(*)) from public.series') ->> 'resultado')::integer) > 0);
select pg_temp.confere('a profissional vê as séries do salão',
  ((pg_temp.rodar('authenticated', pg_temp.u('ana'), 'select to_jsonb(count(*)) from public.series') ->> 'resultado')::integer) > 0);
select pg_temp.igual('conta sem salão não vê série nenhuma', 'authenticated', pg_temp.u('sem_salao'),
  'select to_jsonb(count(*)) from public.series', '0');
select pg_temp.recusa('o dono B não repete agendamento do A', 'authenticated', pg_temp.u('dono_b'),
  pg_temp.repetir(pg_temp.n('o8'), pg_temp.rep('semanal', 3)), 'nao_encontrado');
select pg_temp.recusa('o dono B não cancela série do A', 'authenticated', pg_temp.u('dono_b'),
  pg_temp.cancelar(pg_temp.n('r4')), 'nao_encontrado');
select pg_temp.recusa('o dono B não remarca agendamento do A', 'authenticated', pg_temp.u('dono_b'),
  pg_temp.remarcar(pg_temp.n('r4'), pg_temp.as(pg_temp.segunda(6), '10:00'), pg_temp.n('b_dono'), true), 'nao_encontrado');
select pg_temp.recusa('o dono B não vê a prévia de remarcar do A', 'authenticated', pg_temp.u('dono_b'),
  pg_temp.previa_remarcar(pg_temp.n('r4'), pg_temp.as(pg_temp.segunda(6), '10:00'), pg_temp.n('b_dono'), true), 'nao_encontrado');
select pg_temp.recusa('o dono B não vê a prévia na agenda de um profissional do A', 'authenticated', pg_temp.u('dono_b'),
  pg_temp.previa(pg_temp.n('x'), pg_temp.as(pg_temp.d(0), '15:00'), 30, pg_temp.rep('semanal', 3)), 'profissional_invalido');
select pg_temp.recusa('o dono B não marca série na agenda de um profissional do A', 'authenticated', pg_temp.u('dono_b'),
  format($c$select public.salao_criar_agendamento_repetido(null, %s, %L, %s, null, null, null, 'salao', 30, %L, false)$c$,
    pg_temp.n('x'), pg_temp.as(pg_temp.segunda(6), '10:00'), pg_temp.n('cliente'), pg_temp.rep('semanal', 3)));
select pg_temp.recusa('o dono B não passa um agendamento dele para um profissional do A', 'authenticated', pg_temp.u('dono_b'),
  pg_temp.remarcar(pg_temp.n('b_ag'), pg_temp.as(pg_temp.segunda(6), '10:00'), pg_temp.n('x'), false), 'profissional_invalido');
select pg_temp.confere('nenhuma tentativa do dono B mudou os agendamentos do salão A',
  (select md5(string_agg(to_jsonb(a)::text, '|' order by a.id)) from public.agendamentos a
   where a.salao_id = '00000000-0000-4000-8000-000000000001') = pg_temp.lido('ags_a'));
select pg_temp.guarde('r', pg_temp.aceita('o dono B repete o agendamento dele', 'authenticated', pg_temp.u('dono_b'),
  pg_temp.repetir(pg_temp.n('b_ag'), pg_temp.rep('semanal', 2)))::text);
select pg_temp.confere('a série do B fica no salão B',
  (select s.salao_id = '00000000-0000-4000-8000-000000000031' from public.series s where s.id = (pg_temp.lido('r')::jsonb ->> 'serie_id')::bigint)
  and (select a.salao_id = '00000000-0000-4000-8000-000000000031' from public.agendamentos a where a.id = pg_temp.criado(pg_temp.lido('r')::jsonb, 0)));
select pg_temp.recusa('nem pelo banco uma série de um salão entra num agendamento do outro', current_user, null,
  format('update public.agendamentos set serie_id = %s where id = %s', (pg_temp.lido('r')::jsonb ->> 'serie_id'), pg_temp.n('o1')), 'agendamentos_da_serie');


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
