import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import {
  formaInicialAoConcluir,
  formaValida,
  listarSemForma,
  mensagemDoErroDaForma,
  semFormaInformada,
  textoDaFormaSalva,
  textoDoBotaoSemForma,
} from './formaRecebida.js'

describe('formaValida e semFormaInformada', () => {
  it('aceita só as quatro formas', () => {
    for (const forma of ['dinheiro', 'pix', 'debito', 'credito']) assert.equal(formaValida(forma), true)
    for (const forma of ['boleto', '', null, undefined]) assert.equal(formaValida(forma), false)
  })

  it('só o concluído sem forma conta como sem forma', () => {
    assert.equal(semFormaInformada({ status: 'concluido', forma_recebida: null }), true)
    assert.equal(semFormaInformada({ status: 'concluido', forma_recebida: 'pix' }), false)
    assert.equal(semFormaInformada({ status: 'agendado', forma_recebida: null }), false)
    assert.equal(semFormaInformada({ status: 'faltou', forma_recebida: null }), false)
  })
})

describe('formaInicialAoConcluir', () => {
  it('vem com Pix marcado quando o Pix pelo app já foi pago', () => {
    assert.equal(formaInicialAoConcluir({ forma_pagamento: 'pix', pago: true }), 'pix')
  })

  it('vem sem forma quando o Pix ainda não foi pago ou o pagamento é no salão', () => {
    assert.equal(formaInicialAoConcluir({ forma_pagamento: 'pix', pago: false }), '')
    assert.equal(formaInicialAoConcluir({ forma_pagamento: 'salao', pago: true }), '')
    assert.equal(formaInicialAoConcluir({ forma_pagamento: 'salao', pago: false }), '')
  })
})

describe('textos da forma', () => {
  it('confirma a forma salva pelo nome', () => {
    assert.equal(textoDaFormaSalva('pix'), 'Forma recebida salva: Pix.')
    assert.equal(textoDaFormaSalva('credito'), 'Forma recebida salva: Cartão de crédito.')
    assert.equal(textoDaFormaSalva('boleto'), 'Forma recebida salva.')
  })

  it('explica os erros do banco', () => {
    assert.equal(mensagemDoErroDaForma('mudanca_invalida'), 'Este atendimento não está mais concluído. A tela foi atualizada.')
    assert.equal(mensagemDoErroDaForma('nao_encontrado'), 'Você não pode mudar a forma deste atendimento.')
    assert.equal(mensagemDoErroDaForma('sem_internet'), 'Sem internet. Confira a conexão e tente de novo.')
    assert.equal(mensagemDoErroDaForma('erro_inesperado'), 'Não conseguimos salvar a forma. Tente de novo.')
  })

  it('conta os atendimentos sem forma no botão', () => {
    assert.equal(textoDoBotaoSemForma(1), 'Ver o atendimento sem forma')
    assert.equal(textoDoBotaoSemForma(3), 'Ver os 3 atendimentos sem forma')
  })
})

describe('listarSemForma', () => {
  it('lista só os concluídos sem forma, do mais recente ao mais antigo', () => {
    const lista = listarSemForma([
      { id: 1, status: 'concluido', forma_recebida: null, inicio: '2026-12-10T13:00:00Z' },
      { id: 2, status: 'concluido', forma_recebida: 'pix', inicio: '2026-12-11T13:00:00Z' },
      { id: 3, status: 'concluido', forma_recebida: null, inicio: '2026-12-12T13:00:00Z' },
      { id: 4, status: 'agendado', forma_recebida: null, inicio: '2026-12-13T13:00:00Z' },
      { id: 5, status: 'concluido', forma_recebida: null, inicio: '2026-12-12T13:00:00Z' },
    ])
    assert.deepEqual(lista.map((item) => item.id), [5, 3, 1])
  })
})
