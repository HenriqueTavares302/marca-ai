import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { limparArquivosSoltos, nomeDeArquivo } from './galeria.js'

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
    const resultado = await limparArquivosSoltos({
      chamar: async () => [salao + '/capa-' + foto + '.webp', salao + '/' + foto + '.webp', 'outra/coisa.txt', 7],
      apagarArquivos: async (nomes) => {
        apagados = nomes
      },
    })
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
