import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import {
  appAntigo,
  appDaEquipe,
  appDaPagina,
  dadosDoApp,
  ehAberturaDoAppAntigo,
  manifestDaEquipe,
  manifestDoSalao,
  slugDeApp,
  textoDoManifest,
} from './appsDosSaloes.js'

function dentroDoEscopo(caminho, escopo) {
  return caminho.startsWith(escopo)
}

function lerArquivo(caminho) {
  return readFileSync(new URL('../../' + caminho, import.meta.url), 'utf8').replace(/\r\n/g, '\n')
}

const barbearia = { slug: 'barbearia-exemplo', nome: 'Barbearia Exemplo', nomeCurto: 'Barbearia' }

test('só link de salão vira app de salão', () => {
  assert.equal(slugDeApp('barbearia-exemplo'), true)
  for (const slug of ['', 'ab', 'Barbearia', 'barbearia--exemplo', 'servicos', 'admin', 'entrar', 'salao', 'salao-exemplo', 'salaoexemplo', repeat61()]) {
    assert.equal(slugDeApp(slug), false, slug)
  }
  assert.equal(slugDeApp(null), false)
})

function repeat61() {
  return 'a'.repeat(61)
}

test('dados do banco viram o app do salão', () => {
  assert.deepEqual(dadosDoApp('barbearia-exemplo', { nome: 'Barbearia Exemplo', nome_curto: 'Barbearia' }), barbearia)
  assert.deepEqual(dadosDoApp('barbearia-exemplo', { nome: 'Barbearia Exemplo', nome_curto: 'Exemplo Quinze!' }).nomeCurto, 'Exemplo Quinze!')
})

test('dados estranhos do banco não viram app', () => {
  const casos = [
    null,
    [],
    'Barbearia',
    { nome: 'Barbearia Exemplo' },
    { nome: 'B', nome_curto: 'B' },
    { nome: ' Barbearia', nome_curto: 'B' },
    { nome: 'Barbearia', nome_curto: '' },
    { nome: 'Barbearia', nome_curto: 'Nome curto demais' },
    { nome: 'Barbearia', nome_curto: 'Barb\nearia' },
    { nome: 'Barbearia\u0085', nome_curto: 'B' },
    { nome: 'Barbearia', nome_curto: 15 },
  ]
  for (const dados of casos) assert.equal(dadosDoApp('barbearia-exemplo', dados), null, JSON.stringify(dados))
  assert.equal(dadosDoApp('salao-exemplo', { nome: 'Barbearia', nome_curto: 'B' }), null)
})

test('manifest do salão tem id, escopo e início do próprio link', () => {
  const manifest = manifestDoSalao(barbearia)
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
  assert.deepEqual(
    manifest.icons.map((icone) => icone.src),
    ['/icones/icone-192.png', '/icones/icone-512.png', '/icones/icone-maskable-512.png'],
  )
})

test('o texto do manifest do salão é o mesmo que o build da v1.27.0 gerava', () => {
  const esperado =
    '{\n  "id": "/barbearia-exemplo",\n  "name": "Barbearia Exemplo",\n  "short_name": "Barbearia",\n  "description": "Agende seu horário no salão.",\n  "lang": "pt-BR",\n  "dir": "ltr",\n  "start_url": "/barbearia-exemplo",\n  "scope": "/barbearia-exemplo",\n  "display": "standalone",\n  "background_color": "#FAF7F2",\n  "theme_color": "#1F4D3A",\n  "icons": [\n    {\n      "src": "/icones/icone-192.png",\n      "sizes": "192x192",\n      "type": "image/png",\n      "purpose": "any"\n    },\n    {\n      "src": "/icones/icone-512.png",\n      "sizes": "512x512",\n      "type": "image/png",\n      "purpose": "any"\n    },\n    {\n      "src": "/icones/icone-maskable-512.png",\n      "sizes": "512x512",\n      "type": "image/png",\n      "purpose": "maskable"\n    }\n  ],\n  "shortcuts": [\n    {\n      "name": "Meus horários",\n      "url": "/barbearia-exemplo/meus-agendamentos",\n      "icons": [\n        {\n          "src": "/icones/icone-192.png",\n          "sizes": "192x192",\n          "type": "image/png"\n        }\n      ]\n    },\n    {\n      "name": "Agendar",\n      "url": "/barbearia-exemplo/servicos",\n      "icons": [\n        {\n          "src": "/icones/icone-192.png",\n          "sizes": "192x192",\n          "type": "image/png"\n        }\n      ]\n    }\n  ]\n}\n'
  assert.equal(textoDoManifest(manifestDoSalao(barbearia)), esperado)
})

test('manifest da equipe fica em /salao e o arquivo fixo é igual à regra', () => {
  const manifest = manifestDaEquipe()
  assert.equal(manifest.id, '/salao')
  assert.equal(manifest.scope, '/salao')
  assert.equal(manifest.start_url, '/salao')
  assert.equal(manifest.name, 'Marca Aí Equipe')
  assert.equal(manifest.shortcuts, undefined)
  assert.equal(lerArquivo('public/equipe.webmanifest'), textoDoManifest(manifest))
})

test('o app antigo continua igual', () => {
  const manifest = JSON.parse(lerArquivo('public/manifest.webmanifest'))
  assert.equal(manifest.id, '/')
  assert.equal(manifest.scope, '/')
  assert.equal(manifest.start_url, '/?origem=app')
})

test('os apps não se misturam: o escopo de um salão não pega a equipe nem outro salão', () => {
  const manifests = [manifestDoSalao(barbearia), manifestDoSalao({ slug: 'studio-exemplo', nome: 'Studio Exemplo', nomeCurto: 'Studio' }), manifestDaEquipe()]
  for (const um of manifests) {
    for (const outro of manifests) {
      if (um === outro) continue
      assert.ok(!dentroDoEscopo(outro.start_url, um.scope), um.scope + ' contém ' + outro.start_url)
    }
  }
})

test('qual app cada página usa', () => {
  const salao = appDaPagina('/barbearia-exemplo', '')
  assert.equal(salao.tipo, 'salao')
  assert.equal(salao.slug, 'barbearia-exemplo')
  assert.equal(salao.manifest, '/manifest-barbearia-exemplo.webmanifest')
  assert.equal(salao.nomeCurto, null)
  assert.equal(appDaPagina('/barbearia-exemplo/servicos', '').manifest, '/manifest-barbearia-exemplo.webmanifest')
  assert.equal(appDaPagina('/studio-exemplo/meus-agendamentos', '').manifest, '/manifest-studio-exemplo.webmanifest')
  assert.equal(appDaPagina('/salao', ''), appDaEquipe)
  assert.equal(appDaPagina('/salao/entrar', '?salao=barbearia-exemplo'), appDaEquipe)
  assert.equal(appDaPagina('/salao-outro', ''), appAntigo)
  assert.equal(appDaPagina('/', ''), appAntigo)
  assert.equal(appDaPagina('/', '?origem=app'), appAntigo)
  assert.equal(appDaPagina('/servicos', '?origem=app'), appAntigo)
  for (const caminho of ['/avaliar/abc', '/entrar', '/termos', '/privacidade', '/admin', '/servicos', '/meus-agendamentos', '/Barbearia']) {
    assert.equal(appDaPagina(caminho, ''), appAntigo, caminho)
  }
})

test('abertura do app antigo', () => {
  assert.equal(ehAberturaDoAppAntigo('/', '?origem=app'), true)
  assert.equal(ehAberturaDoAppAntigo('/servicos', '?origem=app'), true)
  assert.equal(ehAberturaDoAppAntigo('/meus-agendamentos', '?origem=app'), true)
  assert.equal(ehAberturaDoAppAntigo('/', ''), false)
  assert.equal(ehAberturaDoAppAntigo('/barbearia-exemplo', '?origem=app'), false)
})

test('vercel.json: o manifest do salão vai para a função, antes do index.html, em gru1', () => {
  const vercel = JSON.parse(lerArquivo('vercel.json'))
  assert.deepEqual(vercel.regions, ['gru1'])
  assert.equal(vercel.functions['api/manifest-do-salao.js'].maxDuration, 10)
  assert.deepEqual(vercel.rewrites[0], { source: '/manifest-:slug.webmanifest', destination: '/api/manifest-do-salao?slug=:slug' })
  assert.equal(vercel.rewrites.at(-1).source, '/(.*)')
  assert.equal(vercel.rewrites.length, 2)
  assert.ok(!vercel.headers.some((regra) => regra.source.includes(':slug')))
  assert.ok(vercel.headers.some((regra) => regra.source === '/equipe.webmanifest'))
})
