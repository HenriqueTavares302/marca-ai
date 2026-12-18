import { dadosDoApp, manifestDoSalao, slugDeApp, textoDoManifest } from './appsDosSaloes.js'

export const esperaDoBanco = 3000

const cabecalhosDoManifest = {
  'Content-Type': 'application/manifest+json',
  'Cache-Control': 'no-cache',
  'Vercel-CDN-Cache-Control': 'max-age=300, stale-while-revalidate=86400, stale-if-error=604800',
}

const cabecalhosDoNaoEncontrado = {
  'Content-Type': 'text/plain; charset=utf-8',
  'Cache-Control': 'no-cache',
  'Vercel-CDN-Cache-Control': 'max-age=60',
}

const cabecalhosDoIndisponivel = {
  'Content-Type': 'text/plain; charset=utf-8',
  'Cache-Control': 'no-store',
  'Vercel-CDN-Cache-Control': 'no-store',
}

function responder(status, corpo, cabecalhos, metodo) {
  return new Response(metodo === 'HEAD' ? null : corpo, { status, headers: cabecalhos })
}

export function slugDoPedido(endereco) {
  const busca = new URL(endereco).searchParams
  const chaves = new Set(busca.keys())
  if (chaves.size !== 1 || !chaves.has('slug')) return null
  const valores = new Set(busca.getAll('slug'))
  if (valores.size !== 1) return null
  const [slug] = valores
  return slugDeApp(slug) ? slug : null
}

async function lerDoBanco(slug, { url, chave, buscar }) {
  const resposta = await buscar(url.replace(/\/+$/, '') + '/rest/v1/rpc/app_do_salao', {
    method: 'POST',
    headers: { apikey: chave, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ p_slug: slug }),
    signal: AbortSignal.timeout(esperaDoBanco),
  })
  if (!resposta.ok) throw new Error('banco_' + resposta.status)
  return resposta.json()
}

export async function responderManifest(pedido, { url, chave, buscar = fetch }) {
  const metodo = pedido.method
  if (metodo !== 'GET' && metodo !== 'HEAD') {
    return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD', 'Cache-Control': 'no-store' } })
  }
  const slug = slugDoPedido(pedido.url)
  if (!slug) return responder(404, 'Não encontrado', cabecalhosDoNaoEncontrado, metodo)
  if (!url || !chave || !/^(https:\/\/|http:\/\/(localhost|127\.0\.0\.1)(:\d+)?(\/|$))/.test(url)) return responder(503, 'Indisponível', cabecalhosDoIndisponivel, metodo)
  let dados
  try {
    dados = await lerDoBanco(slug, { url, chave, buscar })
  } catch {
    return responder(503, 'Indisponível', cabecalhosDoIndisponivel, metodo)
  }
  if (dados === null) return responder(404, 'Não encontrado', cabecalhosDoNaoEncontrado, metodo)
  const app = dadosDoApp(slug, dados)
  if (!app) return responder(503, 'Indisponível', cabecalhosDoIndisponivel, metodo)
  return responder(200, textoDoManifest(manifestDoSalao(app)), cabecalhosDoManifest, metodo)
}
