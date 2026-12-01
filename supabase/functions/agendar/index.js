import { atenderPedido, codigoDoErroDoBanco } from './agendamento.js'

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
const segredoDoTurnstile = Deno.env.get('TURNSTILE_SEGREDO') || ''
const modoTeste = Deno.env.get('TURNSTILE_MODO_TESTE') === 'sim'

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

async function verificar({ token, ip }) {
  try {
    const formulario = new URLSearchParams({ secret: segredoDoTurnstile, response: token })
    if (ip) formulario.set('remoteip', ip)
    const resposta = await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify', {
      method: 'POST',
      body: formulario,
      signal: AbortSignal.timeout(5000),
    })
    if (!resposta.ok) return null
    return await lerJson(resposta)
  } catch {
    return null
  }
}

function responder(status, corpo) {
  return Response.json(corpo, { status, headers: cabecalhosDoNavegador })
}

Deno.serve(async (pedido) => {
  if (pedido.method === 'OPTIONS') return new Response(null, { status: 204, headers: cabecalhosDoNavegador })
  if (pedido.method !== 'POST') return responder(405, { erro: 'pedido_invalido' })
  if (!enderecoDoBanco || !chaveDoServidor) return responder(500, { erro: 'configuracao_incompleta' })

  let corpo = null
  try {
    const texto = await pedido.text()
    if (texto.length > 4000) return responder(400, { erro: 'pedido_invalido' })
    corpo = JSON.parse(texto)
  } catch {
    return responder(400, { erro: 'pedido_invalido' })
  }

  const resultado = await atenderPedido({
    corpo,
    cabecalhos: pedido.headers,
    segredo: segredoDoTurnstile,
    modoTeste,
    verificar,
    chamar,
  })
  return responder(resultado.status, resultado.corpo)
})
