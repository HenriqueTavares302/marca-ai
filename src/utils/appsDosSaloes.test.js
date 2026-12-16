import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  appAntigo,
  appDaEquipe,
  appDaPagina,
  ehAberturaDoAppAntigo,
  iconesDoApp,
  lerAppsDosSaloes,
  manifestDaEquipe,
  manifestDoSalao,
  manifestsParaGerar,
} from './appsDosSaloes.js'

const exemplo = JSON.stringify([
  { slug: 'barbearia-exemplo', nome: 'Barbearia Exemplo', nomeCurto: 'Barbearia' },
  { slug: 'studio-exemplo', nome: 'Studio Exemplo', nomeCurto: 'Studio' },
])

function dentroDoEscopo(caminho, escopo) {
  return caminho.startsWith(escopo)
}

test('lista vazia ou ausente não cria app', () => {
  assert.deepEqual(lerAppsDosSaloes(undefined), [])
  assert.deepEqual(lerAppsDosSaloes(''), [])
  assert.deepEqual(lerAppsDosSaloes('   '), [])
})

test('lê a lista de exemplo', () => {
  assert.deepEqual(lerAppsDosSaloes(exemplo), [
    { slug: 'barbearia-exemplo', nome: 'Barbearia Exemplo', nomeCurto: 'Barbearia', icones: false },
    { slug: 'studio-exemplo', nome: 'Studio Exemplo', nomeCurto: 'Studio', icones: false },
  ])
})

test('recusa lista errada', () => {
  const casos = [
    ['não é json', /JSON válido/],
    ['{"slug":"barbearia-exemplo"}', /lista/],
    ['[1]', /não é um objeto/],
    ['[{"slug":"barbearia-exemplo","nome":"Barbearia","nomeCurto":"B","cor":"x"}]', /campo desconhecido/],
    ['[{"slug":"Barbearia","nome":"Barbearia","nomeCurto":"B"}]', /slug inválido/],
    ['[{"slug":"servicos","nome":"Barbearia","nomeCurto":"B"}]', /slug inválido/],
    ['[{"slug":"salao-exemplo","nome":"Salão","nomeCurto":"S"}]', /não pode começar com salao/],
    ['[{"slug":"barbearia-exemplo","nome":"B","nomeCurto":"B"}]', /nome/],
    ['[{"slug":"barbearia-exemplo","nome":" Barbearia","nomeCurto":"B"}]', /nome/],
    ['[{"slug":"barbearia-exemplo","nome":"Barbearia\\u0007","nomeCurto":"B"}]', /nome/],
    ['[{"slug":"barbearia-exemplo","nome":"Barbearia","nomeCurto":""}]', /nomeCurto/],
    ['[{"slug":"barbearia-exemplo","nome":"Barbearia","nomeCurto":"Nome curto demais"}]', /nomeCurto/],
    ['[{"slug":"barbearia-exemplo","nome":"Barbearia","nomeCurto":"B","icones":"sim"}]', /icones/],
    [
      '[{"slug":"barbearia-exemplo","nome":"Barbearia","nomeCurto":"B"},{"slug":"barbearia-exemplo","nome":"Outra","nomeCurto":"O"}]',
      /duas vezes/,
    ],
    [
      '[{"slug":"barbearia","nome":"Barbearia","nomeCurto":"B"},{"slug":"barbearia-centro","nome":"Centro","nomeCurto":"C"}]',
      /se misturariam/,
    ],
    [
      '[{"slug":"studio-exemplo2","nome":"Studio 2","nomeCurto":"S2"},{"slug":"studio-exemplo","nome":"Studio","nomeCurto":"S"}]',
      /se misturariam/,
    ],
  ]
  for (const [texto, erro] of casos) {
    assert.throws(() => lerAppsDosSaloes(texto), erro, texto)
  }
  const muitos = JSON.stringify(Array.from({ length: 51 }, (_, i) => ({ slug: 'loja' + String(i).padStart(3, '0') + 'x', nome: 'Loja', nomeCurto: 'L' })))
  assert.throws(() => lerAppsDosSaloes(muitos), /até 50/)
})

test('manifest do salão tem id, escopo e início do próprio link', () => {
  const [app] = lerAppsDosSaloes(exemplo)
  const manifest = manifestDoSalao(app)
  assert.equal(manifest.id, '/barbearia-exemplo')
  assert.equal(manifest.scope, '/barbearia-exemplo')
  assert.equal(manifest.start_url, '/barbearia-exemplo')
  assert.equal(manifest.name, 'Barbearia Exemplo')
  assert.equal(manifest.short_name, 'Barbearia')
  assert.equal(manifest.display, 'standalone')
  assert.ok(dentroDoEscopo(manifest.start_url, manifest.scope))
  for (const atalho of manifest.shortcuts) assert.ok(dentroDoEscopo(atalho.url, manifest.scope), atalho.url)
  assert.deepEqual(
    manifest.shortcuts.map((atalho) => atalho.url),
    ['/barbearia-exemplo/meus-agendamentos', '/barbearia-exemplo/servicos'],
  )
  assert.equal(manifest.icons[0].src, '/icones/icone-192.png')
})

test('manifest da equipe fica em /salao', () => {
  const manifest = manifestDaEquipe()
  assert.equal(manifest.id, '/salao')
  assert.equal(manifest.scope, '/salao')
  assert.equal(manifest.start_url, '/salao')
  assert.equal(manifest.name, 'Marca Aí Equipe')
  assert.equal(manifest.shortcuts, undefined)
})

test('os apps não se misturam: nenhum escopo contém o outro', () => {
  const manifests = manifestsParaGerar(lerAppsDosSaloes(exemplo)).map((item) => item.conteudo)
  const ids = manifests.map((manifest) => manifest.id)
  assert.equal(new Set(ids).size, ids.length)
  for (const um of manifests) {
    for (const outro of manifests) {
      if (um === outro) continue
      assert.ok(!dentroDoEscopo(outro.start_url, um.scope), um.scope + ' contém ' + outro.start_url)
    }
  }
})

test('arquivos gerados', () => {
  assert.deepEqual(
    manifestsParaGerar(lerAppsDosSaloes(exemplo)).map((item) => item.arquivo),
    ['equipe.webmanifest', 'manifest-barbearia-exemplo.webmanifest', 'manifest-studio-exemplo.webmanifest'],
  )
  assert.deepEqual(
    manifestsParaGerar([]).map((item) => item.arquivo),
    ['equipe.webmanifest'],
  )
})

test('ícone próprio do salão fica pronto para o futuro', () => {
  const app = { slug: 'barbearia-exemplo', nome: 'Barbearia Exemplo', nomeCurto: 'Barbearia', icones: true }
  assert.deepEqual(iconesDoApp(app), {
    pequeno: '/icones/saloes/barbearia-exemplo-192.png',
    grande: '/icones/saloes/barbearia-exemplo-512.png',
    mascara: '/icones/saloes/barbearia-exemplo-maskable-512.png',
    iphone: '/icones/saloes/barbearia-exemplo-iphone-180.png',
  })
  assert.equal(manifestDoSalao(app).icons[2].src, '/icones/saloes/barbearia-exemplo-maskable-512.png')
})

test('qual app cada página usa', () => {
  const apps = lerAppsDosSaloes(exemplo)
  assert.equal(appDaPagina('/barbearia-exemplo', '', apps).manifest, '/manifest-barbearia-exemplo.webmanifest')
  assert.equal(appDaPagina('/barbearia-exemplo/servicos', '', apps).nomeCurto, 'Barbearia')
  assert.equal(appDaPagina('/studio-exemplo/meus-agendamentos', '', apps).manifest, '/manifest-studio-exemplo.webmanifest')
  assert.equal(appDaPagina('/salao', '', apps), appDaEquipe)
  assert.equal(appDaPagina('/salao/entrar', '?salao=barbearia-exemplo', apps), appDaEquipe)
  assert.equal(appDaPagina('/salao-outro', '', apps), appAntigo)
  assert.equal(appDaPagina('/outro-salao', '', apps), appAntigo)
  assert.equal(appDaPagina('/', '', apps), appAntigo)
  assert.equal(appDaPagina('/', '?origem=app', apps), appAntigo)
  assert.equal(appDaPagina('/avaliar/abc', '', apps), appAntigo)
  assert.equal(appDaPagina('/barbearia-exemplo', '', []), appAntigo)
})

test('abertura do app antigo', () => {
  assert.equal(ehAberturaDoAppAntigo('/', '?origem=app'), true)
  assert.equal(ehAberturaDoAppAntigo('/servicos', '?origem=app'), true)
  assert.equal(ehAberturaDoAppAntigo('/meus-agendamentos', '?origem=app'), true)
  assert.equal(ehAberturaDoAppAntigo('/', ''), false)
  assert.equal(ehAberturaDoAppAntigo('/barbearia-exemplo', '?origem=app'), false)
})
