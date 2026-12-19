import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { formatarPreco } from './formatos.js'
import {
  avisoDepoisDoBloqueio,
  chavesDaSessaoDoAdmin,
  codigoDoAutenticadorVenceu,
  codigoDoErroDoAdmin,
  erroDoCodigoDigitado,
  errosDaTrocaDeSenha,
  explicacaoDoBloqueio,
  gruposDaJanelaDoBloqueio,
  lerValorEmReais,
  linhasDoSalao,
  mensagemDoAdmin,
  nomesEmAtraso,
  ordenarSaloes,
  passoDoAcesso,
  passouDoTempoSemUso,
  resumoDoAtraso,
  segredoEmGrupos,
  textoDoCartaoDoBloqueio,
  textoDoPagamento,
  textoDosVencimentos,
  tituloDaJanelaDoBloqueio,
  valorParaOCampo,
} from './admin.js'

const hora = 60 * 60 * 1000

describe('passoDoAcesso', () => {
  it('sem sessão pede o login', () => {
    assert.equal(passoDoAcesso({ temSessao: false }), 'entrar')
  })
  it('sem autenticador pede o cadastro', () => {
    assert.equal(passoDoAcesso({ temSessao: true, nivel: 'aal1', fatoresVerificados: 0 }), 'cadastrar')
  })
  it('mais de um autenticador para', () => {
    assert.equal(passoDoAcesso({ temSessao: true, nivel: 'aal2', fatoresVerificados: 2 }), 'fatores_demais')
  })
  it('aal1 pede o código', () => {
    assert.equal(passoDoAcesso({ temSessao: true, nivel: 'aal1', fatoresVerificados: 1 }), 'codigo')
  })
  it('aal2 com código velho pede o código de novo', () => {
    assert.equal(passoDoAcesso({ temSessao: true, nivel: 'aal2', fatoresVerificados: 1, codigoVenceu: true }), 'codigo')
  })
  it('aal2 com código recente libera', () => {
    assert.equal(passoDoAcesso({ temSessao: true, nivel: 'aal2', fatoresVerificados: 1, codigoVenceu: false }), 'pronto')
  })
})

describe('codigoDoAutenticadorVenceu', () => {
  const agora = Date.UTC(2026, 11, 17, 12)
  it('sem código na sessão venceu', () => {
    assert.equal(codigoDoAutenticadorVenceu([{ method: 'password', timestamp: agora / 1000 }], agora), true)
    assert.equal(codigoDoAutenticadorVenceu(undefined, agora), true)
  })
  it('código de 1 hora atrás ainda vale', () => {
    assert.equal(codigoDoAutenticadorVenceu([{ method: 'totp', timestamp: (agora - hora) / 1000 }], agora), false)
  })
  it('pede de novo 5 minutos antes das 8 horas, antes de o banco recusar', () => {
    assert.equal(codigoDoAutenticadorVenceu([{ method: 'totp', timestamp: (agora - 8 * hora + 6 * 60000) / 1000 }], agora), false)
    assert.equal(codigoDoAutenticadorVenceu([{ method: 'totp', timestamp: (agora - 8 * hora + 5 * 60000) / 1000 }], agora), true)
  })
  it('vale o código mais recente', () => {
    const metodos = [
      { method: 'totp', timestamp: (agora - 9 * hora) / 1000 },
      { method: 'totp', timestamp: (agora - hora) / 1000 },
    ]
    assert.equal(codigoDoAutenticadorVenceu(metodos, agora), false)
  })
})

describe('passouDoTempoSemUso', () => {
  it('30 minutos sem uso encerram', () => {
    assert.equal(passouDoTempoSemUso(0, 29 * 60000), false)
    assert.equal(passouDoTempoSemUso(0, 30 * 60000), true)
  })
})

describe('chavesDaSessaoDoAdmin', () => {
  it('só as chaves do admin, nunca as da equipe', () => {
    assert.deepEqual(
      chavesDaSessaoDoAdmin(['marca-ai:admin', 'marca-ai:admin-code-verifier', 'marca-ai:sessao', 'outra', null]),
      ['marca-ai:admin', 'marca-ai:admin-code-verifier'],
    )
  })
})

describe('erros', () => {
  it('reconhece só os códigos das funções do admin', () => {
    assert.equal(codigoDoErroDoAdmin('pagamento_repetido'), 'pagamento_repetido')
    assert.equal(codigoDoErroDoAdmin('permission denied for function admin_saloes'), null)
  })
  it('acesso negado tem a frase curta', () => {
    assert.equal(mensagemDoAdmin('acesso_negado'), 'Acesso negado.')
    assert.equal(mensagemDoAdmin('qualquer_coisa'), 'Algo deu errado. Tente de novo.')
  })
})

describe('campos', () => {
  it('código de 6 números', () => {
    assert.equal(erroDoCodigoDigitado('123456'), '')
    assert.equal(erroDoCodigoDigitado(' 123456 '), '')
    assert.notEqual(erroDoCodigoDigitado('12345'), '')
    assert.notEqual(erroDoCodigoDigitado('12a456'), '')
  })
  it('valor em reais', () => {
    assert.equal(lerValorEmReais('29,90'), 29.9)
    assert.equal(lerValorEmReais('20'), 20)
    assert.equal(lerValorEmReais('R$ 49.90'), 49.9)
    assert.equal(lerValorEmReais('100000'), 100000)
    assert.equal(lerValorEmReais('100000,01'), null)
    assert.equal(lerValorEmReais('0'), null)
    assert.equal(lerValorEmReais('1,234'), null)
    assert.equal(lerValorEmReais('1.234,56'), null)
    assert.equal(lerValorEmReais('-5'), null)
    assert.equal(lerValorEmReais(''), null)
  })
  it('valor para o campo', () => {
    assert.equal(valorParaOCampo(29.9), '29,90')
    assert.equal(valorParaOCampo('499'), '499,00')
    assert.equal(valorParaOCampo(null), '')
  })
  it('segredo em grupos de 4', () => {
    assert.equal(segredoEmGrupos('ABCDEFGHIJ'), 'ABCD EFGH IJ')
    assert.equal(segredoEmGrupos(''), '')
  })
})

describe('errosDaTrocaDeSenha', () => {
  it('tudo certo', () => {
    assert.deepEqual(errosDaTrocaDeSenha({ atual: 'senha-antiga-1', nova: 'senha-nova-123', repetida: 'senha-nova-123' }), {
      atual: '',
      nova: '',
      repetida: '',
    })
  })
  it('campos vazios', () => {
    const erros = errosDaTrocaDeSenha({ atual: '', nova: '', repetida: '' })
    assert.equal(erros.atual, 'Digite a senha atual.')
    assert.equal(erros.nova, 'Digite a senha nova.')
    assert.equal(erros.repetida, 'Digite a senha nova de novo.')
  })
  it('senha nova curta, igual à atual ou repetida diferente', () => {
    assert.equal(errosDaTrocaDeSenha({ atual: 'a', nova: 'curta-123', repetida: 'curta-123' }).nova, 'A senha nova precisa ter pelo menos 12 caracteres.')
    assert.equal(
      errosDaTrocaDeSenha({ atual: 'mesma-senha-123', nova: 'mesma-senha-123', repetida: 'mesma-senha-123' }).nova,
      'A senha nova precisa ser diferente da atual.',
    )
    assert.equal(errosDaTrocaDeSenha({ atual: 'a', nova: 'senha-nova-123', repetida: 'senha-nova-124' }).repetida, 'As duas senhas novas não são iguais.')
  })
})

describe('salões', () => {
  it('atrasados primeiro, do mais atrasado ao menos', () => {
    const lista = [
      { slug: 'a', dias_de_atraso: 0 },
      { slug: 'b', dias_de_atraso: 3 },
      { slug: 'c', status: 'isenta', dias_de_atraso: 0 },
      { slug: 'd', dias_de_atraso: 40 },
    ]
    assert.deepEqual(ordenarSaloes(lista).map((salao) => salao.slug), ['d', 'b', 'a', 'c'])
  })

  it('linhas de um salão em teste', () => {
    assert.deepEqual(
      linhasDoSalao({
        status: 'teste',
        plano: 'individual',
        plano_da_proxima_cobranca: 'salao',
        periodo: 'mensal',
        preco_personalizado: null,
        valor_da_proxima_cobranca: 49.9,
        vencimento: '2027-01-16',
        dias_de_atraso: 0,
        profissionais_agora: 2,
      }),
      ['Próxima cobrança: Salão · ' + formatarPreco(49.9) + '/mês', 'Teste até 16/01/2027', '2 profissionais contam hoje'],
    )
  })

  it('preço combinado e atraso', () => {
    assert.deepEqual(
      linhasDoSalao({
        status: 'atrasada',
        plano: 'individual',
        plano_da_proxima_cobranca: 'individual',
        periodo: 'mensal',
        preco_personalizado: 20,
        valor_da_proxima_cobranca: 20,
        vencimento: '2027-01-15',
        dias_de_atraso: 1,
        profissionais_agora: 1,
      }),
      [
        'Próxima cobrança: Individual · ' + formatarPreco(20) + '/mês (preço combinado)',
        'Vencimento: 15/01/2027',
        '1 dia de atraso',
        '1 profissional conta hoje',
      ],
    )
  })

  it('isento e sem assinatura', () => {
    assert.deepEqual(linhasDoSalao({ status: 'isenta', fase: 'isenta' }), ['Plano: isento'])
    assert.deepEqual(linhasDoSalao({ status: 'sem_assinatura' }), [])
  })
})

describe('pagamentos', () => {
  it('texto do pagamento e dos vencimentos', () => {
    const pagamento = { valor: 29.9, forma: 'pix', pago_em: '2026-12-15', vencimento_anterior: '2026-12-16', vencimento_novo: '2027-01-16' }
    assert.equal(textoDoPagamento(pagamento), formatarPreco(29.9) + ' · Pix · pago em 15/12/2026')
    assert.equal(textoDosVencimentos(pagamento), 'Vencimento de 16/12/2026 para 16/01/2027')
  })
})

describe('bloqueio por atraso', () => {
  const saloes = [
    { nome: 'Salão Vitrine B', status: 'atrasada', dias_de_atraso: 31 },
    { nome: 'Salão Vitrine A', status: 'atrasada', dias_de_atraso: 45 },
    { nome: 'Salão Painel', status: 'atrasada', dias_de_atraso: 8 },
    { nome: 'Salão Quase', status: 'atrasada', dias_de_atraso: 30 },
    { nome: 'Salão Tolerância', status: 'atrasada', dias_de_atraso: 1 },
    { nome: 'Salão Sete', status: 'atrasada', dias_de_atraso: 7 },
    { nome: 'Salão Em Dia', status: 'ativa', dias_de_atraso: 0 },
    { nome: 'Salão Isento', status: 'isenta', dias_de_atraso: 0 },
    { nome: 'Salão Cancelado', status: 'atrasada', dias_de_atraso: 40, cancelada_em: '2026-11-01T12:00:00Z' },
    { nome: 'Salão Saindo', status: 'atrasada', dias_de_atraso: 12, exclusao_pedida_em: '2026-12-10T12:00:00Z' },
    { nome: 'Salão Sem Assinatura', status: 'sem_assinatura' },
  ]

  it('separa por dias de atraso e deixa de fora isento, em dia, cancelado e exclusão pedida', () => {
    assert.deepEqual(nomesEmAtraso(saloes), {
      vitrine: ['Salão Vitrine A', 'Salão Vitrine B'],
      painel: ['Salão Painel', 'Salão Quase'],
      tolerancia: ['Salão Sete', 'Salão Tolerância'],
    })
  })

  it('lista vazia ou inválida não tem ninguém em atraso', () => {
    assert.deepEqual(nomesEmAtraso(null), { vitrine: [], painel: [], tolerancia: [] })
    assert.deepEqual(gruposDaJanelaDoBloqueio([], true), [])
  })

  it('grupos ao ligar, com a contagem', () => {
    assert.deepEqual(
      gruposDaJanelaDoBloqueio(saloes, true).map((grupo) => grupo.titulo),
      ['Fecham o painel e a vitrine agora (2)', 'Fecham o painel agora (2)', 'Ainda na tolerância, fecham se não pagarem (2)'],
    )
  })

  it('grupos ao desligar, com a contagem', () => {
    assert.deepEqual(
      gruposDaJanelaDoBloqueio(saloes, false).map((grupo) => grupo.titulo),
      ['Voltam a abrir agora o painel e a vitrine (2)', 'Voltam a abrir agora o painel (2)', 'Ainda na tolerância, não fecham mais por atraso (2)'],
    )
  })

  it('grupo vazio não aparece', () => {
    const grupos = gruposDaJanelaDoBloqueio([{ nome: 'Só Um', status: 'atrasada', dias_de_atraso: 3 }], true)
    assert.deepEqual(grupos, [{ chave: 'tolerancia', titulo: 'Ainda na tolerância, fecham se não pagarem (1)', nomes: ['Só Um'] }])
  })

  it('resumo da contagem', () => {
    assert.equal(resumoDoAtraso([]), 'Nenhum salão em atraso hoje.')
    assert.equal(resumoDoAtraso([{ nomes: ['A'] }]), '1 salão não isento está em atraso hoje:')
    assert.equal(resumoDoAtraso(gruposDaJanelaDoBloqueio(saloes, true)), '6 salões não isentos estão em atraso hoje:')
  })

  it('textos da janela e do cartão', () => {
    assert.equal(tituloDaJanelaDoBloqueio(true), 'Ligar o bloqueio por atraso?')
    assert.equal(tituloDaJanelaDoBloqueio(false), 'Desligar o bloqueio por atraso?')
    assert.match(explicacaoDoBloqueio(true), /8º dia de atraso/)
    assert.match(explicacaoDoBloqueio(true), /31º/)
    assert.match(explicacaoDoBloqueio(true), /isento nunca é bloqueado/)
    assert.match(explicacaoDoBloqueio(false), /nenhum salão é fechado por atraso/)
    assert.match(explicacaoDoBloqueio(false), /isento nunca é bloqueado/)
    assert.equal(textoDoCartaoDoBloqueio(false), 'Nenhum salão é fechado por atraso.')
    assert.equal(avisoDepoisDoBloqueio(true), 'Bloqueio ligado.')
    assert.equal(avisoDepoisDoBloqueio(false), 'Bloqueio desligado.')
  })
})
