alter table public.profissionais
  drop constraint profissionais_user_id_fkey,
  add constraint profissionais_user_id_fkey foreign key (user_id) references auth.users (id) on delete set null;


create table privado.convites (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  profissional_id bigint not null,
  email text not null check (char_length(email) between 3 and 254),
  conta uuid,
  pedido_por bigint references public.profissionais (id) on delete set null,
  criado_em timestamptz not null default now(),
  foreign key (salao_id, profissional_id) references public.profissionais (salao_id, id) on delete cascade
);

create index on privado.convites (profissional_id, criado_em);
create index on privado.convites (salao_id, criado_em);

alter table privado.convites enable row level security;
revoke all on privado.convites from public, anon, authenticated;


create function privado.conta_usada(p_conta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.users u
    where u.id = p_conta and (u.last_sign_in_at is not null or u.email_confirmed_at is not null)
  )
$$;


create function privado.dono_que_pede(p_conta uuid) returns public.profissionais
language sql stable security definer set search_path = '' as $$
  select p.* from public.profissionais p
  where p_conta is not null and p.user_id = p_conta and p.ativo and p.papel = 'dono'
$$;


create function privado.profissional_do_dono(p_dono public.profissionais, p_profissional_id bigint) returns public.profissionais
language plpgsql security definer set search_path = '' as $$
declare
  v_profissional public.profissionais;
begin
  if p_dono.id is null then
    raise exception 'sem_permissao';
  end if;
  select p.* into v_profissional from public.profissionais p
  where p.id = p_profissional_id and p.salao_id = p_dono.salao_id
  for update;
  if v_profissional.id is null then
    raise exception 'nao_encontrado';
  end if;
  return v_profissional;
end;
$$;


create function public.convite_preparar(p_quem_pede uuid, p_profissional_id bigint, p_email text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_dono public.profissionais := privado.dono_que_pede(p_quem_pede);
  v_profissional public.profissionais;
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_outra uuid;
  v_convite bigint;
begin
  v_profissional := privado.profissional_do_dono(v_dono, p_profissional_id);
  if not v_profissional.ativo then
    raise exception 'profissional_desativado';
  end if;
  if char_length(v_email) > 254 or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]{2,}$' then
    raise exception 'email_invalido';
  end if;
  if v_profissional.user_id is not null and privado.conta_usada(v_profissional.user_id) then
    raise exception 'ja_tem_acesso';
  end if;

  select u.id into v_outra from auth.users u
  where lower(u.email) = v_email and u.id is distinct from v_profissional.user_id
  limit 1;
  if v_outra is not null then
    if exists (select 1 from public.profissionais p where p.user_id = v_outra) then
      raise exception 'email_da_equipe';
    end if;
    raise exception 'email_com_conta';
  end if;

  perform 1 from public.salao s where s.id = v_dono.salao_id for update;
  if (
    select count(*) from privado.convites c
    where c.profissional_id = v_profissional.id and c.criado_em > now() - interval '1 day'
  ) >= 3 or (
    select count(*) from privado.convites c
    where c.salao_id = v_dono.salao_id and c.criado_em > now() - interval '1 day'
  ) >= 10 then
    raise exception 'convites_demais';
  end if;

  insert into privado.convites (salao_id, profissional_id, email, pedido_por)
  values (v_dono.salao_id, v_profissional.id, v_email, v_dono.id)
  returning id into v_convite;

  return jsonb_build_object(
    'convite', v_convite,
    'email', v_email,
    'conta_antiga', v_profissional.user_id,
    'nome', v_profissional.nome,
    'salao', (select s.nome from public.salao s where s.id = v_dono.salao_id)
  );
end;
$$;


create function public.convite_ligar(p_convite_id bigint, p_conta uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_convite privado.convites;
begin
  select c.* into v_convite from privado.convites c where c.id = p_convite_id for update;
  if v_convite.id is null or v_convite.conta is not null or p_conta is null
    or v_convite.criado_em < now() - interval '10 minutes' then
    raise exception 'pedido_invalido';
  end if;
  if not exists (select 1 from auth.users u where u.id = p_conta and lower(u.email) = v_convite.email) then
    raise exception 'pedido_invalido';
  end if;
  if exists (select 1 from public.profissionais p where p.user_id = p_conta) then
    raise exception 'email_da_equipe';
  end if;

  update public.profissionais p set user_id = p_conta
  where p.id = v_convite.profissional_id and p.salao_id = v_convite.salao_id and p.ativo and p.user_id is null;
  if not found then
    raise exception 'ja_tem_acesso';
  end if;
  update privado.convites c set conta = p_conta where c.id = v_convite.id;
  return jsonb_build_object('profissional_id', v_convite.profissional_id);
end;
$$;


create function public.convite_desfazer(p_convite_id bigint) returns void
language sql security definer set search_path = '' as $$
  delete from privado.convites c where c.id = p_convite_id and c.conta is null
$$;


create function public.convite_cancelar(p_quem_pede uuid, p_profissional_id bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_profissional public.profissionais := privado.profissional_do_dono(privado.dono_que_pede(p_quem_pede), p_profissional_id);
begin
  if v_profissional.user_id is null then
    raise exception 'sem_convite';
  end if;
  if privado.conta_usada(v_profissional.user_id) then
    raise exception 'ja_tem_acesso';
  end if;
  return jsonb_build_object('conta', v_profissional.user_id);
end;
$$;


create function public.equipe_do_salao() returns jsonb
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
    where p.salao_id = privado.meu_salao()
  ), '[]'::jsonb);
end;
$$;


revoke all on function
  privado.conta_usada(uuid),
  privado.dono_que_pede(uuid),
  privado.profissional_do_dono(public.profissionais, bigint)
from public, anon, authenticated, service_role;

revoke all on function
  public.convite_preparar(uuid, bigint, text),
  public.convite_ligar(bigint, uuid),
  public.convite_desfazer(bigint),
  public.convite_cancelar(uuid, bigint),
  public.equipe_do_salao()
from public, anon, authenticated, service_role;

grant execute on function
  public.convite_preparar(uuid, bigint, text),
  public.convite_ligar(bigint, uuid),
  public.convite_desfazer(bigint),
  public.convite_cancelar(uuid, bigint)
to service_role;

grant execute on function
  public.equipe_do_salao()
to authenticated;
