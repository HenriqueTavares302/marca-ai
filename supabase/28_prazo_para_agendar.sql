alter table public.salao add column prazo_para_agendar_dias integer not null default 90;
alter table public.salao add constraint salao_prazo_para_agendar check (prazo_para_agendar_dias in (7, 15, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330, 365));
grant update (prazo_para_agendar_dias) on public.salao to authenticated;

create or replace function privado.validar_horario(
  p_salao_id uuid,
  p_profissional_id bigint,
  p_inicio timestamptz,
  p_fim timestamptz,
  p_ignorar_agendamento_id bigint,
  p_pelo_salao boolean
) returns void
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
begin
  select s.* into v_salao from public.salao s where s.id = p_salao_id;

  if not exists (
    select 1 from public.profissionais p
    where p.id = p_profissional_id and p.salao_id = p_salao_id and p.ativo
  ) then
    raise exception 'profissional_invalido';
  end if;

  if p_inicio is null or p_fim is null or p_fim <= p_inicio then
    raise exception 'horario_invalido';
  end if;

  if not p_pelo_salao then
    if p_inicio < now() + make_interval(mins => v_salao.antecedencia_minima_minutos) then
      raise exception 'antecedencia_minima';
    end if;
    if p_inicio > now() + make_interval(days => v_salao.prazo_para_agendar_dias) then
      raise exception 'muito_distante';
    end if;
    if not privado.cabe_na_grade(p_salao_id, p_profissional_id, p_inicio, p_fim) then
      raise exception 'fora_do_expediente';
    end if;
  end if;

  if exists (
    select 1 from public.bloqueios b
    where b.profissional_id = p_profissional_id and tstzrange(b.inicio, b.fim) && tstzrange(p_inicio, p_fim)
  ) then
    raise exception 'horario_bloqueado';
  end if;

  if not privado.sem_conflito(p_profissional_id, p_inicio, p_fim, p_ignorar_agendamento_id) then
    raise exception 'horario_ocupado';
  end if;
end;
$$;

create or replace function privado.vaga_na_espera(p_espera privado.lista_de_espera) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_horarios jsonb;
begin
  select s.* into v_salao from public.salao s where s.id = p_espera.salao_id;
  v_horarios := privado.montar_horarios(
    p_espera.salao_id, p_espera.profissional_id, p_espera.itens, p_espera.data, null, null,
    now() + make_interval(mins => v_salao.antecedencia_minima_minutos),
    now() + make_interval(days => v_salao.prazo_para_agendar_dias)
  ) -> 'horarios';
  return exists (
    select 1 from jsonb_array_elements(v_horarios) h
    where p_espera.periodo = 'qualquer'
      or (p_espera.periodo = 'manha' and h ->> 'hora' < '12:00')
      or (p_espera.periodo = 'tarde' and h ->> 'hora' >= '12:00')
  );
exception when raise_exception then
  return false;
end;
$$;

create or replace function public.dias_abertos(
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_de date,
  p_ate date,
  p_remarcar_id bigint default null,
  p_codigo text default null
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_itens jsonb := p_itens;
  v_ignorar bigint;
  v_duracao integer;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;

  if p_remarcar_id is not null then
    select r.id, r.itens, r.duracao_min into v_ignorar, v_itens, v_duracao
    from privado.agendamento_para_remarcar(v_salao.id, p_remarcar_id, p_codigo) r;
    if not found then
      raise exception 'nao_encontrado';
    end if;
  end if;

  return privado.montar_dias(
    v_salao.id, p_profissional_id,
    v_itens,
    p_de, p_ate,
    v_ignorar,
    v_duracao,
    now() + make_interval(mins => v_salao.antecedencia_minima_minutos),
    now() + make_interval(days => v_salao.prazo_para_agendar_dias)
  );
end;
$$;

create or replace function public.horarios_livres(
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_data date,
  p_remarcar_id bigint default null,
  p_codigo text default null
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_itens jsonb := p_itens;
  v_ignorar bigint;
  v_duracao integer;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;

  if p_remarcar_id is not null then
    select r.id, r.itens, r.duracao_min into v_ignorar, v_itens, v_duracao
    from privado.agendamento_para_remarcar(v_salao.id, p_remarcar_id, p_codigo) r;
    if not found then
      raise exception 'nao_encontrado';
    end if;
  end if;

  return privado.montar_horarios(
    v_salao.id, p_profissional_id,
    v_itens,
    p_data,
    v_ignorar,
    v_duracao,
    now() + make_interval(mins => v_salao.antecedencia_minima_minutos),
    now() + make_interval(days => v_salao.prazo_para_agendar_dias)
  );
end;
$$;

create or replace function public.entrar_na_lista_de_espera(
  p_slug text,
  p_itens jsonb,
  p_profissional_id bigint,
  p_data date,
  p_periodo text,
  p_nome text,
  p_telefone text,
  p_endpoint text default null,
  p_p256dh text default null,
  p_auth text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_nome text := btrim(p_nome);
  v_hoje date;
  v_codigo text;
  v_espera privado.lista_de_espera;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;
  v_hoje := (now() at time zone v_salao.fuso_horario)::date;

  if v_nome is null or char_length(v_nome) not between 2 and 80 then
    raise exception 'nome_invalido';
  end if;
  if p_telefone is null or p_telefone !~ '^[0-9]{10,11}$' then
    raise exception 'telefone_invalido';
  end if;
  if p_data is null or p_data < v_hoje or p_data > v_hoje + v_salao.prazo_para_agendar_dias then
    raise exception 'data_invalida';
  end if;
  if coalesce(p_periodo, '') not in ('manha', 'tarde', 'qualquer') then
    raise exception 'periodo_invalido';
  end if;
  if p_endpoint is not null or p_p256dh is not null or p_auth is not null then
    if p_endpoint is null or p_p256dh is null or p_auth is null
      or char_length(p_endpoint) > 1000
      or p_endpoint !~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[A-Za-z0-9_:%./~=+-]+$'
      or p_p256dh !~ '^[A-Za-z0-9_-]{86,88}={0,2}$'
      or p_auth !~ '^[A-Za-z0-9_-]{21,24}={0,2}$' then
      raise exception 'inscricao_invalida';
    end if;
  end if;

  perform 1 from privado.candidatos(v_salao.id, p_profissional_id, p_itens);

  if (
    select count(*) from privado.lista_de_espera e
    where e.salao_id = v_salao.id and e.telefone = p_telefone and e.data >= v_hoje and e.data <> p_data
  ) >= 3 then
    raise exception 'limite_da_lista';
  end if;
  if (
    select count(*) from privado.lista_de_espera e
    where e.salao_id = v_salao.id and e.data = p_data and e.telefone <> p_telefone
  ) >= 30 then
    raise exception 'lista_cheia';
  end if;

  v_codigo := encode(extensions.gen_random_bytes(32), 'hex');

  insert into privado.lista_de_espera (
    salao_id, data, profissional_id, itens, periodo, nome, telefone, codigo_hash, endpoint, p256dh, auth
  ) values (
    v_salao.id, p_data, p_profissional_id, p_itens, p_periodo, v_nome, p_telefone,
    extensions.digest(v_codigo, 'sha256'), p_endpoint, p_p256dh, p_auth
  )
  on conflict (salao_id, telefone, data) do update
    set profissional_id = excluded.profissional_id,
        itens = excluded.itens,
        periodo = excluded.periodo,
        nome = excluded.nome,
        codigo_hash = excluded.codigo_hash,
        endpoint = excluded.endpoint,
        p256dh = excluded.p256dh,
        auth = excluded.auth,
        avisos_enviados = 0,
        avisado_whatsapp_em = null,
        criado_em = now()
  returning * into v_espera;

  update privado.lista_de_espera e set tinha_vaga = privado.vaga_na_espera(v_espera)
  where e.id = v_espera.id
  returning * into v_espera;

  return privado.espera_para_o_cliente(v_espera) || jsonb_build_object('codigo', v_codigo);
end;
$$;

create or replace function public.vitrine(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_hoje date;
  v_avaliacoes jsonb;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;
  v_hoje := (now() at time zone v_salao.fuso_horario)::date;
  if v_salao.mostrar_avaliacoes then
    v_avaliacoes := privado.contar_avaliacoes_da_vitrine(v_salao.id);
    if (v_avaliacoes ->> 'total')::integer < privado.minimo_de_avaliacoes() then
      v_avaliacoes := null;
    end if;
  end if;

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
      'prazo_para_agendar_dias', v_salao.prazo_para_agendar_dias,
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
    'avaliacoes', v_avaliacoes,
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
