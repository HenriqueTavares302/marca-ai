begin;

do $$
begin
  if to_regprocedure('public.salvar_foto_da_capa(text)') is null then
    raise exception 'Rode o 57 antes do 58.';
  end if;
  if to_regprocedure('public.informar_forma_recebida(bigint, text)') is not null then
    raise exception 'O 58 já rodou neste banco.';
  end if;
end;
$$;

create function public.informar_forma_recebida(p_agendamento_id bigint, p_forma text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_agendamento public.agendamentos;
begin
  if coalesce(p_forma, '') not in ('dinheiro', 'pix', 'debito', 'credito') then
    raise exception 'forma_invalida';
  end if;

  select a.* into v_agendamento
  from public.agendamentos a
  where a.id = p_agendamento_id
    and a.salao_id = privado.meu_salao()
    and (a.profissional_id = privado.meu_profissional() or coalesce(privado.sou_dono(), false))
  for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;

  if v_agendamento.status <> 'concluido' then
    raise exception 'mudanca_invalida';
  end if;

  if v_agendamento.forma_recebida is distinct from p_forma then
    update public.agendamentos a
    set forma_recebida = p_forma
    where a.id = v_agendamento.id;
  end if;

  return jsonb_build_object('id', v_agendamento.id, 'forma_recebida', p_forma);
end;
$$;

revoke all on function public.informar_forma_recebida(bigint, text) from public, anon, authenticated, service_role;
grant execute on function public.informar_forma_recebida(bigint, text) to authenticated;

commit;

select p.proname, p.prosecdef as security_definer, p.proconfig as configuracao
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'informar_forma_recebida';
