import { slugLogado } from '../utils/sessao.js'

const formatoDoSlug = /^[a-z0-9]+(-[a-z0-9]+)*$/
const chaveDoUltimoSalao = 'marca-ai:ultimo-salao'
const telasDeAcesso = ['/salao/entrar', '/salao/esqueci-senha', '/salao/nova-senha']

export const slugsReservados = [
  'salao',
  'servicos',
  'agendar',
  'meus-agendamentos',
  'avaliar',
  'entrar',
  'cadastro',
  'assets',
  'fontes',
  'icones',
  'api',
  'admin',
  'app',
  'ajuda',
  'conta',
  'login',
  'sair',
  'inicio',
  'novo',
  'termos',
  'privacidade',
  'sobre',
  'suporte',
  'contato',
  'planos',
  'www',
  'marca-ai',
  'marcaai',
]

export function slugValido(slug) {
  const texto = typeof slug === 'string' ? slug : ''
  return texto.length >= 3 && texto.length <= 60 && formatoDoSlug.test(texto) && !slugsReservados.includes(texto)
}

export function slugDosEnderecosAntigos() {
  const slug = String(import.meta.env.VITE_SALAO_SLUG || '').trim()
  return slugValido(slug) ? slug : null
}

export function slugDoEndereco(caminhoAtual = window.location.pathname) {
  const primeiro = String(caminhoAtual).split('/')[1] || ''
  return slugValido(primeiro) ? primeiro : null
}

export function ultimoSalao() {
  try {
    const slug = localStorage.getItem(chaveDoUltimoSalao)
    return slugValido(slug) ? slug : null
  } catch {
    return null
  }
}

export function guardarUltimoSalao(slug) {
  if (!slugValido(slug)) return
  try {
    localStorage.setItem(chaveDoUltimoSalao, slug)
  } catch {
    return
  }
}

export function ehTelaDeAcesso(caminhoAtual) {
  return telasDeAcesso.includes(caminhoAtual)
}

export function ehAreaDoSalao(caminhoAtual = window.location.pathname) {
  return (caminhoAtual === '/salao' || caminhoAtual.startsWith('/salao/')) && !ehTelaDeAcesso(caminhoAtual)
}

export function slugDaTelaDeAcesso(caminhoAtual, busca) {
  const pedido = new URLSearchParams(busca).get('salao')
  if (slugValido(pedido)) return pedido
  return caminhoAtual === '/salao/nova-senha' ? null : ultimoSalao()
}

export function slugDaEquipe() {
  const slug = slugLogado()
  return slugValido(slug) ? slug : null
}

export function slugDoSalao() {
  const { pathname, search } = window.location
  if (ehTelaDeAcesso(pathname)) return slugDaTelaDeAcesso(pathname, search)
  if (ehAreaDoSalao(pathname)) return slugDaEquipe()
  return slugDoEndereco(pathname)
}

export function caminhoDoSalao(slug, destino = '/') {
  if (!slugValido(slug)) return destino
  return '/' + slug + (destino === '/' ? '' : destino)
}

export function caminhoDoLoginDoSalao(slug) {
  return slugValido(slug) ? '/salao/entrar?salao=' + slug : '/salao/entrar'
}

export function caminho(destino) {
  return caminhoDoSalao(slugDoEndereco(), destino)
}

export function ehDoSalaoDoEndereco(item) {
  const slug = item && typeof item.salao_slug === 'string' ? item.salao_slug : null
  return slug === null || slug === slugDoSalao()
}

export function linkDaVitrine() {
  const slug = slugDaEquipe()
  return window.location.origin + (slug ? '/' + slug : '/')
}

export function linkDeAvaliacao(token) {
  return window.location.origin + caminhoDoSalao(slugDaEquipe(), '/avaliar/') + token
}
