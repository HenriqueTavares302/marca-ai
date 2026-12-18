import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs'
import { join, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { slugDeApp } from '../src/utils/appsDosSaloes.js'

const repositorio = resolve(fileURLToPath(new URL('..', import.meta.url)))

class Parada extends Error {}

function parar(mensagem) {
  process.stderr.write(mensagem + '\n')
  throw new Parada()
}

function uso() {
  parar(
    'Use:\n  node scripts/comparar-manifests.mjs guardar <pasta fora do repositório> <endereço> <link> [<link> ...]\n  node scripts/comparar-manifests.mjs comparar <pasta> <endereço>',
  )
}

function pastaForaDoRepositorio(pedida) {
  const pasta = resolve(pedida)
  const caminho = relative(repositorio, pasta)
  if (caminho === '' || (!caminho.startsWith('..') && !caminho.includes(':'))) {
    parar('A pasta precisa ficar fora do repositório, para os nomes dos salões nunca entrarem nele.')
  }
  return pasta
}

function origemDoEndereco(pedido) {
  let origem
  try {
    origem = new URL(pedido)
  } catch {
    parar('Endereço inválido: ' + pedido)
  }
  if (origem.protocol !== 'https:' && !['localhost', '127.0.0.1'].includes(origem.hostname)) parar('Use um endereço https.')
  return origem
}

async function baixar(origem, arquivo) {
  const resposta = await fetch(new URL('/' + arquivo, origem), { cache: 'no-store', redirect: 'manual' })
  const texto = await resposta.text()
  return { status: resposta.status, tipo: resposta.headers.get('content-type') || '', texto }
}

async function guardar(pasta, origem, links) {
  if (links.length === 0) uso()
  const invalidos = links.filter((link) => !slugDeApp(link))
  if (invalidos.length > 0) parar('Link inválido: ' + invalidos.join(', '))
  mkdirSync(pasta, { recursive: true })
  const arquivos = ['manifest.webmanifest', 'equipe.webmanifest', ...links.map((link) => 'manifest-' + link + '.webmanifest')]
  const existentes = arquivos.filter((arquivo) => existsSync(join(pasta, arquivo)))
  if (existentes.length > 0) parar('Já existem na pasta (nada foi sobrescrito): ' + existentes.join(', '))
  for (const arquivo of arquivos) {
    const baixado = await baixar(origem, arquivo)
    if (baixado.status !== 200 || !baixado.tipo.includes('application/manifest+json')) {
      parar(arquivo + ': veio ' + baixado.status + ' ' + baixado.tipo + '. Nada mais foi guardado depois dele.')
    }
    writeFileSync(join(pasta, arquivo), baixado.texto)
    process.stdout.write('Guardado ' + arquivo + ' (' + Buffer.byteLength(baixado.texto) + ' bytes)\n')
  }
}

async function comparar(pasta, origem, links) {
  if (links.length > 0) uso()
  if (!existsSync(pasta)) parar('A pasta não existe: ' + pasta)
  const arquivos = readdirSync(pasta)
    .filter((arquivo) => /^(manifest|equipe|manifest-[a-z0-9-]+)\.webmanifest$/.test(arquivo))
    .sort()
  if (arquivos.length === 0) parar('Nenhum manifest guardado na pasta.')
  let diferentes = 0
  for (const arquivo of arquivos) {
    const guardado = readFileSync(join(pasta, arquivo), 'utf8')
    const baixado = await baixar(origem, arquivo)
    const igual = baixado.status === 200 && baixado.tipo.includes('application/manifest+json') && baixado.texto === guardado
    if (!igual) diferentes += 1
    process.stdout.write((igual ? 'IGUAL      ' : 'DIFERENTE  ') + arquivo + (igual ? '' : '  (veio ' + baixado.status + ' ' + baixado.tipo + ')') + '\n')
  }
  process.stdout.write(diferentes === 0 ? 'Todos iguais byte a byte.\n' : diferentes + ' diferente(s): volte a versão anterior (Instant Rollback).\n')
  if (diferentes > 0) process.exitCode = 1
}

async function principal() {
  const [modo, pastaPedida, enderecoPedido, ...links] = process.argv.slice(2)
  if (!['guardar', 'comparar'].includes(modo) || !pastaPedida || !enderecoPedido) uso()
  const pasta = pastaForaDoRepositorio(pastaPedida)
  const origem = origemDoEndereco(enderecoPedido)
  if (modo === 'guardar') await guardar(pasta, origem, links)
  else await comparar(pasta, origem, links)
}

try {
  await principal()
} catch (erro) {
  if (!(erro instanceof Parada)) throw erro
  process.exitCode = 1
}
