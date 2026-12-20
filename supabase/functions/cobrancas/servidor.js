import { autorizarPedido, tamanhoMaximoDoCorpo } from './assinatura.js'
import { criarAsaas, situacaoDaChave } from './asaas.js'
import { processarCobrancas } from './cobrancas.js'

export function configuracaoCompleta({ enderecoDoBanco, chaveDoServidor, chaveDasCobrancas, chaveDoAsaas, ambiente }) {
  return (
    typeof enderecoDoBanco === 'string' &&
    enderecoDoBanco.startsWith('https://') &&
    typeof chaveDoServidor === 'string' &&
    chaveDoServidor.length > 0 &&
    typeof chaveDasCobrancas === 'string' &&
    chaveDasCobrancas.length >= 32 &&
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

function salaoDoCorpo(bytes) {
  try {
    const corpo = JSON.parse(new TextDecoder().decode(bytes))
    return corpo !== null && typeof corpo.salao === 'string' ? corpo.salao : null
  } catch {
    return null
  }
}

export function criarAtendimento(configuracao, { buscar = fetch, relogio = () => new Date() } = {}) {
  const completa = configuracaoCompleta(configuracao)
  const chamar = completa ? criarChamar({ ...configuracao, buscar }) : null
  const pedir = completa ? criarAsaas({ chave: configuracao.chaveDoAsaas, ambiente: configuracao.ambiente, buscar }) : null

  return async function atender(pedido) {
    if (!completa) return new Response(null, { status: 503 })
    if (pedido.method !== 'POST') return new Response(null, { status: 405 })
    if (Number(pedido.headers.get('content-length') || '0') > tamanhoMaximoDoCorpo) return new Response(null, { status: 401 })
    const corpo = new Uint8Array(await pedido.arrayBuffer())
    const autorizacao = await autorizarPedido({
      cabecalhos: pedido.headers,
      corpo,
      chave: configuracao.chaveDasCobrancas,
      agora: Math.floor(relogio().getTime() / 1000),
      usarNonce: async (nonce) => (await chamar('usar_nonce_dos_lembretes', { p_nonce: nonce })) === true,
    })
    if (autorizacao === 'erro') return new Response(null, { status: 503 })
    if (autorizacao !== 'ok') return new Response(null, { status: 401 })
    try {
      const resumo = await processarCobrancas({
        chamar,
        pedir,
        ambiente: configuracao.ambiente,
        salao: salaoDoCorpo(corpo),
        agora: relogio(),
      })
      return Response.json(resumo)
    } catch {
      return Response.json({ erro: 'falha_ao_processar' }, { status: 500 })
    }
  }
}
