import { test } from 'node:test'
import assert from 'node:assert/strict'
import { manifestDoSalao, textoDoManifest } from './appsDosSaloes.js'
import { responderManifest, slugDoPedido } from './respostaDoManifest.js'

const url = 'https://exemplo.supabase.co'
const chave = 'sb_publishable_exemplo'

function pedido(busca, metodo = 'GET') {
  return new Request('https://exemplo.com/api/manifest-do-salao' + busca, { method: metodo })
}

function bancoQueResponde(corpo, status = 200) {
  const chamadas = []
  const buscar = async (endereco, opcoes) => {
    chamadas.push({ endereco, opcoes })
    return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } })
  }
  return { buscar, chamadas }
}

test('slug do pedido: só a chave slug, um valor só e no formato de link', () => {
  assert.equal(slugDoPedido('https://exemplo.com/x?slug=barbearia-exemplo'), 'barbearia-exemplo')
  assert.equal(slugDoPedido('https://exemplo.com/x?slug=barbearia-exemplo&slug=barbearia-exemplo'), 'barbearia-exemplo')
  for (const busca of ['', '?slug=', '?slug=Barbearia', '?slug=admin', '?slug=salao-exemplo', '?slug=a%2Fb', '?slug=barbearia-exemplo&x=1',
    '?slug=barbearia-exemplo&slug=outro-exemplo', '?outro=barbearia-exemplo', '?slug=..%2Fbarbearia']) {
    assert.equal(slugDoPedido('https://exemplo.com/x' + busca), null, busca)
  }
})

test('salão que existe: 200 com o manifest e o cache da Vercel', async () => {
  const banco = bancoQueResponde({ nome: 'Barbearia Exemplo', nome_curto: 'Barbearia' })
  const resposta = await responderManifest(pedido('?slug=barbearia-exemplo'), { url: url + '/', chave, buscar: banco.buscar })
  assert.equal(resposta.status, 200)
  assert.equal(resposta.headers.get('content-type'), 'application/manifest+json')
  assert.equal(resposta.headers.get('cache-control'), 'no-cache')
  assert.equal(resposta.headers.get('vercel-cdn-cache-control'), 'max-age=300, stale-while-revalidate=86400, stale-if-error=604800')
  assert.equal(await resposta.text(), textoDoManifest(manifestDoSalao({ slug: 'barbearia-exemplo', nome: 'Barbearia Exemplo', nomeCurto: 'Barbearia' })))
  assert.equal(banco.chamadas.length, 1)
  const [{ endereco, opcoes }] = banco.chamadas
  assert.equal(endereco, 'https://exemplo.supabase.co/rest/v1/rpc/app_do_salao')
  assert.equal(opcoes.method, 'POST')
  assert.equal(opcoes.headers.apikey, chave)
  assert.equal(opcoes.headers.Authorization, undefined)
  assert.deepEqual(JSON.parse(opcoes.body), { p_slug: 'barbearia-exemplo' })
  assert.ok(opcoes.signal instanceof AbortSignal)
})

test('HEAD responde igual, sem corpo', async () => {
  const banco = bancoQueResponde({ nome: 'Barbearia Exemplo', nome_curto: 'Barbearia' })
  const resposta = await responderManifest(pedido('?slug=barbearia-exemplo', 'HEAD'), { url, chave, buscar: banco.buscar })
  assert.equal(resposta.status, 200)
  assert.equal(await resposta.text(), '')
})

test('link inválido: 404 sem chamar o banco', async () => {
  const banco = bancoQueResponde(null)
  for (const busca of ['', '?slug=admin', '?slug=salao-exemplo', '?slug=barbearia-exemplo&v=2', '?slug=Barbearia']) {
    const resposta = await responderManifest(pedido(busca), { url, chave, buscar: banco.buscar })
    assert.equal(resposta.status, 404, busca)
    assert.equal(resposta.headers.get('vercel-cdn-cache-control'), 'max-age=60')
  }
  assert.equal(banco.chamadas.length, 0)
})

test('salão que não existe: 404 com 60 s de cache', async () => {
  const banco = bancoQueResponde(null)
  const resposta = await responderManifest(pedido('?slug=nao-existe-exemplo'), { url, chave, buscar: banco.buscar })
  assert.equal(resposta.status, 404)
  assert.equal(resposta.headers.get('vercel-cdn-cache-control'), 'max-age=60')
  assert.equal(banco.chamadas.length, 1)
})

test('banco fora do ar, lento, com erro ou resposta estranha: 503 sem cache', async () => {
  const casos = [
    async () => {
      throw new Error('rede')
    },
    async () => {
      throw new DOMException('tempo', 'TimeoutError')
    },
    bancoQueResponde({ message: 'erro' }, 500).buscar,
    bancoQueResponde({ message: 'pausado' }, 503).buscar,
    bancoQueResponde({ nome: 'Barbearia Exemplo', nome_curto: 'Nome curto demais' }).buscar,
    bancoQueResponde([]).buscar,
    async () => new Response('não é json', { status: 200 }),
  ]
  for (const buscar of casos) {
    const resposta = await responderManifest(pedido('?slug=barbearia-exemplo'), { url, chave, buscar })
    assert.equal(resposta.status, 503)
    assert.equal(resposta.headers.get('cache-control'), 'no-store')
    assert.equal(resposta.headers.get('vercel-cdn-cache-control'), 'no-store')
  }
})

test('sem configuração do banco: 503 sem chamar nada', async () => {
  const banco = bancoQueResponde({ nome: 'Barbearia Exemplo', nome_curto: 'Barbearia' })
  for (const configuracao of [{ url: '', chave }, { url, chave: '' }, { url: 'http://exemplo.com', chave }, { url: 'javascript:alert(1)', chave }]) {
    const resposta = await responderManifest(pedido('?slug=barbearia-exemplo'), { ...configuracao, buscar: banco.buscar })
    assert.equal(resposta.status, 503)
  }
  assert.equal(banco.chamadas.length, 0)
})

test('o banco local do desenvolvimento vale em http', async () => {
  const banco = bancoQueResponde({ nome: 'Barbearia Exemplo', nome_curto: 'Barbearia' })
  const resposta = await responderManifest(pedido('?slug=barbearia-exemplo'), { url: 'http://127.0.0.1:54321', chave, buscar: banco.buscar })
  assert.equal(resposta.status, 200)
  const outro = await responderManifest(pedido('?slug=barbearia-exemplo'), { url: 'http://127.0.0.1.exemplo.com', chave, buscar: banco.buscar })
  assert.equal(outro.status, 503)
})

test('só GET e HEAD', async () => {
  const banco = bancoQueResponde(null)
  const resposta = await responderManifest(pedido('?slug=barbearia-exemplo', 'POST'), { url, chave, buscar: banco.buscar })
  assert.equal(resposta.status, 405)
  assert.equal(banco.chamadas.length, 0)
})
