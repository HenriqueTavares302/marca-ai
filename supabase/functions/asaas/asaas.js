export const enderecosDoAsaas = {
  sandbox: 'https://api-sandbox.asaas.com/v3',
  producao: 'https://api.asaas.com/v3',
}

const prefixosDaChave = {
  sandbox: '$aact_hmlg_',
  producao: '$aact_prod_',
}

export const formatoDoPagamento = /^pay_[A-Za-z0-9_-]{1,60}$/
export const formatoDoCliente = /^cus_[A-Za-z0-9_-]{1,60}$/
const formatoDoLink = /^https:\/\/[a-z0-9.-]+\/[A-Za-z0-9/_.?=&-]*$/
const dominiosDosLinks = {
  sandbox: ['sandbox.asaas.com'],
  producao: ['www.asaas.com', 'asaas.com'],
}
const formatoDoDia = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/
const formatoDaHoraDoAsaas = /^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$/

export class ErroDoAsaas extends Error {
  constructor(codigo) {
    super(codigo)
    this.codigo = codigo
  }
}

export function situacaoDaChave(chave, ambiente) {
  if (!Object.hasOwn(enderecosDoAsaas, ambiente || '')) return 'ambiente_invalido'
  if (typeof chave !== 'string' || chave === '') return 'sem_chave'
  if (!chave.startsWith(prefixosDaChave[ambiente])) return 'chave_de_outro_ambiente'
  if (chave.length <= prefixosDaChave[ambiente].length) return 'sem_chave'
  return 'ok'
}

export function criarAsaas({ chave, ambiente, buscar = fetch, prazoDoPedido = 15000, prazoDoCorpo = 10000 }) {
  const base = enderecosDoAsaas[ambiente]
  return async function pedir(metodo, caminho, corpo) {
    const controle = new AbortController()
    let relogio = setTimeout(() => controle.abort(), prazoDoPedido)
    let resposta
    try {
      resposta = await buscar(base + caminho, {
        method: metodo,
        headers: { access_token: chave, 'User-Agent': 'marca-ai', 'Content-Type': 'application/json' },
        body: corpo === undefined ? undefined : JSON.stringify(corpo),
        signal: controle.signal,
      })
    } catch {
      clearTimeout(relogio)
      throw new ErroDoAsaas('sem_resposta')
    }
    clearTimeout(relogio)
    relogio = setTimeout(() => controle.abort(), prazoDoCorpo)
    let texto = null
    try {
      texto = await resposta.text()
    } catch {
      texto = null
    } finally {
      clearTimeout(relogio)
    }
    if (texto === null) return { status: resposta.status, dados: null, problema: 'sem_corpo' }
    try {
      return { status: resposta.status, dados: JSON.parse(texto), problema: null }
    } catch {
      return { status: resposta.status, dados: null, problema: 'corpo_invalido' }
    }
  }
}

export function chamadaDoAsaas(metodo, caminho) {
  const semConsulta = String(caminho || '').split('?')[0]
  const partes = semConsulta.split('/').map((parte) => (/^(pay|cus)_/.test(parte) ? ':id' : parte.replace(/[^A-Za-z0-9]/g, '')))
  return String(metodo || '').replace(/[^A-Z]/g, '') + ' ' + partes.join('/')
}

function lugarDoErro(resposta) {
  return (resposta?.chamada || 'asaas') + ' ' + resposta?.status
}

export function codigoDoErro(resposta) {
  const codigo = resposta?.dados?.errors?.[0]?.code
  const limpo = typeof codigo === 'string' ? codigo.replace(/[^A-Za-z0-9_]/g, '').slice(0, 60) : ''
  return lugarDoErro(resposta) + ' ' + (limpo || 'erro')
}

export function falhaNaResposta(resposta, motivo) {
  return new ErroDoAsaas(lugarDoErro(resposta) + ' ' + motivo)
}

export function exigirSucesso(resposta) {
  if (resposta.status !== 200) throw new ErroDoAsaas(codigoDoErro(resposta))
  if (resposta.problema) throw falhaNaResposta(resposta, resposta.problema)
  return resposta.dados
}

export function linkDoAsaas(texto, ambiente) {
  if (!Object.hasOwn(dominiosDosLinks, ambiente || '')) return null
  if (typeof texto !== 'string' || texto.length > 300 || !formatoDoLink.test(texto)) return null
  let endereco
  try {
    endereco = new URL(texto)
  } catch {
    return null
  }
  if (endereco.protocol !== 'https:' || endereco.port !== '' || endereco.username !== '' || endereco.password !== '') return null
  return dominiosDosLinks[ambiente].includes(endereco.hostname) ? texto : null
}

export function formaDoPagamento(pagamento) {
  return pagamento.billingType === 'PIX' || pagamento.pixTransaction ? 'pix' : 'boleto'
}

export function hojeEmBrasilia(agora) {
  return new Date(agora.getTime() - 3 * 60 * 60 * 1000).toISOString().slice(0, 10)
}

function diaOuNada(texto) {
  return typeof texto === 'string' && formatoDoDia.test(texto) ? texto : null
}

export function pagamentoParaOBanco(pagamento, agora) {
  return {
    id: pagamento.id,
    status: pagamento.status,
    value: pagamento.value,
    externalReference: pagamento.externalReference ?? null,
    customer: pagamento.customer ?? null,
    deleted: pagamento.deleted === true,
    forma: formaDoPagamento(pagamento),
    paymentDate: diaOuNada(pagamento.paymentDate) || diaOuNada(pagamento.clientPaymentDate)
      || diaOuNada(pagamento.confirmedDate) || hojeEmBrasilia(agora),
  }
}

export function horaDoAsaas(texto) {
  if (typeof texto !== 'string' || !formatoDaHoraDoAsaas.test(texto)) return null
  return texto.replace(' ', 'T') + '-03:00'
}
