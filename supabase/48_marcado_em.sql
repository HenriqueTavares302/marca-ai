alter table public.agendamentos
  add column origem text check (origem in ('app', 'balcao')),
  add column remarcado_em timestamptz;

update public.agendamentos set origem = 'app' where codigo_hash is not null and origem is null;

grant select (origem, remarcado_em) on public.agendamentos to authenticated;


create function privado.marcar_origem() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.origem := case when new.codigo_hash is not null then 'app' else 'balcao' end;
  new.remarcado_em := null;
  return new;
end;
$$;

create trigger marcar_origem
  before insert on public.agendamentos
  for each row execute function privado.marcar_origem();


create function privado.marcar_remarcacao() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.origem := old.origem;
  if new.inicio is distinct from old.inicio then
    new.remarcado_em := now();
  else
    new.remarcado_em := old.remarcado_em;
  end if;
  return new;
end;
$$;

create trigger marcar_remarcacao
  before update on public.agendamentos
  for each row execute function privado.marcar_remarcacao();


create or replace function privado.agendamento_para_o_cliente(p_agendamento_id bigint) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', a.id,
    'salao_slug', s.slug,
    'inicio', a.inicio,
    'fim', a.fim,
    'criado_em', a.criado_em,
    'status', a.status,
    'valor_total', a.valor_total,
    'valor_combinado', a.valor_combinado,
    'valor_a_combinar', a.valor_a_combinar,
    'forma_pagamento', a.forma_pagamento,
    'pago', a.pago,
    'valor_pix', a.valor_pix,
    'pix', case when a.forma_pagamento = 'pix' and not a.pago and a.status = 'agendado' and s.pix_chave is not null
      then jsonb_build_object('chave', s.pix_chave, 'nome', s.pix_nome, 'cidade', s.pix_cidade) end,
    'pode_alterar', a.status = 'agendado' and a.inicio - now() >= make_interval(mins => s.cancelamento_minimo_minutos),
    'profissional', jsonb_build_object('id', p.id, 'nome', p.nome, 'foto_url', p.foto_url),
    'servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'servico_id', i.servico_id,
        'nome', sv.nome,
        'variacao_id', i.variacao_id,
        'variacao', v.nome,
        'preco', i.preco,
        'duracao_min', i.duracao_min
      ) order by i.id), '[]'::jsonb)
      from public.agendamento_servicos i
      join public.servicos sv on sv.id = i.servico_id
      left join public.servico_variacoes v on v.id = i.variacao_id
      where i.agendamento_id = a.id
    )
  )
  from public.agendamentos a
  join public.salao s on s.id = a.salao_id
  join public.profissionais p on p.id = a.profissional_id
  where a.id = p_agendamento_id
$$;


revoke all on function
  privado.marcar_origem(),
  privado.marcar_remarcacao()
from public, anon, authenticated, service_role;
