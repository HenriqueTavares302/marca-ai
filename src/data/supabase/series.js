import { apenasDigitosDoCelular } from '../../utils/cliente.js'
import { executar } from './executar.js'
import { quemSouEu } from './salao.js'

function lista(valor) {
  return Array.isArray(valor) ? valor : []
}

function resultadoDaSerie(dados) {
  return {
    agendamentoId: dados && dados.agendamento_id ? dados.agendamento_id : null,
    serieId: dados ? dados.serie_id : null,
    criados: lista(dados && dados.criados),
    pulados: lista(dados && dados.pulados),
  }
}

export async function previaDaRepeticao(profissionalId, inicio, duracaoMin, repeticao) {
  const resultado = await executar((c) =>
    c.rpc('previa_da_repeticao', {
      p_profissional_id: profissionalId,
      p_inicio: inicio,
      p_duracao_min: duracaoMin,
      p_repeticao: repeticao,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { datas: lista(resultado.dados) }
}

export async function repetirAgendamento(agendamentoId, repeticao, marcarFora) {
  const resultado = await executar((c) =>
    c.rpc('repetir_agendamento', {
      p_agendamento_id: agendamentoId,
      p_repeticao: repeticao,
      p_marcar_fora: Boolean(marcarFora),
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return resultadoDaSerie(resultado.dados)
}

export async function criarAgendamentoRepetido({
  clienteId,
  nome,
  telefone,
  profissionalId,
  inicio,
  itens,
  duracaoMin,
  observacoes,
  formaPagamento,
  repeticao,
  marcarFora,
}) {
  const eu = await quemSouEu()
  const resultado = await executar((c) =>
    c.rpc('salao_criar_agendamento_repetido', {
      p_itens: itens.map((item) => ({ servico_id: item.servico_id, variacao_id: item.variacao_id })),
      p_profissional_id: eu.papel === 'dono' ? profissionalId : eu.id,
      p_inicio: inicio,
      p_cliente_id: clienteId || null,
      p_nome: clienteId ? null : nome,
      p_telefone: clienteId ? null : apenasDigitosDoCelular(telefone) || null,
      p_observacoes: observacoes || null,
      p_forma_pagamento: formaPagamento === 'pix' ? 'pix' : 'salao',
      p_duracao_min: itens.length === 0 ? duracaoMin : null,
      p_repeticao: repeticao,
      p_marcar_fora: Boolean(marcarFora),
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return resultadoDaSerie(resultado.dados)
}

export async function cancelarEsteEOsProximos(agendamentoId) {
  const resultado = await executar((c) => c.rpc('cancelar_este_e_os_proximos', { p_agendamento_id: agendamentoId }))
  if (resultado.erro) return { erro: resultado.erro }
  return { quantidade: Number(resultado.dados) || 0 }
}

export async function previaDaRemarcacao(agendamentoId, inicio, profissionalId, proximos) {
  const resultado = await executar((c) =>
    c.rpc('previa_da_remarcacao', {
      p_agendamento_id: agendamentoId,
      p_inicio: inicio,
      p_profissional_id: profissionalId,
      p_proximos: Boolean(proximos),
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { lista: lista(resultado.dados) }
}

export async function remarcarNoSalao(agendamentoId, inicio, profissionalId, proximos, marcarFora) {
  const resultado = await executar((c) =>
    c.rpc('salao_remarcar_agendamento', {
      p_agendamento_id: agendamentoId,
      p_inicio: inicio,
      p_profissional_id: profissionalId,
      p_proximos: Boolean(proximos),
      p_marcar_fora: Boolean(marcarFora),
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { movidos: lista(resultado.dados && resultado.dados.movidos), pulados: lista(resultado.dados && resultado.dados.pulados) }
}
