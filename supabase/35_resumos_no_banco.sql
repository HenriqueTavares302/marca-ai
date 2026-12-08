create function privado.clientes_que_vejo() returns setof bigint
language sql stable security definer set search_path = '' as $$
  with eu as materialized (
    select p.id, p.salao_id, p.papel = 'dono' as dono
    from public.profissionais p
    where p.user_id = auth.uid() and p.ativo
  )
  select c.id
  from eu
  join public.clientes c on c.salao_id = eu.salao_id
  where eu.dono or c.criado_por_profissional_id = eu.id
  union
  select a.cliente_id
  from eu
  join public.agendamentos a on a.salao_id = eu.salao_id and a.profissional_id = eu.id
$$;

create function public.resumo_dos_clientes() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(
    jsonb_agg(jsonb_build_object('cliente_id', r.cliente_id, 'atendimentos', r.atendimentos, 'ultimo_atendimento', r.ultimo) order by r.cliente_id),
    '[]'::jsonb
  )
  from (
    select a.cliente_id, count(*) as atendimentos, max(a.inicio) as ultimo
    from public.agendamentos a
    where a.status = 'concluido'
      and a.cliente_id in (select privado.clientes_que_vejo())
    group by a.cliente_id
  ) r
$$;

create function public.servicos_usados() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(distinct i.servico_id order by i.servico_id), '[]'::jsonb)
  from public.agendamento_servicos i
  join public.agendamentos a on a.salao_id = i.salao_id and a.id = i.agendamento_id
  where a.cliente_id in (select privado.clientes_que_vejo())
$$;


revoke all on function privado.clientes_que_vejo() from public, anon, authenticated, service_role;

revoke all on function
  public.resumo_dos_clientes(),
  public.servicos_usados()
from public, anon, authenticated, service_role;

grant execute on function
  public.resumo_dos_clientes(),
  public.servicos_usados()
to authenticated;
