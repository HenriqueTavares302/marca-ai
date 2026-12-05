do $$
declare
  v_fora text;
begin
  select string_agg(s.slug, ', ') into v_fora
  from public.salao s
  where not (
    char_length(s.slug) between 3 and 60
    and s.slug <> all (array['salao', 'servicos', 'agendar', 'meus-agendamentos', 'avaliar', 'entrar', 'cadastro',
      'assets', 'fontes', 'icones', 'api', 'admin', 'app', 'ajuda', 'conta', 'login', 'sair', 'inicio', 'novo',
      'termos', 'privacidade', 'sobre', 'suporte', 'contato', 'planos', 'www', 'marca-ai', 'marcaai'])
  );
  if v_fora is not null then
    raise exception 'recusado_sem_mudar_nada: estes links ficam proibidos pela regra nova: %', v_fora;
  end if;

  select string_agg(s.slug, ', ') into v_fora
  from public.salao s
  where (s.whatsapp is not null and s.whatsapp !~ '^55[0-9]{10,11}$')
     or (s.telefone is not null and s.telefone !~ '^[0-9]{10,13}$')
     or char_length(s.endereco) > 200;
  if v_fora is not null then
    raise exception 'recusado_sem_mudar_nada: WhatsApp, telefone ou endereço fora do formato em: %', v_fora;
  end if;

  select string_agg(s.slug, ', ') into v_fora
  from public.salao s
  where s.foto_capa_url is not null
    and s.foto_capa_url !~ ('^' || s.id::text || '/capa-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$');
  if v_fora is not null then
    raise exception 'recusado_sem_mudar_nada: foto da capa fora do Storage do salão em: %', v_fora;
  end if;
end;
$$;


alter table public.salao
  add constraint salao_slug_permitido check (
    char_length(slug) between 3 and 60
    and slug <> all (array['salao', 'servicos', 'agendar', 'meus-agendamentos', 'avaliar', 'entrar', 'cadastro',
      'assets', 'fontes', 'icones', 'api', 'admin', 'app', 'ajuda', 'conta', 'login', 'sair', 'inicio', 'novo',
      'termos', 'privacidade', 'sobre', 'suporte', 'contato', 'planos', 'www', 'marca-ai', 'marcaai'])
  ),
  add constraint salao_whatsapp_formato check (whatsapp is null or whatsapp ~ '^55[0-9]{10,11}$'),
  add constraint salao_telefone_formato check (telefone is null or telefone ~ '^[0-9]{10,13}$'),
  add constraint salao_endereco_tamanho check (char_length(endereco) <= 200),
  add constraint salao_foto_capa_no_storage check (
    foto_capa_url is null
    or foto_capa_url ~ ('^' || id::text || '/capa-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$')
  );

revoke update (foto_capa_url) on public.salao from authenticated;


create function privado.criar_salao(p_nome text, p_slug text, p_nome_do_dono text, p_email_do_dono text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_nome text := btrim(coalesce(p_nome, ''));
  v_slug text := btrim(coalesce(p_slug, ''));
  v_nome_do_dono text := btrim(coalesce(p_nome_do_dono, ''));
  v_email text := lower(btrim(coalesce(p_email_do_dono, '')));
  v_conta uuid;
  v_criada_em timestamptz;
  v_convidada_em timestamptz;
  v_salao_id uuid;
  v_dono_id bigint;
begin
  if char_length(v_nome) not between 2 and 80 then
    raise exception 'nome_do_salao_invalido';
  end if;
  if char_length(v_nome_do_dono) not between 2 and 80 then
    raise exception 'nome_do_dono_invalido';
  end if;
  if exists (select 1 from public.salao s where s.slug = v_slug) then
    raise exception 'link_em_uso';
  end if;
  select u.id, u.created_at, u.invited_at into v_conta, v_criada_em, v_convidada_em
  from auth.users u where lower(u.email) = v_email;
  if v_conta is null then
    raise exception 'conta_nao_encontrada';
  end if;
  if exists (select 1 from public.profissionais p where p.user_id = v_conta) then
    raise exception 'conta_ja_e_da_equipe';
  end if;
  if exists (select 1 from privado.codigos_da_conta k where k.conta = v_conta)
    or exists (select 1 from public.clientes c where c.user_id = v_conta) then
    raise exception 'conta_de_cliente';
  end if;
  if v_convidada_em is null then
    raise exception 'conta_sem_convite';
  end if;
  if v_criada_em < v_convidada_em - interval '5 minutes' then
    raise exception 'conta_criada_antes_do_convite';
  end if;

  begin
    insert into public.salao (slug, nome) values (v_slug, v_nome) returning id into v_salao_id;
  exception
    when check_violation then
      raise exception 'link_invalido';
    when unique_violation then
      raise exception 'link_em_uso';
  end;

  insert into public.profissionais (salao_id, user_id, nome, papel, ativo)
  values (v_salao_id, v_conta, v_nome_do_dono, 'dono', true)
  returning id into v_dono_id;

  return jsonb_build_object('salao_id', v_salao_id, 'slug', v_slug, 'dono_id', v_dono_id, 'link', '/' || v_slug);
end;
$$;


create function privado.apagar_salao_novo(p_slug text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_logins jsonb;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug for update;
  if v_salao.id is null then
    raise exception 'nao_encontrado';
  end if;
  if exists (select 1 from public.agendamentos a where a.salao_id = v_salao.id)
    or exists (select 1 from public.clientes c where c.salao_id = v_salao.id)
    or exists (select 1 from public.fotos_da_galeria f where f.salao_id = v_salao.id)
    or exists (select 1 from privado.lista_de_espera e where e.salao_id = v_salao.id) then
    raise exception 'salao_em_uso';
  end if;
  select coalesce(jsonb_agg(u.email order by u.email), '[]'::jsonb) into v_logins
  from public.profissionais p
  join auth.users u on u.id = p.user_id
  where p.salao_id = v_salao.id;
  delete from public.salao s where s.id = v_salao.id;
  return jsonb_build_object('apagado', p_slug, 'logins_para_apagar_no_painel', v_logins);
end;
$$;


create or replace function privado.agendamento_para_o_cliente(p_agendamento_id bigint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', a.id,
    'salao_slug', s.slug,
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


create or replace function privado.espera_para_o_cliente(p_espera privado.lista_de_espera) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p_espera.id,
    'salao_slug', s.slug,
    'data', p_espera.data,
    'periodo', p_espera.periodo,
    'itens', p_espera.itens,
    'servicos', privado.servicos_da_espera(p_espera.itens),
    'profissional', case when p.id is null then null else jsonb_build_object('id', p.id, 'nome', p.nome) end,
    'notificacao', p_espera.endpoint is not null,
    'tem_vaga', privado.vaga_na_espera(p_espera)
  )
  from public.salao s
  left join public.profissionais p on p.id = p_espera.profissional_id
  where s.id = p_espera.salao_id
$$;


create or replace function public.lembretes_para_enviar() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from privado.lembretes l
  using public.agendamentos a
  where a.id = l.agendamento_id and (a.status <> 'agendado' or a.inicio <= now());

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', x.id,
      'tipo', x.tipo,
      'endpoint', x.endpoint,
      'p256dh', x.p256dh,
      'auth', x.auth,
      'dia', case when (x.inicio at time zone x.fuso)::date = (now() at time zone x.fuso)::date then 'hoje' else 'amanha' end,
      'hora', to_char(x.inicio at time zone x.fuso, 'HH24:MI'),
      'servicos', x.servicos,
      'salao', x.salao,
      'slug', x.slug
    ) order by x.inicio)
    from (
      select l.id, l.endpoint, l.p256dh, l.auth, a.inicio, s.fuso_horario as fuso, s.nome as salao, s.slug,
        case
          when l.enviado_2h_em is null and a.inicio <= now() + interval '2 hours'
            and l.marcado_em <= a.inicio - interval '2 hours' then '2h'
          else '1d'
        end as tipo,
        coalesce((
          select string_agg(case when v.id is null then sv.nome else sv.nome || ' · ' || v.nome end, ' + ' order by i.id)
          from public.agendamento_servicos i
          join public.servicos sv on sv.id = i.servico_id
          left join public.servico_variacoes v on v.id = i.variacao_id
          where i.agendamento_id = a.id
        ), '') as servicos
      from privado.lembretes l
      join public.agendamentos a on a.id = l.agendamento_id
      join public.salao s on s.id = a.salao_id
      where a.status = 'agendado' and a.inicio > now()
        and (
          (l.enviado_2h_em is null and a.inicio <= now() + interval '2 hours'
            and l.marcado_em <= a.inicio - interval '2 hours')
          or (l.enviado_1d_em is null and a.inicio <= now() + interval '24 hours' and a.inicio > now() + interval '2 hours'
            and l.marcado_em <= a.inicio - interval '24 hours')
        )
      limit 500
    ) x
  ), '[]'::jsonb);
end;
$$;


create or replace function public.esperas_para_avisar() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_espera record;
  v_tem boolean;
  v_lista jsonb := '[]'::jsonb;
begin
  delete from privado.lista_de_espera e
  using public.salao s
  where s.id = e.salao_id and e.data < (now() at time zone s.fuso_horario)::date;

  for v_espera in
    select e.*, s.nome as salao, s.slug as slug
    from privado.lista_de_espera e
    join public.salao s on s.id = e.salao_id
    where e.endpoint is not null and e.avisos_enviados < 3
    order by e.data, e.id
    limit 200
  loop
    v_tem := privado.vaga_na_espera(
      (select x from privado.lista_de_espera x where x.id = v_espera.id)
    );
    if v_tem and not v_espera.tinha_vaga then
      v_lista := v_lista || jsonb_build_array(jsonb_build_object(
        'id', v_espera.id,
        'endpoint', v_espera.endpoint,
        'p256dh', v_espera.p256dh,
        'auth', v_espera.auth,
        'dia', privado.dia_da_espera(v_espera.data),
        'salao', v_espera.salao,
        'slug', v_espera.slug
      ));
    end if;
    if v_tem is distinct from v_espera.tinha_vaga then
      update privado.lista_de_espera e set tinha_vaga = v_tem where e.id = v_espera.id;
    end if;
  end loop;

  return v_lista;
end;
$$;


create or replace function public.atendimento_do_link(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_pedido privado.pedidos_de_avaliacao := privado.pedido_pelo_token(p_token);
  v_agendamento public.agendamentos;
  v_erro text;
  v_salao public.salao;
begin
  if v_pedido.id is null then
    raise exception 'link_invalido';
  end if;
  select a.* into v_agendamento from public.agendamentos a where a.id = v_pedido.agendamento_id;
  v_erro := privado.erro_da_avaliacao(v_agendamento);
  if v_erro = 'fora_do_prazo' then
    raise exception 'link_vencido';
  end if;
  if v_erro is not null then
    raise exception 'link_invalido';
  end if;
  select s.* into v_salao from public.salao s where s.id = v_agendamento.salao_id;
  return jsonb_build_object(
    'salao', v_salao.nome,
    'slug', v_salao.slug,
    'dia', (v_agendamento.inicio at time zone v_salao.fuso_horario)::date,
    'hora', to_char(v_agendamento.inicio at time zone v_salao.fuso_horario, 'HH24:MI'),
    'servicos', privado.servicos_do_agendamento(v_agendamento.id),
    'profissional', (select p.nome from public.profissionais p where p.id = v_agendamento.profissional_id),
    'avaliado', v_pedido.usado_em is not null or exists (select 1 from public.avaliacoes v where v.agendamento_id = v_agendamento.id)
  );
end;
$$;


revoke all on function
  privado.criar_salao(text, text, text, text),
  privado.apagar_salao_novo(text)
from public, anon, authenticated, service_role;
