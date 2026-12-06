alter table public.clientes
  add column aniversario_dia smallint,
  add column aniversario_mes smallint,
  add constraint aniversario_valido check (
    (aniversario_dia is null) = (aniversario_mes is null)
    and (
      aniversario_mes is null
      or (
        aniversario_mes between 1 and 12
        and aniversario_dia between 1 and case
          when aniversario_mes = 2 then 29
          when aniversario_mes in (4, 6, 9, 11) then 30
          else 31
        end
      )
    )
  );

grant insert (aniversario_dia, aniversario_mes), update (aniversario_dia, aniversario_mes) on public.clientes to authenticated;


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
  delete from public.fotos_da_galeria g where g.cliente_id = p_cliente_id;
  delete from privado.lista_de_espera e
  using public.clientes c
  where c.id = p_cliente_id and e.salao_id = c.salao_id and e.telefone = c.telefone;
  delete from privado.retornos_avisados r
  using public.agendamentos a
  where a.id = r.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.pedidos_de_avaliacao p
  using public.agendamentos a
  where a.id = p.agendamento_id and a.cliente_id = p_cliente_id;
  delete from privado.codigos_da_conta k
  using public.agendamentos a
  where a.id = k.agendamento_id and a.cliente_id = p_cliente_id;
  update public.avaliacoes v set comentario = null, atualizado_em = now()
  from public.agendamentos a
  where a.id = v.agendamento_id and a.cliente_id = p_cliente_id and v.comentario is not null;

  if exists (select 1 from public.agendamentos a where a.cliente_id = p_cliente_id) then
    update public.clientes c
    set nome = 'Cliente removido', telefone = null, email = null, observacoes = null, user_id = null,
        sem_retorno_em = null, aniversario_dia = null, aniversario_mes = null,
        removido_em = coalesce(c.removido_em, now())
    where c.id = p_cliente_id;
    return 'anonimizado';
  end if;

  delete from public.clientes c where c.id = p_cliente_id;
  return 'apagado';
end;
$$;
