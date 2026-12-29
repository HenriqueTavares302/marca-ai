import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import {
  caminhosDaFotoDoCorte,
  chegouNoLimite,
  descricaoDaFotoDoCorte,
  mensagemDasFotosDoCorte,
  mexeNasFotosDoCorte,
  primeirasPorAtendimento,
  recebeFotoDoCorte,
  textoDaQuantidade,
  textoDasOutras,
} from './fotosDoCorte.js'

const agora = Date.parse('2026-12-28T15:00:00Z')
const atendimento = { profissional_id: 2, status: 'concluido', inicio: '2026-12-28T14:00:00Z', cliente: { removido_em: null } }
const ana = { papel: 'profissional', profissionalId: 2, agora }

describe('quem coloca foto no atendimento', () => {
  it('a profissional do atendimento e o dono', () => {
    assert.equal(recebeFotoDoCorte(atendimento, ana), true)
    assert.equal(recebeFotoDoCorte(atendimento, { papel: 'dono', profissionalId: 1, agora }), true)
  })

  it('outra profissional ou quem não é da equipe não', () => {
    assert.equal(recebeFotoDoCorte(atendimento, { ...ana, profissionalId: 3 }), false)
    assert.equal(mexeNasFotosDoCorte({ profissional_id: null }, { papel: null, profissionalId: null }), false)
  })

  it('só concluído ou agendado que já começou', () => {
    assert.equal(recebeFotoDoCorte({ ...atendimento, status: 'agendado' }, ana), true)
    assert.equal(recebeFotoDoCorte({ ...atendimento, status: 'agendado', inicio: '2026-12-28T15:00:01Z' }, ana), false)
    assert.equal(recebeFotoDoCorte({ ...atendimento, status: 'cancelado' }, ana), false)
    assert.equal(recebeFotoDoCorte({ ...atendimento, status: 'faltou' }, ana), false)
  })

  it('cliente com os dados removidos não recebe foto', () => {
    assert.equal(recebeFotoDoCorte({ ...atendimento, cliente: { removido_em: '2026-12-01T00:00:00Z' } }, ana), false)
  })
})

describe('fotos na tela', () => {
  it('o limite de 5 conta só as fotos da equipe', () => {
    const equipe = Array.from({ length: 4 }, () => ({ origem: 'equipe' }))
    assert.equal(chegouNoLimite(equipe), false)
    assert.equal(chegouNoLimite([...equipe, { origem: 'cliente' }]), false)
    assert.equal(chegouNoLimite([...equipe, { origem: 'equipe' }]), true)
  })

  it('o +N aparece só a partir da segunda foto', () => {
    assert.equal(textoDasOutras(1), '')
    assert.equal(textoDasOutras(2), '+1')
    assert.equal(textoDasOutras(5), '+4')
  })

  it('textos da quantidade e da descrição', () => {
    assert.equal(textoDaQuantidade(1), '1 foto')
    assert.equal(textoDaQuantidade(5), '5 fotos')
    assert.equal(descricaoDaFotoDoCorte(0, 3), 'Foto do corte, 1 de 3')
  })

  it('junta por atendimento com a primeira foto de cada um', () => {
    const a1 = { id: 1, agendamento_id: 10 }
    const b1 = { id: 2, agendamento_id: 20 }
    const a2 = { id: 3, agendamento_id: 10 }
    assert.deepEqual(primeirasPorAtendimento([a1, b1, a2]), [
      { agendamento_id: 10, total: 2, primeira: a1 },
      { agendamento_id: 20, total: 1, primeira: b1 },
    ])
    assert.deepEqual(primeirasPorAtendimento([]), [])
  })
})

describe('caminhos dos arquivos', () => {
  const salao = '00000000-0000-4000-8000-000000000001'
  const nome = '11111111-2222-4333-8444-555555555555'

  it('ficam na pasta do salão, com a miniatura do mesmo nome', () => {
    assert.deepEqual(caminhosDaFotoDoCorte(salao, nome, 'image/webp', 'image/jpeg'), {
      grande: salao + '/equipe-' + nome + '.webp',
      miniatura: salao + '/equipe-' + nome + '-mini.jpg',
    })
  })

  it('sem salão ou com nome estranho não monta caminho', () => {
    assert.equal(caminhosDaFotoDoCorte(null, nome, 'image/webp', 'image/webp'), null)
    assert.equal(caminhosDaFotoDoCorte(salao, '../x', 'image/webp', 'image/webp'), null)
  })
})

describe('mensagens', () => {
  it('a recusa da sexta foto diz o que fazer', () => {
    assert.equal(mensagemDasFotosDoCorte('fotos_demais'), 'Este atendimento já tem as 5 fotos. Para colocar outra, tire uma.')
  })

  it('código desconhecido fica com a mensagem geral do app', () => {
    assert.equal(mensagemDasFotosDoCorte('sem_internet'), null)
  })
})
