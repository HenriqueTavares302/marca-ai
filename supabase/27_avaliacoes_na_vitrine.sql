alter table public.salao add column mostrar_avaliacoes boolean not null default false;

grant update (mostrar_avaliacoes) on public.salao to authenticated;


create function privado.minimo_de_avaliacoes() returns integer
language sql immutable set search_path = '' as $$
  select 5
$$;


create function privado.contar_avaliacoes_da_vitrine(p_salao_id uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('total', count(*), 'soma', coalesce(sum(v.nota), 0))
  from public.avaliacoes v
  join public.profissionais p on p.salao_id = v.salao_id and p.id = v.profissional_id
  where v.salao_id = p_salao_id
    and p.ativo
    and v.atendimento_em >= now() - interval '12 months'
$$;


create function public.avaliacoes_para_a_vitrine() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao_id uuid := privado.meu_salao();
begin
  if v_salao_id is null or not privado.sou_dono() then
    raise exception 'sem_permissao';
  end if;
  return privado.contar_avaliacoes_da_vitrine(v_salao_id) || jsonb_build_object('minimo', privado.minimo_de_avaliacoes());
end;
$$;

revoke all on function public.avaliacoes_para_a_vitrine() from public, anon, authenticated, service_role;
grant execute on function public.avaliacoes_para_a_vitrine() to authenticated;


create or replace function public.vitrine(p_slug text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_salao public.salao;
  v_hoje date;
  v_avaliacoes jsonb;
begin
  select s.* into v_salao from public.salao s where s.slug = p_slug;
  if not found then
    raise exception 'salao_nao_encontrado';
  end if;
  v_hoje := (now() at time zone v_salao.fuso_horario)::date;
  if v_salao.mostrar_avaliacoes then
    v_avaliacoes := privado.contar_avaliacoes_da_vitrine(v_salao.id);
    if (v_avaliacoes ->> 'total')::integer < privado.minimo_de_avaliacoes() then
      v_avaliacoes := null;
    end if;
  end if;

  return jsonb_build_object(
    'salao', jsonb_build_object(
      'id', v_salao.id,
      'nome', v_salao.nome,
      'descricao', v_salao.descricao,
      'foto_capa_url', v_salao.foto_capa_url,
      'endereco', v_salao.endereco,
      'telefone', v_salao.telefone,
      'whatsapp', v_salao.whatsapp,
      'intervalo_minutos', v_salao.intervalo_minutos,
      'antecedencia_minima_minutos', v_salao.antecedencia_minima_minutos,
      'cancelamento_minimo_minutos', v_salao.cancelamento_minimo_minutos,
      'pix_ativo', v_salao.pix_ativo,
      'pix_cobranca', case when v_salao.pix_ativo then v_salao.pix_cobranca end,
      'pix_sinal', case when v_salao.pix_ativo then v_salao.pix_sinal end,
      'fuso_horario', v_salao.fuso_horario
    ),
    'profissionais', (
      select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nome', p.nome, 'foto_url', p.foto_url) order by p.id), '[]'::jsonb)
      from public.profissionais p
      where p.salao_id = v_salao.id and p.ativo
    ),
    'categorias', (
      select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'nome', c.nome, 'ordem', c.ordem) order by c.ordem, c.id), '[]'::jsonb)
      from public.categorias c
      where c.salao_id = v_salao.id
    ),
    'servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', s.id, 'categoria_id', s.categoria_id, 'nome', s.nome, 'descricao', s.descricao,
        'foto_url', s.foto_url, 'duracao_min', s.duracao_min, 'preco', s.preco,
        'tipo_preco', s.tipo_preco, 'ordem', s.ordem
      ) order by s.ordem, s.id), '[]'::jsonb)
      from public.servicos s
      where s.salao_id = v_salao.id and s.ativo
    ),
    'variacoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', v.id, 'servico_id', v.servico_id, 'nome', v.nome, 'preco', v.preco,
        'duracao_min', v.duracao_min, 'ordem', v.ordem
      ) order by v.servico_id, v.ordem, v.id), '[]'::jsonb)
      from public.servico_variacoes v
      join public.servicos s on s.id = v.servico_id
      where v.salao_id = v_salao.id and v.ativa and s.ativo
    ),
    'profissional_servicos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', ps.profissional_id, 'servico_id', ps.servico_id, 'preco', ps.preco
      ) order by ps.profissional_id, ps.servico_id), '[]'::jsonb)
      from public.profissional_servicos ps
      join public.profissionais p on p.id = ps.profissional_id
      join public.servicos s on s.id = ps.servico_id
      where ps.salao_id = v_salao.id and p.ativo and s.ativo
    ),
    'profissional_variacoes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', pv.profissional_id, 'variacao_id', pv.variacao_id, 'preco', pv.preco
      ) order by pv.profissional_id, pv.variacao_id), '[]'::jsonb)
      from public.profissional_variacoes pv
      join public.profissionais p on p.id = pv.profissional_id
      join public.servico_variacoes v on v.id = pv.variacao_id
      join public.servicos s on s.id = v.servico_id
      where pv.salao_id = v_salao.id and p.ativo and v.ativa and s.ativo
    ),
    'horarios_trabalho', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', h.profissional_id, 'dia_semana', h.dia_semana, 'inicio', h.inicio, 'fim', h.fim
      ) order by h.profissional_id, h.dia_semana, h.inicio), '[]'::jsonb)
      from public.horarios_trabalho h
      join public.profissionais p on p.id = h.profissional_id
      where h.salao_id = v_salao.id and p.ativo
    ),
    'horarios_especiais', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'profissional_id', e.profissional_id, 'data', e.data, 'inicio', e.inicio, 'fim', e.fim
      ) order by e.data, e.profissional_id, e.inicio), '[]'::jsonb)
      from public.horarios_especiais e
      join public.profissionais p on p.id = e.profissional_id
      where e.salao_id = v_salao.id and p.ativo
        and e.data between v_hoje and v_hoje + 90
    ),
    'avaliacoes', v_avaliacoes,
    'mais_pedidos', (
      select coalesce(jsonb_agg(x.id order by x.posicao), '[]'::jsonb)
      from (
        select s.id, row_number() over (order by coalesce(c.vezes, 0) desc, s.ordem, s.id) as posicao
        from public.servicos s
        left join (
          select i.servico_id, count(*) as vezes
          from public.agendamento_servicos i
          join public.agendamentos a on a.salao_id = i.salao_id and a.id = i.agendamento_id
          where i.salao_id = v_salao.id
            and a.status <> 'cancelado'
            and a.inicio >= now() - interval '90 days'
          group by i.servico_id
        ) c on c.servico_id = s.id
        where s.salao_id = v_salao.id and s.ativo
        order by posicao
        limit 4
      ) x
    )
  );
end;
$$;
