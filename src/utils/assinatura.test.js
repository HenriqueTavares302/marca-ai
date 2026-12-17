import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { formatarPreco } from './formatos.js'
import { formatarDataDoBanco, linhasDaAssinatura, textoDoValorDoPlano } from './assinatura.js'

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
