import { formatoDoPagamento, pagamentoParaOBanco } from './asaas.js'

export const tamanhoMaximoDoCorpo = 65536

const formatoDoEvento = /^[A-Za-z0-9_&.:-]{1,120}$/

export const eventosDePagamento = new Set([
  'PAYMENT_CREATED',
  'PAYMENT_UPDATED',
  'PAYMENT_CONFIRMED',
  'PAYMENT_RECEIVED',
  'PAYMENT_OVERDUE',
  'PAYMENT_DELETED',
  'PAYMENT_RESTORED',
  'PAYMENT_REFUNDED',
  'PAYMENT_PARTIALLY_REFUNDED',
  'PAYMENT_REFUND_IN_PROGRESS',
  'PAYMENT_RECEIVED_IN_CASH_UNDONE',
  'PAYMENT_CHARGEBACK_REQUESTED',
  'PAYMENT_CHARGEBACK_DISPUTE',
  'PAYMENT_AWAITING_CHARGEBACK_REVERSAL',
  'PAYMENT_DUNNING_RECEIVED',
  'PAYMENT_BANK_SLIP_CANCELLED',
])

export const eventosDaChave = new Set([
  'ACCESS_TOKEN_CREATED',
  'ACCESS_TOKEN_ENABLED',
  'ACCESS_TOKEN_DISABLED',
  'ACCESS_TOKEN_DELETED',
  'ACCESS_TOKEN_EXPIRING_SOON',
  'ACCESS_TOKEN_EXPIRED',
])

const codificador = new TextEncoder()

async function resumo(texto) {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', codificador.encode(texto)))
}

export async function tokenConfere(recebido, esperado) {
  if (typeof esperado !== 'string' || esperado.length < 32 || esperado.length > 255) return false
  if (typeof recebido !== 'string' || recebido.length === 0 || recebido.length > 255) return false
  const [a, b] = await Promise.all([resumo(recebido), resumo(esperado)])
  let diferenca = 0
  for (let i = 0; i < a.length; i++) diferenca |= a[i] ^ b[i]
  return diferenca === 0
}

export function lerEvento(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.length === 0 || bytes.length > tamanhoMaximoDoCorpo) return null
  try {
    const evento = JSON.parse(new TextDecoder().decode(bytes))
    return evento !== null && typeof evento === 'object' && !Array.isArray(evento) ? evento : null
  } catch {
    return null
  }
}

function erroDoBanco(falha) {
  const codigo = falha && typeof falha.message === 'string' ? falha.message : ''
  return /^banco_4[0-9]{2}$/.test(codigo)
}

async function aoBanco(chamar, funcao, parametros) {
  try {
    const resposta = await chamar(funcao, parametros)
    return { status: 200, corpo: { resultado: resposta?.resultado ?? 'ok' } }
  } catch (falha) {
    if (erroDoBanco(falha)) return { status: 200, corpo: { resultado: 'recusado' } }
    return { status: 500, corpo: { erro: 'banco_indisponivel' } }
  }
}

export async function processarEvento({ evento, chamar, pedir, ambiente, agora }) {
  if (!evento) return { status: 400, corpo: { erro: 'evento_invalido' } }
  const tipo = evento.event
  const idDoEvento = typeof evento.id === 'string' && formatoDoEvento.test(evento.id) ? evento.id : null
  if (eventosDaChave.has(tipo)) {
    if (!idDoEvento) return { status: 200, corpo: { resultado: 'ignorado' } }
    const chave = evento.accessToken !== null && typeof evento.accessToken === 'object' ? evento.accessToken : {}
    return aoBanco(chamar, 'asaas_evento_da_chave', { p_evento: idDoEvento, p_tipo: tipo, p_ambiente: ambiente, p_chave: chave })
  }
  if (!eventosDePagamento.has(tipo)) return { status: 200, corpo: { resultado: 'ignorado' } }
  const doEvento = evento.payment !== null && typeof evento.payment === 'object' ? evento.payment : {}
  const idDoPagamento = doEvento.id
  if (!idDoEvento || typeof idDoPagamento !== 'string' || !formatoDoPagamento.test(idDoPagamento)) {
    return { status: 200, corpo: { resultado: 'ignorado' } }
  }
  let resposta
  try {
    resposta = await pedir('GET', '/payments/' + idDoPagamento)
  } catch {
    return { status: 500, corpo: { erro: 'asaas_sem_resposta' } }
  }
  if (resposta.status === 401) {
    try {
      await chamar('asaas_chave_recusada', { p_ambiente: ambiente })
    } catch {
      resposta = null
    }
    return { status: 500, corpo: { erro: 'chave_recusada' } }
  }
  let pagamento
  if (resposta.status === 404) {
    pagamento = {
      id: idDoPagamento,
      status: 'DELETED',
      deleted: true,
      externalReference: typeof doEvento.externalReference === 'string' ? doEvento.externalReference : null,
      customer: typeof doEvento.customer === 'string' ? doEvento.customer : null,
    }
  } else if (resposta.status !== 200 || resposta.dados?.id !== idDoPagamento) {
    return { status: 500, corpo: { erro: 'asaas_' + resposta.status } }
  } else {
    pagamento = pagamentoParaOBanco(resposta.dados, agora)
  }
  return aoBanco(chamar, 'asaas_aplicar', { p_evento: idDoEvento, p_tipo: tipo, p_ambiente: ambiente, p_pagamento: pagamento })
}
