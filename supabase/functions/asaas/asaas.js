export const enderecosDoAsaas = {
  sandbox: 'https://api-sandbox.asaas.com/v3',
  producao: 'https://api.asaas.com/v3',
}

const prefixosDaChave = {
  sandbox: '$aact_hmlg_',
  producao: '$aact_prod_',
}

export const formatoDoPagamento = /^pay_[A-Za-z0-9]{1,40}$/
export const formatoDoCliente = /^cus_[A-Za-z0-9]{1,40}$/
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

export function criarAsaas({ chave, ambiente, buscar = fetch, prazo = 15000 }) {
  const base = enderecosDoAsaas[ambiente]
  return async function pedir(metodo, caminho, corpo) {
    let resposta
    try {
      resposta = await buscar(base + caminho, {
        method: metodo,
        headers: { access_token: chave, 'User-Agent': 'marca-ai', 'Content-Type': 'application/json' },
        body: corpo === undefined ? undefined : JSON.stringify(corpo),
        signal: AbortSignal.timeout(prazo),
      })
    } catch {
      throw new ErroDoAsaas('asaas_sem_resposta')
    }
    let dados = null
    try {
      dados = await resposta.json()
    } catch {
      dados = null
    }
    return { status: resposta.status, dados }
  }
}

export function codigoDoErro(resposta) {
  const codigo = resposta?.dados?.errors?.[0]?.code
  const limpo = typeof codigo === 'string' ? codigo.replace(/[^A-Za-z0-9_]/g, '').slice(0, 60) : ''
  return 'asaas_' + resposta.status + (limpo ? ':' + limpo : '')
}

export function exigirSucesso(resposta) {
  if (resposta.status !== 200) throw new ErroDoAsaas(codigoDoErro(resposta))
  return resposta.dados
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
