import { criarAsaas, situacaoDaChave } from './asaas.js'
import { lerEvento, processarEvento, tamanhoMaximoDoCorpo, tokenConfere } from './webhook.js'

export function configuracaoCompleta({ enderecoDoBanco, chaveDoServidor, tokenDoWebhook, chaveDoAsaas, ambiente }) {
  return (
    typeof enderecoDoBanco === 'string' &&
    enderecoDoBanco.startsWith('https://') &&
    typeof chaveDoServidor === 'string' &&
    chaveDoServidor.length > 0 &&
    typeof tokenDoWebhook === 'string' &&
    tokenDoWebhook.length >= 32 &&
    tokenDoWebhook.length <= 255 &&
    situacaoDaChave(chaveDoAsaas, ambiente) === 'ok'
  )
}

export function criarChamar({ enderecoDoBanco, chaveDoServidor, buscar = fetch }) {
  const cabecalhos = { apikey: chaveDoServidor, 'Content-Type': 'application/json' }
  if (chaveDoServidor.startsWith('eyJ')) cabecalhos.Authorization = 'Bearer ' + chaveDoServidor
  return async function chamar(funcao, parametros) {
    const resposta = await buscar(enderecoDoBanco + '/rest/v1/rpc/' + funcao, {
      method: 'POST',
      headers: cabecalhos,
      body: JSON.stringify(parametros),
    })
    if (!resposta.ok) throw new Error('banco_' + resposta.status)
    const texto = await resposta.text()
    return texto ? JSON.parse(texto) : null
  }
}

async function lerCorpo(pedido) {
  if (Number(pedido.headers.get('content-length') || '0') > tamanhoMaximoDoCorpo) return null
  const bytes = new Uint8Array(await pedido.arrayBuffer())
  return bytes.length > tamanhoMaximoDoCorpo ? null : bytes
}

export function criarAtendimento(configuracao, { buscar = fetch, relogio = () => new Date() } = {}) {
  const completa = configuracaoCompleta(configuracao)
  const chamar = completa ? criarChamar({ ...configuracao, buscar }) : null
  const pedir = completa ? criarAsaas({ chave: configuracao.chaveDoAsaas, ambiente: configuracao.ambiente, buscar }) : null

  return async function atender(pedido) {
    if (!completa) return new Response(null, { status: 503 })
    if (pedido.method !== 'POST') return new Response(null, { status: 405 })
    if (!(await tokenConfere(pedido.headers.get('asaas-access-token'), configuracao.tokenDoWebhook))) {
      return new Response(null, { status: 401 })
    }
    const bytes = await lerCorpo(pedido)
    if (!bytes) return new Response(null, { status: 413 })
    const resposta = await processarEvento({
      evento: lerEvento(bytes),
      chamar,
      pedir,
      ambiente: configuracao.ambiente,
      agora: relogio(),
    })
    return Response.json(resposta.corpo, { status: resposta.status })
  }
}
