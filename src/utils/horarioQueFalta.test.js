import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { avisoAntesDeInstalar, conviteDepoisDeAgendar, motivosDoHorarioQueFalta } from './horarioQueFalta.js'

describe('motivosDoHorarioQueFalta', () => {
  it('sem conta, explica o balcão, o aparelho e o caminho do login por e-mail', () => {
    const motivos = motivosDoHorarioQueFalta(false)
    assert.equal(motivos.length, 3)
    assert.match(motivos[0], /aparece aqui depois que você abre o link do horário/)
    assert.match(motivos[1], /No iPhone, o app instalado e o Safari são separados/)
    assert.equal(motivos[2], 'Entre com seu e-mail no aparelho onde você agendou. Depois, entre com o mesmo e-mail aqui.')
  })

  it('com conta, pede para entrar com o mesmo e-mail no aparelho onde agendou', () => {
    const motivos = motivosDoHorarioQueFalta(true)
    assert.equal(motivos.length, 3)
    assert.equal(motivos[2], 'Entre com este e-mail também no aparelho onde você agendou.')
  })
})

describe('conviteDepoisDeAgendar', () => {
  it('fala de outro celular e do app', () => {
    assert.equal(conviteDepoisDeAgendar, 'Para ver este horário em outro celular ou no app, entre com seu e-mail.')
  })
})

describe('avisoAntesDeInstalar', () => {
  it('no iPhone sem conta, pede o e-mail antes de instalar', () => {
    assert.equal(avisoAntesDeInstalar('iphone', true, 'sucesso'), 'Antes de instalar, entre com seu e-mail para ver este horário no app.')
    assert.equal(avisoAntesDeInstalar('iphone', true, 'meus'), 'Antes de instalar, entre com seu e-mail para ver seus horários no app.')
  })

  it('com conta aberta, no Android, no computador ou já instalado, não mostra nada', () => {
    assert.equal(avisoAntesDeInstalar('iphone', false, 'sucesso'), '')
    assert.equal(avisoAntesDeInstalar('android', true, 'sucesso'), '')
    assert.equal(avisoAntesDeInstalar('botao', true, 'meus'), '')
    assert.equal(avisoAntesDeInstalar('computador', true, 'meus'), '')
    assert.equal(avisoAntesDeInstalar('instalado', true, 'meus'), '')
  })
})
