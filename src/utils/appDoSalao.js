import { appAntigo, appDaPagina, ehAberturaDoAppAntigo } from './appsDosSaloes.js'
import { esquecerPedidoDeInstalacao } from './instalar.js'

const nomesDosApps = new Map()
let appFixo = null
let atual = appAntigo

function elementoDoCabecalho(seletor, criar) {
  const existente = document.head.querySelector(seletor)
  if (existente) return existente
  const novo = criar()
  document.head.appendChild(novo)
  return novo
}

function colocarTitulo(nomeCurto) {
  const existente = document.head.querySelector('meta[name="apple-mobile-web-app-title"]')
  if (!nomeCurto) {
    if (existente) existente.remove()
    return
  }
  const titulo = elementoDoCabecalho('meta[name="apple-mobile-web-app-title"]', () => {
    const meta = document.createElement('meta')
    meta.setAttribute('name', 'apple-mobile-web-app-title')
    return meta
  })
  titulo.setAttribute('content', nomeCurto)
}

function colocarNoCabecalho(app) {
  const manifest = elementoDoCabecalho('link[rel="manifest"]', () => {
    const link = document.createElement('link')
    link.setAttribute('rel', 'manifest')
    return link
  })
  const mudouOManifest = manifest.getAttribute('href') !== app.manifest
  if (mudouOManifest) manifest.setAttribute('href', app.manifest)

  colocarTitulo(app.nomeCurto)

  const icone = elementoDoCabecalho('link[rel="apple-touch-icon"]', () => {
    const link = document.createElement('link')
    link.setAttribute('rel', 'apple-touch-icon')
    return link
  })
  icone.setAttribute('href', app.iconeDoIphone)

  return mudouOManifest
}

function nomeDoManifest(manifest) {
  if (!manifest || typeof manifest.name !== 'string' || typeof manifest.short_name !== 'string') return null
  return { nome: manifest.name, nomeCurto: manifest.short_name }
}

function completarComONome(app) {
  const guardado = nomesDosApps.get(app.slug)
  if (guardado) return { ...app, ...guardado }
  if (!nomesDosApps.has(app.slug)) {
    nomesDosApps.set(app.slug, null)
    fetch(app.manifest)
      .then((resposta) => (resposta.ok ? resposta.json() : null))
      .then((manifest) => {
        const nomes = nomeDoManifest(manifest)
        if (!nomes) return
        nomesDosApps.set(app.slug, nomes)
        if (atual.tipo === 'salao' && atual.slug === app.slug) {
          atual = { ...atual, ...nomes }
          colocarTitulo(nomes.nomeCurto)
        }
      })
      .catch(() => nomesDosApps.delete(app.slug))
  }
  return app
}

function appComNome(caminho, busca) {
  const app = appDaPagina(caminho, busca)
  return app.tipo === 'salao' ? completarComONome(app) : app
}

export function iniciarAppDaPagina(caminho, busca) {
  if (ehAberturaDoAppAntigo(caminho, busca)) appFixo = appAntigo
  atual = appFixo || appComNome(caminho, busca)
  colocarNoCabecalho(atual)
}

export function atualizarAppDaPagina(caminho) {
  if (appFixo) return
  const novo = appComNome(caminho, '')
  atual = novo
  if (colocarNoCabecalho(novo)) esquecerPedidoDeInstalacao()
}

export function appAtual() {
  return atual
}
