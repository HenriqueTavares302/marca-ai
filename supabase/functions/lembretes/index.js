import webpush from 'npm:web-push@3.6.7'
import { processarAvisosDaEquipe } from './avisosDaEquipe.js'
import { processarAvisosDosClientes } from './avisosDoCliente.js'
import { processarEsperas } from './espera.js'
import { limparArquivosSoltos, limparFotosDoCorte } from './galeria.js'
import { processarLembretes } from './lembretes.js'
import { autorizarPedido } from './assinatura.js'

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
const chaveDosLembretes = Deno.env.get('LEMBRETES_CHAVE')
const vapidPublica = Deno.env.get('VAPID_CHAVE_PUBLICA')
const vapidPrivada = Deno.env.get('VAPID_CHAVE_PRIVADA')
const enderecoDoApp = 'https://marca-ai-nine.vercel.app'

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
  return resposta.json()
}

async function apagarArquivos(bucket, nomes) {
  const resposta = await fetch(enderecoDoBanco + '/storage/v1/object/' + bucket, {
    method: 'DELETE',
    headers: cabecalhos(),
    body: JSON.stringify({ prefixes: nomes }),
  })
  if (!resposta.ok) throw new Error('arquivos_' + resposta.status)
}

async function avisarEsperas() {
  try {
    return await processarEsperas({ chamar, enviar })
  } catch {
    return { erro: 'falha_na_lista_de_espera' }
  }
}

async function avisarEquipe() {
  try {
    return await processarAvisosDaEquipe({ chamar, enviar })
  } catch {
    return { erro: 'falha_nos_avisos_da_equipe' }
  }
}

async function avisarClientes() {
  try {
    return await processarAvisosDosClientes({ chamar, enviar })
  } catch {
    return { erro: 'falha_nos_avisos_dos_clientes' }
  }
}

function soAvisosDaEquipe(bytes) {
  try {
    if (bytes.length > 100) return false
    const corpo = JSON.parse(new TextDecoder().decode(bytes))
    return corpo !== null && corpo.avisos === true
  } catch {
    return false
  }
}

async function usarNonce(nonce) {
  if (!enderecoDoBanco || !chaveDoServidor) throw new Error('configuracao_incompleta')
  return (await chamar('usar_nonce_dos_lembretes', { p_nonce: nonce })) === true
}

async function limparGaleria() {
  try {
    return await limparArquivosSoltos({ chamar, apagarArquivos })
  } catch {
    return { erro: 'falha_na_galeria' }
  }
}

async function limparCortes() {
  try {
    return await limparFotosDoCorte({ chamar, apagarArquivos })
  } catch {
    return { erro: 'falha_nas_fotos_do_corte' }
  }
}

async function enviar(lembrete, conteudo, validade) {
  try {
    await webpush.sendNotification(
      { endpoint: lembrete.endpoint, keys: { p256dh: lembrete.p256dh, auth: lembrete.auth } },
      conteudo,
      { TTL: validade, urgency: 'high', timeout: 10000 },
    )
    return 'enviado'
  } catch (erro) {
    if (erro && (erro.statusCode === 404 || erro.statusCode === 410)) return 'apagar'
    return 'falhou'
  }
}

Deno.serve(async (pedido) => {
  if (pedido.method !== 'POST') return new Response(null, { status: 405 })
  const corpo = new Uint8Array(await pedido.arrayBuffer())
  const autorizacao = await autorizarPedido({
    cabecalhos: pedido.headers,
    corpo,
    chave: chaveDosLembretes,
    agora: Math.floor(Date.now() / 1000),
    usarNonce,
  })
  if (autorizacao === 'erro') return new Response(null, { status: 503 })
  if (autorizacao !== 'ok') return new Response(null, { status: 401 })
  if (!enderecoDoBanco || !chaveDoServidor || !vapidPublica || !vapidPrivada) {
    return Response.json({ erro: 'configuracao_incompleta' }, { status: 500 })
  }
  try {
    webpush.setVapidDetails(enderecoDoApp, vapidPublica, vapidPrivada)
    if (soAvisosDaEquipe(corpo)) return Response.json({ equipe: await avisarEquipe(), clientes: await avisarClientes() })
    const lembretes = await processarLembretes({ chamar, enviar })
    return Response.json({
      ...lembretes,
      equipe: await avisarEquipe(),
      clientes: await avisarClientes(),
      esperas: await avisarEsperas(),
      galeria: await limparGaleria(),
      cortes: await limparCortes(),
    })
  } catch {
    return Response.json({ erro: 'falha_ao_processar' }, { status: 500 })
  }
})
