import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { limparArquivosSoltos, limparFotosDoCorte, nomeDeArquivo, nomeDeFotoDoCorte } from './galeria.js'

const salao = '00000000-0000-4000-8000-000000000001'
const foto = '11111111-2222-4333-8444-555555555555'

describe('nomes que a limpeza aceita', () => {
  it('foto, miniatura, capa e foto do profissional da galeria', () => {
    assert.ok(nomeDeArquivo.test(salao + '/' + foto + '.webp'))
    assert.ok(nomeDeArquivo.test(salao + '/' + foto + '-mini.jpg'))
    assert.ok(nomeDeArquivo.test(salao + '/capa-' + foto + '.webp'))
    assert.ok(nomeDeArquivo.test(salao + '/capa-' + foto + '.jpg'))
    assert.ok(nomeDeArquivo.test(salao + '/equipe-' + foto + '.webp'))
    assert.ok(nomeDeArquivo.test(salao + '/equipe-' + foto + '.jpg'))
  })

  it('recusa qualquer outro nome', () => {
    assert.ok(!nomeDeArquivo.test(salao + '/capa-' + foto + '-mini.webp'))
    assert.ok(!nomeDeArquivo.test(salao + '/capa-' + foto + '.png'))
    assert.ok(!nomeDeArquivo.test(salao + '/x/capa-' + foto + '.webp'))
    assert.ok(!nomeDeArquivo.test(salao + '/capa.webp'))
    assert.ok(!nomeDeArquivo.test('capa-' + foto + '.webp'))
    assert.ok(!nomeDeArquivo.test(salao + '/../' + foto + '.webp'))
    assert.ok(!nomeDeArquivo.test(salao + '/equipe-' + foto + '-mini.webp'))
    assert.ok(!nomeDeArquivo.test(salao + '/equipe-' + foto + '.png'))
    assert.ok(!nomeDeArquivo.test(salao + '/x/equipe-' + foto + '.webp'))
    assert.ok(!nomeDeArquivo.test(salao + '/equipe.webp'))
    assert.ok(!nomeDeArquivo.test(salao + '/capa-equipe-' + foto + '.webp'))
  })
})

describe('limparArquivosSoltos', () => {
  it('apaga só os nomes aceitos', async () => {
    let apagados = null
    let lugar = null
    const resultado = await limparArquivosSoltos({
      chamar: async () => [salao + '/capa-' + foto + '.webp', salao + '/' + foto + '.webp', 'outra/coisa.txt', 7],
      apagarArquivos: async (bucket, nomes) => {
        lugar = bucket
        apagados = nomes
      },
    })
    assert.equal(lugar, 'galeria')
    assert.deepEqual(apagados, [salao + '/capa-' + foto + '.webp', salao + '/' + foto + '.webp'])
    assert.deepEqual(resultado, { arquivos_apagados: 2 })
  })

  it('sem nada para apagar não chama o Storage', async () => {
    let chamou = false
    const resultado = await limparArquivosSoltos({
      chamar: async () => null,
      apagarArquivos: async () => {
        chamou = true
      },
    })
    assert.equal(chamou, false)
    assert.deepEqual(resultado, { arquivos_apagados: 0 })
  })
})

describe('limparFotosDoCorte', () => {
  it('aceita a foto e a miniatura, da equipe ou do cliente, e nada mais', () => {
    for (const nome of ['/equipe-' + foto + '.webp', '/equipe-' + foto + '-mini.jpg', '/cliente-' + foto + '.jpg', '/cliente-' + foto + '-mini.webp']) {
      assert.ok(nomeDeFotoDoCorte.test(salao + nome), nome)
    }
    for (const nome of ['/' + foto + '.webp', '/capa-' + foto + '.webp', '/equipe-' + foto + '.png', '/x/equipe-' + foto + '.webp', '/../equipe-' + foto + '.webp', '/equipe.webp']) {
      assert.ok(!nomeDeFotoDoCorte.test(salao + nome), nome)
    }
  })

  it('chama a limpeza dos cortes e apaga só no bucket cortes', async () => {
    const chamadas = []
    const apagados = []
    const resultado = await limparFotosDoCorte({
      chamar: async (funcao) => {
        chamadas.push(funcao)
        return [salao + '/equipe-' + foto + '.webp', salao + '/equipe-' + foto + '-mini.webp', salao + '/' + foto + '.webp', null]
      },
      apagarArquivos: async (bucket, nomes) => apagados.push([bucket, nomes]),
    })
    assert.deepEqual(chamadas, ['limpar_fotos_do_corte'])
    assert.deepEqual(apagados, [['cortes', [salao + '/equipe-' + foto + '.webp', salao + '/equipe-' + foto + '-mini.webp']]])
    assert.deepEqual(resultado, { arquivos_apagados: 2 })
  })

  it('sem nada para apagar não chama o Storage', async () => {
    const resultado = await limparFotosDoCorte({ chamar: async () => [], apagarArquivos: async () => assert.fail() })
    assert.deepEqual(resultado, { arquivos_apagados: 0 })
  })
})
