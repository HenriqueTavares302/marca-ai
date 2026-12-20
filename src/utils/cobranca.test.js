import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  errosDosDadosDeCobranca,
  etapaDaCobranca,
  limparDocumento,
  limparNome,
  linkDoBoleto,
  mensagemDaCobranca,
  textoDoDocumento,
  textosDaCobranca,
  tipoDoDocumento,
} from './cobranca.js'

const agora = new Date('2027-01-10T15:00:00Z')

test('limpa pontos, traços, barras e espaços e põe as letras em maiúsculas', () => {
  assert.equal(limparDocumento(' 000.000.001-91 '), '00000000191')
  assert.equal(limparDocumento('12.abc.345/01de-35'), '12ABC34501DE35')
  assert.equal(limparDocumento(null), '')
  assert.equal(limparNome('  Dono   Exemplo  '), 'Dono Exemplo')
})

test('CPF e CNPJ (também com letras) pela mesma regra do banco', () => {
  assert.equal(tipoDoDocumento('000.000.001-91'), 'cpf')
  assert.equal(tipoDoDocumento('00000000192'), null)
  assert.equal(tipoDoDocumento('11111111111'), null)
  assert.equal(tipoDoDocumento('12.ABC.345/01DE-35'), 'cnpj')
  assert.equal(tipoDoDocumento('12abc34501de35'), 'cnpj')
  assert.equal(tipoDoDocumento('12ABC34501DE36'), null)
  assert.equal(tipoDoDocumento('11.222.333/0001-81'), 'cnpj')
  assert.equal(tipoDoDocumento('00000000000000'), null)
  assert.equal(tipoDoDocumento('123'), null)
  assert.equal(tipoDoDocumento(''), null)
})

test('erros do formulário', () => {
  assert.deepEqual(errosDosDadosDeCobranca({ documento: '000.000.001-91', nome: 'Dono Exemplo' }), {})
  assert.deepEqual(errosDosDadosDeCobranca({ documento: '', nome: '' }), {
    documento: 'Digite o CPF ou o CNPJ.',
    nome: 'Digite o nome de quem paga.',
  })
  assert.equal(errosDosDadosDeCobranca({ documento: '00000000192', nome: 'Dono' }).documento, 'Confira o CPF ou o CNPJ: algum número está errado.')
  assert.equal(errosDosDadosDeCobranca({ documento: '00000000191', nome: 'a'.repeat(101) }).nome, 'Use até 100 letras, sem símbolos especiais.')
  assert.equal(errosDosDadosDeCobranca({ documento: '00000000191', nome: 'Dono\u0001Exemplo' }).nome, 'Use até 100 letras, sem símbolos especiais.')
})

const aberta = {
  status: 'pendente',
  valor: 29.9,
  vence_em: '2027-01-15',
  pix_copia_e_cola: '00020101exemplo',
  boleto_url: 'https://sandbox.asaas.com/b/pdf/exemplo',
  linha_digitavel: '00190000090000000000000000000000000000000000000',
}

test('a etapa do cartão segue o que o banco devolve', () => {
  assert.equal(etapaDaCobranca(null), 'desligada')
  assert.equal(etapaDaCobranca({ cobranca_ligada: false, dados: null }), 'desligada')
  assert.equal(etapaDaCobranca({ cobranca_ligada: true, dados: null, gerando: false, cobranca: null }), 'sem_dados')
  assert.equal(etapaDaCobranca({ cobranca_ligada: true, dados: { tipo: 'cpf' }, gerando: false, cobranca: null }), 'aguardando')
  assert.equal(etapaDaCobranca({ cobranca_ligada: true, dados: { tipo: 'cpf' }, gerando: true, cobranca: null }), 'gerando')
  assert.equal(etapaDaCobranca({ cobranca_ligada: true, dados: { tipo: 'cpf' }, gerando: false, cobranca: aberta }), 'aberta')
  assert.equal(etapaDaCobranca({ cobranca_ligada: true, dados: { tipo: 'cpf' }, gerando: true, cobranca: { ...aberta, status: 'paga' } }), 'gerando')
  assert.equal(etapaDaCobranca({ cobranca_ligada: true, dados: { tipo: 'cpf' }, gerando: false, cobranca: { ...aberta, status: 'paga' } }), 'paga')
})

test('textos da cobrança aberta, vencida e paga', () => {
  const dados = { cobranca_ligada: true, dados: { tipo: 'cpf', documento: '***.000.001-**' }, gerando: false, cobranca: aberta }
  assert.deepEqual(textosDaCobranca(dados, agora), {
    etapa: 'aberta',
    valor: textosDaCobranca(dados, agora).valor,
    vencimento: 'Vence em 15/01/2027.',
    pix: '00020101exemplo',
    boleto: 'https://sandbox.asaas.com/b/pdf/exemplo',
    linha: '00190000090000000000000000000000000000000000000',
  })
  assert.match(textosDaCobranca(dados, agora).valor, /29,90/)
  assert.equal(textosDaCobranca({ ...dados, cobranca: { ...aberta, vence_em: '2027-01-10' } }, agora).vencimento, 'Vence hoje (10/01/2027).')
  assert.equal(textosDaCobranca({ ...dados, cobranca: { ...aberta, status: 'vencida', vence_em: '2027-01-05' } }, agora).vencimento,
    'Venceu em 05/01/2027. Ainda dá para pagar.')
  assert.equal(textosDaCobranca({ ...dados, cobranca: { ...aberta, boleto_url: 'javascript:alert(1)' } }, agora).boleto, '')
  const paga = textosDaCobranca({ ...dados, cobranca: { ...aberta, status: 'paga', paga_em: '2027-01-12', forma: 'pix' } }, agora)
  assert.match(paga.linha, /^Pagamento de R\$\s29,90 recebido em 12\/01\/2027 pelo Pix\. Obrigado!$/)
  assert.equal(textoDoDocumento(dados), 'CPF ***.000.001-**')
  assert.equal(textoDoDocumento({ dados: { tipo: 'cnpj', documento: '**.ABC.345/01DE-**' } }), 'CNPJ **.ABC.345/01DE-**')
  assert.equal(textoDoDocumento({ dados: null }), '')
})

test('mensagens dos erros do banco', () => {
  assert.equal(mensagemDaCobranca('mudancas_demais'), 'Os dados de cobrança já foram trocados 10 vezes hoje. Tente de novo amanhã.')
  assert.equal(mensagemDaCobranca('outro', 'Padrão.'), 'Padrão.')
})

test('o botão do boleto só abre link https do Asaas', () => {
  assert.equal(linkDoBoleto('https://sandbox.asaas.com/b/pdf/0_9exemplo00000a'), 'https://sandbox.asaas.com/b/pdf/0_9exemplo00000a')
  assert.equal(linkDoBoleto('https://www.asaas.com/b/pdf/080225913252'), 'https://www.asaas.com/b/pdf/080225913252')
  for (const link of ['http://sandbox.asaas.com/b/pdf/1', 'https://exemplo.com/b/pdf/1', 'https://sandbox.asaas.com.exemplo.com/b/1',
    'https://sandbox.asaas.com@exemplo.com/b/1', 'javascript:alert(1)', null, 'https://sandbox.asaas.com/' + 'a'.repeat(300)]) {
    assert.equal(linkDoBoleto(link), '', String(link))
  }
})
