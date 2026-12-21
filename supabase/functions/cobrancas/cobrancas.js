import {
  ErroDoAsaas,
  chamadaDoAsaas,
  codigoDoErro,
  exigirSucesso,
  falhaNaResposta,
  formatoDoCliente,
  formatoDoPagamento,
  horaDoAsaas,
  linkDoAsaas,
  pagamentoParaOBanco,
} from './asaas.js'

const formatoDoUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

export class ChaveRecusada extends Error {}

export const horaDoChamadoDiario = 9

const situacoesAbertas = ['PENDING', 'OVERDUE']

function contarChamadas(pedir, resumo) {
  return async (metodo, caminho, corpo) => {
    resumo.chamadas_ao_asaas++
    const chamada = chamadaDoAsaas(metodo, caminho)
    let resposta
    try {
      resposta = await pedir(metodo, caminho, corpo)
    } catch {
      throw new ErroDoAsaas(chamada + ' sem_resposta')
    }
    if (resposta.status === 401) throw new ChaveRecusada()
    return { ...resposta, chamada }
  }
}

function codigoDaFalha(erro) {
  if (erro instanceof ErroDoAsaas) return erro.codigo
  if (erro && typeof erro.message === 'string' && /^banco_[0-9]{3}$/.test(erro.message)) return erro.message
  return 'erro_inesperado'
}

async function fazerPendencias({ chamar, pedir, ambiente, resumo }) {
  const { pendencias } = await chamar('asaas_pendencias', { p_ambiente: ambiente, p_limite: 50 })
  for (const pendencia of pendencias) {
    const formato = pendencia.tipo === 'apagar_cliente' ? formatoDoCliente : formatoDoPagamento
    const caminho = pendencia.tipo === 'apagar_cliente' ? '/customers/' : '/payments/'
    if (!formato.test(pendencia.asaas_id || '')) {
      await chamar('asaas_pendencia_feita', { p_pendencia: pendencia.id, p_ok: false, p_erro: 'id_invalido' })
      continue
    }
    let erro = null
    try {
      const resposta = await pedir('DELETE', caminho + pendencia.asaas_id)
      if (resposta.status !== 200 && resposta.status !== 404) erro = codigoDoErro(resposta)
    } catch (falha) {
      if (falha instanceof ChaveRecusada) throw falha
      erro = codigoDaFalha(falha)
    }
    await chamar('asaas_pendencia_feita', { p_pendencia: pendencia.id, p_ok: erro === null, p_erro: erro })
    if (erro === null) resumo.pendencias++
  }
}

function dadosDoCliente(cliente) {
  if (typeof cliente.nome !== 'string' || typeof cliente.documento !== 'string') throw new ErroDoAsaas('dados_ausentes')
  return { name: cliente.nome, cpfCnpj: cliente.documento, notificationDisabled: true }
}

async function prepararCliente({ chamar, pedir, ambiente, cliente }) {
  let id = cliente.asaas_cliente
  let atualizar = cliente.atualizar === true
  if (!id) {
    const busca = exigirSucesso(await pedir('GET', '/customers?externalReference=' + cliente.salao))
    const existente = (busca?.data || []).find((c) => c && c.deleted !== true && formatoDoCliente.test(c.id || ''))
    if (existente) {
      id = existente.id
      atualizar = atualizar && typeof cliente.nome === 'string'
    } else {
      const resposta = await pedir('POST', '/customers', { ...dadosDoCliente(cliente), externalReference: cliente.salao })
      const criado = exigirSucesso(resposta)
      if (!formatoDoCliente.test(criado?.id || '')) throw falhaNaResposta(resposta, 'id_fora_do_formato')
      await chamar('asaas_guardar_cliente', { p_salao: cliente.salao, p_ambiente: ambiente, p_cliente: criado.id, p_versao: cliente.versao })
      return criado.id
    }
  }
  if (!formatoDoCliente.test(id)) throw new ErroDoAsaas('cliente_invalido')
  if (atualizar) exigirSucesso(await pedir('PUT', '/customers/' + id, dadosDoCliente(cliente)))
  if (atualizar || id !== cliente.asaas_cliente) {
    await chamar('asaas_guardar_cliente', { p_salao: cliente.salao, p_ambiente: ambiente, p_cliente: id, p_versao: cliente.versao })
  }
  return id
}

async function lerPix(pedir, idDoPagamento) {
  try {
    const resposta = await pedir('GET', '/payments/' + idDoPagamento + '/pixQrCode')
    if (resposta.status !== 200 || typeof resposta.dados?.payload !== 'string') return { pix: null, venceEm: null }
    return { pix: resposta.dados.payload.slice(0, 1000), venceEm: horaDoAsaas(resposta.dados.expirationDate) }
  } catch (falha) {
    if (falha instanceof ChaveRecusada) throw falha
    return { pix: null, venceEm: null }
  }
}

async function lerLinha(pedir, idDoPagamento) {
  try {
    const resposta = await pedir('GET', '/payments/' + idDoPagamento + '/identificationField')
    const linha = resposta.dados?.identificationField
    return resposta.status === 200 && typeof linha === 'string' ? linha.slice(0, 100) : null
  } catch (falha) {
    if (falha instanceof ChaveRecusada) throw falha
    return null
  }
}

function mesmaCobranca(pagamento, cobranca) {
  return Math.round(Number(pagamento.value) * 100) === Math.round(Number(cobranca.valor) * 100)
    && pagamento.dueDate === cobranca.vence_em
}

function escolherExistente(existentes, cobranca) {
  return existentes.find((p) => !situacoesAbertas.includes(p.status))
    || existentes.find((p) => mesmaCobranca(p, cobranca))
    || null
}

async function cancelarNoAsaas(pedir, idDoPagamento) {
  const resposta = await pedir('DELETE', '/payments/' + idDoPagamento)
  if (resposta.status !== 200 && resposta.status !== 404) throw new ErroDoAsaas(codigoDoErro(resposta))
}

async function acharOuCriarPagamento({ pedir, cliente, cobranca }) {
  const busca = exigirSucesso(await pedir('GET', '/payments?externalReference=' + cobranca.cobranca))
  const existentes = (busca?.data || []).filter((p) => p && p.deleted !== true && p.customer === cliente
    && p.externalReference === cobranca.cobranca && formatoDoPagamento.test(p.id || ''))
  const escolhido = escolherExistente(existentes, cobranca)
  for (const sobra of existentes) {
    if (sobra !== escolhido && situacoesAbertas.includes(sobra.status)) await cancelarNoAsaas(pedir, sobra.id)
  }
  if (escolhido) return { pagamento: escolhido, reaproveitada: true }
  const resposta = await pedir('POST', '/payments', {
    customer: cliente,
    billingType: 'BOLETO',
    value: cobranca.valor,
    dueDate: cobranca.vence_em,
    description: cobranca.descricao,
    externalReference: cobranca.cobranca,
    daysAfterDueDateToRegistrationCancellation: 30,
  })
  const pagamento = exigirSucesso(resposta)
  if (!formatoDoPagamento.test(pagamento?.id || '')) throw falhaNaResposta(resposta, 'id_fora_do_formato')
  return { pagamento, reaproveitada: false }
}

async function criarCobranca({ chamar, pedir, ambiente, cobranca }) {
  if (!formatoDoUuid.test(cobranca.cobranca || '') || !formatoDoUuid.test(cobranca.cliente?.salao || '')) {
    throw new ErroDoAsaas('cobranca_invalida')
  }
  const cliente = await prepararCliente({ chamar, pedir, ambiente, cliente: cobranca.cliente })
  const { pagamento, reaproveitada } = await acharOuCriarPagamento({ pedir, cliente, cobranca })
  const { pix, venceEm } = await lerPix(pedir, pagamento.id)
  const linha = await lerLinha(pedir, pagamento.id)
  const resultado = await chamar('asaas_guardar_cobranca', {
    p_cobranca: cobranca.cobranca,
    p_asaas_id: pagamento.id,
    p_cliente: cliente,
    p_pix: pix,
    p_pix_vence_em: venceEm,
    p_boleto_url: linkDoAsaas(pagamento.bankSlipUrl, ambiente),
    p_fatura_url: linkDoAsaas(pagamento.invoiceUrl, ambiente),
    p_linha: linha,
  })
  if (resultado?.resultado === 'apagar') {
    try {
      await pedir('DELETE', '/payments/' + pagamento.id)
    } catch (falha) {
      if (falha instanceof ChaveRecusada) throw falha
    }
    return 'apagada'
  }
  return reaproveitada ? 'reaproveitada' : 'criada'
}

async function gerarCobrancas({ chamar, pedir, ambiente, salao, resumo }) {
  const reserva = await chamar('asaas_reservar_cobrancas', { p_ambiente: ambiente, p_salao: salao, p_limite: 20 })
  resumo.ligada = reserva.ligada === true
  for (const cobranca of reserva.cobrancas || []) {
    try {
      const feito = await criarCobranca({ chamar, pedir, ambiente, cobranca })
      if (feito === 'criada' || feito === 'reaproveitada') resumo.criadas++
      if (feito === 'reaproveitada') resumo.reaproveitadas++
    } catch (falha) {
      if (falha instanceof ChaveRecusada) throw falha
      resumo.falhas++
      await chamar('asaas_falhou', { p_cobranca: cobranca.cobranca, p_erro: codigoDaFalha(falha) })
    }
  }
}

async function conferirUma({ chamar, pedir, ambiente, cobranca, agora }) {
  if (!formatoDoPagamento.test(cobranca.asaas_id || '')) return
  const resposta = await pedir('GET', '/payments/' + cobranca.asaas_id)
  let pagamento
  if (resposta.status === 404) {
    pagamento = { id: cobranca.asaas_id, status: 'DELETED', deleted: true, externalReference: cobranca.cobranca, customer: cobranca.cliente }
  } else {
    pagamento = pagamentoParaOBanco(exigirSucesso(resposta), agora)
  }
  const aplicado = await chamar('asaas_aplicar', {
    p_evento: null,
    p_tipo: 'PAYMENT_CONFERIDO',
    p_ambiente: ambiente,
    p_pagamento: pagamento,
  })
  const continuaAberta = ['pendente', 'vencida'].includes(cobranca.status) && ['PENDING', 'OVERDUE'].includes(pagamento.status)
    && !pagamento.deleted && ['ignorado', 'pendente', 'vencida'].includes(aplicado?.resultado)
  if (!continuaAberta) return
  const { pix, venceEm } = await lerPix(pedir, cobranca.asaas_id)
  if (!pix) return
  await chamar('asaas_guardar_cobranca', {
    p_cobranca: cobranca.cobranca,
    p_asaas_id: cobranca.asaas_id,
    p_cliente: cobranca.cliente,
    p_pix: pix,
    p_pix_vence_em: venceEm,
    p_boleto_url: null,
    p_fatura_url: null,
    p_linha: null,
  })
}

export const cobrancasPorPagina = 50
export const paginasPorRodada = 4

async function conferirCobrancas({ chamar, pedir, ambiente, agora, resumo }) {
  for (let pagina = 0; pagina < paginasPorRodada; pagina++) {
    const { cobrancas } = await chamar('asaas_cobrancas_para_conferir', { p_ambiente: ambiente, p_limite: cobrancasPorPagina })
    for (const cobranca of cobrancas) {
      try {
        await conferirUma({ chamar, pedir, ambiente, cobranca, agora })
        resumo.conferidas++
      } catch (falha) {
        if (falha instanceof ChaveRecusada) throw falha
        resumo.falhas_na_conferencia++
      }
    }
    if (cobrancas.length < cobrancasPorPagina) return
  }
}

export async function processarCobrancas({ chamar, pedir: pedirAoAsaas, ambiente, salao, agora }) {
  const resumo = { ligada: false, pendencias: 0, criadas: 0, reaproveitadas: 0, falhas: 0, conferidas: 0, falhas_na_conferencia: 0, chamadas_ao_asaas: 0 }
  const pedir = contarChamadas(pedirAoAsaas, resumo)
  const soUmSalao = formatoDoUuid.test(salao || '') ? salao : null
  try {
    await fazerPendencias({ chamar, pedir, ambiente, resumo })
    await gerarCobrancas({ chamar, pedir, ambiente, salao: soUmSalao, resumo })
    if (!soUmSalao) await conferirCobrancas({ chamar, pedir, ambiente, agora, resumo })
    if (!soUmSalao && resumo.chamadas_ao_asaas === 0 && agora.getUTCHours() === horaDoChamadoDiario) {
      try {
        exigirSucesso(await pedir('GET', '/customers?limit=1'))
        resumo.chamado_diario = 'ok'
      } catch (falha) {
        if (falha instanceof ChaveRecusada) throw falha
        resumo.chamado_diario = codigoDaFalha(falha)
      }
    }
  } catch (falha) {
    if (!(falha instanceof ChaveRecusada)) throw falha
    await chamar('asaas_chave_recusada', { p_ambiente: ambiente })
    return { ...resumo, erro: 'chave_recusada' }
  }
  return resumo
}
