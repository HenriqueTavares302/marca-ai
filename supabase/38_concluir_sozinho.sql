alter table public.salao
  add column concluir_sozinho text check (concluir_sozinho in ('1h', '3h', 'fim_do_dia')),
  add column concluir_sozinho_desde timestamptz,
  add constraint concluir_sozinho_com_data check ((concluir_sozinho is null) = (concluir_sozinho_desde is null));
grant update (concluir_sozinho) on public.salao to authenticated;

alter table public.agendamentos
  add column concluido_sozinho_em timestamptz,
  add constraint concluido_sozinho_so_se_concluido check (concluido_sozinho_em is null or status = 'concluido');
grant select (concluido_sozinho_em) on public.agendamentos to authenticated;


create function privado.marcar_inicio_do_concluir_sozinho() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.concluir_sozinho is null then
    new.concluir_sozinho_desde := null;
  elsif old.concluir_sozinho is null then
    new.concluir_sozinho_desde := now();
  else
    new.concluir_sozinho_desde := old.concluir_sozinho_desde;
  end if;
  return new;
end;
$$;

create trigger marcar_inicio_do_concluir_sozinho
before update of concluir_sozinho, concluir_sozinho_desde on public.salao
for each row execute function privado.marcar_inicio_do_concluir_sozinho();


create function privado.limpar_concluido_sozinho() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.status <> 'concluido' then
    new.concluido_sozinho_em := null;
  end if;
  return new;
end;
$$;

create trigger limpar_concluido_sozinho
before update of status on public.agendamentos
for each row execute function privado.limpar_concluido_sozinho();


create function privado.prazo_para_concluir(p_inicio timestamptz, p_fim timestamptz, p_opcao text, p_fuso text)
returns timestamptz
language sql stable security definer set search_path = '' as $$
  select case p_opcao
    when '1h' then p_fim + interval '1 hour'
    when '3h' then p_fim + interval '3 hours'
    when 'fim_do_dia' then greatest(p_fim,
      (((p_inicio at time zone p_fuso)::date)::timestamp + interval '23 hours 59 minutes') at time zone p_fuso)
  end
$$;

create function privado.valor_para_concluir(p_agendamento public.agendamentos) returns numeric
language sql stable security definer set search_path = '' as $$
  select case
    when p_agendamento.valor_a_combinar then null
    when p_agendamento.valor_combinado is not null then p_agendamento.valor_combinado
    else (
      select case when count(*) > 0 and count(*) = count(i.preco) then sum(i.preco) end
      from public.agendamento_servicos i
      where i.agendamento_id = p_agendamento.id
    )
  end
$$;


create function privado.concluir_atendimentos_sozinho() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_total integer;
begin
  with candidatos as (
    select a.id
    from public.agendamentos a
    join public.salao s on s.id = a.salao_id
    where s.concluir_sozinho is not null
      and a.status = 'agendado'
      and a.fim >= s.concluir_sozinho_desde
      and privado.prazo_para_concluir(a.inicio, a.fim, s.concluir_sozinho, s.fuso_horario) <= now()
      and privado.valor_para_concluir(a) is not null
    order by a.fim
    limit 500
    for update of a skip locked
  )
  update public.agendamentos a
  set status = 'concluido',
      valor_total = round(privado.valor_para_concluir(a), 2),
      forma_recebida = null,
      concluido_sozinho_em = now()
  from candidatos c
  where a.id = c.id;
  get diagnostics v_total = row_count;
  return v_total;
end;
$$;


create or replace function public.mudar_status_agendamento(
  p_agendamento_id bigint,
  p_status text,
  p_valor numeric default null,
  p_forma_recebida text default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
begin
  select a.* into v_agendamento
  from public.agendamentos a
  where a.id = p_agendamento_id
    and a.salao_id = privado.meu_salao()
    and (a.profissional_id = privado.meu_profissional() or privado.sou_dono())
  for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;

  if not (
    (v_agendamento.status = 'agendado' and p_status in ('concluido', 'faltou', 'cancelado'))
    or (v_agendamento.status in ('concluido', 'faltou') and p_status = 'agendado')
    or (v_agendamento.status = 'concluido' and p_status = 'faltou')
  ) then
    raise exception 'mudanca_invalida';
  end if;

  if p_status = 'concluido' then
    if p_valor is null or p_valor < 0 or p_valor > 100000
      or coalesce(p_forma_recebida, '') not in ('dinheiro', 'pix', 'debito', 'credito') then
      raise exception 'recebimento_invalido';
    end if;
    update public.agendamentos a
    set status = 'concluido', valor_total = round(p_valor, 2), forma_recebida = p_forma_recebida
    where a.id = v_agendamento.id;
  elsif p_status = 'agendado' then
    update public.agendamentos a
    set status = 'agendado',
        forma_recebida = null,
        valor_total = (select sum(i.preco) from public.agendamento_servicos i where i.agendamento_id = a.id)
    where a.id = v_agendamento.id;
  elsif v_agendamento.status = 'concluido' then
    update public.agendamentos a
    set status = 'faltou',
        forma_recebida = null,
        valor_total = case when a.valor_a_combinar then null else coalesce(a.valor_combinado,
          (select sum(i.preco) from public.agendamento_servicos i where i.agendamento_id = a.id)) end
    where a.id = v_agendamento.id;
  else
    update public.agendamentos a set status = p_status where a.id = v_agendamento.id;
  end if;
end;
$$;


create function public.atendimentos_para_concluir() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_eu bigint := privado.meu_profissional();
  v_dono boolean := privado.sou_dono();
  v_resultado jsonb;
begin
  select s.* into v_salao from public.salao s where s.id = privado.meu_salao();
  if v_salao.id is null or v_eu is null then
    raise exception 'sem_permissao';
  end if;

  with pendentes as (
    select a.id, a.inicio, a.fim, a.cliente_id, a.profissional_id, a.forma_pagamento, a.pago, a.valor_pix,
      a.valor_a_combinar, privado.valor_para_concluir(a) as valor
    from public.agendamentos a
    where a.salao_id = v_salao.id
      and a.status = 'agendado'
      and a.fim <= now()
      and a.inicio >= now() - interval '30 days'
      and (v_dono or a.profissional_id = v_eu)
  ),
  fora as (
    select p.* from pendentes p
    where not (
      v_salao.concluir_sozinho is not null
      and p.valor is not null
      and p.fim >= v_salao.concluir_sozinho_desde
      and privado.prazo_para_concluir(p.inicio, p.fim, v_salao.concluir_sozinho, v_salao.fuso_horario) > now()
    )
  ),
  primeiros as (
    select f.* from fora f order by f.inicio desc, f.id desc limit 100
  )
  select jsonb_build_object(
    'total', (select count(*) from fora),
    'lista', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', x.id,
        'inicio', x.inicio,
        'fim', x.fim,
        'cliente', c.nome,
        'profissional', pr.nome,
        'servicos', privado.servicos_do_agendamento(x.id),
        'valor', x.valor,
        'valor_a_combinar', x.valor_a_combinar,
        'forma_pagamento', x.forma_pagamento,
        'pago', x.pago,
        'valor_pix', x.valor_pix
      ) order by x.inicio desc, x.id desc)
      from primeiros x
      join public.clientes c on c.id = x.cliente_id and c.salao_id = v_salao.id
      join public.profissionais pr on pr.id = x.profissional_id and pr.salao_id = v_salao.id
    ), '[]'::jsonb)
  ) into v_resultado;
  return v_resultado;
end;
$$;


revoke all on function
  privado.marcar_inicio_do_concluir_sozinho(),
  privado.limpar_concluido_sozinho(),
  privado.prazo_para_concluir(timestamptz, timestamptz, text, text),
  privado.valor_para_concluir(public.agendamentos),
  privado.concluir_atendimentos_sozinho()
from public, anon, authenticated, service_role;

revoke all on function public.atendimentos_para_concluir() from public, anon, authenticated, service_role;
grant execute on function public.atendimentos_para_concluir() to authenticated;
revoke all on function public.mudar_status_agendamento(bigint, text, numeric, text) from public, anon, service_role;
grant execute on function public.mudar_status_agendamento(bigint, text, numeric, text) to authenticated;


select cron.unschedule('concluir-sozinho') where exists (select 1 from cron.job where jobname = 'concluir-sozinho');
select cron.schedule('concluir-sozinho', '*/10 * * * *', $$select privado.concluir_atendimentos_sozinho()$$);

select jobid, jobname, schedule, active from cron.job where jobname = 'concluir-sozinho';
