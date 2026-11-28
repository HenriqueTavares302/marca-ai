alter table public.clientes add column removido_em timestamptz;

update public.clientes
set removido_em = now()
where nome = 'Cliente removido' and telefone is null and removido_em is null;


create or replace function public.remover_dados_do_cliente(p_cliente_id bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if not exists (select 1 from public.clientes c where c.id = p_cliente_id and c.salao_id = v_salao_id) then
    raise exception 'cliente_nao_encontrado';
  end if;

  if exists (
    select 1 from public.agendamentos a
    where a.cliente_id = p_cliente_id and a.status = 'agendado' and a.inicio > now()
  ) then
    raise exception 'tem_agendamento_futuro';
  end if;

  if exists (select 1 from public.agendamentos a where a.cliente_id = p_cliente_id) then
    update public.clientes c
    set nome = 'Cliente removido', telefone = null, email = null, observacoes = null, user_id = null,
        removido_em = coalesce(c.removido_em, now())
    where c.id = p_cliente_id;
    return 'anonimizado';
  end if;

  delete from public.clientes c where c.id = p_cliente_id;
  return 'apagado';
end;
$$;


drop function public.salao_criar_agendamento(jsonb, bigint, timestamptz, bigint, text, text, text, text);

create function public.salao_criar_agendamento(
  p_itens jsonb,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_cliente_id bigint default null,
  p_nome text default null,
  p_telefone text default null,
  p_observacoes text default null,
  p_forma_pagamento text default 'salao',
  p_duracao_min integer default null
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_nome text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
  v_telefone text := nullif(btrim(p_telefone), '');
  v_observacoes text := nullif(btrim(p_observacoes), '');
  v_sem_servico boolean := p_itens is null or jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) = 0;
  v_escolha record;
  v_profissional_id bigint;
  v_duracao integer;
  v_cliente_id bigint;
  v_agendamento_id bigint;
  v_valor numeric;
begin
  if v_eu is null then
    raise exception 'sem_permissao';
  end if;
  if p_profissional_id is null or (p_profissional_id <> v_eu and not privado.sou_dono()) then
    raise exception 'sem_permissao';
  end if;
  if char_length(v_observacoes) > 200 then
    raise exception 'observacoes_invalidas';
  end if;
  if coalesce(p_forma_pagamento, '') not in ('salao', 'pix') then
    raise exception 'forma_de_pagamento_invalida';
  end if;

  if v_sem_servico then
    if not exists (
      select 1 from public.profissionais p
      where p.id = p_profissional_id and p.salao_id = v_salao_id and p.ativo
    ) then
      raise exception 'profissional_invalido';
    end if;
    select coalesce(p_duracao_min, s.intervalo_minutos) into v_duracao from public.salao s where s.id = v_salao_id;
    if v_duracao is null or v_duracao not between 5 and 720 then
      raise exception 'horario_invalido';
    end if;
    if p_inicio is null or p_inicio + make_interval(mins => v_duracao) <= now() then
      raise exception 'ja_passou';
    end if;
    if p_inicio > now() + interval '1 year' then
      raise exception 'muito_distante';
    end if;
    perform privado.validar_horario(
      v_salao_id, p_profissional_id, p_inicio, p_inicio + make_interval(mins => v_duracao), null, true
    );
    v_profissional_id := p_profissional_id;
  end if;

  if p_cliente_id is not null then
    if not privado.vejo_cliente(p_cliente_id) or exists (
      select 1 from public.clientes c where c.id = p_cliente_id and c.removido_em is not null
    ) then
      raise exception 'cliente_nao_encontrado';
    end if;
    v_cliente_id := p_cliente_id;
  else
    if char_length(v_nome) not between 2 and 80 then
      raise exception 'nome_invalido';
    end if;
    if v_telefone is null then
      insert into public.clientes (salao_id, nome, telefone, criado_por_profissional_id)
      values (v_salao_id, v_nome, null, v_eu)
      returning id into v_cliente_id;
    else
      if v_telefone !~ '^[0-9]{10,11}$' then
        raise exception 'telefone_invalido';
      end if;
      insert into public.clientes (salao_id, nome, telefone, criado_por_profissional_id)
      values (v_salao_id, v_nome, v_telefone, v_eu)
      on conflict (salao_id, telefone) do nothing
      returning id into v_cliente_id;
      if v_cliente_id is null then
        select c.id into v_cliente_id from public.clientes c where c.salao_id = v_salao_id and c.telefone = v_telefone;
      end if;
    end if;
  end if;

  if not v_sem_servico then
    select e.* into v_escolha
    from privado.escolher_profissional(v_salao_id, p_profissional_id, p_itens, p_inicio, null, true) e;
    v_profissional_id := v_escolha.profissional_id;
    select sum((e.value ->> 'duracao_min')::integer) into v_duracao from jsonb_array_elements(v_escolha.itens) e;
  end if;

  begin
    insert into public.agendamentos (salao_id, cliente_id, profissional_id, inicio, fim, forma_pagamento, observacoes)
    values (
      v_salao_id, v_cliente_id, v_profissional_id, p_inicio, p_inicio + make_interval(mins => v_duracao),
      p_forma_pagamento, v_observacoes
    )
    returning id into v_agendamento_id;
  exception when exclusion_violation then
    raise exception 'horario_ocupado';
  end;

  if not v_sem_servico then
    v_valor := privado.gravar_itens(v_salao_id, v_agendamento_id, v_escolha.itens);
    update public.agendamentos a set valor_total = v_valor where a.id = v_agendamento_id;
  end if;
  return v_agendamento_id;
end;
$$;

revoke all on function public.salao_criar_agendamento(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer) from public, anon, authenticated;
grant execute on function public.salao_criar_agendamento(jsonb, bigint, timestamptz, bigint, text, text, text, text, integer) to authenticated;
