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

create function pg_temp.mudar(p_cliente bigint, p_dia text, p_mes text) returns text
language sql as $$
  select format('with u as (update public.clientes set aniversario_dia = %s, aniversario_mes = %s where id = %s returning 1) select to_jsonb(count(*)) from u',
    p_dia, p_mes, p_cliente)
$$;


insert into auth.users (id, email) values
  ('a0000000-0000-4000-8000-000000000321', 'dono32@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000322', 'ana32@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000323', 'donob32@exemplo.com'),
  ('a0000000-0000-4000-8000-000000000324', 'semsalao32@exemplo.com')
on conflict (id) do nothing;
update public.profissionais set user_id = null where user_id in (
  'a0000000-0000-4000-8000-000000000321', 'a0000000-0000-4000-8000-000000000322');
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000321', papel = 'dono', ativo = true where id = 1;
update public.profissionais set user_id = 'a0000000-0000-4000-8000-000000000322', papel = 'profissional', ativo = true where id = 2;

insert into public.salao (id, slug, nome) values ('00000000-0000-4000-8000-000000000032', 'salao-b32-exemplo', 'Salão B Exemplo');
insert into public.profissionais (salao_id, user_id, nome, papel)
values ('00000000-0000-4000-8000-000000000032', 'a0000000-0000-4000-8000-000000000323', 'Dona B Exemplo', 'dono');

select pg_temp.guarde('dono', 'a0000000-0000-4000-8000-000000000321');
select pg_temp.guarde('ana', 'a0000000-0000-4000-8000-000000000322');
select pg_temp.guarde('dono_b', 'a0000000-0000-4000-8000-000000000323');
select pg_temp.guarde('sem_salao', 'a0000000-0000-4000-8000-000000000324');

update public.clientes set aniversario_dia = null, aniversario_mes = null;


select pg_temp.confere('--- ACESSO', true);

select pg_temp.confere('a equipe lê, cadastra e altera o aniversário',
  has_column_privilege('authenticated', 'public.clientes', 'aniversario_dia', 'select, insert, update')
  and has_column_privilege('authenticated', 'public.clientes', 'aniversario_mes', 'select, insert, update'));
select pg_temp.confere('anon não lê nem altera o aniversário',
  not has_column_privilege('anon', 'public.clientes', 'aniversario_dia', 'select, insert, update')
  and not has_column_privilege('anon', 'public.clientes', 'aniversario_mes', 'select, insert, update'));
select pg_temp.recusa('anon não lê os aniversários', 'anon', null,
  'select to_jsonb(count(*)) from public.clientes where aniversario_mes is not null', 'permission denied');
select pg_temp.recusa('anon não grava aniversário', 'anon', null, pg_temp.mudar(3, '15', '3'), 'permission denied');


select pg_temp.confere('--- DATAS', true);

select pg_temp.igual('15/03 é aceito', 'authenticated', pg_temp.lido('dono')::uuid, pg_temp.mudar(3, '15', '3'), '1');
select pg_temp.confere('o banco guarda dia 15 e mês 3',
  (select aniversario_dia = 15 and aniversario_mes = 3 from public.clientes where id = 3));
select pg_temp.igual(d || '/' || m || ' é aceito', 'authenticated', pg_temp.lido('dono')::uuid, pg_temp.mudar(3, d, m), '1')
from (values ('29', '2'), ('1', '1'), ('31', '1'), ('30', '4'), ('31', '12'), ('28', '2')) v(d, m);
select pg_temp.recusa(d || '/' || m || ' é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar(3, d, m), 'aniversario_valido')
from (values ('31', '2'), ('30', '2'), ('31', '4'), ('31', '6'), ('31', '9'), ('31', '11'), ('0', '5'), ('32', '1'),
  ('10', '13'), ('10', '0'), ('-1', '3'), ('15', 'null'), ('null', '3')) v(d, m);
select pg_temp.confere('depois das recusas continua 28/02',
  (select aniversario_dia = 28 and aniversario_mes = 2 from public.clientes where id = 3));
select pg_temp.igual('dá para apagar o aniversário', 'authenticated', pg_temp.lido('dono')::uuid,
  pg_temp.mudar(3, 'null', 'null'), '1');
select pg_temp.confere('o aniversário ficou vazio',
  (select aniversario_dia is null and aniversario_mes is null from public.clientes where id = 3));
select pg_temp.guarde('novo', pg_temp.aceita('o dono cadastra cliente já com aniversário', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$with novo as (
    insert into public.clientes (salao_id, nome, telefone, aniversario_dia, aniversario_mes)
    values ('00000000-0000-4000-8000-000000000001', 'Cliente Aniversário Exemplo', '00900000321', 29, 2)
    returning id
  ) select to_jsonb(id) from novo$c$)::text);
select pg_temp.recusa('cadastrar com 31/02 é recusado', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$insert into public.clientes (salao_id, nome, telefone, aniversario_dia, aniversario_mes)
     values ('00000000-0000-4000-8000-000000000001', 'Outra Exemplo', '00900000322', 31, 2)$c$, 'aniversario_valido');


select pg_temp.confere('--- QUEM VÊ E QUEM ALTERA', true);

update public.clientes set aniversario_dia = 10, aniversario_mes = 5 where id in (3, 8);
select pg_temp.igual('Ana altera o aniversário de quem ela atende', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.mudar(3, '11', '5'), '1');
select pg_temp.igual('Ana não altera o aniversário de cliente que não pode ver', 'authenticated', pg_temp.lido('ana')::uuid,
  pg_temp.mudar(8, '11', '5'), '0');
select pg_temp.confere('o aniversário do cliente que a Ana não vê ficou igual',
  (select aniversario_dia = 10 from public.clientes where id = 8));
select pg_temp.igual('Ana vê o aniversário de quem ela atende', 'authenticated', pg_temp.lido('ana')::uuid,
  $c$select to_jsonb(count(*)) from public.clientes where id = 3 and aniversario_mes = 5$c$, '1');
select pg_temp.igual('Ana não vê o aniversário de cliente que não pode ver', 'authenticated', pg_temp.lido('ana')::uuid,
  $c$select to_jsonb(count(*)) from public.clientes where id = 8$c$, '0');
select pg_temp.igual('o dono vê os aniversários de todos do salão', 'authenticated', pg_temp.lido('dono')::uuid,
  $c$select to_jsonb(count(*)) from public.clientes where id in (3, 8) and aniversario_mes = 5$c$, '2');
select pg_temp.igual('o dono do outro salão não vê nenhum aniversário daqui', 'authenticated', pg_temp.lido('dono_b')::uuid,
  $c$select to_jsonb(count(*)) from public.clientes where aniversario_mes is not null$c$, '0');
select pg_temp.igual('o dono do outro salão não altera o aniversário daqui', 'authenticated', pg_temp.lido('dono_b')::uuid,
  pg_temp.mudar(3, '1', '1'), '0');
select pg_temp.igual('conta sem salão não vê aniversário', 'authenticated', pg_temp.lido('sem_salao')::uuid,
  $c$select to_jsonb(count(*)) from public.clientes where aniversario_mes is not null$c$, '0');
select pg_temp.igual('conta sem salão não altera aniversário', 'authenticated', pg_temp.lido('sem_salao')::uuid,
  pg_temp.mudar(3, '1', '1'), '0');
select pg_temp.confere('o aniversário do cliente 3 continua 11/05',
  (select aniversario_dia = 11 and aniversario_mes = 5 from public.clientes where id = 3));


select pg_temp.confere('--- REMOVER OS DADOS DO CLIENTE', true);

insert into public.clientes (salao_id, nome, telefone, aniversario_dia, aniversario_mes)
values ('00000000-0000-4000-8000-000000000001', 'Com Histórico Exemplo', '00900000323', 5, 6);
select pg_temp.guarde('com_historico', (select id::text from public.clientes where telefone = '00900000323'));
insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, status)
values ('00000000-0000-4000-8000-000000000001', pg_temp.lido('com_historico')::bigint, 1,
  now() - interval '400 days', now() - interval '400 days' + interval '30 minutes', 'concluido');

select pg_temp.recusa('a profissional não remove os dados do cliente', 'authenticated', pg_temp.lido('ana')::uuid,
  format('select public.remover_dados_do_cliente(%s)', pg_temp.lido('com_historico')), 'sem_permissao');
select pg_temp.igual('o dono remove os dados do cliente com histórico', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', pg_temp.lido('com_historico')), '"anonimizado"');
select pg_temp.confere('o aniversário do cliente anonimizado foi apagado',
  (select aniversario_dia is null and aniversario_mes is null and removido_em is not null
   from public.clientes where id = pg_temp.lido('com_historico')::bigint));
select pg_temp.igual('o dono remove os dados do cliente sem histórico', 'authenticated', pg_temp.lido('dono')::uuid,
  format('select to_jsonb(public.remover_dados_do_cliente(%s))', pg_temp.lido('novo')), '"apagado"');
select pg_temp.confere('o cliente sem histórico sumiu com o aniversário',
  not exists (select 1 from public.clientes where id = pg_temp.lido('novo')::bigint));
select pg_temp.recusa('o dono do outro salão não remove os dados de cliente daqui', 'authenticated', pg_temp.lido('dono_b')::uuid,
  'select public.remover_dados_do_cliente(3)', 'cliente_nao_encontrado');
select pg_temp.confere('o aniversário do cliente 3 continua lá',
  (select aniversario_dia = 11 and aniversario_mes = 5 from public.clientes where id = 3));


select resultado from (
  select n, resultado from pg_temp.resultados
  union all
  select 100000, 'TOTAL: ' || count(*) filter (where resultado like 'OK %' and resultado not like '%---%')
    || ' OK, ' || count(*) filter (where resultado like 'FALHOU%') || ' FALHOU'
  from pg_temp.resultados
) x order by n;

rollback;
