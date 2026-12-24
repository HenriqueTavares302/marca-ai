import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import {
  avisoDeAbrirDeNovo,
  avisoDePassarDoFechamento,
  ehFechamentoDaAgenda,
  enderecoDoRegistroNoFechado,
  horariosDoFechamento,
  podeAbrirDeNovo,
  podeRegistrarNoFechado,
  textoDoFechamento,
  ultimoDiaDoFechamento,
} from './fechamentoQuePassou.js'

const agora = new Date('2026-12-23T15:20:00-03:00').getTime()
const hoje = '2026-12-23'

function fechamento(inicio, fim, motivo = 'ocupado', id = 7, profissional = 3) {
  return { id, profissional_id: profissional, inicio, fim, motivo: 'Fechado pela agenda', motivo_para_cliente: motivo }
}

describe('ehFechamentoDaAgenda', () => {
  it('só o atalho da Agenda (ocupado) conta como fechamento', () => {
    assert.ok(ehFechamentoDaAgenda(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00')))
    for (const motivo of ['folga', 'ferias', 'feriado', 'compromisso', 'curso', 'outro']) {
      assert.ok(!ehFechamentoDaAgenda(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00', motivo)))
    }
    assert.ok(!ehFechamentoDaAgenda(null))
  })
})

describe('podeAbrirDeNovo', () => {
  it('o que ainda não terminou abre como antes, de qualquer tipo', () => {
    assert.ok(podeAbrirDeNovo(fechamento('2026-12-23T15:00:00-03:00', '2026-12-23T16:00:00-03:00'), agora, hoje))
    assert.ok(podeAbrirDeNovo(fechamento('2026-12-24T09:00:00-03:00', '2026-12-24T10:00:00-03:00', 'folga'), agora, hoje))
  })
  it('o fechamento que já passou abre até 30 dias atrás pelo dia de Brasília', () => {
    assert.ok(podeAbrirDeNovo(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00'), agora, hoje))
    assert.ok(podeAbrirDeNovo(fechamento('2026-11-23T10:00:00-03:00', '2026-11-23T11:00:00-03:00'), agora, hoje))
    assert.ok(!podeAbrirDeNovo(fechamento('2026-11-22T10:00:00-03:00', '2026-11-22T11:00:00-03:00'), agora, hoje))
  })
  it('vale o último dia: o que vira a noite conta pelo dia em que termina, e a meia-noite fica no dia anterior', () => {
    assert.ok(podeAbrirDeNovo(fechamento('2026-11-22T23:00:00-03:00', '2026-11-23T01:00:00-03:00'), agora, hoje))
    assert.ok(!podeAbrirDeNovo(fechamento('2026-11-22T22:00:00-03:00', '2026-11-23T00:00:00-03:00'), agora, hoje))
    assert.equal(ultimoDiaDoFechamento(fechamento('2026-11-22T22:00:00-03:00', '2026-11-23T00:00:00-03:00')), '2026-11-22')
  })
  it('folga, férias e outros bloqueios que já passaram continuam sem o botão', () => {
    assert.ok(!podeAbrirDeNovo(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00', 'folga'), agora, hoje))
  })
})

describe('avisoDeAbrirDeNovo', () => {
  it('o texto diz o que volta a ficar livre', () => {
    assert.equal(
      avisoDeAbrirDeNovo(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00'), agora),
      'Horário que já passou não fica livre para os clientes.',
    )
    assert.equal(
      avisoDeAbrirDeNovo(fechamento('2026-12-23T15:00:00-03:00', '2026-12-23T16:00:00-03:00'), agora),
      'Os horários que ainda não passaram voltam a ficar livres para os clientes.',
    )
    assert.equal(
      avisoDeAbrirDeNovo(fechamento('2026-12-23T17:00:00-03:00', '2026-12-23T18:00:00-03:00'), agora),
      'Os horários voltam a ficar livres para os clientes.',
    )
  })
})

describe('horariosDoFechamento', () => {
  it('de intervalo em intervalo, do início do fechamento até antes do fim', () => {
    const lista = horariosDoFechamento(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:30:00-03:00'), agora, hoje, 30)
    assert.deepEqual(
      lista.map((item) => item.data + ' ' + item.minutos),
      ['2026-12-22 600', '2026-12-22 630', '2026-12-22 660'],
    )
  })
  it('no fechamento que ainda não terminou, só até agora', () => {
    const lista = horariosDoFechamento(fechamento('2026-12-23T14:20:00-03:00', '2026-12-23T17:00:00-03:00'), agora, hoje, 30)
    assert.deepEqual(lista.map((item) => item.minutos), [860, 890, 920])
  })
  it('o que ainda não começou e o que não é fechamento da Agenda ficam sem horários', () => {
    assert.deepEqual(horariosDoFechamento(fechamento('2026-12-23T16:00:00-03:00', '2026-12-23T17:00:00-03:00'), agora, hoje, 30), [])
    assert.deepEqual(horariosDoFechamento(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00', 'folga'), agora, hoje, 30), [])
    assert.ok(!podeRegistrarNoFechado(fechamento('2026-12-23T16:00:00-03:00', '2026-12-23T17:00:00-03:00'), agora, hoje, 30))
  })
  it('dias de mais de 30 dias atrás ficam de fora, mesmo no fechamento que vira a noite', () => {
    const lista = horariosDoFechamento(fechamento('2026-11-22T23:00:00-03:00', '2026-11-23T01:00:00-03:00'), agora, hoje, 30)
    assert.deepEqual(lista.map((item) => item.data + ' ' + item.minutos), ['2026-11-23 0', '2026-11-23 30'])
    assert.ok(!podeRegistrarNoFechado(fechamento('2026-11-22T10:00:00-03:00', '2026-11-22T11:00:00-03:00'), agora, hoje, 30))
  })
  it('intervalo inválido usa 30 minutos', () => {
    assert.equal(horariosDoFechamento(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00'), agora, hoje, null).length, 2)
  })
})

describe('enderecoDoRegistroNoFechado', () => {
  it('leva ao Novo agendamento com o dia, a hora, o profissional e o fechamento', () => {
    assert.equal(
      enderecoDoRegistroNoFechado(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T11:00:00-03:00'), agora, hoje, 30),
      '/salao/novo?data=2026-12-22&hora=10:00&profissional=3&fechamento=7',
    )
    assert.equal(enderecoDoRegistroNoFechado(fechamento('2026-12-24T10:00:00-03:00', '2026-12-24T11:00:00-03:00'), agora, hoje, 30), null)
  })
})

describe('textoDoFechamento', () => {
  it('o período fechado em um dia ou virando a noite', () => {
    assert.equal(
      textoDoFechamento(fechamento('2026-12-22T10:00:00-03:00', '2026-12-22T12:00:00-03:00')),
      'Horário fechado: Ter, 22 de dez, das 10:00 às 12:00.',
    )
    assert.equal(
      textoDoFechamento(fechamento('2026-12-22T22:00:00-03:00', '2026-12-23T00:00:00-03:00')),
      'Horário fechado: Ter, 22 de dez, das 22:00 às 24:00.',
    )
    assert.equal(
      textoDoFechamento(fechamento('2026-12-22T23:00:00-03:00', '2026-12-23T01:00:00-03:00')),
      'Horário fechado: Ter, 22 de dez às 23:00 até Qua, 23 de dez às 01:00.',
    )
  })
})

describe('avisoDePassarDoFechamento', () => {
  const f = fechamento('2026-12-22T15:00:00-03:00', '2026-12-22T16:00:00-03:00')
  const as = (hora) => new Date('2026-12-22T' + hora + ':00-03:00').getTime()

  it('avisa quando o atendimento passa do fim do fechamento', () => {
    assert.equal(
      avisoDePassarDoFechamento(f, as('15:30'), 60),
      'Com esses serviços, o atendimento vai até 16:30 e passa do fim do fechamento (16:00). Das 16:00 às 16:30 a agenda precisa estar livre: se tiver outro atendimento ou bloqueio, o registro não é feito.',
    )
  })

  it('fica vazio quando o atendimento cabe no fechamento ou termina junto com ele', () => {
    assert.equal(avisoDePassarDoFechamento(f, as('15:00'), 30), '')
    assert.equal(avisoDePassarDoFechamento(f, as('15:30'), 30), '')
  })

  it('fica vazio sem fechamento da Agenda', () => {
    assert.equal(avisoDePassarDoFechamento(null, as('15:30'), 60), '')
    assert.equal(avisoDePassarDoFechamento(fechamento(f.inicio, f.fim, 'folga'), as('15:30'), 60), '')
  })

  it('o fechamento que termina à meia-noite aparece como 24:00', () => {
    const noite = fechamento('2026-12-22T23:00:00-03:00', '2026-12-23T00:00:00-03:00')
    assert.match(avisoDePassarDoFechamento(noite, as('23:30'), 60), /vai até 00:30 e passa do fim do fechamento \(24:00\)/)
  })
})
