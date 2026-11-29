create table public.fichas_do_atendimento (
  id bigint generated always as identity primary key,
  salao_id uuid not null,
  agendamento_id bigint not null,
  cliente_id bigint not null,
  registrado_por bigint not null,
  como_foi_feito text check (char_length(como_foi_feito) between 1 and 500),
  cor_marca text check (char_length(cor_marca) between 1 and 60),
  cor_formula text check (char_length(cor_formula) between 1 and 200),
  cor_oxidante text check (char_length(cor_oxidante) between 1 and 30),
  cor_pausa_min integer check (cor_pausa_min between 1 and 240),
  observacoes text check (char_length(observacoes) between 1 and 500),
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (agendamento_id),
  unique (salao_id, id),
  foreign key (salao_id, agendamento_id) references public.agendamentos (salao_id, id) on delete cascade,
  foreign key (salao_id, cliente_id) references public.clientes (salao_id, id) on delete cascade,
  foreign key (salao_id, registrado_por) references public.profissionais (salao_id, id),
  constraint ficha_preenchida check (
    como_foi_feito is not null or cor_marca is not null or cor_formula is not null
    or cor_oxidante is not null or cor_pausa_min is not null or observacoes is not null
  )
);

create index on public.fichas_do_atendimento (salao_id, cliente_id);

alter table public.fichas_do_atendimento enable row level security;
revoke all on public.fichas_do_atendimento from public, anon, authenticated;
grant select on public.fichas_do_atendimento to authenticated;

create policy "equipe le as fichas dos atendimentos que pode ver" on public.fichas_do_atendimento for select to authenticated
  using (
    salao_id = (select privado.meu_salao())
    and agendamento_id in (select a.id from public.agendamentos a)
  );

create trigger avisar_mudanca
after insert or update or delete on public.fichas_do_atendimento
for each row execute function privado.avisar_mudanca('clientes');


create function privado.texto_da_ficha(p_dados jsonb, p_campo text, p_limite integer) returns text
language plpgsql immutable set search_path = '' as $$
declare
  v_texto text;
begin
  if p_dados is null or not (p_dados ? p_campo) or jsonb_typeof(p_dados -> p_campo) = 'null' then
    return null;
  end if;
  if jsonb_typeof(p_dados -> p_campo) <> 'string' then
    raise exception 'ficha_invalida';
  end if;
  v_texto := nullif(btrim(p_dados ->> p_campo), '');
  if char_length(v_texto) > p_limite then
    raise exception 'ficha_invalida';
  end if;
  return v_texto;
end;
$$;


create function public.salvar_ficha_do_atendimento(p_agendamento_id bigint, p_dados jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_dono boolean := privado.sou_dono();
  v_agendamento public.agendamentos;
  v_existente public.fichas_do_atendimento;
  v_como text;
  v_marca text;
  v_formula text;
  v_oxidante text;
  v_pausa integer;
  v_observacoes text;
  v_ficha public.fichas_do_atendimento;
begin
  if v_eu is null then
    raise exception 'sem_permissao';
  end if;
  select a.* into v_agendamento from public.agendamentos a
  where a.id = p_agendamento_id and a.salao_id = v_salao_id;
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

  select f.* into v_existente from public.fichas_do_atendimento f where f.agendamento_id = v_agendamento.id;
  if v_existente.id is not null and not v_dono and v_existente.registrado_por <> v_eu then
    raise exception 'sem_permissao';
  end if;

  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'ficha_invalida';
  end if;
  v_como := privado.texto_da_ficha(p_dados, 'como_foi_feito', 500);
  v_marca := privado.texto_da_ficha(p_dados, 'cor_marca', 60);
  v_formula := privado.texto_da_ficha(p_dados, 'cor_formula', 200);
  v_oxidante := privado.texto_da_ficha(p_dados, 'cor_oxidante', 30);
  v_observacoes := privado.texto_da_ficha(p_dados, 'observacoes', 500);
  if p_dados ? 'cor_pausa_min' and jsonb_typeof(p_dados -> 'cor_pausa_min') <> 'null' then
    if jsonb_typeof(p_dados -> 'cor_pausa_min') <> 'number'
      or (p_dados ->> 'cor_pausa_min')::numeric <> trunc((p_dados ->> 'cor_pausa_min')::numeric)
      or (p_dados ->> 'cor_pausa_min')::numeric not between 1 and 240 then
      raise exception 'ficha_invalida';
    end if;
    v_pausa := (p_dados ->> 'cor_pausa_min')::integer;
  end if;
  if v_como is null and v_marca is null and v_formula is null and v_oxidante is null and v_pausa is null and v_observacoes is null then
    raise exception 'ficha_vazia';
  end if;

  insert into public.fichas_do_atendimento (
    salao_id, agendamento_id, cliente_id, registrado_por,
    como_foi_feito, cor_marca, cor_formula, cor_oxidante, cor_pausa_min, observacoes
  )
  values (
    v_salao_id, v_agendamento.id, v_agendamento.cliente_id, v_eu,
    v_como, v_marca, v_formula, v_oxidante, v_pausa, v_observacoes
  )
  on conflict (agendamento_id) do update
    set como_foi_feito = excluded.como_foi_feito,
        cor_marca = excluded.cor_marca,
        cor_formula = excluded.cor_formula,
        cor_oxidante = excluded.cor_oxidante,
        cor_pausa_min = excluded.cor_pausa_min,
        observacoes = excluded.observacoes,
        atualizado_em = now()
  returning * into v_ficha;

  return to_jsonb(v_ficha) - 'salao_id';
end;
$$;


create function public.apagar_ficha_do_atendimento(p_agendamento_id bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_ficha public.fichas_do_atendimento;
begin
  if v_eu is null then
    raise exception 'sem_permissao';
  end if;
  select f.* into v_ficha from public.fichas_do_atendimento f
  where f.agendamento_id = p_agendamento_id and f.salao_id = privado.meu_salao();
  if v_ficha.id is null then
    raise exception 'nao_encontrado';
  end if;
  if not privado.sou_dono() and v_ficha.registrado_por <> v_eu then
    raise exception 'sem_permissao';
  end if;
  delete from public.fichas_do_atendimento f where f.id = v_ficha.id;
  return true;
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


revoke all on function privado.texto_da_ficha(jsonb, text, integer) from public, anon, authenticated;

revoke all on function
  public.salvar_ficha_do_atendimento(bigint, jsonb),
  public.apagar_ficha_do_atendimento(bigint)
from public, anon, authenticated;

grant execute on function
  public.salvar_ficha_do_atendimento(bigint, jsonb),
  public.apagar_ficha_do_atendimento(bigint)
to authenticated;
