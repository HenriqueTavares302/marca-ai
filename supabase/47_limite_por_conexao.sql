create or replace function privado.conferir_limites_da_vitrine(p_salao_id uuid, p_tipo text, p_ip bytea) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.salao s where s.id = p_salao_id for update;
  delete from privado.envios_da_vitrine e where e.criado_em < now() - interval '1 day';
  if p_ip is not null and (
    select count(*) from privado.envios_da_vitrine e
    where e.salao_id = p_salao_id and e.tipo = p_tipo and e.ip_hash = p_ip and e.criado_em > now() - interval '1 hour'
  ) >= (case when p_tipo = 'agendamento' then 50 else 10 end) then
    raise exception 'muitos_pedidos';
  end if;
  if p_tipo = 'agendamento' and (
    select count(*) from privado.envios_da_vitrine e
    where e.salao_id = p_salao_id and e.tipo = 'agendamento' and e.criado_em > now() - interval '1 hour'
  ) >= 100 then
    raise exception 'agenda_movimentada';
  end if;
end;
$$;

revoke all on function privado.conferir_limites_da_vitrine(uuid, text, bytea)
from public, anon, authenticated, service_role;
