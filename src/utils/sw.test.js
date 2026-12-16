import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'

const codigo = readFileSync(new URL('../../public/sw.js', import.meta.url), 'utf8')
const origem = 'https://marca-ai.exemplo.com'

function janela(caminho, registro) {
  const item = {
    url: origem + caminho,
    navigate(url) {
      registro.push(['navegou', caminho, url])
      return Promise.resolve(item)
    },
    focus() {
      registro.push(['focou', caminho])
      return Promise.resolve(item)
    },
  }
  return item
}

function carregar({ caminhos, abreJanela = true }) {
  const registro = []
  const ouvintes = {}
  const janelas = caminhos.map((caminho) => janela(caminho, registro))
  const self = {
    location: { origin: origem },
    addEventListener(nome, funcao) {
      ouvintes[nome] = funcao
    },
    clients: {
      matchAll: () => Promise.resolve(janelas),
      openWindow(url) {
        registro.push(['abriu', url])
        if (abreJanela === 'erro') return Promise.reject(new Error('sem permissão'))
        return Promise.resolve(abreJanela ? janela(url, registro) : null)
      },
    },
  }
  runInNewContext(codigo, { self, URL, caches: {} })
  return { ouvintes, registro }
}

async function tocar(ouvintes, url) {
  let espera = Promise.resolve()
  ouvintes.notificationclick({
    notification: { data: { url }, close() {} },
    waitUntil(promessa) {
      espera = promessa
    },
  })
  await espera
}

test('aviso do salão B não troca a janela do salão A', async () => {
  const { ouvintes, registro } = carregar({ caminhos: ['/barbearia-exemplo'] })
  await tocar(ouvintes, '/studio-exemplo/meus-agendamentos')
  assert.deepEqual(registro, [['abriu', '/studio-exemplo/meus-agendamentos']])
})

test('aviso do salão usa a janela do próprio salão', async () => {
  const { ouvintes, registro } = carregar({ caminhos: ['/barbearia-exemplo', '/studio-exemplo/servicos'] })
  await tocar(ouvintes, '/studio-exemplo/meus-agendamentos')
  assert.deepEqual(registro, [
    ['navegou', '/studio-exemplo/servicos', '/studio-exemplo/meus-agendamentos'],
    ['focou', '/studio-exemplo/servicos'],
  ])
})

test('aviso da equipe usa a janela da área do salão', async () => {
  const { ouvintes, registro } = carregar({ caminhos: ['/barbearia-exemplo', '/salao/configuracoes'] })
  await tocar(ouvintes, '/salao?data=2026-12-15&todos=1')
  assert.deepEqual(registro, [
    ['navegou', '/salao/configuracoes', '/salao?data=2026-12-15&todos=1'],
    ['focou', '/salao/configuracoes'],
  ])
})

test('salão com nome parecido não conta como o mesmo', async () => {
  const { ouvintes, registro } = carregar({ caminhos: ['/studio-exemplo2'] })
  await tocar(ouvintes, '/studio-exemplo/meus-agendamentos')
  assert.deepEqual(registro, [['abriu', '/studio-exemplo/meus-agendamentos']])
})

test('sem abrir janela nova, usa a janela que estiver aberta, como antes', async () => {
  for (const abreJanela of [false, 'erro']) {
    const { ouvintes, registro } = carregar({ caminhos: ['/barbearia-exemplo'], abreJanela })
    await tocar(ouvintes, '/salao?data=2026-12-15')
    assert.deepEqual(registro, [
      ['abriu', '/salao?data=2026-12-15'],
      ['navegou', '/barbearia-exemplo', '/salao?data=2026-12-15'],
      ['focou', '/barbearia-exemplo'],
    ])
  }
})

test('endereço fora do formato continua indo para Meus agendamentos', async () => {
  const { ouvintes, registro } = carregar({ caminhos: [] })
  await tocar(ouvintes, 'https://outro-site.exemplo.com/golpe')
  assert.deepEqual(registro, [['abriu', '/meus-agendamentos']])
})
