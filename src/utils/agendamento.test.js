import { afterEach, describe, it, mock } from 'node:test'
import assert from 'node:assert/strict'
import { textoDoLimiteParaAlterar } from './agendamento.js'

function agoraEm(instante) {
  mock.timers.reset()
  mock.timers.enable({ apis: ['Date'], now: new Date(instante) })
}

afterEach(() => {
  mock.timers.reset()
})

describe('textoDoLimiteParaAlterar', () => {
  it('limite de hoje', () => {
    agoraEm('2026-12-16T08:00:00-03:00')
    assert.equal(textoDoLimiteParaAlterar('2026-12-16T15:30:00-03:00', 0), 'Você pode cancelar ou remarcar até hoje, às 15:30')
    assert.equal(textoDoLimiteParaAlterar('2026-12-16T15:30:00-03:00', 120), 'Você pode cancelar ou remarcar até hoje, às 13:30')
  })

  it('limite de amanhã', () => {
    agoraEm('2026-12-16T08:00:00-03:00')
    assert.equal(textoDoLimiteParaAlterar('2026-12-17T09:15:00-03:00', 0), 'Você pode cancelar ou remarcar até amanhã, às 09:15')
    assert.equal(textoDoLimiteParaAlterar('2026-12-18T09:15:00-03:00', 1440), 'Você pode cancelar ou remarcar até amanhã, às 09:15')
  })

  it('limite em outro dia mostra o dia da semana e a data, mesmo no dia do horário', () => {
    agoraEm('2026-12-16T08:00:00-03:00')
    assert.equal(textoDoLimiteParaAlterar('2026-12-19T09:15:00-03:00', 0), 'Você pode cancelar ou remarcar até sábado, 19/12, às 09:15')
    assert.equal(textoDoLimiteParaAlterar('2026-12-20T09:15:00-03:00', 1440), 'Você pode cancelar ou remarcar até sábado, 19/12, às 09:15')
  })

  it('horário de amanhã com limite ainda hoje', () => {
    agoraEm('2026-12-16T08:00:00-03:00')
    assert.equal(textoDoLimiteParaAlterar('2026-12-17T08:00:00-03:00', 720), 'Você pode cancelar ou remarcar até hoje, às 20:00')
  })

  it('a virada do dia segue o horário de São Paulo', () => {
    agoraEm('2026-12-16T22:30:00-03:00')
    assert.equal(textoDoLimiteParaAlterar('2026-12-17T00:30:00-03:00', 0), 'Você pode cancelar ou remarcar até amanhã, às 00:30')
    assert.equal(textoDoLimiteParaAlterar('2026-12-17T00:30:00-03:00', 120), 'Você pode cancelar ou remarcar até hoje, às 22:30')
  })

  it('lê a data no formato que o banco manda', () => {
    agoraEm('2026-12-16T08:00:00-03:00')
    assert.equal(textoDoLimiteParaAlterar('2026-12-16T18:30:00+00:00', 0), 'Você pode cancelar ou remarcar até hoje, às 15:30')
  })

  it('não mostra nada sem prazo ou com data que não dá para ler', () => {
    assert.equal(textoDoLimiteParaAlterar('2026-12-16T18:30:00+00:00', null), null)
    assert.equal(textoDoLimiteParaAlterar('2026-12-16T18:30:00+00:00', undefined), null)
    assert.equal(textoDoLimiteParaAlterar('2026-12-16T18:30:00+00:00', -5), null)
    assert.equal(textoDoLimiteParaAlterar('sem data', 0), null)
  })
})
