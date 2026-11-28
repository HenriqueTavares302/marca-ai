alter table public.agendamentos add column removido_da_agenda_em timestamptz;

alter table public.agendamentos add constraint removido_da_agenda_so_cancelado
  check (removido_da_agenda_em is null or status = 'cancelado');

grant select (removido_da_agenda_em) on public.agendamentos to authenticated;


create function public.remover_da_agenda(p_ids bigint[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
  v_eu bigint := privado.meu_profissional();
  v_dono boolean := privado.sou_dono();
  v_total integer;
begin
  if v_salao_id is null or v_eu is null then
    raise exception 'sem_permissao';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 or cardinality(p_ids) > 200 or array_position(p_ids, null) is not null then
    raise exception 'pedido_invalido';
  end if;

  perform 1
  from public.agendamentos a
  where a.id = any(p_ids) and a.salao_id = v_salao_id
  for update;

  if exists (
    select 1
    from unnest(p_ids) as pedido (id)
    where not exists (
      select 1 from public.agendamentos a
      where a.id = pedido.id and a.salao_id = v_salao_id and (v_dono or a.profissional_id = v_eu)
    )
  ) then
    raise exception 'nao_encontrado';
  end if;

  if exists (
    select 1 from public.agendamentos a
    where a.id = any(p_ids) and a.status <> 'cancelado'
  ) then
    raise exception 'nao_cancelado';
  end if;

  update public.agendamentos a
  set removido_da_agenda_em = now()
  where a.id = any(p_ids) and a.removido_da_agenda_em is null;
  get diagnostics v_total = row_count;
  return v_total;
end;
$$;

revoke all on function public.remover_da_agenda(bigint[]) from public, anon, authenticated;
grant execute on function public.remover_da_agenda(bigint[]) to authenticated;
