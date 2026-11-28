alter table public.salao
  add column pix_tipo_chave text check (pix_tipo_chave in ('aleatoria', 'celular', 'email', 'cnpj', 'cpf')),
  add column pix_chave text check (char_length(pix_chave) between 1 and 77),
  add column pix_nome text check (char_length(pix_nome) between 2 and 25),
  add column pix_cidade text check (char_length(pix_cidade) between 2 and 15),
  add column pix_cobranca text not null default 'inteiro' check (pix_cobranca in ('inteiro', 'fixo', 'porcentagem')),
  add column pix_sinal numeric(10,2);

update public.salao set pix_ativo = false where pix_ativo;

alter table public.salao add constraint pix_completo check (
  not pix_ativo or (pix_tipo_chave is not null and pix_chave is not null and pix_nome is not null and pix_cidade is not null)
);

alter table public.salao add constraint pix_sinal_da_cobranca check (
  (pix_cobranca = 'inteiro' and pix_sinal is null)
  or (pix_cobranca = 'fixo' and pix_sinal between 1 and 100000)
  or (pix_cobranca = 'porcentagem' and pix_sinal between 1 and 100 and pix_sinal = trunc(pix_sinal))
);

revoke update (pix_ativo) on public.salao from authenticated;

alter table public.agendamentos add column valor_pix numeric(10,2) check (valor_pix > 0);

update public.agendamentos set valor_pix = valor_total where forma_pagamento = 'pix' and valor_total > 0;

grant select (valor_pix) on public.agendamentos to authenticated;


create function privado.cpf_valido(p_cpf text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare
  v_soma integer;
  v_posicao integer;
  i integer;
begin
  if p_cpf !~ '^[0-9]{11}$' or p_cpf ~ '^(.)\1{10}$' then
    return false;
  end if;
  for v_posicao in 9..10 loop
    v_soma := 0;
    for i in 1..v_posicao loop
      v_soma := v_soma + substr(p_cpf, i, 1)::integer * (v_posicao + 2 - i);
    end loop;
    if (v_soma * 10) % 11 % 10 <> substr(p_cpf, v_posicao + 1, 1)::integer then
      return false;
    end if;
  end loop;
  return true;
end;
$$;

create function privado.cnpj_valido(p_cnpj text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare
  v_soma integer;
  v_posicao integer;
  v_resto integer;
  i integer;
begin
  if p_cnpj !~ '^[0-9A-Z]{12}[0-9]{2}$' or p_cnpj ~ '^(.)\1{13}$' then
    return false;
  end if;
  for v_posicao in 12..13 loop
    v_soma := 0;
    for i in 1..v_posicao loop
      v_soma := v_soma + (ascii(substr(p_cnpj, i, 1)) - 48) * ((v_posicao - i) % 8 + 2);
    end loop;
    v_resto := v_soma % 11;
    if (case when v_resto < 2 then 0 else 11 - v_resto end) <> substr(p_cnpj, v_posicao + 1, 1)::integer then
      return false;
    end if;
  end loop;
  return true;
end;
$$;

create function privado.chave_pix(p_tipo text, p_chave text) returns text
language plpgsql immutable set search_path = '' as $$
declare
  v_texto text := btrim(coalesce(p_chave, ''));
  v_digitos text := regexp_replace(coalesce(p_chave, ''), '[^0-9]', '', 'g');
begin
  if p_tipo = 'aleatoria' then
    v_texto := lower(v_texto);
    if v_texto ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      return v_texto;
    end if;
  elsif p_tipo = 'celular' then
    if char_length(v_digitos) = 13 and v_digitos like '55%' then
      v_digitos := substr(v_digitos, 3);
    end if;
    if v_texto ~ '^[0-9+() .-]+$' and v_digitos ~ '^[0-9]{2}9[0-9]{8}$' then
      return '+55' || v_digitos;
    end if;
  elsif p_tipo = 'email' then
    v_texto := lower(v_texto);
    if char_length(v_texto) <= 77 and v_texto ~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)+$' then
      return v_texto;
    end if;
  elsif p_tipo = 'cpf' then
    if v_texto ~ '^[0-9 .-]+$' and privado.cpf_valido(v_digitos) then
      return v_digitos;
    end if;
  elsif p_tipo = 'cnpj' then
    v_texto := upper(v_texto);
    if v_texto ~ '^[0-9A-Z ./-]+$' and privado.cnpj_valido(regexp_replace(v_texto, '[^0-9A-Z]', '', 'g')) then
      return regexp_replace(v_texto, '[^0-9A-Z]', '', 'g');
    end if;
  end if;
  raise exception 'chave_pix_invalida';
end;
$$;

create function privado.valor_do_pix(p_agendamento_id bigint) returns numeric
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_base numeric;
  v_valor numeric;
begin
  select s.* into v_salao
  from public.salao s
  join public.agendamentos a on a.salao_id = s.id
  where a.id = p_agendamento_id;

  select case when count(*) > 0 and count(*) = count(i.preco) then sum(i.preco) end into v_base
  from public.agendamento_servicos i
  where i.agendamento_id = p_agendamento_id;

  v_valor := case v_salao.pix_cobranca
    when 'inteiro' then v_base
    when 'porcentagem' then case when v_base is not null then greatest(round(v_base * v_salao.pix_sinal / 100, 2), 1) end
    else v_salao.pix_sinal
  end;
  if v_base is not null then
    v_valor := least(v_valor, v_base);
  end if;
  if v_valor < 1 then
    return null;
  end if;
  return v_valor;
end;
$$;

create function public.salvar_pix(
  p_ativo boolean,
  p_tipo_chave text,
  p_chave text,
  p_nome text,
  p_cidade text,
  p_cobranca text,
  p_sinal numeric
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_nome text := nullif(btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g')), '');
  v_cidade text := nullif(btrim(regexp_replace(coalesce(p_cidade, ''), '\s+', ' ', 'g')), '');
  v_tipo text;
  v_chave text;
  v_sinal numeric;
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if p_ativo is null or coalesce(p_cobranca, '') not in ('inteiro', 'fixo', 'porcentagem') then
    raise exception 'pedido_invalido';
  end if;

  if p_ativo or nullif(btrim(p_chave), '') is not null then
    if coalesce(p_tipo_chave, '') not in ('aleatoria', 'celular', 'email', 'cnpj', 'cpf') then
      raise exception 'chave_pix_invalida';
    end if;
    v_tipo := p_tipo_chave;
    v_chave := privado.chave_pix(p_tipo_chave, p_chave);
  end if;
  if (p_ativo and v_nome is null) or char_length(v_nome) not between 2 and 25 then
    raise exception 'nome_pix_invalido';
  end if;
  if (p_ativo and v_cidade is null) or char_length(v_cidade) not between 2 and 15 then
    raise exception 'cidade_pix_invalida';
  end if;

  if p_cobranca = 'fixo' then
    if p_sinal is null or p_sinal not between 1 and 100000 then
      raise exception 'sinal_invalido';
    end if;
    v_sinal := round(p_sinal, 2);
  elsif p_cobranca = 'porcentagem' then
    if p_sinal is null or p_sinal not between 1 and 100 or p_sinal <> trunc(p_sinal) then
      raise exception 'sinal_invalido';
    end if;
    v_sinal := p_sinal;
  end if;

  update public.salao s
  set pix_ativo = p_ativo, pix_tipo_chave = v_tipo, pix_chave = v_chave, pix_nome = v_nome,
      pix_cidade = v_cidade, pix_cobranca = p_cobranca, pix_sinal = v_sinal
  where s.id = privado.meu_salao();
end;
$$;

create function public.marcar_pix_pago(p_agendamento_id bigint, p_pago boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if p_pago is null then
    raise exception 'pedido_invalido';
  end if;
  update public.agendamentos a
  set pago = p_pago
  where a.id = p_agendamento_id and a.salao_id = privado.meu_salao() and a.forma_pagamento = 'pix';
  if not found then
    raise exception 'nao_encontrado';
  end if;
end;
$$;

create or replace function privado.agendamento_para_o_cliente(p_agendamento_id bigint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', a.id,
    'inicio', a.inicio,
    'fim', a.fim,
    'status', a.status,
    'valor_total', a.valor_total,
    'forma_pagamento', a.forma_pagamento,
    'pago', a.pago,
    'valor_pix', a.valor_pix,
    'pix', case when a.forma_pagamento = 'pix' and not a.pago and a.status = 'agendado' and s.pix_chave is not null
      then jsonb_build_object('chave', s.pix_chave, 'nome', s.pix_nome, 'cidade', s.pix_cidade) end,
    'pode_alterar', a.status = 'agendado' and a.inicio - now() >= make_interval(mins => s.cancelamento_minimo_minutos),
    'profissional', jsonb_build_object('id', p.id, 'nome', p.nome, 'foto_url', p.foto_url),
    'servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'servico_id', i.servico_id,
        'nome', sv.nome,
        'variacao_id', i.variacao_id,
        'variacao', v.nome,
        'preco', i.preco,
        'duracao_min', i.duracao_min
      ) order by i.id), '[]'::jsonb)
      from public.agendamento_servicos i
      join public.servicos sv on sv.id = i.servico_id
      left join public.servico_variacoes v on v.id = i.variacao_id
      where i.agendamento_id = a.id
    )
  )
  from public.agendamentos a
  join public.salao s on s.id = a.salao_id
  join public.profissionais p on p.id = a.profissional_id
  where a.id = p_agendamento_id
$$;


create or replace function public.vitrine(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_hoje date;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;
  v_hoje := (now() at time zone v_salao.fuso_horario)::date;

  return jsonb_build_object(
    'salao', jsonb_build_object(
      'id', v_salao.id,
      'nome', v_salao.nome,
      'descricao', v_salao.descricao,
      'foto_capa_url', v_salao.foto_capa_url,
      'endereco', v_salao.endereco,
      'telefone', v_salao.telefone,
      'whatsapp', v_salao.whatsapp,
      'intervalo_minutos', v_salao.intervalo_minutos,
      'antecedencia_minima_minutos', v_salao.antecedencia_minima_minutos,
      'cancelamento_minimo_minutos', v_salao.cancelamento_minimo_minutos,
      'pix_ativo', v_salao.pix_ativo,
      'pix_cobranca', case when v_salao.pix_ativo then v_salao.pix_cobranca end,
      'pix_sinal', case when v_salao.pix_ativo then v_salao.pix_sinal end,
      'fuso_horario', v_salao.fuso_horario
    ),
    'profissionais', (
      select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nome', p.nome, 'foto_url', p.foto_url) order by p.id), '[]'::jsonb)
      from public.profissionais p
      where p.salao_id = v_salao.id and p.ativo
    ),
    'categorias', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'nome', c.nome, 'ordem', c.ordem) order by c.ordem, c.id), '[]'::jsonb)
      from public.categorias c
      where c.salao_id = v_salao.id
    ),
    'servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', s.id, 'categoria_id', s.categoria_id, 'nome', s.nome, 'descricao', s.descricao,
        'foto_url', s.foto_url, 'duracao_min', s.duracao_min, 'preco', s.preco,
        'tipo_preco', s.tipo_preco, 'ordem', s.ordem
      ) order by s.ordem, s.id), '[]'::jsonb)
      from public.servicos s
      where s.salao_id = v_salao.id and s.ativo
    ),
    'variacoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', v.id, 'servico_id', v.servico_id, 'nome', v.nome, 'preco', v.preco,
        'duracao_min', v.duracao_min, 'ordem', v.ordem
      ) order by v.servico_id, v.ordem, v.id), '[]'::jsonb)
      from public.servico_variacoes v
      join public.servicos s on s.id = v.servico_id
      where v.salao_id = v_salao.id and v.ativa and s.ativo
    ),
    'profissional_servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', ps.profissional_id, 'servico_id', ps.servico_id, 'preco', ps.preco
      ) order by ps.profissional_id, ps.servico_id), '[]'::jsonb)
      from public.profissional_servicos ps
      join public.profissionais p on p.id = ps.profissional_id
      join public.servicos s on s.id = ps.servico_id
      where ps.salao_id = v_salao.id and p.ativo and s.ativo
    ),
    'profissional_variacoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', pv.profissional_id, 'variacao_id', pv.variacao_id, 'preco', pv.preco
      ) order by pv.profissional_id, pv.variacao_id), '[]'::jsonb)
      from public.profissional_variacoes pv
      join public.profissionais p on p.id = pv.profissional_id
      join public.servico_variacoes v on v.id = pv.variacao_id
      join public.servicos s on s.id = v.servico_id
      where pv.salao_id = v_salao.id and p.ativo and v.ativa and s.ativo
    ),
    'horarios_trabalho', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', h.profissional_id, 'dia_semana', h.dia_semana, 'inicio', h.inicio, 'fim', h.fim
      ) order by h.profissional_id, h.dia_semana, h.inicio), '[]'::jsonb)
      from public.horarios_trabalho h
      join public.profissionais p on p.id = h.profissional_id
      where h.salao_id = v_salao.id and p.ativo
    ),
    'horarios_especiais', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', e.profissional_id, 'data', e.data, 'inicio', e.inicio, 'fim', e.fim
      ) order by e.data, e.profissional_id, e.inicio), '[]'::jsonb)
      from public.horarios_especiais e
      join public.profissionais p on p.id = e.profissional_id
      where e.salao_id = v_salao.id and p.ativo
        and e.data between v_hoje and v_hoje + 90
    ),
    'mais_pedidos', (
      select coalesce(jsonb_agg(x.id order by x.posicao), '[]'::jsonb)
      from (
        select s.id, row_number() over (order by coalesce(c.vezes, 0) desc, s.ordem, s.id) as posicao
        from public.servicos s
        left join (
          select i.servico_id, count(*) as vezes
          from public.agendamento_servicos i
          join public.agendamentos a on a.salao_id = i.salao_id and a.id = i.agendamento_id
          where i.salao_id = v_salao.id
            and a.status <> 'cancelado'
            and a.inicio >= now() - interval '90 days'
          group by i.servico_id
        ) c on c.servico_id = s.id
        where s.salao_id = v_salao.id and s.ativo
        order by posicao
        limit 4
      ) x
    )
  );
end;
$$;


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

  if (
    select count(*) from public.agendamentos a
    join public.clientes c on c.id = a.cliente_id
    where c.salao_id = v_salao.id and c.telefone = p_telefone
      and a.status = 'agendado' and a.inicio > now()
  ) >= 3 then
    raise exception 'limite_de_agendamentos';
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


create or replace function public.remarcar_agendamento(
  p_agendamento_id bigint,
  p_codigo text,
  p_inicio timestamptz,
  p_profissional_id bigint
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
  v_salao public.salao;
  v_itens jsonb;
  v_escolha record;
  v_duracao interval;
  v_valor numeric;
  v_mudou_o_preco boolean := false;
begin
  select a.* into v_agendamento
  from public.agendamentos a
  where a.id = p_agendamento_id and a.codigo_hash = extensions.digest(coalesce(p_codigo, ''), 'sha256')
  for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;

  select s.* into v_salao from public.salao s where s.id = v_agendamento.salao_id;
  if v_agendamento.status <> 'agendado'
    or v_agendamento.inicio - now() < make_interval(mins => v_salao.cancelamento_minimo_minutos) then
    raise exception 'fora_do_prazo';
  end if;

  select jsonb_agg(jsonb_build_object('servico_id', i.servico_id, 'variacao_id', i.variacao_id) order by i.id)
  into v_itens
  from public.agendamento_servicos i
  where i.agendamento_id = v_agendamento.id;

  v_duracao := v_agendamento.fim - v_agendamento.inicio;

  select e.* into v_escolha
  from privado.escolher_profissional(v_salao.id, p_profissional_id, v_itens, p_inicio, v_agendamento.id, false) e;

  perform privado.validar_horario(
    v_salao.id, v_escolha.profissional_id, p_inicio, p_inicio + v_duracao, v_agendamento.id, false
  );

  if v_escolha.profissional_id <> v_agendamento.profissional_id then
    update public.agendamento_servicos i
    set preco = (e.value ->> 'preco')::numeric
    from jsonb_array_elements(v_escolha.itens) e
    where i.agendamento_id = v_agendamento.id
      and i.servico_id = (e.value ->> 'servico_id')::bigint;

    select sum(i.preco) into v_valor from public.agendamento_servicos i where i.agendamento_id = v_agendamento.id;
    v_mudou_o_preco := true;
  else
    v_valor := v_agendamento.valor_total;
  end if;

  begin
    update public.agendamentos a
    set profissional_id = v_escolha.profissional_id,
        inicio = p_inicio,
        fim = p_inicio + v_duracao,
        valor_total = v_valor
    where a.id = v_agendamento.id;
  exception when exclusion_violation then
    raise exception 'horario_ocupado';
  end;

  if v_mudou_o_preco and v_agendamento.forma_pagamento = 'pix' and not v_agendamento.pago then
    update public.agendamentos a
    set valor_pix = coalesce(privado.valor_do_pix(a.id), a.valor_pix)
    where a.id = v_agendamento.id;
  end if;

  return privado.agendamento_para_o_cliente(v_agendamento.id);
end;
$$;


create or replace function public.salao_criar_agendamento(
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
  v_valor_pix numeric;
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
  if coalesce(p_forma_pagamento, '') not in ('salao', 'pix') or (
    p_forma_pagamento = 'pix' and not (select s.pix_ativo from public.salao s where s.id = v_salao_id)
  ) then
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

  if p_forma_pagamento = 'pix' then
    v_valor_pix := privado.valor_do_pix(v_agendamento_id);
    if v_valor_pix is null then
      raise exception 'forma_de_pagamento_invalida';
    end if;
    update public.agendamentos a set valor_pix = v_valor_pix where a.id = v_agendamento_id;
  end if;
  return v_agendamento_id;
end;
$$;


revoke all on function
  privado.cpf_valido(text),
  privado.cnpj_valido(text),
  privado.chave_pix(text, text),
  privado.valor_do_pix(bigint)
from public, anon, authenticated;

revoke all on function
  public.salvar_pix(boolean, text, text, text, text, text, numeric),
  public.marcar_pix_pago(bigint, boolean)
from public, anon, authenticated;

grant execute on function
  public.salvar_pix(boolean, text, text, text, text, text, numeric),
  public.marcar_pix_pago(bigint, boolean)
to authenticated;
