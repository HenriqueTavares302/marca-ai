begin;

do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'privado' and table_name = 'cobrancas_do_asaas' and column_name = 'falhas') then
    raise exception 'Rode antes o 60b_ids_do_asaas.sql.';
  end if;
  if pg_get_functiondef('public.asaas_cobrancas_para_conferir(text, integer)'::regprocedure) like '%30 minutes%' then
    raise exception 'Este banco já confere as cobranças de hora em hora (o 60c já rodou, ou o 60 já veio com ele). Nada mudou.';
  end if;
end;
$$;

create or replace function public.asaas_cobrancas_para_conferir(p_ambiente text, p_limite integer) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_lista jsonb;
begin
  if p_ambiente is null or p_ambiente not in ('sandbox', 'producao') then
    raise exception 'ambiente_invalido';
  end if;
  with escolhidas as (
    select c.id from privado.cobrancas_do_asaas c
    where c.ambiente = p_ambiente and c.asaas_id is not null
      and c.status in ('pendente', 'vencida', 'cancelando')
      and (c.conferida_em is null or c.conferida_em < now() - interval '30 minutes')
    order by c.conferida_em nulls first, c.criada_em
    limit greatest(least(coalesce(p_limite, 50), 100), 1)
    for update skip locked
  ), marcadas as (
    update privado.cobrancas_do_asaas c set conferida_em = now()
    from escolhidas e where c.id = e.id
    returning c.id, c.asaas_id, c.asaas_cliente, c.status
  )
  select coalesce(jsonb_agg(jsonb_build_object('cobranca', m.id, 'asaas_id', m.asaas_id, 'cliente', m.asaas_cliente, 'status', m.status)), '[]'::jsonb)
  into v_lista from marcadas m;
  return jsonb_build_object('cobrancas', v_lista);
end;
$$;

select c.status, c.asaas_id, to_char(c.conferida_em at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI') as conferida_em,
  c.conferida_em is null or c.conferida_em < now() - interval '30 minutes' as entra_na_proxima_rodada
from privado.cobrancas_do_asaas c
where c.status in ('pendente', 'vencida', 'cancelando')
order by c.criada_em;

commit;
