create table public.regras_de_comissao (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  profissional_id bigint not null,
  servico_id bigint,
  percentual numeric(5, 2) not null check (percentual between 0 and 100),
  atualizado_em timestamptz not null default now(),
  unique nulls not distinct (profissional_id, servico_id),
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id) on delete cascade,
  foreign key (salao_id, servico_id) references public.servicos (salao_id, id) on delete cascade
);

create index on public.regras_de_comissao (salao_id);

create table public.pagamentos_de_comissao (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  profissional_id bigint not null,
  de date not null,
  ate date not null,
  valor numeric(10, 2) not null check (valor > 0),
  quantidade integer not null check (quantidade > 0),
  despesa_id bigint references public.despesas (id) on delete set null,
  pago_por bigint,
  pago_em timestamptz not null default now(),
  check (ate >= de and ate - de <= 366),
  unique (salao_id, id),
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id),
  foreign key (salao_id, pago_por) references public.profissionais (salao_id, id)
);

create index on public.pagamentos_de_comissao (salao_id, profissional_id, de);

create table public.comissoes (
  agendamento_id bigint primary key,
  salao_id uuid not null,
  profissional_id bigint not null,
  atendimento_em timestamptz not null,
  valor_cobrado numeric(10, 2) not null check (valor_cobrado >= 0),
  valor numeric(10, 2) not null check (valor >= 0 and valor <= valor_cobrado),
  itens jsonb not null check (jsonb_typeof(itens) = 'array'),
  calculada_em timestamptz not null default now(),
  pagamento_id bigint,
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade,
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id),
  foreign key (salao_id, pagamento_id) references public.pagamentos_de_comissao (salao_id, id)
);

create index on public.comissoes (salao_id, profissional_id, atendimento_em);
create index on public.comissoes (pagamento_id);

alter table public.regras_de_comissao enable row level security;
alter table public.pagamentos_de_comissao enable row level security;
alter table public.comissoes enable row level security;
revoke all on public.regras_de_comissao, public.pagamentos_de_comissao, public.comissoes from public, anon, authenticated;
grant select on public.regras_de_comissao, public.pagamentos_de_comissao, public.comissoes to authenticated;

create policy "equipe le as regras de comissao que pode ver" on public.regras_de_comissao for select to authenticated
  using (salao_id = (select privado.meu_salao())
    and ((select privado.sou_dono()) or profissional_id = (select privado.meu_profissional())));

create policy "equipe le os pagamentos de comissao que pode ver" on public.pagamentos_de_comissao for select to authenticated
  using (salao_id = (select privado.meu_salao())
    and ((select privado.sou_dono()) or profissional_id = (select privado.meu_profissional())));

create policy "equipe le as comissoes que pode ver" on public.comissoes for select to authenticated
  using (salao_id = (select privado.meu_salao())
    and ((select privado.sou_dono()) or profissional_id = (select privado.meu_profissional())));


create function privado.registrar_comissao() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_valor numeric;
  v_padrao numeric;
  v_itens jsonb;
  v_total numeric;
begin
  if old.status <> 'concluido' and new.status <> 'concluido' then
    return null;
  end if;
  if old.status = 'concluido' and new.status = 'concluido'
    and new.valor_total is not distinct from old.valor_total
    and new.profissional_id = old.profissional_id
    and new.inicio = old.inicio then
    return null;
  end if;

  if exists (select 1 from public.comissoes c where c.agendamento_id = new.id and c.pagamento_id is not null) then
    if privado.meu_profissional() is not null then
      raise exception 'comissao_paga';
    end if;
    return null;
  end if;

  delete from public.comissoes c where c.agendamento_id = new.id;
  if new.status <> 'concluido' then
    return null;
  end if;

  v_valor := coalesce(new.valor_total, 0);
  select r.percentual into v_padrao
  from public.regras_de_comissao r
  where r.profissional_id = new.profissional_id and r.servico_id is null;
  v_padrao := coalesce(v_padrao, 0);

  with itens as (
    select i.id, i.servico_id, s.nome, coalesce(i.preco, 0) as preco,
      coalesce(r.percentual, v_padrao) as percentual,
      sum(coalesce(i.preco, 0)) over (order by i.id) as acumulado,
      row_number() over (order by i.id) as ordem
    from public.agendamento_servicos i
    join public.servicos s on s.id = i.servico_id
    left join public.regras_de_comissao r on r.profissional_id = new.profissional_id and r.servico_id = i.servico_id
    where i.agendamento_id = new.id
  ),
  totais as (
    select sum(preco) as soma, count(*) as quantos from itens
  ),
  limites as (
    select it.*,
      case when t.soma > 0 then round(v_valor * it.acumulado / t.soma, 2)
        else round(v_valor * it.ordem / t.quantos, 2) end as ate_aqui
    from itens it, totais t
  ),
  partes as (
    select l.*, l.ate_aqui - coalesce(lag(l.ate_aqui) over (order by l.id), 0) as base from limites l
  )
  select jsonb_agg(jsonb_build_object('servico_id', p.servico_id, 'servico', p.nome, 'percentual', p.percentual,
           'base', p.base, 'comissao', round(p.base * p.percentual / 100, 2)) order by p.id),
         sum(round(p.base * p.percentual / 100, 2))
  into v_itens, v_total
  from partes p;

  if v_itens is null then
    v_total := round(v_valor * v_padrao / 100, 2);
    v_itens := jsonb_build_array(jsonb_build_object('servico_id', null, 'servico', null, 'percentual', v_padrao,
      'base', v_valor, 'comissao', v_total));
  end if;

  insert into public.comissoes (agendamento_id, salao_id, profissional_id, atendimento_em, valor_cobrado, valor, itens)
  values (new.id, new.salao_id, new.profissional_id, new.inicio, v_valor, coalesce(v_total, 0), v_itens);
  return null;
end;
$$;

create trigger registrar_comissao
  after update of status, valor_total, profissional_id, inicio on public.agendamentos
  for each row execute function privado.registrar_comissao();


create function public.salvar_comissao_do_profissional(p_profissional_id bigint, p_padrao numeric, p_por_servico jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_lista jsonb := coalesce(p_por_servico, '[]'::jsonb);
  v_item jsonb;
  v_percentual numeric;
begin
  if v_salao_id is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if not exists (select 1 from public.profissionais p where p.id = p_profissional_id and p.salao_id = v_salao_id) then
    raise exception 'profissional_invalido';
  end if;
  if p_padrao is not null and (p_padrao < 0 or p_padrao > 100 or p_padrao <> round(p_padrao, 2)) then
    raise exception 'percentual_invalido';
  end if;
  if jsonb_typeof(v_lista) <> 'array' then
    raise exception 'comissao_invalida';
  end if;
  if jsonb_array_length(v_lista) > 200 then
    raise exception 'comissao_invalida';
  end if;

  for v_item in select value from jsonb_array_elements(v_lista) loop
    if jsonb_typeof(v_item) <> 'object'
      or jsonb_typeof(v_item -> 'servico_id') is distinct from 'number'
      or (v_item ->> 'servico_id') !~ '^\d{1,18}$' then
      raise exception 'comissao_invalida';
    end if;
    if jsonb_typeof(v_item -> 'percentual') is distinct from 'number' then
      raise exception 'percentual_invalido';
    end if;
    v_percentual := (v_item ->> 'percentual')::numeric;
    if v_percentual < 0 or v_percentual > 100 or v_percentual <> round(v_percentual, 2) then
      raise exception 'percentual_invalido';
    end if;
    if not exists (select 1 from public.servicos s where s.id = (v_item ->> 'servico_id')::bigint and s.salao_id = v_salao_id) then
      raise exception 'servico_invalido';
    end if;
  end loop;
  if (select count(distinct value ->> 'servico_id') from jsonb_array_elements(v_lista)) <> jsonb_array_length(v_lista) then
    raise exception 'comissao_invalida';
  end if;

  delete from public.regras_de_comissao r where r.profissional_id = p_profissional_id and r.salao_id = v_salao_id;
  if p_padrao is not null then
    insert into public.regras_de_comissao (salao_id, profissional_id, servico_id, percentual)
    values (v_salao_id, p_profissional_id, null, p_padrao);
  end if;
  insert into public.regras_de_comissao (salao_id, profissional_id, servico_id, percentual)
  select v_salao_id, p_profissional_id, (e ->> 'servico_id')::bigint, (e ->> 'percentual')::numeric
  from jsonb_array_elements(v_lista) e;

  return jsonb_build_object(
    'padrao', p_padrao,
    'por_servico', coalesce((
      select jsonb_agg(jsonb_build_object('servico_id', r.servico_id, 'percentual', r.percentual) order by r.servico_id)
      from public.regras_de_comissao r
      where r.profissional_id = p_profissional_id and r.servico_id is not null), '[]'::jsonb)
  );
end;
$$;


create function public.comissoes_do_periodo(p_de date, p_ate date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_dono boolean := privado.sou_dono();
  v_eu bigint := privado.meu_profissional();
  v_resultado jsonb;
begin
  if privado.meu_salao() is null or v_eu is null then
    raise exception 'sem_permissao';
  end if;
  if p_de is null or p_ate is null or p_ate < p_de or p_ate - p_de > 366 then
    raise exception 'periodo_invalido';
  end if;
  select s.* into v_salao from public.salao s where s.id = privado.meu_salao();

  with atendimentos as (
    select a.id, a.profissional_id, a.inicio, cl.nome as cliente,
      (select string_agg(s.nome, ', ' order by i.id) from public.agendamento_servicos i
         join public.servicos s on s.id = i.servico_id where i.agendamento_id = a.id) as servicos,
      coalesce(c.valor_cobrado, a.valor_total, 0) as valor_cobrado,
      coalesce(c.valor, 0) as comissao,
      coalesce(c.itens, '[]'::jsonb) as itens,
      c.agendamento_id is not null as calculada,
      c.pagamento_id
    from public.agendamentos a
    join public.clientes cl on cl.id = a.cliente_id
    left join public.comissoes c on c.agendamento_id = a.id
    where a.salao_id = v_salao.id
      and a.status = 'concluido'
      and (v_dono or a.profissional_id = v_eu)
      and a.inicio >= (p_de::timestamp at time zone v_salao.fuso_horario)
      and a.inicio < ((p_ate + 1)::timestamp at time zone v_salao.fuso_horario)
  ),
  totais as (
    select x.profissional_id, count(*) as atendimentos, sum(x.valor_cobrado) as total_cobrado, sum(x.comissao) as comissao,
      sum(x.comissao) filter (where x.pagamento_id is not null) as paga
    from atendimentos x
    group by x.profissional_id
  )
  select jsonb_build_object(
    'profissionais', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', p.id, 'nome', p.nome, 'ativo', p.ativo,
          'padrao', (select r.percentual from public.regras_de_comissao r where r.profissional_id = p.id and r.servico_id is null),
          'tem_por_servico', exists (select 1 from public.regras_de_comissao r where r.profissional_id = p.id and r.servico_id is not null),
          'atendimentos', coalesce(t.atendimentos, 0),
          'total_cobrado', coalesce(t.total_cobrado, 0),
          'comissao', coalesce(t.comissao, 0),
          'paga', coalesce(t.paga, 0),
          'a_pagar', coalesce(t.comissao, 0) - coalesce(t.paga, 0))
        order by p.papel = 'dono', p.nome, p.id)
      from public.profissionais p
      left join totais t on t.profissional_id = p.id
      where p.salao_id = v_salao.id
        and (v_dono or p.id = v_eu)
        and (p.ativo or t.atendimentos > 0)), '[]'::jsonb),
    'atendimentos', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', x.id, 'profissional_id', x.profissional_id, 'inicio', x.inicio, 'cliente', x.cliente,
          'servicos', x.servicos, 'valor_cobrado', x.valor_cobrado, 'comissao', x.comissao, 'itens', x.itens,
          'calculada', x.calculada, 'paga', x.pagamento_id is not null, 'pagamento_id', x.pagamento_id)
        order by x.inicio, x.id)
      from atendimentos x), '[]'::jsonb),
    'pagamentos', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', g.id, 'profissional_id', g.profissional_id, 'de', g.de, 'ate', g.ate, 'valor', g.valor,
          'quantidade', g.quantidade, 'pago_em', g.pago_em,
          'despesa_id', case when v_dono then g.despesa_id end)
        order by g.pago_em desc, g.id desc)
      from public.pagamentos_de_comissao g
      where g.salao_id = v_salao.id
        and (v_dono or g.profissional_id = v_eu)
        and g.de <= p_ate and g.ate >= p_de), '[]'::jsonb)
  ) into v_resultado;

  return v_resultado;
end;
$$;


create function public.pagar_comissao(p_profissional_id bigint, p_de date, p_ate date, p_lancar_despesa boolean, p_forma text)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_nome text;
  v_ids bigint[];
  v_valor numeric;
  v_pagamento_id bigint;
  v_despesa_id bigint;
  v_hoje date;
begin
  if privado.meu_salao() is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  select s.* into v_salao from public.salao s where s.id = privado.meu_salao();
  select p.nome into v_nome from public.profissionais p where p.id = p_profissional_id and p.salao_id = v_salao.id;
  if v_nome is null then
    raise exception 'profissional_invalido';
  end if;
  if p_de is null or p_ate is null or p_ate < p_de or p_ate - p_de > 366 then
    raise exception 'periodo_invalido';
  end if;
  if p_lancar_despesa is null then
    raise exception 'pedido_invalido';
  end if;
  if p_lancar_despesa and coalesce(p_forma, '') not in ('dinheiro', 'pix', 'debito', 'credito', 'boleto') then
    raise exception 'forma_invalida';
  end if;

  select array_agg(c.agendamento_id order by c.agendamento_id), sum(c.valor)
  into v_ids, v_valor
  from (
    select c.agendamento_id, c.valor
    from public.comissoes c
    where c.salao_id = v_salao.id
      and c.profissional_id = p_profissional_id
      and c.pagamento_id is null
      and c.atendimento_em >= (p_de::timestamp at time zone v_salao.fuso_horario)
      and c.atendimento_em < ((p_ate + 1)::timestamp at time zone v_salao.fuso_horario)
    for update
  ) c;
  if v_ids is null or v_valor <= 0 then
    raise exception 'nada_a_pagar';
  end if;

  if p_lancar_despesa then
    if v_valor > 100000 then
      raise exception 'valor_invalido';
    end if;
    v_hoje := (now() at time zone v_salao.fuso_horario)::date;
    insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data)
    values (v_salao.id,
      'Comissão de ' || left(v_nome, 40) || ' (' || to_char(p_de, 'DD/MM') || ' a ' || to_char(p_ate, 'DD/MM') || ')',
      v_valor, p_forma, 'salarios', v_hoje)
    returning id into v_despesa_id;
  end if;

  insert into public.pagamentos_de_comissao (salao_id, profissional_id, de, ate, valor, quantidade, despesa_id, pago_por)
  values (v_salao.id, p_profissional_id, p_de, p_ate, v_valor, cardinality(v_ids), v_despesa_id, privado.meu_profissional())
  returning id into v_pagamento_id;

  update public.comissoes c set pagamento_id = v_pagamento_id where c.agendamento_id = any (v_ids);

  return jsonb_build_object('id', v_pagamento_id, 'valor', v_valor, 'quantidade', cardinality(v_ids), 'despesa_id', v_despesa_id);
end;
$$;


create function public.desfazer_pagamento_de_comissao(p_id bigint, p_apagar_despesa boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_pagamento public.pagamentos_de_comissao;
  v_apagou boolean := false;
begin
  if privado.meu_salao() is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  select g.* into v_pagamento
  from public.pagamentos_de_comissao g
  where g.id = p_id and g.salao_id = privado.meu_salao()
  for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;

  update public.comissoes c set pagamento_id = null where c.pagamento_id = v_pagamento.id;
  delete from public.pagamentos_de_comissao g where g.id = v_pagamento.id;
  if coalesce(p_apagar_despesa, false) and v_pagamento.despesa_id is not null then
    delete from public.despesas d where d.id = v_pagamento.despesa_id and d.salao_id = v_pagamento.salao_id;
    v_apagou := found;
  end if;

  return jsonb_build_object('despesa_apagada', v_apagou);
end;
$$;


revoke all on function privado.registrar_comissao() from public, anon, authenticated, service_role;

revoke all on function
  public.salvar_comissao_do_profissional(bigint, numeric, jsonb),
  public.comissoes_do_periodo(date, date),
  public.pagar_comissao(bigint, date, date, boolean, text),
  public.desfazer_pagamento_de_comissao(bigint, boolean)
from public, anon, authenticated, service_role;

grant execute on function
  public.salvar_comissao_do_profissional(bigint, numeric, jsonb),
  public.comissoes_do_periodo(date, date),
  public.pagar_comissao(bigint, date, date, boolean, text),
  public.desfazer_pagamento_de_comissao(bigint, boolean)
to authenticated;
