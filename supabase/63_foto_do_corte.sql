begin;

do $$
begin
  if to_regprocedure('public.salvar_foto_do_profissional(bigint, text)') is null then
    raise exception 'Rode o 62 antes do 63.';
  end if;
  if to_regclass('public.fotos_do_corte') is not null then
    raise exception 'O 63 já rodou neste banco.';
  end if;
  if not exists (
    select 1 from storage.buckets b
    where b.id = 'cortes'
      and not b.public
      and b.file_size_limit is not null
      and b.file_size_limit <= 307200
      and b.allowed_mime_types @> array['image/webp', 'image/jpeg']
      and b.allowed_mime_types <@ array['image/webp', 'image/jpeg']
  ) then
    raise exception 'Crie antes o bucket "cortes" no painel: PRIVADO, até 300 KB por arquivo e só image/webp e image/jpeg.';
  end if;
  if exists (
    select 1 from pg_policies p
    where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname not like 'galeria:%'
  ) then
    raise exception 'Existe uma regra desconhecida em storage.objects. Confira antes de continuar.';
  end if;
end;
$$;

create table public.fotos_do_corte (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  agendamento_id bigint not null,
  origem text not null check (origem in ('equipe', 'cliente')),
  vaga smallint not null check (vaga between 1 and 5),
  caminho text not null unique,
  caminho_miniatura text not null unique,
  largura integer not null check (largura between 1 and 1280),
  altura integer not null check (altura between 1 and 1280),
  enviado_por bigint,
  criado_em timestamptz not null default now(),
  constraint fotos_do_corte_ate_cinco unique (agendamento_id, origem, vaga),
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade,
  foreign key (salao_id, enviado_por) references public.profissionais (salao_id, id),
  constraint fotos_do_corte_quem_enviou check ((origem = 'equipe') = (enviado_por is not null)),
  constraint fotos_do_corte_caminhos check (
    caminho ~ ('^' || salao_id::text || '/' || origem
      || '-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$')
    and caminho_miniatura ~ ('^' || split_part(caminho, '.', 1) || '-mini\.(webp|jpg)$')
  )
);

create index on public.fotos_do_corte (salao_id, agendamento_id);
create index on public.fotos_do_corte (criado_em);

alter table public.fotos_do_corte enable row level security;
revoke all on public.fotos_do_corte from public, anon, authenticated, service_role;
grant select on public.fotos_do_corte to authenticated;

create function privado.vejo_fotos_do_atendimento(p_agendamento_id bigint) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.agendamentos a
    where a.id = p_agendamento_id
      and a.salao_id = privado.meu_salao()
      and (a.profissional_id = privado.meu_profissional() or privado.vejo_cliente(a.cliente_id))
  )
$$;

create function privado.foto_do_corte_registrada(p_nome text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.fotos_do_corte f
    where f.caminho = p_nome or f.caminho_miniatura = p_nome
  )
$$;

create policy "equipe le as fotos do corte que pode ver" on public.fotos_do_corte for select to authenticated
  using (
    salao_id = (select privado.meu_salao())
    and privado.vejo_fotos_do_atendimento(agendamento_id)
  );

create trigger avisar_mudanca
after insert or update or delete on public.fotos_do_corte
for each row execute function privado.avisar_mudanca('clientes');

create policy "cortes: equipe envia na pasta do salao" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'cortes'
    and (select privado.meu_profissional()) is not null
    and name ~ ('^' || (select privado.meu_salao())::text
      || '/equipe-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(-mini)?\.(webp|jpg)$')
  );

create policy "cortes: equipe abre as fotos que pode ver" on storage.objects for select to authenticated
  using (
    bucket_id = 'cortes'
    and split_part(name, '/', 1) = (select privado.meu_salao())::text
    and (
      exists (
        select 1 from public.fotos_do_corte f
        where f.caminho = objects.name or f.caminho_miniatura = objects.name
      )
      or (
        ((select privado.sou_dono()) or owner_id = (select auth.uid())::text)
        and not privado.foto_do_corte_registrada(name)
      )
    )
  );

create policy "cortes: apaga arquivo solto de quem enviou ou pelo dono" on storage.objects for delete to authenticated
  using (
    bucket_id = 'cortes'
    and split_part(name, '/', 1) = (select privado.meu_salao())::text
    and ((select privado.sou_dono()) or owner_id = (select auth.uid())::text)
    and not privado.foto_do_corte_registrada(name)
  );

create function public.registrar_foto_do_corte(p_agendamento_id bigint, p_dados jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_dono boolean := coalesce(privado.sou_dono(), false);
  v_antes public.agendamentos;
  v_agendamento public.agendamentos;
  v_caminho text;
  v_miniatura text;
  v_nome text;
  v_vaga smallint;
  v_foto public.fotos_do_corte;
begin
  if v_eu is null or v_salao_id is null then
    raise exception 'sem_permissao';
  end if;
  select a.* into v_antes from public.agendamentos a
  where a.id = p_agendamento_id and a.salao_id = v_salao_id;
  if v_antes.id is null then
    raise exception 'nao_encontrado';
  end if;
  if not v_dono and v_antes.profissional_id <> v_eu then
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
    || '/(equipe-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.(?:webp|jpg)$');
  if v_nome is null or v_miniatura !~ ('^' || v_salao_id::text || '/' || v_nome || '-mini\.(webp|jpg)$') then
    raise exception 'foto_invalida';
  end if;
  if (p_dados ->> 'largura')::numeric <> trunc((p_dados ->> 'largura')::numeric)
    or (p_dados ->> 'altura')::numeric <> trunc((p_dados ->> 'altura')::numeric)
    or (p_dados ->> 'largura')::numeric not between 1 and 1280
    or (p_dados ->> 'altura')::numeric not between 1 and 1280 then
    raise exception 'foto_invalida';
  end if;

  perform 1 from public.clientes c
  where c.id = v_antes.cliente_id and c.salao_id = v_salao_id and c.removido_em is null
  for share;
  if not found then
    raise exception 'cliente_nao_encontrado';
  end if;

  select a.* into v_agendamento from public.agendamentos a
  where a.id = p_agendamento_id and a.salao_id = v_salao_id
  for update;
  if v_agendamento.id is null then
    raise exception 'nao_encontrado';
  end if;
  if v_agendamento.cliente_id <> v_antes.cliente_id then
    raise exception 'atendimento_mudou';
  end if;
  if not v_dono and v_agendamento.profissional_id <> v_eu then
    raise exception 'sem_permissao';
  end if;
  if v_agendamento.status not in ('agendado', 'concluido') then
    raise exception 'atendimento_cancelado';
  end if;
  if v_agendamento.status = 'agendado' and v_agendamento.inicio > now() then
    raise exception 'ainda_nao_comecou';
  end if;

  select min(n)::smallint into v_vaga from generate_series(1, 5) n
  where not exists (
    select 1 from public.fotos_do_corte f
    where f.agendamento_id = v_agendamento.id and f.origem = 'equipe' and f.vaga = n
  );
  if v_vaga is null then
    raise exception 'fotos_demais';
  end if;

  if (
    select count(*) from storage.objects o
    where o.bucket_id = 'cortes' and o.name in (v_caminho, v_miniatura) and o.owner_id = auth.uid()::text
  ) <> 2 then
    raise exception 'arquivo_nao_encontrado';
  end if;
  if privado.foto_do_corte_registrada(v_caminho) or privado.foto_do_corte_registrada(v_miniatura) then
    raise exception 'foto_invalida';
  end if;

  insert into public.fotos_do_corte (
    salao_id, agendamento_id, origem, vaga, caminho, caminho_miniatura, largura, altura, enviado_por
  )
  values (
    v_salao_id, v_agendamento.id, 'equipe', v_vaga, v_caminho, v_miniatura,
    (p_dados ->> 'largura')::integer, (p_dados ->> 'altura')::integer, v_eu
  )
  returning * into v_foto;

  return to_jsonb(v_foto) - 'salao_id';
end;
$$;

create function public.tirar_foto_do_corte(p_id bigint) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_foto public.fotos_do_corte;
begin
  if v_eu is null or v_salao_id is null then
    raise exception 'sem_permissao';
  end if;
  select f.* into v_foto from public.fotos_do_corte f
  where f.id = p_id and f.salao_id = v_salao_id and f.origem = 'equipe';
  if v_foto.id is null then
    raise exception 'nao_encontrado';
  end if;
  if not coalesce(privado.sou_dono(), false) and not exists (
    select 1 from public.agendamentos a
    where a.id = v_foto.agendamento_id and a.profissional_id = v_eu
  ) then
    raise exception 'sem_permissao';
  end if;
  delete from public.fotos_do_corte f where f.id = v_foto.id;
  return jsonb_build_array(v_foto.caminho, v_foto.caminho_miniatura);
end;
$$;

create function privado.fotos_dos_codigos(p_codigos text[])
returns table (
  posicao integer, id bigint, agendamento_id bigint, origem text, caminho text, caminho_miniatura text,
  largura integer, altura integer, criado_em timestamptz
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_codigos is null or cardinality(p_codigos) = 0 then
    return;
  end if;
  if cardinality(p_codigos) > 100 then
    raise exception 'codigos_demais';
  end if;
  return query
    select k.lugar, f.id, f.agendamento_id, f.origem, f.caminho, f.caminho_miniatura, f.largura, f.altura, f.criado_em
    from (
      select extensions.digest(x.codigo, 'sha256') as resumo, (min(x.ordem) - 1)::integer as lugar
      from unnest(p_codigos) with ordinality x(codigo, ordem)
      where x.codigo ~ '^[0-9a-f]{64}$'
      group by x.codigo
    ) k
    join public.agendamentos a on a.codigo_hash = k.resumo
    join public.clientes c on c.id = a.cliente_id and c.removido_em is null
    join public.fotos_do_corte f on f.agendamento_id = a.id and f.salao_id = a.salao_id
    where a.status in ('agendado', 'concluido')
      and a.inicio <= now()
      and f.criado_em >= now() - interval '1 year';
end;
$$;

create function public.minhas_fotos_do_corte(p_codigos text[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'agendamento_id', t.agendamento_id, 'quantidade', t.quantidade) order by t.agendamento_id), '[]'::jsonb)
  from (
    select f.agendamento_id, count(*) as quantidade
    from privado.fotos_dos_codigos(p_codigos) f
    group by f.agendamento_id
  ) t
$$;

create function public.fotos_do_corte_pelos_codigos(p_codigos text[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'posicao', f.posicao,
    'caminho', f.caminho,
    'caminho_miniatura', f.caminho_miniatura,
    'largura', f.largura,
    'altura', f.altura
  ) order by f.posicao, f.criado_em, f.id), '[]'::jsonb)
  from privado.fotos_dos_codigos(p_codigos) f
$$;

create function public.limpar_fotos_do_corte() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  delete from public.fotos_do_corte f where f.criado_em < now() - interval '1 year';
  return coalesce((
    select jsonb_agg(soltos.name)
    from (
      select o.name from storage.objects o
      where o.bucket_id = 'cortes'
        and o.created_at < now() - interval '15 minutes'
        and not privado.foto_do_corte_registrada(o.name)
      order by o.created_at
      limit 100
    ) soltos
  ), '[]'::jsonb);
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
  perform 1 from public.clientes c
  where c.id = p_cliente_id and c.salao_id = v_salao_id
  for no key update;
  if not found then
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
  delete from public.fotos_do_corte f
  using public.agendamentos a
  where a.id = f.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.lista_de_espera e
  using public.clientes c
  where c.id = p_cliente_id and e.salao_id = c.salao_id and e.telefone = c.telefone;
  delete from privado.retornos_avisados r
  using public.agendamentos a
  where a.id = r.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.pedidos_de_avaliacao p
  using public.agendamentos a
  where a.id = p.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.codigos_da_conta k
  using public.agendamentos a
  where a.id = k.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.clientes_avisados_do_balcao b where b.cliente_id = p_cliente_id;
  update public.avaliacoes v set comentario = null, atualizado_em = now()
  from public.agendamentos a
  where a.id = v.agendamento_id and a.cliente_id = p_cliente_id and v.comentario is not null;
  update public.agendamentos a set observacoes = null
  where a.cliente_id = p_cliente_id and a.observacoes is not null;

  if exists (select 1 from public.agendamentos a where a.cliente_id = p_cliente_id) then
    update public.clientes c
    set nome = 'Cliente removido', telefone = null, email = null, observacoes = null, user_id = null,
        sem_retorno_em = null, aniversario_dia = null, aniversario_mes = null,
        removido_em = coalesce(c.removido_em, now())
    where c.id = p_cliente_id;
    return 'anonimizado';
  end if;

  delete from public.clientes c where c.id = p_cliente_id;
  return 'apagado';
end;
$$;

revoke all on function
  privado.vejo_fotos_do_atendimento(bigint),
  privado.foto_do_corte_registrada(text),
  privado.fotos_dos_codigos(text[]),
  public.registrar_foto_do_corte(bigint, jsonb),
  public.tirar_foto_do_corte(bigint),
  public.minhas_fotos_do_corte(text[]),
  public.fotos_do_corte_pelos_codigos(text[]),
  public.limpar_fotos_do_corte()
from public, anon, authenticated, service_role;

grant execute on function
  privado.vejo_fotos_do_atendimento(bigint),
  privado.foto_do_corte_registrada(text),
  public.registrar_foto_do_corte(bigint, jsonb),
  public.tirar_foto_do_corte(bigint)
to authenticated;

grant execute on function public.minhas_fotos_do_corte(text[]) to anon, authenticated;

grant execute on function
  public.fotos_do_corte_pelos_codigos(text[]),
  public.limpar_fotos_do_corte()
to service_role;

commit;

select p.policyname, p.cmd from pg_policies p
where p.schemaname = 'storage' and p.tablename = 'objects'
order by p.policyname;
