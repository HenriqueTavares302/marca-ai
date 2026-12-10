alter table public.salao
  add column limite_de_agendamentos_futuros integer,
  add constraint salao_limite_de_agendamentos_futuros check (limite_de_agendamentos_futuros in (1, 2, 3, 5, 10));

grant update (limite_de_agendamentos_futuros) on public.salao to authenticated;

create or replace function public.criar_agendamento(
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_nome text,
  p_telefone text,
  p_observacoes text default null,
  p_forma_pagamento text default 'salao'
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_nome text := btrim(p_nome);
  v_observacoes text := nullif(btrim(p_observacoes), '');
  v_escolha record;
  v_duracao integer;
  v_cliente_id bigint;
  v_agendamento_id bigint;
  v_codigo text;
  v_valor numeric;
  v_valor_pix numeric;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;

  if v_nome is null or char_length(v_nome) not between 2 and 80 then
    raise exception 'nome_invalido';
  end if;
  if p_telefone is null or p_telefone !~ '^[0-9]{10,11}$' then
    raise exception 'telefone_invalido';
  end if;
  if char_length(v_observacoes) > 200 then
    raise exception 'observacoes_invalidas';
  end if;
  if coalesce(p_forma_pagamento, '') not in ('salao', 'pix') or (p_forma_pagamento = 'pix' and not v_salao.pix_ativo) then
    raise exception 'forma_de_pagamento_invalida';
  end if;

  if v_salao.limite_de_agendamentos_futuros is not null and (
    select count(*) from public.agendamentos a
    join public.clientes c on c.id = a.cliente_id
    where c.salao_id = v_salao.id and c.telefone = p_telefone
      and a.status = 'agendado' and a.inicio > now() and a.serie_id is null
  ) >= v_salao.limite_de_agendamentos_futuros then
    raise exception 'limite_de_agendamentos_%', v_salao.limite_de_agendamentos_futuros;
  end if;

  select e.* into v_escolha
  from privado.escolher_profissional(v_salao.id, p_profissional_id, p_itens, p_inicio, null, false) e;

  select sum((e.value ->> 'duracao_min')::integer) into v_duracao from jsonb_array_elements(v_escolha.itens) e;

  insert into public.clientes (salao_id, nome, telefone)
  values (v_salao.id, v_nome, p_telefone)
  on conflict (salao_id, telefone) do nothing
  returning id into v_cliente_id;
  if v_cliente_id is null then
    select c.id into v_cliente_id from public.clientes c where c.salao_id = v_salao.id and c.telefone = p_telefone;
  end if;

  v_codigo := encode(extensions.gen_random_bytes(32), 'hex');

  begin
    insert into public.agendamentos (
      salao_id, cliente_id, profissional_id, inicio, fim, forma_pagamento, observacoes, codigo_hash
    ) values (
      v_salao.id, v_cliente_id, v_escolha.profissional_id, p_inicio, p_inicio + make_interval(mins => v_duracao),
      p_forma_pagamento, v_observacoes, extensions.digest(v_codigo, 'sha256')
    )
    returning id into v_agendamento_id;
  exception when exclusion_violation then
    raise exception 'horario_ocupado';
  end;

  v_valor := privado.gravar_itens(v_salao.id, v_agendamento_id, v_escolha.itens);
  update public.agendamentos a set valor_total = v_valor where a.id = v_agendamento_id;

  if p_forma_pagamento = 'pix' then
    v_valor_pix := privado.valor_do_pix(v_agendamento_id);
    if v_valor_pix is null then
      raise exception 'forma_de_pagamento_invalida';
    end if;
    update public.agendamentos a set valor_pix = v_valor_pix where a.id = v_agendamento_id;
  end if;

  return privado.agendamento_para_o_cliente(v_agendamento_id)
    || jsonb_build_object('codigo', v_codigo, 'cliente', jsonb_build_object('nome', v_nome, 'telefone', p_telefone));
end;
$$;
