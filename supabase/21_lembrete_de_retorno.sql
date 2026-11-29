alter table public.servicos add column retorno_dias integer check (retorno_dias between 7 and 365);

alter table public.clientes add column sem_retorno_em timestamptz;

create table privado.retornos_avisados (
  agendamento_id bigint primary key,
  salao_id uuid not null,
  avisado_em timestamptz not null default now(),
  avisado_por bigint references public.profissionais (id) on delete set null,
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade
);

alter table privado.retornos_avisados enable row level security;
revoke all on privado.retornos_avisados from public, anon, authenticated;

create trigger avisar_mudanca
after insert or update or delete on privado.retornos_avisados
for each row execute function privado.avisar_mudanca('clientes');


create or replace function public.salvar_servico(p_dados jsonb) returns bigint
language plpgsql security invoker set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_id bigint := nullif(p_dados ->> 'id', '')::bigint;
  v_nome text := btrim(regexp_replace(coalesce(p_dados ->> 'nome', ''), '\s+', ' ', 'g'));
  v_nome_categoria text := btrim(regexp_replace(coalesce(p_dados ->> 'categoria', ''), '\s+', ' ', 'g'));
  v_descricao text := nullif(btrim(coalesce(p_dados ->> 'descricao', '')), '');
  v_variacoes jsonb := coalesce(p_dados -> 'variacoes', '[]'::jsonb);
  v_tem_retorno boolean := p_dados ? 'retorno_dias';
  v_retorno integer := nullif(p_dados ->> 'retorno_dias', '')::integer;
  v_profissionais bigint[];
  v_precos jsonb := coalesce(p_dados -> 'precos_profissionais', '[]'::jsonb);
  v_com_variacoes boolean;
  v_tipo_preco text;
  v_preco numeric;
  v_duracao integer;
  v_categoria_id bigint;
  v_variacao jsonb;
  v_variacao_id bigint;
  v_indice integer := 0;
  v_ids_da_ordem bigint[] := '{}';
  v_profissional_id bigint;
  v_preco_proprio jsonb;
begin
  if v_salao_id is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if jsonb_typeof(v_variacoes) <> 'array' or jsonb_array_length(v_variacoes) > 10 then
    raise exception 'servico_invalido';
  end if;
  if v_nome = '' or v_nome_categoria = '' or exists (
    select 1 from jsonb_array_elements(v_variacoes) e
    where btrim(regexp_replace(coalesce(e.value ->> 'nome', ''), '\s+', ' ', 'g')) = ''
  ) then
    raise exception 'servico_invalido';
  end if;

  select coalesce(array_agg(distinct e.value::bigint), '{}')
  into v_profissionais
  from jsonb_array_elements_text(coalesce(p_dados -> 'profissional_ids', '[]'::jsonb)) e;
  if cardinality(v_profissionais) = 0 then
    raise exception 'sem_profissional';
  end if;
  if exists (
    select 1 from unnest(v_profissionais) p(id)
    where not exists (
      select 1 from public.profissionais x where x.id = p.id and x.salao_id = v_salao_id and x.ativo
    )
  ) then
    raise exception 'profissional_invalido';
  end if;

  v_com_variacoes := jsonb_array_length(v_variacoes) > 0;
  if v_com_variacoes then
    v_tipo_preco := 'a_partir';
    select min((e.value ->> 'preco')::numeric), min((e.value ->> 'duracao_min')::integer)
    into v_preco, v_duracao
    from jsonb_array_elements(v_variacoes) e;
  else
    v_tipo_preco := p_dados ->> 'tipo_preco';
    if v_tipo_preco is null or v_tipo_preco not in ('fixo', 'a_partir', 'consulta') then
      raise exception 'servico_invalido';
    end if;
    v_preco := case when v_tipo_preco = 'consulta' then null else (p_dados ->> 'preco')::numeric end;
    v_duracao := (p_dados ->> 'duracao_min')::integer;
  end if;

  select c.id into v_categoria_id
  from public.categorias c
  where c.salao_id = v_salao_id and lower(c.nome) = lower(v_nome_categoria);
  if v_categoria_id is null then
    insert into public.categorias (salao_id, nome, ordem)
    values (
      v_salao_id, v_nome_categoria,
      coalesce((select max(c.ordem) from public.categorias c where c.salao_id = v_salao_id), 0) + 1
    )
    returning id into v_categoria_id;
  end if;

  if v_id is null then
    insert into public.servicos (salao_id, categoria_id, nome, descricao, duracao_min, preco, tipo_preco, ativo, ordem, retorno_dias)
    values (
      v_salao_id, v_categoria_id, v_nome, v_descricao, v_duracao, v_preco, v_tipo_preco,
      coalesce((p_dados ->> 'ativo')::boolean, true),
      coalesce((select max(s.ordem) from public.servicos s where s.salao_id = v_salao_id), 0) + 1,
      v_retorno
    )
    returning id into v_id;
  else
    update public.servicos s
    set categoria_id = v_categoria_id, nome = v_nome, descricao = v_descricao, duracao_min = v_duracao,
        preco = v_preco, tipo_preco = v_tipo_preco, ativo = coalesce((p_dados ->> 'ativo')::boolean, true),
        retorno_dias = case when v_tem_retorno then v_retorno else s.retorno_dias end
    where s.id = v_id and s.salao_id = v_salao_id;
    if not found then
      raise exception 'nao_encontrado';
    end if;
  end if;

  for v_variacao in select e.value from jsonb_array_elements(v_variacoes) e loop
    v_indice := v_indice + 1;
    v_variacao_id := nullif(v_variacao ->> 'id', '')::bigint;
    if v_variacao_id is not null then
      update public.servico_variacoes v
      set nome = btrim(regexp_replace(v_variacao ->> 'nome', '\s+', ' ', 'g')),
          preco = (v_variacao ->> 'preco')::numeric,
          duracao_min = (v_variacao ->> 'duracao_min')::integer,
          ordem = v_indice,
          ativa = true
      where v.id = v_variacao_id and v.servico_id = v_id and v.salao_id = v_salao_id;
      if not found then
        v_variacao_id := null;
      end if;
    end if;
    if v_variacao_id is null then
      insert into public.servico_variacoes (salao_id, servico_id, nome, preco, duracao_min, ordem)
      values (
        v_salao_id, v_id, btrim(regexp_replace(v_variacao ->> 'nome', '\s+', ' ', 'g')),
        (v_variacao ->> 'preco')::numeric, (v_variacao ->> 'duracao_min')::integer, v_indice
      )
      returning id into v_variacao_id;
    end if;
    v_ids_da_ordem := v_ids_da_ordem || v_variacao_id;
  end loop;

  update public.servico_variacoes v
  set ativa = false
  where v.servico_id = v_id and v.salao_id = v_salao_id and v.id <> all (v_ids_da_ordem)
    and exists (select 1 from public.agendamento_servicos i where i.variacao_id = v.id);
  delete from public.servico_variacoes v
  where v.servico_id = v_id and v.salao_id = v_salao_id and v.id <> all (v_ids_da_ordem)
    and not exists (select 1 from public.agendamento_servicos i where i.variacao_id = v.id);

  delete from public.profissional_servicos ps
  where ps.servico_id = v_id and ps.salao_id = v_salao_id and ps.profissional_id <> all (v_profissionais);
  delete from public.profissional_variacoes pv
  where pv.salao_id = v_salao_id
    and pv.variacao_id in (select v.id from public.servico_variacoes v where v.servico_id = v_id);

  foreach v_profissional_id in array v_profissionais loop
    select e.value into v_preco_proprio
    from jsonb_array_elements(v_precos) e
    where (e.value ->> 'profissional_id')::bigint = v_profissional_id
    limit 1;

    insert into public.profissional_servicos (salao_id, profissional_id, servico_id, preco)
    values (
      v_salao_id, v_profissional_id, v_id,
      case
        when v_tipo_preco = 'consulta' or v_com_variacoes then null
        when jsonb_typeof(v_preco_proprio -> 'preco') = 'number' then (v_preco_proprio ->> 'preco')::numeric
        else null
      end
    )
    on conflict (profissional_id, servico_id) do update set preco = excluded.preco;

    if v_com_variacoes and v_preco_proprio is not null then
      insert into public.profissional_variacoes (salao_id, profissional_id, variacao_id, preco)
      select v_salao_id, v_profissional_id, v_ids_da_ordem[p.posicao], (p.valor #>> '{}')::numeric
      from jsonb_array_elements(coalesce(v_preco_proprio -> 'variacoes', '[]'::jsonb)) with ordinality p(valor, posicao)
      where jsonb_typeof(p.valor) = 'number' and p.posicao <= cardinality(v_ids_da_ordem);
    end if;
  end loop;

  return v_id;
exception
  when check_violation or not_null_violation or invalid_text_representation or numeric_value_out_of_range then
    raise exception 'servico_invalido';
  when unique_violation then
    raise exception 'servico_repetido';
end;
$$;


create function privado.servicos_do_agendamento(p_agendamento_id bigint) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(string_agg(case when v.id is null then s.nome else s.nome || ' · ' || v.nome end, ' + ' order by i.id), '')
  from public.agendamento_servicos i
  join public.servicos s on s.id = i.servico_id
  left join public.servico_variacoes v on v.id = i.variacao_id
  where i.agendamento_id = p_agendamento_id
$$;


create function privado.retornos_do_salao(p_salao_id uuid, p_cliente_id bigint)
returns table (
  cliente_id bigint,
  agendamento_id bigint,
  profissional_id bigint,
  ultima_visita date,
  prazo integer,
  vence_em date,
  hoje date
)
language sql stable security definer set search_path = '' as $$
  with salao as (
    select s.fuso_horario, (now() at time zone s.fuso_horario)::date as hoje
    from public.salao s
    where s.id = p_salao_id
  ),
  visitas as (
    select distinct on (a.cliente_id) a.cliente_id, a.id, a.profissional_id, a.inicio
    from public.agendamentos a
    where a.salao_id = p_salao_id
      and (p_cliente_id is null or a.cliente_id = p_cliente_id)
      and (a.status = 'concluido' or (a.status = 'agendado' and a.inicio <= now()))
    order by a.cliente_id, a.inicio desc, a.id desc
  )
  select v.cliente_id, v.id, v.profissional_id,
    (v.inicio at time zone x.fuso_horario)::date,
    p.prazo,
    (v.inicio at time zone x.fuso_horario)::date + p.prazo,
    x.hoje
  from visitas v
  cross join salao x
  cross join lateral (
    select min(s.retorno_dias) as prazo
    from public.agendamento_servicos i
    join public.servicos s on s.id = i.servico_id
    where i.agendamento_id = v.id
  ) p
  where p.prazo is not null
$$;


create function privado.retorno_em_jsonb(
  p_agendamento_id bigint,
  p_profissional_id bigint,
  p_ultima_visita date,
  p_prazo integer,
  p_vence_em date,
  p_hoje date,
  p_avisado_em timestamptz
) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'agendamento_id', p_agendamento_id,
    'ultima_visita', p_ultima_visita,
    'dias', p_hoje - p_ultima_visita,
    'prazo', p_prazo,
    'vence_em', p_vence_em,
    'servicos', privado.servicos_do_agendamento(p_agendamento_id),
    'profissional_id', p_profissional_id,
    'profissional', (select p.nome from public.profissionais p where p.id = p_profissional_id),
    'avisado_em', p_avisado_em
  )
$$;


create function privado.tem_horario_marcado(p_cliente_id bigint) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.agendamentos a
    where a.cliente_id = p_cliente_id and a.status = 'agendado' and a.inicio > now()
  )
$$;


create function public.retornos_para_avisar() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_eu bigint := privado.meu_profissional();
  v_dono boolean := privado.sou_dono();
begin
  if v_salao_id is null or v_eu is null then
    raise exception 'sem_permissao';
  end if;
  return coalesce((
    select jsonb_agg(
      jsonb_build_object('cliente_id', c.id, 'nome', c.nome, 'telefone', c.telefone)
        || privado.retorno_em_jsonb(r.agendamento_id, r.profissional_id, r.ultima_visita, r.prazo, r.vence_em, r.hoje, av.avisado_em)
      order by av.avisado_em is not null, r.vence_em, c.nome, c.id
    )
    from privado.retornos_do_salao(v_salao_id, null) r
    join public.clientes c on c.id = r.cliente_id
    left join privado.retornos_avisados av on av.agendamento_id = r.agendamento_id
    where r.hoje between r.vence_em and r.vence_em + 60
      and c.removido_em is null
      and c.telefone is not null
      and c.sem_retorno_em is null
      and (v_dono or r.profissional_id = v_eu)
      and not privado.tem_horario_marcado(c.id)
  ), '[]'::jsonb);
end;
$$;


create function public.retorno_do_cliente(p_cliente_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_eu bigint := privado.meu_profissional();
  v_cliente public.clientes;
  v_retorno jsonb;
begin
  if v_salao_id is null or v_eu is null then
    raise exception 'sem_permissao';
  end if;
  select c.* into v_cliente from public.clientes c where c.id = p_cliente_id and c.salao_id = v_salao_id;
  if v_cliente.id is null or v_cliente.removido_em is not null or not privado.vejo_cliente(p_cliente_id) then
    raise exception 'nao_encontrado';
  end if;

  select privado.retorno_em_jsonb(r.agendamento_id, r.profissional_id, r.ultima_visita, r.prazo, r.vence_em, r.hoje, av.avisado_em)
  into v_retorno
  from privado.retornos_do_salao(v_salao_id, p_cliente_id) r
  left join privado.retornos_avisados av on av.agendamento_id = r.agendamento_id
  where privado.sou_dono() or r.profissional_id = v_eu;

  return jsonb_build_object(
    'sem_retorno', v_cliente.sem_retorno_em is not null,
    'tem_horario_marcado', privado.tem_horario_marcado(p_cliente_id),
    'retorno', v_retorno
  );
end;
$$;


create function public.marcar_retorno_avisado(p_agendamento_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_eu bigint := privado.meu_profissional();
  v_cliente_id bigint;
begin
  if v_salao_id is null or v_eu is null then
    raise exception 'sem_permissao';
  end if;
  select a.cliente_id into v_cliente_id
  from public.agendamentos a
  where a.id = p_agendamento_id and a.salao_id = v_salao_id;
  if v_cliente_id is null or not exists (
    select 1 from privado.retornos_do_salao(v_salao_id, v_cliente_id) r
    where r.agendamento_id = p_agendamento_id and (privado.sou_dono() or r.profissional_id = v_eu)
  ) then
    raise exception 'nao_encontrado';
  end if;

  insert into privado.retornos_avisados (agendamento_id, salao_id, avisado_por)
  values (p_agendamento_id, v_salao_id, v_eu)
  on conflict (agendamento_id) do update set avisado_em = now(), avisado_por = excluded.avisado_por;
  return true;
end;
$$;


create function public.lembrete_de_retorno(p_cliente_id bigint, p_ligado boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
begin
  if v_salao_id is null or privado.meu_profissional() is null then
    raise exception 'sem_permissao';
  end if;
  if p_ligado is null then
    raise exception 'pedido_invalido';
  end if;
  update public.clientes c
  set sem_retorno_em = case when p_ligado then null else coalesce(c.sem_retorno_em, now()) end
  where c.id = p_cliente_id and c.salao_id = v_salao_id and c.removido_em is null
    and privado.vejo_cliente(c.id);
  if not found then
    raise exception 'nao_encontrado';
  end if;
  return p_ligado;
end;
$$;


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

  delete from public.fichas_do_atendimento f where f.cliente_id = p_cliente_id;
  delete from public.fotos_da_galeria g where g.cliente_id = p_cliente_id;
  delete from privado.lista_de_espera e
  using public.clientes c
  where c.id = p_cliente_id and e.salao_id = c.salao_id and e.telefone = c.telefone;
  delete from privado.retornos_avisados r
  using public.agendamentos a
  where a.id = r.agendamento_id and a.cliente_id = p_cliente_id;

  if exists (select 1 from public.agendamentos a where a.cliente_id = p_cliente_id) then
    update public.clientes c
    set nome = 'Cliente removido', telefone = null, email = null, observacoes = null, user_id = null,
        sem_retorno_em = null, removido_em = coalesce(c.removido_em, now())
    where c.id = p_cliente_id;
    return 'anonimizado';
  end if;

  delete from public.clientes c where c.id = p_cliente_id;
  return 'apagado';
end;
$$;


revoke all on function
  privado.servicos_do_agendamento(bigint),
  privado.retornos_do_salao(uuid, bigint),
  privado.retorno_em_jsonb(bigint, bigint, date, integer, date, date, timestamptz),
  privado.tem_horario_marcado(bigint)
from public, anon, authenticated, service_role;

revoke all on function
  public.retornos_para_avisar(),
  public.retorno_do_cliente(bigint),
  public.marcar_retorno_avisado(bigint),
  public.lembrete_de_retorno(bigint, boolean)
from public, anon, authenticated, service_role;

grant execute on function
  public.retornos_para_avisar(),
  public.retorno_do_cliente(bigint),
  public.marcar_retorno_avisado(bigint),
  public.lembrete_de_retorno(bigint, boolean)
to authenticated;
