import { autorizarPedido } from './assinatura.js'
import { criarAsaas, situacaoDaChave } from './asaas.js'
import { processarCobrancas } from './cobrancas.js'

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
const chaveDasCobrancas = Deno.env.get('COBRANCAS_CHAVE')
const chaveDoAsaas = Deno.env.get('ASAAS_API_KEY')
const ambiente = Deno.env.get('ASAAS_AMBIENTE')

function cabecalhos() {
  const lista = { apikey: chaveDoServidor, 'Content-Type': 'application/json' }
  if (chaveDoServidor.startsWith('eyJ')) lista.Authorization = 'Bearer ' + chaveDoServidor
  return lista
}

async function chamar(funcao, parametros) {
  const resposta = await fetch(enderecoDoBanco + '/rest/v1/rpc/' + funcao, {
    method: 'POST',
    headers: cabecalhos(),
    body: JSON.stringify(parametros),
  })
  if (!resposta.ok) throw new Error('banco_' + resposta.status)
  const texto = await resposta.text()
  return texto ? JSON.parse(texto) : null
}

async function usarNonce(nonce) {
  if (!enderecoDoBanco || !chaveDoServidor) throw new Error('configuracao_incompleta')
  return (await chamar('usar_nonce_dos_lembretes', { p_nonce: nonce })) === true
}

function salaoDoCorpo(bytes) {
  try {
    const corpo = JSON.parse(new TextDecoder().decode(bytes))
    return corpo !== null && typeof corpo.salao === 'string' ? corpo.salao : null
  } catch {
    return null
  }
}

Deno.serve(async (pedido) => {
  if (pedido.method !== 'POST') return new Response(null, { status: 405 })
  const corpo = new Uint8Array(await pedido.arrayBuffer())
  const autorizacao = await autorizarPedido({
    cabecalhos: pedido.headers,
    corpo,
    chave: chaveDasCobrancas,
    agora: Math.floor(Date.now() / 1000),
    usarNonce,
  })
  if (autorizacao === 'erro') return new Response(null, { status: 503 })
  if (autorizacao !== 'ok') return new Response(null, { status: 401 })
  if (!enderecoDoBanco || !chaveDoServidor) return Response.json({ erro: 'configuracao_incompleta' }, { status: 500 })
  const situacao = situacaoDaChave(chaveDoAsaas, ambiente)
  if (situacao === 'sem_chave') return Response.json({ erro: 'sem_chave' })
  if (situacao !== 'ok') return Response.json({ erro: situacao }, { status: 500 })
  try {
    const resumo = await processarCobrancas({
      chamar,
      pedir: criarAsaas({ chave: chaveDoAsaas, ambiente }),
      ambiente,
      salao: salaoDoCorpo(corpo),
      agora: new Date(),
    })
    return Response.json(resumo)
  } catch {
    return Response.json({ erro: 'falha_ao_processar' }, { status: 500 })
  }
})
