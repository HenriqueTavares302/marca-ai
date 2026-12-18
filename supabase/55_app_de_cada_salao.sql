begin;

do $$
begin
  if to_regprocedure('privado.criar_assinatura_de_teste(uuid, timestamptz)') is null then
    raise exception 'rode o 54 antes do 55; nada foi mudado';
  end if;
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'salao' and column_name = 'nome_curto') then
    raise exception 'o 55 já foi rodado; nada foi mudado';
  end if;
end;
$$;

create function privado.nome_curto_padrao(p_nome text) returns text
language sql immutable set search_path = '' as $$
  select case
    when char_length(x.nome) <= 15 then x.nome
    else btrim(left(split_part(x.nome, ' ', 1), 15))
  end
  from (select btrim(regexp_replace(regexp_replace(coalesce(p_nome, ''), '[[:cntrl:]]', ' ', 'g'), '\s+', ' ', 'g')) as nome) x
$$;

create function privado.preencher_nome_curto() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.nome_curto is null then
    new.nome_curto := privado.nome_curto_padrao(new.nome);
  end if;
  return new;
end;
$$;

revoke all on function privado.nome_curto_padrao(text) from public, anon, authenticated, service_role;
revoke all on function privado.preencher_nome_curto() from public, anon, authenticated, service_role;

do $$
declare
  v_slugs text;
begin
  select string_agg(s.slug, ', ' order by s.slug) into v_slugs
  from public.salao s
  where char_length(privado.nome_curto_padrao(s.nome)) not between 1 and 15;
  if v_slugs is not null then
    raise exception 'nome_curto_invalido: os salões % ficariam sem nome curto; nada foi mudado', v_slugs;
  end if;
end;
$$;

alter table public.salao add column nome_curto text;

update public.salao set nome_curto = privado.nome_curto_padrao(nome);

alter table public.salao
  alter column nome_curto set not null,
  add constraint salao_nome_curto_valido check (
    char_length(nome_curto) between 1 and 15
    and nome_curto = btrim(nome_curto)
    and nome_curto !~ '[[:cntrl:]]'
  );

create trigger preencher_nome_curto before insert on public.salao
for each row execute function privado.preencher_nome_curto();

grant update (nome_curto) on public.salao to authenticated;

create function public.app_do_salao(p_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('nome', s.nome, 'nome_curto', s.nome_curto)
  from public.salao s
  where char_length(coalesce(p_slug, '')) between 3 and 60
    and p_slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'
    and not starts_with(p_slug, 'salao')
    and s.slug = p_slug
$$;

revoke all on function public.app_do_salao(text) from public, anon, authenticated, service_role;
grant execute on function public.app_do_salao(text) to anon, authenticated;

commit;
