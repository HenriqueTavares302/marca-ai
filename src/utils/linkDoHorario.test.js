import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { horarioRecebeLink, linkPedeOSalao, mensagemDoLinkDoHorario, textoDaSituacaoDoLink } from './linkDoHorario.js'

describe('mensagemDoLinkDoHorario', () => {
  it('os erros do link mandam falar com o salão', () => {
    assert.equal(mensagemDoLinkDoHorario('link_usado'), 'Este link já foi usado. Fale com o salão.')
    assert.equal(mensagemDoLinkDoHorario('link_invalido'), 'Este link não vale mais. Fale com o salão.')
    assert.equal(mensagemDoLinkDoHorario('muitos_pedidos'), 'Muitas tentativas. Tente de novo mais tarde.')
    assert.equal(mensagemDoLinkDoHorario('qualquer_outro'), 'Não conseguimos abrir o link agora. Tente de novo.')
    assert.ok(linkPedeOSalao('link_usado') && linkPedeOSalao('link_invalido') && linkPedeOSalao('muitos_pedidos'))
    assert.ok(!linkPedeOSalao('sem_internet'))
  })
})

describe('textoDaSituacaoDoLink', () => {
  const agora = new Date('2026-12-19T15:00:00-03:00').getTime()
  it('sem link, criado, usado e vencido', () => {
    assert.equal(textoDaSituacaoDoLink(null, agora), 'Link do horário: ainda não enviado')
    assert.equal(
      textoDaSituacaoDoLink({ criado_em: '2026-12-19T13:30:00Z', usado_em: null, usos: 0, vence_em: '2026-12-26T13:30:00Z' }, agora),
      'Link do horário: criado em 19/12 às 10:30, ainda não usado',
    )
    assert.equal(
      textoDaSituacaoDoLink({ criado_em: '2026-12-19T13:30:00Z', usado_em: '2026-12-19T13:32:00Z', usos: 1, vence_em: '2026-12-26T13:30:00Z' }, agora),
      'Link do horário: usado em 19/12 às 10:32',
    )
    assert.equal(
      textoDaSituacaoDoLink({ criado_em: '2026-12-19T13:30:00Z', usado_em: '2026-12-19T13:32:00Z', usos: 2, vence_em: '2026-12-26T13:30:00Z' }, agora),
      'Link do horário: usado em 19/12 às 10:32 (aberto 2 vezes)',
    )
    assert.equal(
      textoDaSituacaoDoLink({ criado_em: '2026-12-10T13:30:00Z', usado_em: null, usos: 0, vence_em: '2026-12-17T13:30:00Z' }, agora),
      'Link do horário: venceu sem ser usado',
    )
  })
})

describe('horarioRecebeLink', () => {
  it('só o horário marcado pelo app fica sem link', () => {
    assert.equal(horarioRecebeLink({ origem: 'app' }), false)
    assert.equal(horarioRecebeLink({ origem: 'balcao' }), true)
    assert.equal(horarioRecebeLink({ origem: null }), true)
    assert.equal(horarioRecebeLink(null), false)
  })
})
