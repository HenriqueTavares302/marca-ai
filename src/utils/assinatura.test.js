import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { formatarPreco } from './formatos.js'
import {
  agendaDoBloqueio,
  avisoDaAssinatura,
  contatoDoSuporte,
  formatarDataDoBanco,
  linhasDaAssinatura,
  linkDigitadoConfere,
  mensagemDaAssinatura,
  pagamentoDaAssinatura,
  textoDoValorDoPlano,
  textosDoBloqueio,
} from './assinatura.js'

const base = {
  status: 'teste',
  fase: 'em_dia',
  nome_do_plano: 'Individual',
  periodo: 'mensal',
  vencimento: '2027-01-16',
  dias_para_vencer: 30,
  dias_de_atraso: 0,
  profissionais_agora: 1,
  valor_da_proxima_cobranca: 29.9,
}

describe('formatarDataDoBanco', () => {
  it('troca AAAA-MM-DD por DD/MM/AAAA', () => {
    assert.equal(formatarDataDoBanco('2027-01-16'), '16/01/2027')
  })
  it('devolve vazio para o que não é data', () => {
    assert.equal(formatarDataDoBanco(null), '')
    assert.equal(formatarDataDoBanco('16/01/2027'), '')
  })
})

describe('textoDoValorDoPlano', () => {
  it('mensal e anual', () => {
    assert.equal(textoDoValorDoPlano(29.9, 'mensal'), formatarPreco(29.9) + '/mês')
    assert.equal(textoDoValorDoPlano('299.00', 'anual'), formatarPreco(299) + '/ano')
  })
  it('sem valor fica vazio', () => {
    assert.equal(textoDoValorDoPlano(null, 'mensal'), '')
    assert.equal(textoDoValorDoPlano('abc', 'mensal'), '')
  })
})

describe('linhasDaAssinatura', () => {
  it('nada para quem não é dono', () => {
    assert.equal(linhasDaAssinatura(null), null)
  })

  it('em teste mostra o plano, o valor e até quando vai o teste', () => {
    assert.deepEqual(linhasDaAssinatura(base), {
      plano: 'Plano: Individual · ' + formatarPreco(29.9) + '/mês',
      situacao: 'Teste grátis até 16/01/2027',
      aviso: '',
      atrasada: false,
    })
  })

  it('ativa mostra o próximo vencimento', () => {
    const linhas = linhasDaAssinatura({ ...base, status: 'ativa', nome_do_plano: 'Salão', valor_da_proxima_cobranca: 499, periodo: 'anual' })
    assert.equal(linhas.plano, 'Plano: Salão · ' + formatarPreco(499) + '/ano')
    assert.equal(linhas.situacao, 'Próximo vencimento: 16/01/2027')
  })

  it('na semana do vencimento avisa quantos dias faltam', () => {
    assert.equal(linhasDaAssinatura({ ...base, status: 'ativa', fase: 'aviso', dias_para_vencer: 1 }).aviso, 'Faltam 1 dia.')
    assert.equal(linhasDaAssinatura({ ...base, status: 'ativa', fase: 'aviso', dias_para_vencer: 7 }).aviso, 'Faltam 7 dias.')
    assert.equal(linhasDaAssinatura({ ...base, status: 'ativa', fase: 'aviso', dias_para_vencer: 0 }).aviso, 'Vence hoje.')
  })

  it('atrasada mostra há quantos dias', () => {
    assert.deepEqual(linhasDaAssinatura({ ...base, status: 'atrasada', fase: 'tolerancia', dias_de_atraso: 1 }), {
      plano: 'Plano: Individual · ' + formatarPreco(29.9) + '/mês',
      situacao: 'Atrasada há 1 dia',
      aviso: '',
      atrasada: true,
    })
    assert.equal(linhasDaAssinatura({ ...base, status: 'atrasada', fase: 'painel_bloqueado', dias_de_atraso: 12 }).situacao, 'Atrasada há 12 dias')
  })

  it('isenta mostra só "Plano: isento"', () => {
    assert.deepEqual(linhasDaAssinatura({ status: 'isenta', fase: 'isenta' }), {
      plano: 'Plano: isento',
      situacao: '',
      aviso: '',
      atrasada: false,
    })
  })

  it('preço combinado aparece como o valor da próxima cobrança', () => {
    assert.equal(linhasDaAssinatura({ ...base, valor_da_proxima_cobranca: 20 }).plano, 'Plano: Individual · ' + formatarPreco(20) + '/mês')
  })

  it('resposta sem nome do plano não mostra o cartão', () => {
    assert.equal(linhasDaAssinatura({ ...base, nome_do_plano: null }), null)
  })
})

describe('cancelada no cartão', () => {
  it('mostra até quando o salão funciona', () => {
    assert.equal(
      linhasDaAssinatura({ ...base, status: 'ativa', cancelada_em: '2026-12-18T10:00:00Z' }).situacao,
      'Cancelada. O salão funciona até 16/01/2027.',
    )
  })
})

describe('avisoDaAssinatura', () => {
  const suporte = { whatsapp_do_suporte: '5500900000000', email_do_suporte: 'suporte@exemplo.com' }

  it('nada para isento, em dia ou sem resposta', () => {
    assert.equal(avisoDaAssinatura(null), null)
    assert.equal(avisoDaAssinatura({ status: 'isenta', fase: 'isenta' }), null)
    assert.equal(avisoDaAssinatura({ ...base, status: 'ativa' }), null)
  })

  it('na semana do vencimento mostra o valor e a data', () => {
    const aviso = avisoDaAssinatura({ ...base, status: 'ativa', fase: 'aviso', dias_para_vencer: 3, ...suporte })
    assert.equal(aviso.titulo, 'Sua assinatura vence em 3 dias')
    assert.equal(aviso.linhas[0], 'Vencimento: 16/01/2027. Valor: ' + formatarPreco(29.9) + '/mês.')
    assert.equal(aviso.linhas.length, 1)
    assert.deepEqual(aviso.contato, { linkDoWhatsapp: '', linkDoEmail: '', email: '' })
  })

  it('hoje e amanhã', () => {
    assert.equal(avisoDaAssinatura({ ...base, status: 'ativa', fase: 'aviso', dias_para_vencer: 0 }).titulo, 'Sua assinatura vence hoje')
    assert.equal(avisoDaAssinatura({ ...base, status: 'ativa', fase: 'aviso', dias_para_vencer: 1 }).titulo, 'Sua assinatura vence amanhã')
  })

  it('teste grátis no fim', () => {
    const aviso = avisoDaAssinatura({ ...base, fase: 'aviso', dias_para_vencer: 2 })
    assert.equal(aviso.titulo, 'Seu teste grátis termina em 2 dias')
    assert.equal(aviso.linhas.length, 1)
    assert.equal(aviso.contato.linkDoWhatsapp, '')
  })

  it('atrasada com o interruptor ligado diz até quando pagar', () => {
    const aviso = avisoDaAssinatura({ ...base, status: 'atrasada', fase: 'tolerancia', dias_de_atraso: 2, vencimento: '2026-12-16', bloqueio_ligado: true })
    assert.equal(aviso.tipo, 'atraso')
    assert.equal(aviso.linhas[0], 'Venceu em 16/12/2026 (há 2 dias). Valor: ' + formatarPreco(29.9) + '/mês.')
    assert.equal(aviso.linhas[1], 'Pague até 23/12/2026 para a agenda continuar aberta.')
  })

  it('atrasada com o interruptor desligado não fala de fechar', () => {
    const aviso = avisoDaAssinatura({ ...base, status: 'atrasada', fase: 'painel_bloqueado', dias_de_atraso: 45, bloqueio_ligado: false })
    assert.equal(aviso.linhas.some((linha) => /aberta|fech/.test(linha)), false)
  })

  it('cancelada diz até quando funciona', () => {
    const aviso = avisoDaAssinatura({ ...base, status: 'ativa', cancelada_em: '2026-12-18T10:00:00Z' })
    assert.equal(aviso.tipo, 'cancelada')
    assert.equal(aviso.linhas[0], 'O salão funciona normalmente até 16/01/2027.')
  })

  it('contato fora do formato não vira link', () => {
    const contato = contatoDoSuporte({ whatsapp_do_suporte: 'javascript:x', email_do_suporte: 'sem arroba' })
    assert.deepEqual(contato, { linkDoWhatsapp: '', linkDoEmail: '', email: '' })
  })
})

describe('textosDoBloqueio', () => {
  it('nada quando não está bloqueado', () => {
    assert.equal(textosDoBloqueio({ bloqueado: false }), null)
    assert.equal(textosDoBloqueio(null), null)
  })

  it('funcionário não vê valores', () => {
    const textos = textosDoBloqueio({ bloqueado: true, dono: false, motivo: 'atraso', whatsapp_do_suporte: '5500900000000' })
    assert.equal(textos.titulo, 'O painel do salão está fechado')
    assert.equal(textos.linhas[0], 'Por enquanto, a agenda não pode ser mudada por aqui. Seus próximos horários estão abaixo.')
    assert.equal(textos.linhas.join(' ').includes('R$'), false)
    assert.equal(textos.contato.linkDoWhatsapp, '')
  })

  it('dono atrasado vê data, dias e valor', () => {
    const textos = textosDoBloqueio({
      bloqueado: true,
      dono: true,
      motivo: 'atraso',
      vencimento: '2026-12-01',
      dias_de_atraso: 17,
      valor_da_proxima_cobranca: 29.9,
      vitrine_fechada: false,
    })
    assert.equal(textos.linhas[0], 'A assinatura venceu em 01/12/2026 (há 17 dias). Valor: ' + formatarPreco(29.9) + '.')
    assert.equal(textos.linhas[1], 'Os clientes continuam marcando pela vitrine.')
  })

  it('cancelada e exclusão', () => {
    assert.equal(
      textosDoBloqueio({ bloqueado: true, dono: true, motivo: 'cancelada', vencimento: '2026-12-01' }).titulo,
      'Sua assinatura foi cancelada',
    )
    assert.equal(
      textosDoBloqueio({ bloqueado: true, dono: true, motivo: 'exclusao', exclusao_em: '2027-01-17T15:00:00Z' }).titulo,
      'O salão será excluído em 17/01/2027',
    )
  })
})

describe('linkDigitadoConfere', () => {
  it('aceita espaços e maiúsculas', () => {
    assert.equal(linkDigitadoConfere(' Salao-Exemplo ', 'salao-exemplo'), true)
    assert.equal(linkDigitadoConfere('outro', 'salao-exemplo'), false)
    assert.equal(linkDigitadoConfere('x', null), false)
  })
})

describe('mensagemDaAssinatura', () => {
  it('textos próprios e o padrão', () => {
    assert.equal(mensagemDaAssinatura('senha_errada'), 'Senha incorreta. Digite a senha que você usa para entrar no app.')
    assert.equal(mensagemDaAssinatura('outro', 'Padrão'), 'Padrão')
  })
})

describe('agendaDoBloqueio', () => {
  it('junta por dia, com Hoje e Amanhã, no horário de Brasília', () => {
    const dias = agendaDoBloqueio(
      [
        { inicio: '2026-12-18T13:00:00Z', fim: '2026-12-18T13:30:00Z', cliente: 'Cliente Exemplo', servicos: 'Corte masculino', profissional: 'Roberto' },
        { inicio: '2026-12-19T02:30:00Z', fim: '2026-12-19T03:00:00Z', cliente: 'Cliente Exemplo 2', servicos: null, profissional: 'Ana' },
        { inicio: '2026-12-21T12:00:00Z', fim: null, cliente: 'Cliente removido', servicos: 'Barba', profissional: 'Ana' },
      ],
      '2026-12-18',
    )
    assert.deepEqual(
      dias.map((dia) => [dia.titulo, dia.horarios.map((h) => [h.hora, h.ate, h.cliente, h.servicos, h.profissional])]),
      [
        ['Hoje', [['10:00', '10:30', 'Cliente Exemplo', 'Corte masculino', 'Roberto'], ['23:30', '00:00', 'Cliente Exemplo 2', 'Sem serviço', 'Ana']]],
        ['Seg, 21 de dez', [['09:00', '', 'Cliente removido', 'Barba', 'Ana']]],
      ],
    )
  })

  it('amanhã', () => {
    assert.equal(agendaDoBloqueio([{ inicio: '2026-12-19T12:00:00Z', cliente: 'X' }], '2026-12-18')[0].titulo, 'Amanhã')
  })

  it('lista vazia ou errada', () => {
    assert.deepEqual(agendaDoBloqueio(null, '2026-12-18'), [])
    assert.deepEqual(agendaDoBloqueio([null, {}], '2026-12-18'), [])
  })
})

describe('pagamentoDaAssinatura', () => {
  it('com o suporte cadastrado, mostra os contatos', () => {
    const pagamento = pagamentoDaAssinatura({ ...base, status: 'ativa', whatsapp_do_suporte: '5500900000000', email_do_suporte: 'suporte@exemplo.com' })
    assert.equal(pagamento.texto, 'Para pagar, fale com o suporte do Marca Aí.')
    assert.equal(pagamento.contato.linkDoWhatsapp, 'https://wa.me/5500900000000')
    assert.equal(pagamento.contato.linkDoEmail, 'mailto:suporte@exemplo.com')
  })
  it('sem suporte cadastrado, manda falar com quem convidou', () => {
    assert.equal(pagamentoDaAssinatura({ ...base }).texto, 'Para pagar, fale com quem te convidou para o Marca Aí.')
  })
  it('nada para isento e cancelada', () => {
    assert.equal(pagamentoDaAssinatura({ status: 'isenta' }), null)
    assert.equal(pagamentoDaAssinatura({ ...base, cancelada_em: '2026-12-18T10:00:00Z' }), null)
    assert.equal(pagamentoDaAssinatura(null), null)
  })
})
