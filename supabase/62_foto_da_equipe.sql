begin;

do $$
declare
  v_fora text;
begin
  if to_regprocedure('public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)') is null then
    raise exception 'Rode o 61 antes do 62.';
  end if;
  if to_regprocedure('public.salvar_foto_do_profissional(bigint, text)') is not null then
    raise exception 'O 62 já rodou neste banco.';
  end if;
  if not exists (select 1 from storage.buckets b where b.id = 'galeria') then
    raise exception 'O bucket "galeria" do 19 não existe neste banco.';
  end if;
  select string_agg(s.slug || ' (' || p.id || ')', ', ') into v_fora
  from public.profissionais p join public.salao s on s.id = p.salao_id
  where p.foto_url is not null
    and p.foto_url !~ ('^' || p.salao_id::text
      || '/equipe-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$');
  if v_fora is not null then
    raise exception 'recusado_sem_mudar_nada: foto da equipe fora do Storage do salão em: %', v_fora;
  end if;
end;
$$;

alter table public.profissionais
  add constraint profissionais_foto_no_storage check (
    foto_url is null
    or foto_url ~ ('^' || salao_id::text
      || '/equipe-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$')
  );

create unique index profissionais_foto_unica on public.profissionais (foto_url) where foto_url is not null;

revoke insert (foto_url), update (foto_url) on public.profissionais from authenticated;

create or replace function privado.foto_registrada(p_nome text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.fotos_da_galeria f
    where f.caminho = p_nome or f.caminho_miniatura = p_nome
  ) or exists (
    select 1 from public.salao s where s.foto_capa_url = p_nome
  ) or exists (
    select 1 from public.profissionais p where p.foto_url = p_nome
  )
$$;

create function privado.tirar_foto_de_quem_sai() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.foto_url := null;
  return new;
end;
$$;

revoke all on function privado.tirar_foto_de_quem_sai() from public, anon, authenticated, service_role;

create trigger tirar_foto_de_quem_sai
  before update on public.profissionais
  for each row when (not new.ativo and new.foto_url is not null)
  execute function privado.tirar_foto_de_quem_sai();

create policy "galeria: equipe envia a foto do profissional" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'galeria'
    and (select privado.meu_profissional()) is not null
    and name ~ ('^' || (select privado.meu_salao())::text
      || '/equipe-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$')
  );

create function public.salvar_foto_do_profissional(p_profissional_id bigint, p_caminho text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_profissional public.profissionais;
begin
  if v_eu is null or v_salao_id is null or p_profissional_id is null then
    raise exception 'sem_permissao';
  end if;
  if p_profissional_id <> v_eu and not coalesce(privado.sou_dono(), false) then
    raise exception 'sem_permissao';
  end if;
  select p.* into v_profissional from public.profissionais p
  where p.id = p_profissional_id and p.salao_id = v_salao_id
  for update;
  if v_profissional.id is null then
    raise exception 'sem_permissao';
  end if;
  if not v_profissional.ativo then
    raise exception 'profissional_inativo';
  end if;
  if p_caminho is not null and p_caminho !~ ('^' || v_salao_id::text
      || '/equipe-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$') then
    raise exception 'foto_invalida';
  end if;
  if p_caminho is not null and not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'galeria' and o.name = p_caminho and o.owner_id = auth.uid()::text
  ) then
    raise exception 'arquivo_nao_encontrado';
  end if;
  if v_profissional.foto_url is not distinct from p_caminho then
    raise exception 'sem_mudanca';
  end if;
  if p_caminho is not null and privado.foto_registrada(p_caminho) then
    raise exception 'foto_invalida';
  end if;
  update public.profissionais set foto_url = p_caminho where id = v_profissional.id;
  return jsonb_build_object('foto_url', p_caminho, 'anterior', v_profissional.foto_url);
end;
$$;

revoke all on function public.salvar_foto_do_profissional(bigint, text) from public, anon, authenticated, service_role;
grant execute on function public.salvar_foto_do_profissional(bigint, text) to authenticated;

create or replace function public.equipe_do_salao() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id,
      'nome', p.nome,
      'telefone', p.telefone,
      'papel', p.papel,
      'ativo', p.ativo,
      'foto_url', p.foto_url,
      'acesso', case
        when p.user_id is null then 'sem_acesso'
        when privado.conta_usada(p.user_id) then 'ativo'
        else 'convite'
      end,
      'email', u.email,
      'convidado_em', (
        select max(c.criado_em) from privado.convites c
        where c.profissional_id = p.id and c.conta = p.user_id
      )
    ) order by p.ativo desc, p.nome, p.id)
    from public.profissionais p
    left join auth.users u on u.id = p.user_id
    where p.salao_id = (select privado.meu_salao())
  ), '[]'::jsonb);
end;
$$;

commit;

select p.policyname, p.cmd from pg_policies p
where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname like 'galeria:%'
order by p.policyname;
