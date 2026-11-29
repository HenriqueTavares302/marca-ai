do $$
begin
  if not exists (
    select 1 from storage.buckets b
    where b.id = 'galeria'
      and b.public
      and b.file_size_limit is not null
      and b.file_size_limit <= 1048576
      and b.allowed_mime_types @> array['image/webp', 'image/jpeg']
      and b.allowed_mime_types <@ array['image/webp', 'image/jpeg']
  ) then
    raise exception 'Crie antes o bucket "galeria" no painel: público, até 1 MB por arquivo e só image/webp e image/jpeg.';
  end if;
end;
$$;


create table public.fotos_da_galeria (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  caminho text not null unique,
  caminho_miniatura text not null unique,
  largura integer not null check (largura between 1 and 4000),
  altura integer not null check (altura between 1 and 4000),
  legenda text check (char_length(legenda) between 1 and 120),
  servico_id bigint,
  profissional_id bigint not null,
  enviado_por bigint not null,
  cliente_id bigint,
  agendamento_id bigint,
  autorizada_em timestamptz not null default now(),
  escondida boolean not null default false,
  criado_em timestamptz not null default now(),
  unique (salao_id, id),
  foreign key (salao_id, servico_id) references public.servicos (salao_id, id) on delete set null (servico_id),
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id),
  foreign key (salao_id, enviado_por) references public.profissionais (salao_id, id),
  foreign key (salao_id, cliente_id) references public.clientes (salao_id, id) on delete cascade,
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete set null (agendamento_id)
);

create index on public.fotos_da_galeria (salao_id, criado_em desc);
create index on public.fotos_da_galeria (salao_id, cliente_id);

alter table public.fotos_da_galeria enable row level security;
revoke all on public.fotos_da_galeria from public, anon, authenticated;
grant select on public.fotos_da_galeria to authenticated;

create policy "equipe le as fotos da galeria do salao" on public.fotos_da_galeria for select to authenticated
  using (salao_id = (select privado.meu_salao()));


create function privado.foto_registrada(p_nome text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.fotos_da_galeria f
    where f.caminho = p_nome or f.caminho_miniatura = p_nome
  )
$$;


create policy "galeria: equipe envia na pasta do salao" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'galeria'
    and (select privado.meu_profissional()) is not null
    and name ~ ('^' || (select privado.meu_salao())::text
      || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(-mini)?\.(webp|jpg)$')
  );

create policy "galeria: equipe le a pasta do salao" on storage.objects for select to authenticated
  using (
    bucket_id = 'galeria'
    and split_part(name, '/', 1) = (select privado.meu_salao())::text
  );

create policy "galeria: apaga arquivo solto de quem enviou ou pelo dono" on storage.objects for delete to authenticated
  using (
    bucket_id = 'galeria'
    and split_part(name, '/', 1) = (select privado.meu_salao())::text
    and ((select privado.sou_dono()) or owner_id = (select auth.uid())::text)
    and not privado.foto_registrada(name)
  );


create function public.registrar_foto_da_galeria(p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_dono boolean := privado.sou_dono();
  v_caminho text;
  v_miniatura text;
  v_nome text;
  v_legenda text;
  v_largura integer;
  v_altura integer;
  v_servico_id bigint;
  v_profissional_id bigint;
  v_cliente_id bigint;
  v_agendamento public.agendamentos;
  v_foto public.fotos_da_galeria;
begin
  if v_eu is null then
    raise exception 'sem_permissao';
  end if;
  if p_dados is null or jsonb_typeof(p_dados) <> 'object'
    or jsonb_typeof(p_dados -> 'caminho') is distinct from 'string'
    or jsonb_typeof(p_dados -> 'caminho_miniatura') is distinct from 'string'
    or jsonb_typeof(p_dados -> 'largura') is distinct from 'number'
    or jsonb_typeof(p_dados -> 'altura') is distinct from 'number' then
    raise exception 'foto_invalida';
  end if;

  v_caminho := p_dados ->> 'caminho';
  v_miniatura := p_dados ->> 'caminho_miniatura';
  v_nome := substring(v_caminho from '^' || v_salao_id::text
    || '/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.(?:webp|jpg)$');
  if v_nome is null or v_miniatura !~ ('^' || v_salao_id::text || '/' || v_nome || '-mini\.(webp|jpg)$') then
    raise exception 'foto_invalida';
  end if;
  if (p_dados ->> 'largura')::numeric <> trunc((p_dados ->> 'largura')::numeric)
    or (p_dados ->> 'altura')::numeric <> trunc((p_dados ->> 'altura')::numeric)
    or (p_dados ->> 'largura')::numeric not between 1 and 4000
    or (p_dados ->> 'altura')::numeric not between 1 and 4000 then
    raise exception 'foto_invalida';
  end if;
  v_largura := (p_dados ->> 'largura')::integer;
  v_altura := (p_dados ->> 'altura')::integer;

  if p_dados ? 'legenda' and jsonb_typeof(p_dados -> 'legenda') <> 'null' then
    if jsonb_typeof(p_dados -> 'legenda') <> 'string' then
      raise exception 'foto_invalida';
    end if;
    v_legenda := nullif(btrim(p_dados ->> 'legenda'), '');
    if char_length(v_legenda) > 120 then
      raise exception 'foto_invalida';
    end if;
  end if;

  if p_dados -> 'autorizada' is distinct from 'true'::jsonb then
    raise exception 'autorizacao_obrigatoria';
  end if;

  if p_dados ? 'agendamento_id' and jsonb_typeof(p_dados -> 'agendamento_id') <> 'null' then
    if jsonb_typeof(p_dados -> 'agendamento_id') <> 'number' then
      raise exception 'foto_invalida';
    end if;
    select a.* into v_agendamento from public.agendamentos a
    where a.id = (p_dados ->> 'agendamento_id')::bigint and a.salao_id = v_salao_id;
    if v_agendamento.id is null then
      raise exception 'nao_encontrado';
    end if;
    if not v_dono and v_agendamento.profissional_id <> v_eu then
      raise exception 'sem_permissao';
    end if;
    if v_agendamento.status not in ('agendado', 'concluido') then
      raise exception 'atendimento_cancelado';
    end if;
    if exists (select 1 from public.clientes c where c.id = v_agendamento.cliente_id and c.removido_em is not null) then
      raise exception 'cliente_nao_encontrado';
    end if;
    v_profissional_id := v_agendamento.profissional_id;
    v_cliente_id := v_agendamento.cliente_id;
  elsif p_dados ? 'profissional_id' and jsonb_typeof(p_dados -> 'profissional_id') <> 'null' then
    if jsonb_typeof(p_dados -> 'profissional_id') <> 'number' then
      raise exception 'foto_invalida';
    end if;
    v_profissional_id := (p_dados ->> 'profissional_id')::bigint;
    if not v_dono and v_profissional_id <> v_eu then
      raise exception 'sem_permissao';
    end if;
    if not exists (
      select 1 from public.profissionais p
      where p.id = v_profissional_id and p.salao_id = v_salao_id and p.ativo
    ) then
      raise exception 'profissional_invalido';
    end if;
  else
    v_profissional_id := v_eu;
  end if;

  if p_dados ? 'servico_id' and jsonb_typeof(p_dados -> 'servico_id') <> 'null' then
    if jsonb_typeof(p_dados -> 'servico_id') <> 'number' then
      raise exception 'foto_invalida';
    end if;
    v_servico_id := (p_dados ->> 'servico_id')::bigint;
    if not exists (
      select 1 from public.servicos s
      where s.id = v_servico_id and s.salao_id = v_salao_id and s.ativo
    ) then
      raise exception 'servico_invalido';
    end if;
  end if;

  perform 1 from public.salao s where s.id = v_salao_id for update;
  if (select count(*) from public.fotos_da_galeria f where f.salao_id = v_salao_id) >= 60 then
    raise exception 'galeria_cheia';
  end if;

  if (
    select count(*) from storage.objects o
    where o.bucket_id = 'galeria'
      and o.name in (v_caminho, v_miniatura)
      and o.owner_id = auth.uid()::text
  ) <> 2 then
    raise exception 'arquivo_nao_encontrado';
  end if;

  insert into public.fotos_da_galeria (
    salao_id, caminho, caminho_miniatura, largura, altura, legenda,
    servico_id, profissional_id, enviado_por, cliente_id, agendamento_id
  )
  values (
    v_salao_id, v_caminho, v_miniatura, v_largura, v_altura, v_legenda,
    v_servico_id, v_profissional_id, v_eu, v_cliente_id, v_agendamento.id
  )
  returning * into v_foto;

  return to_jsonb(v_foto) - 'salao_id';
end;
$$;


create function public.apagar_foto_da_galeria(p_id bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_foto public.fotos_da_galeria;
begin
  if v_eu is null then
    raise exception 'sem_permissao';
  end if;
  select f.* into v_foto from public.fotos_da_galeria f
  where f.id = p_id and f.salao_id = privado.meu_salao();
  if v_foto.id is null then
    raise exception 'nao_encontrado';
  end if;
  if not privado.sou_dono() and v_foto.enviado_por <> v_eu then
    raise exception 'sem_permissao';
  end if;
  delete from public.fotos_da_galeria f where f.id = v_foto.id;
  return jsonb_build_array(v_foto.caminho, v_foto.caminho_miniatura);
end;
$$;


create function public.esconder_foto_da_galeria(p_id bigint, p_escondida boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  if p_escondida is null then
    raise exception 'pedido_invalido';
  end if;
  update public.fotos_da_galeria f set escondida = p_escondida
  where f.id = p_id and f.salao_id = privado.meu_salao();
  if not found then
    raise exception 'nao_encontrado';
  end if;
  return p_escondida;
end;
$$;


create function public.galeria_da_vitrine(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid;
begin
  select s.id into v_salao_id from public.salao s where s.slug = p_slug;
  if v_salao_id is null then
    raise exception 'salao_nao_encontrado';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', f.id,
      'caminho', f.caminho,
      'caminho_miniatura', f.caminho_miniatura,
      'largura', f.largura,
      'altura', f.altura,
      'legenda', f.legenda,
      'servico_id', s.id,
      'servico', s.nome,
      'profissional', p.nome
    ) order by f.criado_em desc, f.id desc)
    from public.fotos_da_galeria f
    left join public.servicos s on s.id = f.servico_id and s.ativo
    left join public.profissionais p on p.id = f.profissional_id and p.ativo
    where f.salao_id = v_salao_id and not f.escondida
  ), '[]'::jsonb);
end;
$$;


create function public.arquivos_soltos_da_galeria() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(soltos.name), '[]'::jsonb)
  from (
    select o.name from storage.objects o
    where o.bucket_id = 'galeria'
      and o.created_at < now() - interval '15 minutes'
      and not privado.foto_registrada(o.name)
    order by o.created_at
    limit 100
  ) soltos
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


revoke all on function privado.foto_registrada(text) from public, anon, authenticated;
grant execute on function privado.foto_registrada(text) to authenticated;

revoke all on function
  public.registrar_foto_da_galeria(jsonb),
  public.apagar_foto_da_galeria(bigint),
  public.esconder_foto_da_galeria(bigint, boolean),
  public.galeria_da_vitrine(text),
  public.arquivos_soltos_da_galeria()
from public, anon, authenticated, service_role;

grant execute on function
  public.registrar_foto_da_galeria(jsonb),
  public.apagar_foto_da_galeria(bigint),
  public.esconder_foto_da_galeria(bigint, boolean)
to authenticated;

grant execute on function public.galeria_da_vitrine(text) to anon, authenticated;

grant execute on function public.arquivos_soltos_da_galeria() to service_role;
