import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import {
  avisoDepoisDaFoto,
  caminhoDaFotoDoProfissional,
  iniciaisDoNome,
  linhaDaPaginaDoSalao,
  mensagemDaFotoDoProfissional,
  textoDaSituacaoDaFoto,
} from './fotoDoProfissional.js'
import { recorteQuadrado, tamanhoDaFotoDoProfissional } from './fotos.js'

const salao = '00000000-0000-4000-8000-000000000001'
const nome = '11111111-2222-4333-8444-555555555555'

describe('caminhoDaFotoDoProfissional', () => {
  it('monta o caminho na pasta do salão, com a extensão do tipo', () => {
    assert.equal(caminhoDaFotoDoProfissional(salao, nome, 'image/webp'), salao + '/equipe-' + nome + '.webp')
    assert.equal(caminhoDaFotoDoProfissional(salao, nome, 'image/jpeg'), salao + '/equipe-' + nome + '.jpg')
  })

  it('recusa salão ou nome fora do formato', () => {
    assert.equal(caminhoDaFotoDoProfissional('', nome, 'image/webp'), null)
    assert.equal(caminhoDaFotoDoProfissional(salao + '/..', nome, 'image/webp'), null)
    assert.equal(caminhoDaFotoDoProfissional(salao, 'foto', 'image/webp'), null)
    assert.equal(caminhoDaFotoDoProfissional(salao, 'ABCDEF12-2222-4333-8444-555555555555', 'image/webp'), null)
  })
})

describe('recorteQuadrado', () => {
  it('corta o meio da foto deitada e reduz para 400 px', () => {
    assert.deepEqual(recorteQuadrado(4000, 3000, 400), { x: 500, y: 0, lado: 3000, saida: 400 })
  })

  it('corta o meio da foto em pé', () => {
    assert.deepEqual(recorteQuadrado(1080, 1920, 400), { x: 0, y: 420, lado: 1080, saida: 400 })
  })

  it('não aumenta foto pequena', () => {
    assert.deepEqual(recorteQuadrado(300, 250, 400), { x: 25, y: 0, lado: 250, saida: 250 })
  })

  it('a foto do profissional tem até 400 px e 60 KB', () => {
    assert.deepEqual(tamanhoDaFotoDoProfissional, { lado: 400, bytes: 60 * 1024 })
  })
})

describe('iniciaisDoNome', () => {
  it('usa a primeira letra do primeiro e do último nome', () => {
    assert.equal(iniciaisDoNome('Ana Souza'), 'AS')
    assert.equal(iniciaisDoNome('  roberto  da   silva '), 'RS')
    assert.equal(iniciaisDoNome('Bia'), 'B')
    assert.equal(iniciaisDoNome(''), '')
    assert.equal(iniciaisDoNome(null), '')
  })
})

describe('textos da foto do profissional', () => {
  it('mostra a linha pedida sobre a página do salão', () => {
    assert.equal(linhaDaPaginaDoSalao, 'A foto aparece para os clientes na página do salão. Você pode tirar quando quiser.')
  })

  it('diz a situação da foto', () => {
    assert.equal(textoDaSituacaoDaFoto({ temFoto: false, temPrevia: false }), 'Sem foto: aparecem as iniciais do nome.')
    assert.equal(textoDaSituacaoDaFoto({ temFoto: true, temPrevia: false }), 'Esta é a foto que aparece hoje.')
    assert.equal(textoDaSituacaoDaFoto({ temFoto: true, temPrevia: true }), 'Prévia: a foto ainda não foi salva.')
  })

  it('traduz os erros do banco e da redução', () => {
    assert.equal(mensagemDaFotoDoProfissional('grande_demais'), 'Esta foto continua grande demais mesmo reduzida. Tente outra.')
    assert.equal(mensagemDaFotoDoProfissional('sem_permissao'), 'Você só muda a sua foto. O dono muda a de qualquer um do salão.')
    assert.equal(mensagemDaFotoDoProfissional('profissional_inativo'), 'Este profissional está desativado. Ative de novo para pôr uma foto.')
    assert.equal(mensagemDaFotoDoProfissional('outro'), null)
  })

  it('avisa depois de salvar e de tirar', () => {
    assert.equal(avisoDepoisDaFoto('salvar'), 'Foto salva. Ela já aparece na página do salão.')
    assert.equal(avisoDepoisDaFoto('tirar'), 'Foto tirada. Agora aparecem as iniciais do nome.')
  })
})
