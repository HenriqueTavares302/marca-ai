begin;

do $$
begin
  if to_regclass('privado.marca') is null then
    raise exception 'Rode o 56 antes do 57.';
  end if;
  if to_regprocedure('public.salvar_foto_da_capa(text)') is not null then
    raise exception 'O 57 já rodou neste banco.';
  end if;
  if not exists (select 1 from storage.buckets b where b.id = 'galeria') then
    raise exception 'O bucket "galeria" do 19 não existe neste banco.';
  end if;
end;
$$;

create or replace function privado.foto_registrada(p_nome text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.fotos_da_galeria f
    where f.caminho = p_nome or f.caminho_miniatura = p_nome
  ) or exists (
    select 1 from public.salao s where s.foto_capa_url = p_nome
  )
$$;

create policy "galeria: dono envia a capa do salao" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'galeria'
    and coalesce((select privado.sou_dono()), false)
    and name ~ ('^' || (select privado.meu_salao())::text
      || '/capa-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$')
  );

create function public.salvar_foto_da_capa(p_caminho text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_anterior text;
begin
  if not coalesce(privado.sou_dono(), false) or v_salao_id is null then
    raise exception 'sem_permissao';
  end if;
  if p_caminho is not null and p_caminho !~ ('^' || v_salao_id::text
      || '/capa-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(webp|jpg)$') then
    raise exception 'foto_invalida';
  end if;
  if p_caminho is not null and not exists (
    select 1 from storage.objects o
    where o.bucket_id = 'galeria' and o.name = p_caminho and o.owner_id = auth.uid()::text
  ) then
    raise exception 'arquivo_nao_encontrado';
  end if;
  select s.foto_capa_url into v_anterior from public.salao s where s.id = v_salao_id for update;
  if v_anterior is not distinct from p_caminho then
    raise exception 'sem_mudanca';
  end if;
  update public.salao set foto_capa_url = p_caminho where id = v_salao_id;
  return jsonb_build_object('foto_capa_url', p_caminho, 'anterior', v_anterior);
end;
$$;

revoke all on function public.salvar_foto_da_capa(text) from public, anon, authenticated, service_role;
grant execute on function public.salvar_foto_da_capa(text) to authenticated;

commit;

select p.policyname, p.cmd from pg_policies p
where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname like 'galeria:%'
order by p.policyname;
