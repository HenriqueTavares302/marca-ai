import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { avisoDepoisDaCapa, caminhoDaCapa, mensagemDaCapa, textoDaSituacaoDaCapa } from './capa.js'

const salao = '00000000-0000-4000-8000-000000000001'
const nome = '11111111-2222-4333-8444-555555555555'

describe('caminhoDaCapa', () => {
  it('monta o caminho na pasta do salão, com a extensão do tipo', () => {
    assert.equal(caminhoDaCapa(salao, nome, 'image/webp'), salao + '/capa-' + nome + '.webp')
    assert.equal(caminhoDaCapa(salao, nome, 'image/jpeg'), salao + '/capa-' + nome + '.jpg')
  })

  it('recusa salão ou nome fora do formato', () => {
    assert.equal(caminhoDaCapa('', nome, 'image/webp'), null)
    assert.equal(caminhoDaCapa(salao + '/..', nome, 'image/webp'), null)
    assert.equal(caminhoDaCapa(salao, 'capa', 'image/webp'), null)
    assert.equal(caminhoDaCapa(salao, 'ABCDEF12-2222-4333-8444-555555555555', 'image/webp'), null)
  })
})

describe('textos da capa', () => {
  it('situação sem foto, com foto e com a prévia', () => {
    assert.equal(textoDaSituacaoDaCapa({ temFoto: false, temPrevia: false }), 'Sem foto: a vitrine mostra a capa verde.')
    assert.match(textoDaSituacaoDaCapa({ temFoto: true, temPrevia: false }), /^A vitrine mostra esta foto/)
    assert.equal(textoDaSituacaoDaCapa({ temFoto: true, temPrevia: true }), 'Prévia: a foto ainda não foi salva.')
  })

  it('mensagens dos erros conhecidos e nada para os outros', () => {
    assert.equal(mensagemDaCapa('sem_permissao'), 'Só o dono muda a foto da capa.')
    assert.equal(mensagemDaCapa('sem_mudanca'), 'A capa já estava assim. A tela foi atualizada.')
    assert.equal(mensagemDaCapa('nao_abriu'), 'Não conseguimos abrir esta foto. Tente outra.')
    assert.equal(mensagemDaCapa('qualquer_outro'), null)
  })

  it('aviso depois de salvar e de tirar', () => {
    assert.equal(avisoDepoisDaCapa('salvar'), 'Foto da capa salva. A vitrine já mostra a foto nova.')
    assert.equal(avisoDepoisDaCapa('tirar'), 'Foto tirada. A vitrine voltou para a capa verde.')
  })
})
