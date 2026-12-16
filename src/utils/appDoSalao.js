import { appAntigo, appDaPagina, ehAberturaDoAppAntigo, lerAppsDosSaloes } from './appsDosSaloes.js'
import { esquecerPedidoDeInstalacao } from './instalar.js'

function appsConfigurados() {
  try {
    return lerAppsDosSaloes(import.meta.env.VITE_APPS_DOS_SALOES)
  } catch {
    return []
  }
}

const apps = appsConfigurados()
let appFixo = null
let atual = appAntigo

function elementoDoCabecalho(seletor, criar) {
  const existente = document.head.querySelector(seletor)
  if (existente) return existente
  const novo = criar()
  document.head.appendChild(novo)
  return novo
}

function colocarNoCabecalho(app) {
  const manifest = elementoDoCabecalho('link[rel="manifest"]', () => {
    const link = document.createElement('link')
    link.setAttribute('rel', 'manifest')
    return link
  })
  const mudouOManifest = manifest.getAttribute('href') !== app.manifest
  if (mudouOManifest) manifest.setAttribute('href', app.manifest)

  const titulo = elementoDoCabecalho('meta[name="apple-mobile-web-app-title"]', () => {
    const meta = document.createElement('meta')
    meta.setAttribute('name', 'apple-mobile-web-app-title')
    return meta
  })
  titulo.setAttribute('content', app.nomeCurto)

  const icone = elementoDoCabecalho('link[rel="apple-touch-icon"]', () => {
    const link = document.createElement('link')
    link.setAttribute('rel', 'apple-touch-icon')
    return link
  })
  icone.setAttribute('href', app.iconeDoIphone)

  return mudouOManifest
}

export function iniciarAppDaPagina(caminho, busca) {
  if (ehAberturaDoAppAntigo(caminho, busca)) appFixo = appAntigo
  atual = appFixo || appDaPagina(caminho, busca, apps)
  colocarNoCabecalho(atual)
}

export function atualizarAppDaPagina(caminho) {
  if (appFixo) return
  const novo = appDaPagina(caminho, '', apps)
  atual = novo
  if (colocarNoCabecalho(novo)) esquecerPedidoDeInstalacao()
}

export function appAtual() {
  return atual
}
