import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { camposQueMudaram, dadosParaOBanco, opcoesDaAntecedencia, opcoesDoCancelamento } from './dadosDoSalao.js'

const formulario = {
  nome: 'Salão Exemplo',
  descricao: '',
  endereco: 'Rua Exemplo, 100',
  whatsapp: '(00) 90000-0001',
  intervalo: 30,
  antecedencia: 60,
  cancelamento: 0,
  prazoParaAgendar: 90,
  limiteDeAgendamentos: 0,
  mostrarAvaliacoes: false,
  agendaDesde: null,
  agendaAte: null,
  concluirSozinho: null,
  listaDeEspera: true,
}

describe('camposQueMudaram', () => {
  const salvos = dadosParaOBanco(formulario)

  it('sem mudança, não manda nada', () => {
    assert.deepEqual(camposQueMudaram(dadosParaOBanco({ ...formulario }), salvos), {})
  })

  it('mudando só a faixa da agenda, não manda o prazo de cancelamento', () => {
    const mudaram = camposQueMudaram(dadosParaOBanco({ ...formulario, agendaDesde: 360, agendaAte: 1380 }), salvos)
    assert.deepEqual(mudaram, { agenda_desde: '06:00', agenda_ate: '23:00' })
  })

  it('manda o prazo de cancelamento quando ele muda, inclusive para 0', () => {
    const outro = dadosParaOBanco({ ...formulario, cancelamento: 120 })
    assert.deepEqual(camposQueMudaram(outro, salvos), { cancelamento_minimo_minutos: 120 })
    assert.deepEqual(camposQueMudaram(salvos, outro), { cancelamento_minimo_minutos: 0 })
  })

  it('espaços a mais no nome não contam como mudança', () => {
    assert.deepEqual(camposQueMudaram(dadosParaOBanco({ ...formulario, nome: '  Salão   Exemplo ' }), salvos), {})
  })
})

describe('opção 0 dos prazos', () => {
  it('a antecedência e o cancelamento têm textos diferentes', () => {
    assert.equal(opcoesDaAntecedencia(60)[0].texto, 'Sem antecedência (até a hora do horário)')
    assert.equal(opcoesDoCancelamento(0)[0].texto, 'Até a hora do horário')
  })
})
