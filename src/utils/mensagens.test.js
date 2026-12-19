import { afterEach, describe, it, mock } from 'node:test'
import assert from 'node:assert/strict'
import {
  diaDaMensagem,
  mensagemDaEdicaoPelaEquipe,
  mensagemDeCancelamentoPelaEquipe,
  mensagemDeConfirmacaoDoBalcao,
  mensagemDeLembrete,
  mensagemDeQuemAgendou,
  mensagemDeRemarcacao,
  mensagemDeRemarcacaoPelaEquipe,
  mensagemDeVagaNaEspera,
  mensagemDosProximosHorarios,
} from './mensagens.js'

const salao = { nome: 'Salão Exemplo', endereco: '' }
const link = 'https://exemplo.com/salao-exemplo'

function agoraEm(instante) {
  mock.timers.reset()
  mock.timers.enable({ apis: ['Date'], now: new Date(instante) })
}

function confirmacao(inicio) {
  return mensagemDeConfirmacaoDoBalcao({
    nomeDoCliente: 'Maria Exemplo',
    salao,
    inicio,
    servicos: ['Corte'],
    linkDaVitrine: link,
  }).split('\n')[0]
}

afterEach(() => mock.timers.reset())

describe('dia nas mensagens da equipe', () => {
  it('horário de hoje', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    assert.equal(
      confirmacao('2026-12-16T15:00:00-03:00'),
      'Olá, Maria! Seu horário no Salão Exemplo está marcado para hoje (quarta, 16/12), às 15:00 (Corte).',
    )
  })

  it('horário que já passou hoje continua sendo hoje', () => {
    agoraEm('2026-12-16T18:00:00-03:00')
    assert.equal(diaDaMensagem('2026-12-16'), 'hoje (quarta, 16/12)')
  })

  it('horário de amanhã', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    assert.equal(
      confirmacao('2026-12-17T15:00:00-03:00'),
      'Olá, Maria! Seu horário no Salão Exemplo está marcado para amanhã (quinta, 17/12), às 15:00 (Corte).',
    )
  })

  it('depois de amanhã continua como antes', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    assert.equal(
      confirmacao('2026-12-18T15:00:00-03:00'),
      'Olá, Maria! Seu horário no Salão Exemplo está marcado para sexta, 18/12, às 15:00 (Corte).',
    )
  })

  it('perto da meia-noite vale o dia de Brasília', () => {
    agoraEm('2026-12-15T23:30:00-03:00')
    assert.equal(diaDaMensagem('2026-12-15'), 'hoje (terça, 15/12)')
    assert.equal(diaDaMensagem('2026-12-16'), 'amanhã (quarta, 16/12)')
    assert.equal(
      confirmacao('2026-12-16T00:30:00-03:00'),
      'Olá, Maria! Seu horário no Salão Exemplo está marcado para amanhã (quarta, 16/12), às 00:30 (Corte).',
    )
  })

  it('logo depois da meia-noite o dia já virou, mesmo com o UTC em outro dia', () => {
    agoraEm('2026-12-16T00:05:00-03:00')
    assert.equal(diaDaMensagem('2026-12-15'), 'terça, 15/12')
    assert.equal(diaDaMensagem('2026-12-16'), 'hoje (quarta, 16/12)')
    assert.equal(diaDaMensagem('2026-12-17'), 'amanhã (quinta, 17/12)')
    agoraEm('2026-12-16T22:30:00-03:00')
    assert.equal(
      confirmacao('2026-12-16T23:30:00-03:00'),
      'Olá, Maria! Seu horário no Salão Exemplo está marcado para hoje (quarta, 16/12), às 23:30 (Corte).',
    )
  })

  it('virada do mês', () => {
    agoraEm('2026-11-30T22:00:00-03:00')
    assert.equal(diaDaMensagem('2026-11-30'), 'hoje (segunda, 30/11)')
    assert.equal(diaDaMensagem('2026-12-01'), 'amanhã (terça, 01/12)')
    assert.equal(diaDaMensagem('2026-12-02'), 'quarta, 02/12')
  })

  it('virada do ano', () => {
    agoraEm('2026-12-31T20:00:00-03:00')
    assert.equal(diaDaMensagem('2026-12-31'), 'hoje (quinta, 31/12)')
    assert.equal(
      confirmacao('2027-01-01T10:00:00-03:00'),
      'Olá, Maria! Seu horário no Salão Exemplo está marcado para amanhã (sexta, 01/01), às 10:00 (Corte).',
    )
    assert.equal(diaDaMensagem('2027-01-02'), 'sábado, 02/01')
    agoraEm('2027-01-01T00:10:00-03:00')
    assert.equal(diaDaMensagem('2026-12-31'), 'quinta, 31/12')
    assert.equal(diaDaMensagem('2027-01-01'), 'hoje (sexta, 01/01)')
  })

  it('listas de horários, remarcação, cancelamento e edição', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    const horarios = ['2026-12-18T15:00:00-03:00', '2026-12-16T15:00:00-03:00', '2026-12-17T09:30:00-03:00']
    assert.deepEqual(
      mensagemDosProximosHorarios({ nomeDoCliente: 'Maria Exemplo', salao, horarios, linkDaVitrine: link }).split('\n').slice(1, 4),
      ['- hoje (quarta, 16/12), às 15:00', '- amanhã (quinta, 17/12), às 09:30', '- sexta, 18/12, às 15:00'],
    )
    assert.deepEqual(
      mensagemDeConfirmacaoDoBalcao({
        nomeDoCliente: 'Maria Exemplo',
        salao,
        inicio: '2026-12-16T15:00:00-03:00',
        servicos: [],
        linkDaVitrine: link,
        proximos: ['2026-12-17T15:00:00-03:00'],
      })
        .split('\n')
        .slice(0, 3),
      [
        'Olá, Maria! Seu horário no Salão Exemplo está marcado para hoje (quarta, 16/12), às 15:00.',
        'Também ficaram marcados:',
        '- amanhã (quinta, 17/12), às 15:00',
      ],
    )
    assert.equal(
      mensagemDeRemarcacaoPelaEquipe({
        nomeDoCliente: 'Maria Exemplo',
        salao,
        horarios: ['2026-12-17T15:00:00-03:00'],
        linkDaVitrine: link,
      }).split('\n')[0],
      'Olá, Maria! Seu horário no Salão Exemplo foi remarcado para amanhã (quinta, 17/12), às 15:00.',
    )
    assert.equal(
      mensagemDeCancelamentoPelaEquipe({
        nomeDoCliente: 'Maria Exemplo',
        salao,
        inicio: '2026-12-16T15:00:00-03:00',
        quantidade: 1,
        linkDaVitrine: link,
      }).split('\n')[0],
      'Olá, Maria! Seu horário no Salão Exemplo de hoje (quarta, 16/12), às 15:00 foi cancelado.',
    )
    assert.equal(
      mensagemDeCancelamentoPelaEquipe({
        nomeDoCliente: 'Maria Exemplo',
        salao,
        inicio: '2026-12-17T15:00:00-03:00',
        quantidade: 3,
        linkDaVitrine: link,
      }).split('\n')[0],
      'Olá, Maria! Seus horários no Salão Exemplo a partir de amanhã (quinta, 17/12), às 15:00 foram cancelados (3 horários).',
    )
    assert.equal(
      mensagemDaEdicaoPelaEquipe({
        nomeDoCliente: 'Maria Exemplo',
        salao,
        inicio: '2026-12-16T15:00:00-03:00',
        fim: '2026-12-16T16:00:00-03:00',
        servicos: [],
        valor: 'R$ 50,00',
        mudou: ['valor'],
        linkDaVitrine: link,
      }).split('\n')[0],
      'Olá, Maria! Seu horário no Salão Exemplo de hoje (quarta, 16/12), às 15:00 foi atualizado:',
    )
  })

  it('pedido de remarcação mantém o formato curto', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    const agendamento = (inicio) => ({ inicio, cliente: { nome: 'Maria Exemplo' } })
    assert.match(
      mensagemDeRemarcacao(agendamento('2026-12-16T15:00:00-03:00'), 'Salão Exemplo'),
      /remarcar seu horário de hoje \(qua, 16 de dez\) às 15:00\./,
    )
    assert.match(
      mensagemDeRemarcacao(agendamento('2026-12-17T15:00:00-03:00'), 'Salão Exemplo'),
      /remarcar seu horário de amanhã \(qui, 17 de dez\) às 15:00\./,
    )
    assert.match(
      mensagemDeRemarcacao(agendamento('2026-12-18T15:00:00-03:00'), 'Salão Exemplo'),
      /remarcar seu horário de sex, 18 de dez às 15:00\./,
    )
  })

  it('lembrete de amanhã não repete o amanhã', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    assert.equal(
      mensagemDeLembrete({ inicio: '2026-12-17T15:00:00-03:00', cliente: { nome: 'Maria Exemplo' } }, 'Salão Exemplo'),
      'Olá, Maria! Passando para lembrar do seu horário amanhã, quinta, 17/12, às 15:00 no Salão Exemplo. Até lá!',
    )
  })

  it('vaga na lista de espera', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    const vaga = (data) => mensagemDeVagaNaEspera({ nome: 'Maria Exemplo', data }, 'Salão Exemplo', 'https://exemplo.com/salao-exemplo')
    assert.equal(
      vaga('2026-12-16'),
      'Olá, Maria! Abriu um horário no Salão Exemplo hoje (quarta, 16/12). Para agendar: https://exemplo.com/salao-exemplo',
    )
    assert.equal(
      vaga('2026-12-17'),
      'Olá, Maria! Abriu um horário no Salão Exemplo amanhã (quinta, 17/12). Para agendar: https://exemplo.com/salao-exemplo',
    )
    assert.equal(
      vaga('2026-12-18'),
      'Olá, Maria! Abriu um horário no Salão Exemplo em sexta, 18/12. Para agendar: https://exemplo.com/salao-exemplo',
    )
    agoraEm('2026-12-31T23:30:00-03:00')
    assert.match(vaga('2027-01-01'), /no Salão Exemplo amanhã \(sexta, 01\/01\)\./)
  })

  it('mensagem do cliente para o salão não muda', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    assert.equal(
      mensagemDeQuemAgendou({ servicos: ['Corte'], profissional: 'Ana', inicio: '2026-12-16T15:00:00-03:00' }),
      'Olá! Acabei de agendar Corte com Ana para quarta, 16/12, às 15:00 pelo Marca Aí.',
    )
  })
})

describe('link do horário na confirmação do balcão', () => {
  it('a linha do link vem antes do link da vitrine, no singular ou no plural', () => {
    agoraEm('2026-12-16T12:00:00-03:00')
    const base = { nomeDoCliente: 'Maria Exemplo', salao, inicio: '2026-12-18T15:00:00-03:00', servicos: ['Corte'], linkDaVitrine: link }
    const comLink = mensagemDeConfirmacaoDoBalcao({ ...base, linkDoHorario: 'https://exemplo.com/salao-exemplo/horario#' + 'a'.repeat(64) }).split('\n')
    assert.equal(
      comLink[comLink.length - 2],
      'Para ver seu horário no app (o link funciona uma vez, só no seu celular): https://exemplo.com/salao-exemplo/horario#' + 'a'.repeat(64),
    )
    assert.equal(comLink[comLink.length - 1], 'Para agendar das próximas vezes: ' + link)
    const daSerie = mensagemDeConfirmacaoDoBalcao({ ...base, proximos: ['2026-12-25T15:00:00-03:00'], linkDoHorario: 'L' })
    assert.match(daSerie, /Para ver seus horários no app \(o link funciona uma vez, só no seu celular\): L\n/)
    assert.doesNotMatch(mensagemDeConfirmacaoDoBalcao(base), /link funciona uma vez/)
  })
})
