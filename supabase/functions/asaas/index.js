import { criarAsaas, situacaoDaChave } from './asaas.js'
import { lerEvento, processarEvento, tamanhoMaximoDoCorpo, tokenConfere } from './webhook.js'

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
const tokenDoWebhook = Deno.env.get('ASAAS_WEBHOOK_TOKEN')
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

async function lerCorpo(pedido) {
  const tamanho = Number(pedido.headers.get('content-length') || '0')
  if (tamanho > tamanhoMaximoDoCorpo) return null
  const bytes = new Uint8Array(await pedido.arrayBuffer())
  return bytes.length > tamanhoMaximoDoCorpo ? null : bytes
}

Deno.serve(async (pedido) => {
  if (pedido.method !== 'POST') return new Response(null, { status: 405 })
  if (!(await tokenConfere(pedido.headers.get('asaas-access-token'), tokenDoWebhook))) {
    return new Response(null, { status: 401 })
  }
  if (!enderecoDoBanco || !chaveDoServidor || situacaoDaChave(chaveDoAsaas, ambiente) !== 'ok') {
    return Response.json({ erro: 'configuracao_incompleta' }, { status: 500 })
  }
  const bytes = await lerCorpo(pedido)
  if (!bytes) return new Response(null, { status: 413 })
  const resposta = await processarEvento({
    evento: lerEvento(bytes),
    chamar,
    pedir: criarAsaas({ chave: chaveDoAsaas, ambiente }),
    ambiente,
    agora: new Date(),
  })
  return Response.json(resposta.corpo, { status: resposta.status })
})
