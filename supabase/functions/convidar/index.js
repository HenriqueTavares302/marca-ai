import { atenderPedido, codigoDoErroDoBanco, codigoDoErroDoConvite } from './convites.js'

function chaveSecreta() {
  try {
    const chaves = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}')
    if (typeof chaves.default === 'string' && chaves.default) return chaves.default
  } catch {
    return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
}

const enderecoDoBanco = Deno.env.get('SUPABASE_URL')
const chaveDoServidor = chaveSecreta()

const cabecalhosDoNavegador = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

function cabecalhos() {
  const lista = { apikey: chaveDoServidor, 'Content-Type': 'application/json' }
  if (chaveDoServidor.startsWith('eyJ')) lista.Authorization = 'Bearer ' + chaveDoServidor
  return lista
}

async function lerJson(resposta) {
  try {
    return await resposta.json()
  } catch {
    return null
  }
}

async function chamar(funcao, parametros) {
  const resposta = await fetch(enderecoDoBanco + '/rest/v1/rpc/' + funcao, {
    method: 'POST',
    headers: cabecalhos(),
    body: JSON.stringify(parametros),
  })
  const corpo = await lerJson(resposta)
  if (!resposta.ok) return { erro: codigoDoErroDoBanco(corpo) }
  return { dados: corpo }
}

const auth = {
  async usuarioDoToken(token) {
    const resposta = await fetch(enderecoDoBanco + '/auth/v1/user', {
      headers: { apikey: chaveDoServidor, Authorization: 'Bearer ' + token },
    })
    if (!resposta.ok) return null
    return lerJson(resposta)
  },
  async convidar(email, dados) {
    const resposta = await fetch(enderecoDoBanco + '/auth/v1/invite', {
      method: 'POST',
      headers: cabecalhos(),
      body: JSON.stringify({ email, data: dados }),
    })
    const corpo = await lerJson(resposta)
    if (!resposta.ok) return { erro: codigoDoErroDoConvite(resposta.status, corpo) }
    if (!corpo || typeof corpo.id !== 'string') return { erro: 'falha_no_envio' }
    return { conta: corpo.id }
  },
  async apagarConta(id) {
    const resposta = await fetch(enderecoDoBanco + '/auth/v1/admin/users/' + encodeURIComponent(id), {
      method: 'DELETE',
      headers: cabecalhos(),
    })
    return resposta.ok || resposta.status === 404
  },
}

function responder(status, corpo) {
  return Response.json(corpo, { status, headers: cabecalhosDoNavegador })
}

Deno.serve(async (pedido) => {
  if (pedido.method === 'OPTIONS') return new Response(null, { status: 204, headers: cabecalhosDoNavegador })
  if (pedido.method !== 'POST') return responder(405, { erro: 'pedido_invalido' })
  if (!enderecoDoBanco || !chaveDoServidor) return responder(500, { erro: 'configuracao_incompleta' })

  const token = (pedido.headers.get('authorization') || '').replace(/^Bearer\s+/i, '')
  let corpo = null
  try {
    const texto = await pedido.text()
    if (texto.length > 2000) return responder(400, { erro: 'pedido_invalido' })
    corpo = JSON.parse(texto)
  } catch {
    return responder(400, { erro: 'pedido_invalido' })
  }

  const resultado = await atenderPedido({ token, corpo, chamar, auth })
  return responder(resultado.status, resultado.corpo)
})
