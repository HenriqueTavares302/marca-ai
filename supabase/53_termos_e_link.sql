create function privado.links_reservados() returns text[]
language sql immutable set search_path = '' as $$
  select array['salao', 'servicos', 'agendar', 'meus-agendamentos', 'avaliar', 'entrar', 'cadastro',
    'assets', 'fontes', 'icones', 'api', 'admin', 'app', 'ajuda', 'conta', 'login', 'sair', 'inicio', 'novo',
    'termos', 'privacidade', 'sobre', 'suporte', 'contato', 'planos', 'www', 'marca-ai', 'marcaai']
$$;

create function privado.link_livre(p_slug text) returns text
language plpgsql volatile set search_path = '' as $$
declare
  v_slug text := coalesce(p_slug, '');
begin
  perform pg_advisory_xact_lock(hashtext('marca-ai:link-do-salao'));
  if char_length(v_slug) not between 3 and 60
    or v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
    or v_slug = any (privado.links_reservados())
    or starts_with(v_slug, 'salao') then
    return 'link_invalido';
  end if;
  if exists (select 1 from public.salao s where s.slug = v_slug) then
    return 'link_em_uso';
  end if;
  if exists (select 1 from public.salao s where starts_with(s.slug, v_slug) or starts_with(v_slug, s.slug)) then
    return 'link_em_conflito';
  end if;
  return null;
end;
$$;

revoke all on function privado.links_reservados() from public, anon, authenticated, service_role;
revoke all on function privado.link_livre(text) from public, anon, authenticated, service_role;

create or replace function privado.criar_salao(p_nome text, p_slug text, p_nome_do_dono text, p_email_do_dono text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_nome text := btrim(coalesce(p_nome, ''));
  v_slug text := btrim(coalesce(p_slug, ''));
  v_nome_do_dono text := btrim(coalesce(p_nome_do_dono, ''));
  v_email text := lower(btrim(coalesce(p_email_do_dono, '')));
  v_erro_do_link text;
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
  v_erro_do_link := privado.link_livre(v_slug);
  if v_erro_do_link is not null then
    raise exception '%', v_erro_do_link;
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

create table privado.termos_em_vigor (
  id boolean primary key default true check (id),
  versao_dos_termos text not null check (versao_dos_termos ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
  versao_da_privacidade text not null check (versao_da_privacidade ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
  pedir_aceite boolean not null default false,
  mudado_em timestamptz not null default now()
);
alter table privado.termos_em_vigor enable row level security;
revoke all on privado.termos_em_vigor from public, anon, authenticated, service_role;
insert into privado.termos_em_vigor (versao_dos_termos, versao_da_privacidade, pedir_aceite)
values ('2026-12-16', '2026-12-16', false);

create table privado.aceites (
  id bigint generated always as identity primary key,
  salao_id uuid not null references public.salao (id) on delete cascade,
  conta uuid references auth.users (id) on delete set null,
  documento text not null check (documento in ('termos', 'privacidade')),
  versao text not null check (versao ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'),
  aceito_em timestamptz not null default now(),
  unique (salao_id, conta, documento, versao)
);
create index aceites_do_salao on privado.aceites (salao_id, documento, versao);
alter table privado.aceites enable row level security;
revoke all on privado.aceites from public, anon, authenticated, service_role;

create function privado.termos_pendentes_do_salao(p_salao uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'pendentes', coalesce((
      select jsonb_agg(d.documento order by d.documento)
      from (values ('termos', t.versao_dos_termos), ('privacidade', t.versao_da_privacidade)) d (documento, versao)
      where t.pedir_aceite
        and not exists (
          select 1 from privado.aceites a
          where a.salao_id = p_salao and a.documento = d.documento and a.versao = d.versao
        )
    ), '[]'::jsonb),
    'versao_dos_termos', t.versao_dos_termos,
    'versao_da_privacidade', t.versao_da_privacidade
  )
  from privado.termos_em_vigor t
$$;

create function public.termos_pendentes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao uuid := privado.meu_salao();
begin
  if v_salao is null or not privado.sou_dono() then
    return jsonb_build_object('pendentes', '[]'::jsonb);
  end if;
  return privado.termos_pendentes_do_salao(v_salao);
end;
$$;

create function public.aceitar_termos(p_versao_dos_termos text, p_versao_da_privacidade text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_salao uuid := privado.meu_salao();
  v_termos privado.termos_em_vigor;
begin
  if v_salao is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  select * into v_termos from privado.termos_em_vigor;
  if not found or not v_termos.pedir_aceite then
    raise exception 'aceite_desligado';
  end if;
  if p_versao_dos_termos is distinct from v_termos.versao_dos_termos
    or p_versao_da_privacidade is distinct from v_termos.versao_da_privacidade then
    raise exception 'versao_desatualizada';
  end if;
  insert into privado.aceites (salao_id, conta, documento, versao)
  values (v_salao, auth.uid(), 'termos', v_termos.versao_dos_termos),
    (v_salao, auth.uid(), 'privacidade', v_termos.versao_da_privacidade)
  on conflict (salao_id, conta, documento, versao) do nothing;
  return privado.termos_pendentes_do_salao(v_salao);
end;
$$;

revoke all on function privado.termos_pendentes_do_salao(uuid) from public, anon, authenticated, service_role;
revoke all on function public.termos_pendentes() from public, anon, authenticated, service_role;
revoke all on function public.aceitar_termos(text, text) from public, anon, authenticated, service_role;
grant execute on function public.termos_pendentes() to authenticated;
grant execute on function public.aceitar_termos(text, text) to authenticated;
