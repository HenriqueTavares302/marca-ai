import { slugValido } from '../lib/slug.js'

const camposAceitos = ['slug', 'nome', 'nomeCurto', 'icones']
const limiteDeApps = 50

const iconesPadrao = {
  pequeno: '/icones/icone-192.png',
  grande: '/icones/icone-512.png',
  mascara: '/icones/icone-maskable-512.png',
  iphone: '/icones/icone-iphone-180.png',
}

export const appAntigo = {
  tipo: 'antigo',
  manifest: '/manifest.webmanifest',
  nome: 'Marca Aí',
  nomeCurto: 'Marca Aí',
  iconeDoIphone: iconesPadrao.iphone,
}

export const appDaEquipe = {
  tipo: 'equipe',
  manifest: '/equipe.webmanifest',
  nome: 'Marca Aí Equipe',
  nomeCurto: 'Equipe',
  iconeDoIphone: iconesPadrao.iphone,
}

const enderecosDoAppAntigo = ['/', '/meus-agendamentos', '/servicos']

function temCaractereDeControle(texto) {
  return [...texto].some((letra) => letra.charCodeAt(0) < 32 || letra.charCodeAt(0) === 127)
}

function textoValido(texto, minimo, maximo) {
  return typeof texto === 'string' && texto === texto.trim() && texto.length >= minimo && texto.length <= maximo && !temCaractereDeControle(texto)
}

function erroDoApp(app, posicao) {
  if (!app || typeof app !== 'object' || Array.isArray(app)) return 'o item ' + posicao + ' não é um objeto'
  const sobrando = Object.keys(app).filter((campo) => !camposAceitos.includes(campo))
  if (sobrando.length > 0) return 'o item ' + posicao + ' tem campo desconhecido: ' + sobrando.join(', ')
  if (!slugValido(app.slug)) return 'o item ' + posicao + ' tem slug inválido'
  if (app.slug.startsWith('salao')) return 'o slug ' + app.slug + ' não pode começar com salao (é o endereço da equipe)'
  if (!textoValido(app.nome, 2, 80)) return 'o nome do ' + app.slug + ' precisa ter de 2 a 80 letras, sem espaço nas pontas'
  if (!textoValido(app.nomeCurto, 1, 15)) return 'o nomeCurto do ' + app.slug + ' precisa ter de 1 a 15 letras, sem espaço nas pontas'
  if (app.icones !== undefined && typeof app.icones !== 'boolean') return 'o icones do ' + app.slug + ' precisa ser true ou false'
  return null
}

export function lerAppsDosSaloes(texto) {
  if (texto === undefined || texto === null || String(texto).trim() === '') return []
  let lista
  try {
    lista = JSON.parse(String(texto))
  } catch {
    throw new Error('VITE_APPS_DOS_SALOES não é um JSON válido')
  }
  if (!Array.isArray(lista)) throw new Error('VITE_APPS_DOS_SALOES precisa ser uma lista: [ {...}, {...} ]')
  if (lista.length > limiteDeApps) throw new Error('VITE_APPS_DOS_SALOES aceita até ' + limiteDeApps + ' salões')
  lista.forEach((app, indice) => {
    const erro = erroDoApp(app, indice + 1)
    if (erro) throw new Error('VITE_APPS_DOS_SALOES: ' + erro)
  })
  for (const app of lista) {
    for (const outro of lista) {
      if (app === outro) continue
      if (app.slug === outro.slug) throw new Error('VITE_APPS_DOS_SALOES: o slug ' + app.slug + ' aparece duas vezes')
      if (outro.slug.startsWith(app.slug)) {
        throw new Error('VITE_APPS_DOS_SALOES: o slug ' + outro.slug + ' começa com ' + app.slug + ' e os dois apps se misturariam')
      }
    }
  }
  return lista.map((app) => ({ slug: app.slug, nome: app.nome, nomeCurto: app.nomeCurto, icones: app.icones === true }))
}

export function iconesDoApp(app) {
  if (!app || app.icones !== true) return iconesPadrao
  const base = '/icones/saloes/' + app.slug
  return {
    pequeno: base + '-192.png',
    grande: base + '-512.png',
    mascara: base + '-maskable-512.png',
    iphone: base + '-iphone-180.png',
  }
}

export function arquivoDoManifest(slug) {
  return 'manifest-' + slug + '.webmanifest'
}

function listaDeIcones(icones) {
  return [
    { src: icones.pequeno, sizes: '192x192', type: 'image/png', purpose: 'any' },
    { src: icones.grande, sizes: '512x512', type: 'image/png', purpose: 'any' },
    { src: icones.mascara, sizes: '512x512', type: 'image/png', purpose: 'maskable' },
  ]
}

function manifestBase({ id, nome, nomeCurto, inicio, icones }) {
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
    icons: listaDeIcones(icones),
  }
}

export function manifestDoSalao(app) {
  const endereco = '/' + app.slug
  const icones = iconesDoApp(app)
  const atalho = [{ src: icones.pequeno, sizes: '192x192', type: 'image/png' }]
  return {
    ...manifestBase({ id: endereco, nome: app.nome, nomeCurto: app.nomeCurto, inicio: endereco, icones }),
    shortcuts: [
      { name: 'Meus horários', url: endereco + '/meus-agendamentos', icons: atalho },
      { name: 'Agendar', url: endereco + '/servicos', icons: atalho },
    ],
  }
}

export function manifestDaEquipe() {
  return manifestBase({ id: '/salao', nome: appDaEquipe.nome, nomeCurto: appDaEquipe.nomeCurto, inicio: '/salao', icones: iconesPadrao })
}

export function manifestsParaGerar(apps) {
  return [
    { arquivo: 'equipe.webmanifest', conteudo: manifestDaEquipe() },
    ...apps.map((app) => ({ arquivo: arquivoDoManifest(app.slug), conteudo: manifestDoSalao(app) })),
  ]
}

export function ehAberturaDoAppAntigo(caminho, busca) {
  return enderecosDoAppAntigo.includes(caminho) && new URLSearchParams(busca).get('origem') === 'app'
}

export function appDaPagina(caminho, busca, apps) {
  if (ehAberturaDoAppAntigo(caminho, busca)) return appAntigo
  if (caminho === '/salao' || caminho.startsWith('/salao/')) return appDaEquipe
  const primeiro = String(caminho).split('/')[1] || ''
  const app = apps.find((item) => item.slug === primeiro)
  if (!app) return appAntigo
  return {
    tipo: 'salao',
    slug: app.slug,
    manifest: '/' + arquivoDoManifest(app.slug),
    nome: app.nome,
    nomeCurto: app.nomeCurto,
    iconeDoIphone: iconesDoApp(app).iphone,
  }
}
