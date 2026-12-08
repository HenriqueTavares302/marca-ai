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
  ('a0000000-0000-4000-8000-000000000351', 'dono35@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000352', 'ana35@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000353', 'donob35@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000351', 'a0000000-0000-4000-8000-000000000352');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000351', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000352', papel = 'profissional', ativo = true where id = 2;

select pg_temp.guarde('dono', 'a0000000-0000-4000-8000-000000000351');
select pg_temp.guarde('ana', 'a0000000-0000-4000-8000-000000000352');
select pg_temp.guarde('dono_b', 'a0000000-0000-4000-8000-000000000353');

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000035', 'salao-b35-exemplo', 'Salão B Exemplo');
with p as (
  insert into public.profissionais (salao_id, user_id, nome, papel)
  values ('00000000-0000-4000-8000-000000000035', 'a0000000-0000-4000-8000-000000000353', 'Dona B Exemplo', 'dono')
  returning id
)
select pg_temp.guarde('prof_b', id::text) from p;
with c as (insert into public.categorias (salao_id, nome) values ('00000000-0000-4000-8000-000000000035', 'Cabelo B') returning id),
  s as (insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
    select '00000000-0000-4000-8000-000000000035', c.id, 'Corte B', 30, 40 from c returning id)
select pg_temp.guarde('servico_b', id::text) from s;
with c as (
  insert into public.clientes (salao_id, nome, telefone)
  values ('00000000-0000-4000-8000-000000000035', 'Cliente B Exemplo', '00900000351')
  returning id
)
select pg_temp.guarde('cliente_b', id::text) from c;
with a as (
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_recebida)
  values ('00000000-0000-4000-8000-000000000035', pg_temp.lido('cliente_b')::bigint, pg_temp.lido('prof_b')::bigint,
    '2023-03-01 10:00-03', '2023-03-01 10:30-03', 'concluido', 40, 'dinheiro')
  returning id
)
insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
select '00000000-0000-4000-8000-000000000035', a.id, pg_temp.lido('servico_b')::bigint, 40, 30 from a;

with s as (
  insert into public.servicos (salao_id, categoria_id, nome, duracao_min, preco)
  select '00000000-0000-4000-8000-000000000001', categoria_id, 'Serviço do lote', 30, 45 from public.servicos where id = 1
  returning id
)
select pg_temp.guarde('servico_lote', id::text) from s;


select pg_temp.confere('--- MASSA DE DADOS', true);

insert into public.clientes (salao_id, nome, telefone, email)
select '00000000-0000-4000-8000-000000000001', 'Cliente Lote ' || i, '0097' || lpad(i::text, 7, '0'), 'lote' || i || '@exemplo.com'
from generate_series(1, 1300) i;

create temp table lote_clientes as
select row_number() over (order by id) - 1 as n, id from public.clientes
where salao_id = '00000000-0000-4000-8000-000000000001' and telefone like '0097%';

create temp table lote as
select i,
  case when i % 2 = 0 then 1 else 2 end as profissional_id,
  (select id from pg_temp.lote_clientes where n = (i * 7) % 1300) as cliente_id,
  timestamptz '2023-01-02 08:00-03' + (i / 2) * interval '1 hour' as inicio,
  case when i % 10 = 0 then 'faltou' when i % 10 = 1 then 'cancelado' else 'concluido' end as status
from generate_series(1, 1500) i;

create temp table lote_agendamentos (i int, id bigint);
with a as (
  insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status, valor_total, forma_recebida)
  select '00000000-0000-4000-8000-000000000001', l.cliente_id, l.profissional_id, l.inicio, l.inicio + interval '30 minutes',
    l.status, 45, case when l.status = 'concluido' then 'dinheiro' end
  from pg_temp.lote l order by l.i
  returning id, inicio, profissional_id
)
insert into pg_temp.lote_agendamentos (i, id)
select l.i, a.id from a join pg_temp.lote l on l.inicio = a.inicio and l.profissional_id = a.profissional_id;

insert into public.agendamento_servicos (salao_id, agendamento_id, servico_id, preco, duracao_min)
select '00000000-0000-4000-8000-000000000001', la.id,
  case when la.i = 1500 then pg_temp.lido('servico_lote')::bigint else 1 end, 45, 30
from pg_temp.lote_agendamentos la;

select pg_temp.confere('foram criados 1300 clientes de exemplo', (select count(*) = 1300 from pg_temp.lote_clientes));
select pg_temp.confere('foram criados 1500 agendamentos com 1500 itens',
  (select count(*) = 1500 from pg_temp.lote_agendamentos)
  and (select count(*) = 1500 from public.agendamento_servicos where agendamento_id in (select id from pg_temp.lote_agendamentos)));
select pg_temp.confere('o salão passou de 1000 clientes e de 1000 agendamentos',
  (select count(*) > 1000 from public.clientes where salao_id = '00000000-0000-4000-8000-000000000001')
  and (select count(*) > 1000 from public.agendamentos where salao_id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.confere('o serviço do lote só aparece no último item',
  (select count(*) = 1 from public.agendamento_servicos where servico_id = pg_temp.lido('servico_lote')::bigint));

create temp table esperado_dono as
select coalesce(jsonb_agg(jsonb_build_object('cliente_id', cliente_id, 'atendimentos', n, 'ultimo_atendimento', ultimo) order by cliente_id), '[]'::jsonb) as v
from (
  select cliente_id, count(*) as n, max(inicio) as ultimo from public.agendamentos
  where salao_id = '00000000-0000-4000-8000-000000000001' and status = 'concluido'
  group by cliente_id
) x;

select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('a equipe executa as duas funções',
  has_function_privilege('authenticated', 'public.resumo_dos_clientes()', 'execute')
  and has_function_privilege('authenticated', 'public.servicos_usados()', 'execute'));
select pg_temp.confere('anon e public não executam',
  not has_function_privilege('anon', 'public.resumo_dos_clientes()', 'execute')
  and not has_function_privilege('anon', 'public.servicos_usados()', 'execute')
  and (select bool_and(not exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0))
       from pg_proc p where p.oid in ('public.resumo_dos_clientes()'::regprocedure, 'public.servicos_usados()'::regprocedure)));
select pg_temp.confere('as três funções do 35 são security definer com search_path vazio',
  (select bool_and(p.prosecdef and p.proconfig = array['search_path=""']) and count(*) = 3
   from pg_proc p where p.oid in ('public.resumo_dos_clientes()'::regprocedure, 'public.servicos_usados()'::regprocedure,
     'privado.clientes_que_vejo()'::regprocedure)));
select pg_temp.confere('ninguém da API executa privado.clientes_que_vejo',
  not has_function_privilege('anon', 'privado.clientes_que_vejo()', 'execute')
  and not has_function_privilege('authenticated', 'privado.clientes_que_vejo()', 'execute')
  and not has_function_privilege('service_role', 'privado.clientes_que_vejo()', 'execute'));
select pg_temp.recusa('anon não lê o resumo dos clientes', 'anon', null, 'select public.resumo_dos_clientes()', 'permission denied');
select pg_temp.recusa('anon não lê os serviços usados', 'anon', null, 'select public.servicos_usados()', 'permission denied');


select pg_temp.confere('--- RESUMO DOS CLIENTES', true);

select pg_temp.guarde('conta_pelo_rls', 'select coalesce(jsonb_agg(jsonb_build_object(''cliente_id'', cliente_id, ''atendimentos'', n, ''ultimo_atendimento'', ultimo) order by cliente_id), ''[]''::jsonb) from (select cliente_id, count(*) as n, max(inicio) as ultimo from public.agendamentos where status = ''concluido'' group by cliente_id) x');
select pg_temp.guarde('usados_pelo_rls', 'select coalesce(jsonb_agg(distinct servico_id order by servico_id), ''[]''::jsonb) from public.agendamento_servicos');

select pg_temp.guarde('resumo_dono', (pg_temp.aceita('o dono lê o resumo dos clientes', 'authenticated', pg_temp.lido('dono')::uuid,
  'select public.resumo_dos_clientes()'))::text);
select pg_temp.confere('o resumo do dono traz mais de 1000 clientes',
  jsonb_array_length(pg_temp.lido('resumo_dono')::jsonb) > 1000, jsonb_array_length(pg_temp.lido('resumo_dono')::jsonb)::text);
select pg_temp.confere('atendimentos e último atendimento batem com as tabelas, cliente por cliente',
  pg_temp.lido('resumo_dono')::jsonb = (select v from pg_temp.esperado_dono));
select pg_temp.confere('o dono vê o mesmo que o RLS dos agendamentos deixa ver',
  pg_temp.lido('resumo_dono')::jsonb = pg_temp.rodar('authenticated', pg_temp.lido('dono')::uuid, pg_temp.lido('conta_pelo_rls')) -> 'resultado');
select pg_temp.confere('cada cliente do lote tem o número certo de concluídos',
  (select bool_and((r ->> 'atendimentos')::int = l.n)
   from jsonb_array_elements(pg_temp.lido('resumo_dono')::jsonb) r
   join (select cliente_id, count(*) as n from pg_temp.lote where status = 'concluido' group by cliente_id) l
     on l.cliente_id = (r ->> 'cliente_id')::bigint)
  and (select count(distinct cliente_id) from pg_temp.lote where status = 'concluido')
    = (select count(*) from jsonb_array_elements(pg_temp.lido('resumo_dono')::jsonb) r
       where (r ->> 'cliente_id')::bigint in (select id from pg_temp.lote_clientes)));
select pg_temp.confere('o último cliente do lote também aparece',
  exists (select 1 from jsonb_array_elements(pg_temp.lido('resumo_dono')::jsonb) r
    where (r ->> 'cliente_id')::bigint = (select l.cliente_id from pg_temp.lote l where l.status = 'concluido' order by l.i desc limit 1)));
select pg_temp.confere('falta e cancelado não contam',
  (select coalesce(sum((r ->> 'atendimentos')::int), 0) from jsonb_array_elements(pg_temp.lido('resumo_dono')::jsonb) r
   where (r ->> 'cliente_id')::bigint in (select id from pg_temp.lote_clientes))
  = (select count(*) from pg_temp.lote where status = 'concluido'));
select pg_temp.confere('nada do outro salão no resumo do dono',
  not exists (select 1 from jsonb_array_elements(pg_temp.lido('resumo_dono')::jsonb) r
    where (r ->> 'cliente_id')::bigint = pg_temp.lido('cliente_b')::bigint));

select pg_temp.guarde('resumo_ana', (pg_temp.aceita('a profissional lê o resumo dos clientes', 'authenticated', pg_temp.lido('ana')::uuid,
  'select public.resumo_dos_clientes()'))::text);
select pg_temp.confere('a profissional vê exatamente o que o RLS dos agendamentos deixa ela ver, com os números certos',
  pg_temp.lido('resumo_ana')::jsonb = pg_temp.rodar('authenticated', pg_temp.lido('ana')::uuid, pg_temp.lido('conta_pelo_rls')) -> 'resultado');
select pg_temp.confere('a profissional não vê os clientes só do Roberto',
  jsonb_array_length(pg_temp.lido('resumo_ana')::jsonb) < jsonb_array_length(pg_temp.lido('resumo_dono')::jsonb)
  and not exists (select 1 from jsonb_array_elements(pg_temp.lido('resumo_ana')::jsonb) r
    where (r ->> 'cliente_id')::bigint = (select id from pg_temp.lote_clientes where n = 14)));

select pg_temp.igual('o dono do outro salão vê só o próprio cliente', 'authenticated', pg_temp.lido('dono_b')::uuid,
  'select jsonb_agg(r -> ''cliente_id'') from jsonb_array_elements(public.resumo_dos_clientes()) r',
  jsonb_build_array(pg_temp.lido('cliente_b')::bigint));


select pg_temp.confere('--- SERVIÇOS USADOS', true);

select pg_temp.guarde('usados_dono', (pg_temp.aceita('o dono lê os serviços usados', 'authenticated', pg_temp.lido('dono')::uuid,
  'select public.servicos_usados()'))::text);
select pg_temp.confere('os serviços usados batem com os itens do salão',
  pg_temp.lido('usados_dono')::jsonb = (select jsonb_agg(distinct servico_id order by servico_id) from public.agendamento_servicos
    where salao_id = '00000000-0000-4000-8000-000000000001'));
select pg_temp.confere('o dono vê os mesmos serviços usados que o RLS dos itens deixa ver',
  pg_temp.lido('usados_dono')::jsonb = pg_temp.rodar('authenticated', pg_temp.lido('dono')::uuid, pg_temp.lido('usados_pelo_rls')) -> 'resultado');
select pg_temp.confere('o serviço usado só no último dos 1500 itens aparece como usado',
  pg_temp.lido('usados_dono')::jsonb @> jsonb_build_array(pg_temp.lido('servico_lote')::bigint));
select pg_temp.confere('o serviço do outro salão não aparece',
  not pg_temp.lido('usados_dono')::jsonb @> jsonb_build_array(pg_temp.lido('servico_b')::bigint));
select pg_temp.confere('sem login não vem nada',
  pg_temp.rodar('authenticated', 'a0000000-0000-4000-8000-000000000359', 'select public.resumo_dos_clientes() || public.servicos_usados()') -> 'resultado' = '[]'::jsonb);
select pg_temp.igual('o dono do outro salão vê só o próprio serviço', 'authenticated', pg_temp.lido('dono_b')::uuid,
  'select public.servicos_usados()', jsonb_build_array(pg_temp.lido('servico_b')::bigint));
select pg_temp.confere('a profissional vê os mesmos serviços usados que o RLS dos itens deixa ver',
  pg_temp.rodar('authenticated', pg_temp.lido('ana')::uuid, 'select public.servicos_usados()') -> 'resultado'
  = pg_temp.rodar('authenticated', pg_temp.lido('ana')::uuid, pg_temp.lido('usados_pelo_rls')) -> 'resultado');
select pg_temp.igual('a profissional não vê o serviço usado só num atendimento que ela não vê', 'authenticated', pg_temp.lido('ana')::uuid,
  format('select to_jsonb(public.servicos_usados() @> ''[%s]'')', pg_temp.lido('servico_lote')), 'false');


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
