do $$
begin
  if to_regnamespace('cron') is null then
    raise exception 'Ligue a extensão pg_cron antes (Database > Extensions).';
  end if;
end;
$$;


create table public.despesas_fixas (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  descricao text not null check (char_length(descricao) between 2 and 80 and descricao = btrim(descricao) and descricao !~ '[[:cntrl:]]'),
  valor numeric(10, 2) not null check (valor > 0 and valor <= 100000),
  forma_pagamento text not null check (forma_pagamento in ('dinheiro', 'pix', 'debito', 'credito', 'boleto')),
  categoria text not null check (categoria in ('produtos', 'aluguel', 'contas', 'impostos', 'salarios', 'outros')),
  dia integer not null check (dia between 1 and 31),
  lancada_ate date not null check (extract(day from lancada_ate) = 1),
  parada_em timestamptz,
  criado_em timestamptz not null default now(),
  unique (salao_id, id)
);

create index on public.despesas_fixas (salao_id) where parada_em is null;

create table public.despesas (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  descricao text not null check (char_length(descricao) between 2 and 80 and descricao = btrim(descricao) and descricao !~ '[[:cntrl:]]'),
  valor numeric(10, 2) not null check (valor > 0 and valor <= 100000),
  forma_pagamento text not null check (forma_pagamento in ('dinheiro', 'pix', 'debito', 'credito', 'boleto')),
  categoria text not null check (categoria in ('produtos', 'aluguel', 'contas', 'impostos', 'salarios', 'outros')),
  data date not null check (data >= date '2000-01-01'),
  despesa_fixa_id bigint,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  foreign key (salao_id, despesa_fixa_id) references public.despesas_fixas (salao_id, id) on delete cascade
);

create index on public.despesas (salao_id, data);
create index on public.despesas (despesa_fixa_id);

alter table public.despesas enable row level security;
alter table public.despesas_fixas enable row level security;
revoke all on public.despesas, public.despesas_fixas from public, anon, authenticated;
grant select on public.despesas, public.despesas_fixas to authenticated;

create policy "dono le as despesas do salao" on public.despesas for select to authenticated
  using (salao_id = (select privado.meu_salao()) and (select privado.sou_dono()));

create policy "dono le as despesas fixas do salao" on public.despesas_fixas for select to authenticated
  using (salao_id = (select privado.meu_salao()) and (select privado.sou_dono()));


create function privado.despesa_dos_dados(p_dados jsonb, p_hoje date) returns public.despesas
language plpgsql stable security definer set search_path = '' as $$
declare
  v_despesa public.despesas;
  v_valor numeric;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'despesa_invalida';
  end if;

  if jsonb_typeof(p_dados -> 'descricao') is distinct from 'string' then
    raise exception 'descricao_invalida';
  end if;
  v_despesa.descricao := btrim(regexp_replace(p_dados ->> 'descricao', '\s+', ' ', 'g'));
  if char_length(v_despesa.descricao) not between 2 and 80 or v_despesa.descricao ~ '[[:cntrl:]]' then
    raise exception 'descricao_invalida';
  end if;

  if jsonb_typeof(p_dados -> 'valor') is distinct from 'number' then
    raise exception 'valor_invalido';
  end if;
  v_valor := (p_dados ->> 'valor')::numeric;
  if v_valor <= 0 or v_valor > 100000 or v_valor <> round(v_valor, 2) then
    raise exception 'valor_invalido';
  end if;
  v_despesa.valor := v_valor;

  if jsonb_typeof(p_dados -> 'data') is distinct from 'string' or p_dados ->> 'data' !~ '^\d{4}-\d{2}-\d{2}$' then
    raise exception 'data_invalida';
  end if;
  begin
    v_despesa.data := (p_dados ->> 'data')::date;
  exception when others then
    raise exception 'data_invalida';
  end;
  if v_despesa.data < (p_hoje - interval '5 years')::date or v_despesa.data > p_hoje + 366 then
    raise exception 'data_invalida';
  end if;

  if jsonb_typeof(p_dados -> 'forma_pagamento') is distinct from 'string'
    or p_dados ->> 'forma_pagamento' not in ('dinheiro', 'pix', 'debito', 'credito', 'boleto') then
    raise exception 'forma_invalida';
  end if;
  v_despesa.forma_pagamento := p_dados ->> 'forma_pagamento';

  if jsonb_typeof(p_dados -> 'categoria') is distinct from 'string'
    or p_dados ->> 'categoria' not in ('produtos', 'aluguel', 'contas', 'impostos', 'salarios', 'outros') then
    raise exception 'categoria_invalida';
  end if;
  v_despesa.categoria := p_dados ->> 'categoria';

  return v_despesa;
end;
$$;


create function privado.lancar_despesas_fixas(p_salao_id uuid default null, p_hoje date default null) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_fixa record;
  v_hoje date;
  v_mes date;
  v_data date;
  v_voltas integer;
  v_total integer := 0;
begin
  for v_fixa in
    select f.*, s.fuso_horario
    from public.despesas_fixas f
    join public.salao s on s.id = f.salao_id
    where f.parada_em is null and (p_salao_id is null or f.salao_id = p_salao_id)
    order by f.id
    for update of f skip locked
  loop
    v_hoje := coalesce(p_hoje, (now() at time zone v_fixa.fuso_horario)::date);
    v_mes := v_fixa.lancada_ate;
    v_voltas := 0;
    loop
      v_mes := (v_mes + interval '1 month')::date;
      v_data := v_mes + least(v_fixa.dia, extract(day from (v_mes + interval '1 month' - interval '1 day'))::integer) - 1;
      exit when v_data > v_hoje or v_voltas >= 24;
      insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data, despesa_fixa_id)
      values (v_fixa.salao_id, v_fixa.descricao, v_fixa.valor, v_fixa.forma_pagamento, v_fixa.categoria, v_data, v_fixa.id);
      update public.despesas_fixas f set lancada_ate = v_mes where f.id = v_fixa.id;
      v_voltas := v_voltas + 1;
      v_total := v_total + 1;
    end loop;
  end loop;
  return v_total;
end;
$$;


create function public.salvar_despesa(p_id bigint, p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_hoje date;
  v_nova public.despesas;
  v_despesa public.despesas;
  v_fixa_id bigint;
  v_repetir jsonb;
begin
  if v_salao_id is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  select (now() at time zone s.fuso_horario)::date into v_hoje from public.salao s where s.id = v_salao_id;
  v_nova := privado.despesa_dos_dados(p_dados, v_hoje);
  v_repetir := coalesce(p_dados -> 'repetir', 'false'::jsonb);
  if v_repetir not in ('true'::jsonb, 'false'::jsonb) then
    raise exception 'despesa_invalida';
  end if;

  if p_id is null then
    if v_repetir = 'true'::jsonb then
      if v_nova.data not between v_hoje - 31 and v_hoje + 31 then
        raise exception 'data_da_repeticao_invalida';
      end if;
      insert into public.despesas_fixas (salao_id, descricao, valor, forma_pagamento, categoria, dia, lancada_ate)
      values (v_salao_id, v_nova.descricao, v_nova.valor, v_nova.forma_pagamento, v_nova.categoria,
        extract(day from v_nova.data)::integer, date_trunc('month', v_nova.data)::date)
      returning id into v_fixa_id;
    end if;
    insert into public.despesas (salao_id, descricao, valor, forma_pagamento, categoria, data, despesa_fixa_id)
    values (v_salao_id, v_nova.descricao, v_nova.valor, v_nova.forma_pagamento, v_nova.categoria, v_nova.data, v_fixa_id)
    returning * into v_despesa;
    if v_fixa_id is not null then
      perform privado.lancar_despesas_fixas(v_salao_id, v_hoje);
    end if;
  else
    update public.despesas d
    set descricao = v_nova.descricao,
        valor = v_nova.valor,
        forma_pagamento = v_nova.forma_pagamento,
        categoria = v_nova.categoria,
        data = v_nova.data,
        atualizado_em = now()
    where d.id = p_id and d.salao_id = v_salao_id
    returning * into v_despesa;
    if v_despesa.id is null then
      raise exception 'nao_encontrado';
    end if;
  end if;

  return to_jsonb(v_despesa) - 'salao_id';
end;
$$;


create function public.apagar_despesa(p_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if privado.meu_salao() is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  delete from public.despesas d where d.id = p_id and d.salao_id = privado.meu_salao();
  if not found then
    raise exception 'nao_encontrado';
  end if;
  return true;
end;
$$;


create function public.parar_despesa_fixa(p_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if privado.meu_salao() is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if not exists (select 1 from public.despesas_fixas f where f.id = p_id and f.salao_id = privado.meu_salao()) then
    raise exception 'nao_encontrado';
  end if;
  update public.despesas_fixas f set parada_em = now()
  where f.id = p_id and f.salao_id = privado.meu_salao() and f.parada_em is null;
  return true;
end;
$$;


create function public.resumo_do_caixa(p_de date, p_ate date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_entradas numeric;
  v_saidas numeric;
  v_por_categoria jsonb;
begin
  if privado.meu_salao() is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if p_de is null or p_ate is null or p_ate < p_de or p_ate - p_de > 366 then
    raise exception 'periodo_invalido';
  end if;
  select s.* into v_salao from public.salao s where s.id = privado.meu_salao();

  select coalesce(sum(a.valor_total), 0) into v_entradas
  from public.agendamentos a
  where a.salao_id = v_salao.id
    and a.status = 'concluido'
    and a.inicio >= (p_de::timestamp at time zone v_salao.fuso_horario)
    and a.inicio < ((p_ate + 1)::timestamp at time zone v_salao.fuso_horario);

  select coalesce(sum(c.total), 0),
         coalesce(jsonb_agg(jsonb_build_object('categoria', c.categoria, 'total', c.total, 'quantidade', c.quantidade)
           order by c.total desc, c.categoria), '[]'::jsonb)
  into v_saidas, v_por_categoria
  from (
    select d.categoria, sum(d.valor) as total, count(*) as quantidade
    from public.despesas d
    where d.salao_id = v_salao.id and d.data between p_de and p_ate
    group by d.categoria
  ) c;

  return jsonb_build_object(
    'entradas', v_entradas,
    'saidas', v_saidas,
    'saldo', v_entradas - v_saidas,
    'saidas_por_categoria', v_por_categoria
  );
end;
$$;


revoke all on function
  privado.despesa_dos_dados(jsonb, date),
  privado.lancar_despesas_fixas(uuid, date)
from public, anon, authenticated, service_role;

revoke all on function
  public.salvar_despesa(bigint, jsonb),
  public.apagar_despesa(bigint),
  public.parar_despesa_fixa(bigint),
  public.resumo_do_caixa(date, date)
from public, anon, authenticated, service_role;

grant execute on function
  public.salvar_despesa(bigint, jsonb),
  public.apagar_despesa(bigint),
  public.parar_despesa_fixa(bigint),
  public.resumo_do_caixa(date, date)
to authenticated;


select cron.unschedule('despesas-fixas') where exists (select 1 from cron.job where jobname = 'despesas-fixas');

select cron.schedule('despesas-fixas', '5 3 * * *', $$select privado.lancar_despesas_fixas()$$);

select jobid, jobname, schedule, active from cron.job where jobname = 'despesas-fixas';
