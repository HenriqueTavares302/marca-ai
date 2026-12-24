begin;

do $$
begin
  if to_regclass('privado.cobranca_pelo_asaas') is null then
    raise exception 'Rode o 60 antes do 61.';
  end if;
  if to_regprocedure('public.salao_registrar_atendimento(jsonb, bigint, timestamptz, bigint, text, text, text, integer, text, numeric, text)') is null then
    raise exception 'Não achei a salao_registrar_atendimento.';
  end if;
  if to_regprocedure('public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)') is not null
     or exists (select 1 from pg_trigger t where t.tgrelid = 'public.bloqueios'::regclass and t.tgname = 'conferir_abertura_do_fechamento') then
    raise exception 'O 61 já rodou neste banco.';
  end if;
end;
$$;

create function privado.conferir_abertura_do_fechamento()
returns trigger
language plpgsql set search_path = '' as $$
declare
  v_fuso text;
begin
  if old.motivo_para_cliente <> 'ocupado' or current_user <> 'authenticated' then
    return old;
  end if;

  select s.fuso_horario into v_fuso from public.salao s where s.id = old.salao_id;
  v_fuso := coalesce(v_fuso, 'America/Sao_Paulo');

  if ((old.fim - interval '1 microsecond') at time zone v_fuso)::date < (now() at time zone v_fuso)::date - 30 then
    raise exception 'muito_antigo';
  end if;

  return old;
end;
$$;

revoke all on function privado.conferir_abertura_do_fechamento() from public, anon, authenticated, service_role;

create trigger conferir_abertura_do_fechamento
before delete on public.bloqueios
for each row execute function privado.conferir_abertura_do_fechamento();

create function public.salao_registrar_no_fechado(
  p_bloqueio_id bigint,
  p_itens jsonb,
  p_inicio timestamptz,
  p_cliente_id bigint,
  p_nome text,
  p_telefone text,
  p_observacoes text,
  p_duracao_min integer,
  p_status text,
  p_valor numeric default null,
  p_forma_recebida text default null
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_eu bigint := privado.meu_profissional();
  v_salao_id uuid := privado.meu_salao();
  v_bloqueio public.bloqueios;
  v_id bigint;
  v_fim timestamptz;
begin
  if v_eu is null or v_salao_id is null then
    raise exception 'sem_permissao';
  end if;

  select b.* into v_bloqueio
  from public.bloqueios b
  where b.id = p_bloqueio_id
    and b.salao_id = v_salao_id
    and b.motivo_para_cliente = 'ocupado'
    and (privado.sou_dono() or b.profissional_id = v_eu)
  for update;
  if not found then
    raise exception 'nao_encontrado';
  end if;

  if p_inicio is null or p_inicio < v_bloqueio.inicio or p_inicio >= v_bloqueio.fim then
    raise exception 'fora_do_fechamento';
  end if;
  if p_inicio > now() then
    raise exception 'nao_passou';
  end if;

  if p_inicio > v_bloqueio.inicio then
    update public.bloqueios b set fim = p_inicio where b.id = v_bloqueio.id;
  else
    delete from public.bloqueios b where b.id = v_bloqueio.id;
  end if;

  v_id := public.salao_registrar_atendimento(
    p_itens, v_bloqueio.profissional_id, p_inicio, p_cliente_id, p_nome, p_telefone, p_observacoes,
    p_duracao_min, p_status, p_valor, p_forma_recebida
  );

  select a.fim into v_fim from public.agendamentos a where a.id = v_id;
  if v_fim < v_bloqueio.fim then
    insert into public.bloqueios (salao_id, profissional_id, inicio, fim, motivo, motivo_para_cliente)
    values (v_bloqueio.salao_id, v_bloqueio.profissional_id, v_fim, v_bloqueio.fim, v_bloqueio.motivo, v_bloqueio.motivo_para_cliente);
  end if;

  return v_id;
end;
$$;

revoke all on function
  public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)
from public, anon, authenticated, service_role;
grant execute on function
  public.salao_registrar_no_fechado(bigint, jsonb, timestamptz, bigint, text, text, text, integer, text, numeric, text)
to authenticated;

commit;
