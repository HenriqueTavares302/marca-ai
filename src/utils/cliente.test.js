import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { avisoDoNoveNoCelular, completarCelular, erroDeTelefoneFixo, erroDoCelular, errosDoCliente, formatarCelular } from './cliente.js'
import { erroDeTelefoneFixoDoSalao, errosDosDadosDoSalao, whatsappParaOBanco } from './dadosDoSalao.js'

describe('completarCelular', () => {
  it('coloca o 9 quando o número começa com 6, 7, 8 ou 9 depois do DDD', () => {
    assert.deepEqual(completarCelular('(20) 8000-0001'), { celular: '(20) 98000-0001', corrigido: true })
    assert.deepEqual(completarCelular('(20) 6000-0001'), { celular: '(20) 96000-0001', corrigido: true })
    assert.deepEqual(completarCelular('(20) 7000-0001'), { celular: '(20) 97000-0001', corrigido: true })
    assert.deepEqual(completarCelular('2090000001'), { celular: '(20) 99000-0001', corrigido: true })
  })

  it('coloca o 9 com +55 na frente', () => {
    assert.deepEqual(completarCelular('+55 20 6000-0001'), { celular: '(20) 96000-0001', corrigido: true })
  })

  it('não mexe no telefone fixo', () => {
    for (const fixo of ['(20) 2000-0001', '(20) 3000-0001', '(20) 4000-0001', '(20) 5000-0001']) {
      assert.deepEqual(completarCelular(fixo), { celular: fixo, corrigido: false })
    }
  })

  it('não mexe quando começa com 0 ou 1, faltam números ou já tem 11', () => {
    for (const texto of ['(20) 0000-0001', '(20) 1000-0001', '(20) 8000-000', '(20) 98000-0001', '', '(20']) {
      assert.deepEqual(completarCelular(texto), { celular: texto, corrigido: false })
    }
  })

  it('não mexe com DDD fora de 11 a 99', () => {
    assert.deepEqual(completarCelular('(00) 8000-0001'), { celular: '(00) 8000-0001', corrigido: false })
    assert.deepEqual(completarCelular('(10) 8000-0001'), { celular: '(10) 8000-0001', corrigido: false })
  })

  it('o número corrigido passa na validação', () => {
    assert.equal(erroDoCelular(completarCelular('(20) 8000-0001').celular), '')
  })

  it('tem o aviso do 9', () => {
    assert.equal(avisoDoNoveNoCelular, 'Colocamos o 9 que falta no celular. Confira se está certo.')
  })
})

describe('erroDoCelular', () => {
  it('avisa do telefone fixo', () => {
    assert.equal(erroDeTelefoneFixo, 'Esse parece um telefone fixo. Coloque um celular, para o salão poder chamar no WhatsApp.')
    for (const fixo of ['(20) 2000-0001', '(20) 3000-0001', '(20) 4000-0001', '+55 20 5000-0001']) {
      assert.equal(erroDoCelular(fixo), erroDeTelefoneFixo)
    }
  })

  it('mantém as mensagens de hoje nos outros números de 10 dígitos', () => {
    assert.equal(erroDoCelular('(20) 1000-0001'), 'O celular precisa ter DDD e mais 9 números.')
    assert.equal(erroDoCelular('(20) 8000-0001'), 'O celular precisa ter DDD e mais 9 números.')
    assert.equal(erroDoCelular('(00) 3000-0001'), 'O celular precisa ter DDD e mais 9 números.')
    assert.equal(erroDoCelular('(00) 8000-0001'), 'O celular precisa ter DDD e mais 9 números.')
  })

  it('mantém a validação de hoje com 11 dígitos', () => {
    assert.equal(erroDoCelular('(20) 90000-0001'), '')
    assert.equal(erroDoCelular('(20) 80000-0001'), 'O número de celular começa com 9 depois do DDD.')
    assert.equal(erroDoCelular('(00) 90000-0001'), 'Confira o DDD: ele vai de 11 a 99.')
    assert.equal(erroDoCelular('(10) 90000-0001'), 'Confira o DDD: ele vai de 11 a 99.')
    assert.equal(erroDoCelular(''), 'Digite seu celular com DDD.')
    assert.equal(erroDoCelular('(20) 9000'), 'O celular precisa ter DDD e mais 9 números.')
  })
})

describe('WhatsApp do salão', () => {
  const dados = { nome: 'Salão Exemplo', nomeCurto: 'Exemplo', descricao: '', endereco: '', agendaDesde: null, agendaAte: null }

  it('tem a frase própria para o telefone fixo', () => {
    assert.equal(errosDosDadosDoSalao({ ...dados, whatsapp: '(20) 3000-0001' }).whatsapp, erroDeTelefoneFixoDoSalao)
    assert.equal(erroDeTelefoneFixoDoSalao, 'Esse parece um telefone fixo. Coloque um celular, para os clientes chamarem o salão no WhatsApp.')
  })

  it('aceita o celular corrigido e grava com 55', () => {
    const whatsapp = completarCelular('(20) 8000-0001').celular
    assert.equal(errosDosDadosDoSalao({ ...dados, whatsapp }).whatsapp, undefined)
    assert.equal(whatsappParaOBanco(whatsapp), '5520980000001')
  })
})

describe('errosDoCliente', () => {
  it('mostra o aviso de fixo no cadastro novo', () => {
    assert.deepEqual(errosDoCliente({ nome: 'Cliente Exemplo', celular: '(20) 3000-0001' }, []), { celular: erroDeTelefoneFixo })
  })

  it('deixa como está o fixo antigo que ninguém mudou', () => {
    const lista = [{ id: 1, nome: 'Cliente Exemplo', telefone: '2030000001' }]
    assert.deepEqual(errosDoCliente({ id: 1, nome: 'Cliente Exemplo', celular: '(20) 3000-0001' }, lista), {})
  })

  it('aceita o celular corrigido', () => {
    const lista = [{ id: 1, nome: 'Cliente Exemplo', telefone: '2080000001' }]
    const celular = completarCelular('(20) 8000-0001').celular
    assert.deepEqual(errosDoCliente({ id: 1, nome: 'Cliente Exemplo', celular }, lista), {})
  })
})

describe('formatarCelular', () => {
  it('mostra 10 números como 4 e 4 e 11 como 5 e 4', () => {
    assert.equal(formatarCelular('2030000001'), '(20) 3000-0001')
    assert.equal(formatarCelular('20980000001'), '(20) 98000-0001')
    assert.equal(formatarCelular('2098000'), '(20) 98000')
    assert.equal(formatarCelular('209800000'), '(20) 98000-00')
    assert.equal(formatarCelular('+55 (00) 90000-0001'), '(00) 90000-0001')
  })
})
