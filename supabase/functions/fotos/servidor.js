import { atenderPedido, lerCorpo } from './fotos.js'

const cabecalhosDaResposta = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'no-store',
}

export function criarAtendimento({ enderecoDoBanco, chaveDoServidor, buscar = fetch }) {
  function cabecalhos() {
    const lista = { apikey: chaveDoServidor, 'Content-Type': 'application/json' }
    if (chaveDoServidor.startsWith('eyJ')) lista.Authorization = 'Bearer ' + chaveDoServidor
    return lista
  }

  async function enviar(caminho, corpo) {
    const resposta = await buscar(enderecoDoBanco + caminho, {
      method: 'POST',
      headers: cabecalhos(),
      body: JSON.stringify(corpo),
    })
    if (!resposta.ok) throw new Error('falha_' + resposta.status)
    return resposta.json()
  }

  const chamar = (funcao, parametros) => enviar('/rest/v1/rpc/' + funcao, parametros)

  async function assinar(caminhos, validade) {
    const lista = await enviar('/storage/v1/object/sign/cortes', { expiresIn: validade, paths: caminhos })
    return lista.map((item) => ({
      ...item,
      signedURL: item.signedURL ? enderecoDoBanco + '/storage/v1' + item.signedURL : null,
    }))
  }

  const responder = (status, corpo) => Response.json(corpo, { status, headers: cabecalhosDaResposta })

  return async function atender(pedido) {
    if (pedido.method === 'OPTIONS') return new Response(null, { status: 204, headers: cabecalhosDaResposta })
    if (pedido.method !== 'POST') return responder(405, { erro: 'pedido_invalido' })
    if (!enderecoDoBanco || !chaveDoServidor) return responder(500, { erro: 'configuracao_incompleta' })
    let texto = null
    try {
      texto = await lerCorpo(pedido)
    } catch {
      return responder(400, { erro: 'pedido_invalido' })
    }
    const resultado = await atenderPedido({ texto, chamar, assinar })
    return responder(resultado.status, resultado.corpo)
  }
}
