import { slugValido } from '../lib/slug.js'
import { nomeDaMarca, nomeDaEquipe } from './marca.js'

const icones = {
  pequeno: '/icones/icone-192.png',
  grande: '/icones/icone-512.png',
  mascara: '/icones/icone-maskable-512.png',
  iphone: '/icones/icone-iphone-180.png',
}

export const appAntigo = {
  tipo: 'antigo',
  manifest: '/manifest.webmanifest',
  nome: nomeDaMarca,
  nomeCurto: nomeDaMarca,
  iconeDoIphone: icones.iphone,
}

export const appDaEquipe = {
  tipo: 'equipe',
  manifest: '/equipe.webmanifest',
  nome: nomeDaEquipe,
  nomeCurto: 'Equipe',
  iconeDoIphone: icones.iphone,
}

export const limiteDoNomeCurto = 15
export const nomeCurtoComprido = 12

const enderecosDoAppAntigo = ['/', '/meus-agendamentos', '/servicos']

function temCaractereDeControle(texto) {
  return [...texto].some((letra) => letra.charCodeAt(0) < 32 || (letra.charCodeAt(0) >= 127 && letra.charCodeAt(0) <= 159))
}

function textoValido(texto, minimo, maximo) {
  return typeof texto === 'string' && texto === texto.trim() && texto.length >= minimo && texto.length <= maximo && !temCaractereDeControle(texto)
}

export function slugDeApp(slug) {
  return slugValido(slug) && !slug.startsWith('salao')
}

export function dadosDoApp(slug, dados) {
  if (!slugDeApp(slug) || !dados || typeof dados !== 'object' || Array.isArray(dados)) return null
  if (!textoValido(dados.nome, 2, 80) || !textoValido(dados.nome_curto, 1, limiteDoNomeCurto)) return null
  return { slug, nome: dados.nome, nomeCurto: dados.nome_curto }
}

export function arquivoDoManifest(slug) {
  return 'manifest-' + slug + '.webmanifest'
}

function listaDeIcones() {
  return [
    { src: icones.pequeno, sizes: '192x192', type: 'image/png', purpose: 'any' },
    { src: icones.grande, sizes: '512x512', type: 'image/png', purpose: 'any' },
    { src: icones.mascara, sizes: '512x512', type: 'image/png', purpose: 'maskable' },
  ]
}

function manifestBase({ id, nome, nomeCurto, inicio }) {
  return {
    id,
    name: nome,
    short_name: nomeCurto,
    description: 'Agende seu horário no salão.',
    lang: 'pt-BR',
    dir: 'ltr',
    start_url: inicio,
    scope: id,
    display: 'standalone',
    background_color: '#FAF7F2',
    theme_color: '#1F4D3A',
    icons: listaDeIcones(),
  }
}

export function manifestDoSalao(app) {
  const endereco = '/' + app.slug
  const atalho = [{ src: icones.pequeno, sizes: '192x192', type: 'image/png' }]
  return {
    ...manifestBase({ id: endereco, nome: app.nome, nomeCurto: app.nomeCurto, inicio: endereco }),
    shortcuts: [
      { name: 'Meus horários', url: endereco + '/meus-agendamentos', icons: atalho },
      { name: 'Agendar', url: endereco + '/servicos', icons: atalho },
    ],
  }
}

export function manifestDaEquipe() {
  return manifestBase({ id: '/salao', nome: appDaEquipe.nome, nomeCurto: appDaEquipe.nomeCurto, inicio: '/salao' })
}

export function textoDoManifest(manifest) {
  return JSON.stringify(manifest, null, 2) + '\n'
}

export function ehAberturaDoAppAntigo(caminho, busca) {
  return enderecosDoAppAntigo.includes(caminho) && new URLSearchParams(busca).get('origem') === 'app'
}

export function appDaPagina(caminho, busca) {
  if (ehAberturaDoAppAntigo(caminho, busca)) return appAntigo
  if (caminho === '/salao' || caminho.startsWith('/salao/')) return appDaEquipe
  const primeiro = String(caminho).split('/')[1] || ''
  if (!slugDeApp(primeiro)) return appAntigo
  return {
    tipo: 'salao',
    slug: primeiro,
    manifest: '/' + arquivoDoManifest(primeiro),
    nome: null,
    nomeCurto: null,
    iconeDoIphone: icones.iphone,
  }
}
