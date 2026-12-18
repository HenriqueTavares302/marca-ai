import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { celula, dataEHora, nomeDoArquivo, planilhaDeAgendamentos, planilhaDeClientes, valorEmReais } from './exportacao.js'

describe('celula', () => {
  it('põe aspas e dobra as aspas de dentro', () => {
    assert.equal(celula('Ana "Cabelo"'), '"Ana ""Cabelo"""')
  })
  it('vazio fica entre aspas', () => {
    assert.equal(celula(null), '""')
    assert.equal(celula(undefined), '""')
  })
  it('texto que começa como fórmula ganha um apóstrofo', () => {
    for (const perigoso of ['=1+1', '+5511', '-2', '@SOMA(A1)', '\tx', '\rx']) {
      assert.equal(celula(perigoso), '"\'' + perigoso + '"')
    }
  })
  it('fórmula no meio do texto não muda', () => {
    assert.equal(celula('Corte =barba'), '"Corte =barba"')
  })
})

describe('datas e valores', () => {
  it('troca a data do banco pela brasileira', () => {
    assert.equal(dataEHora('2026-12-18 14:30'), '18/12/2026 14:30')
    assert.equal(dataEHora('2026-12-18'), '18/12/2026')
    assert.equal(dataEHora('ontem'), '')
  })
  it('valor com vírgula e duas casas', () => {
    assert.equal(valorEmReais(50), '50,00')
    assert.equal(valorEmReais('29.9'), '29,90')
    assert.equal(valorEmReais(null), '')
  })
})

describe('planilhas', () => {
  it('clientes com cabeçalho, ponto e vírgula e BOM', () => {
    const texto = planilhaDeClientes([
      { nome: 'Cliente Exemplo', celular: '00900000001', aniversario: '05/03', observacoes: null, cadastrado_em: '2026-12-01 09:00', removido: false },
      { nome: 'Cliente removido', celular: null, aniversario: null, observacoes: null, cadastrado_em: '2026-11-01 10:00', removido: true },
    ])
    assert.ok(texto.startsWith('\uFEFF"Nome";"Celular";'))
    const linhas = texto.slice(1).trimEnd().split('\r\n')
    assert.equal(linhas.length, 3)
    assert.equal(linhas[1], '"Cliente Exemplo";"00900000001";"05/03";"";"01/12/2026 09:00";"Não"')
    assert.equal(linhas[2], '"Cliente removido";"";"";"";"01/11/2026 10:00";"Sim"')
  })
  it('agendamentos com a situação e a forma em português', () => {
    const texto = planilhaDeAgendamentos([
      {
        inicio: '2026-12-20 10:00',
        fim: '2026-12-20 10:30',
        status: 'concluido',
        cliente: '=HIPERLINK("x")',
        profissional: 'Roberto',
        servicos: 'Corte',
        valor_total: 50,
        forma_de_pagamento: 'salao',
        forma_recebida: 'pix',
        observacoes: null,
        marcado_em: '2026-12-18 08:00',
      },
    ])
    const [cabecalho, linha] = texto.slice(1).trimEnd().split('\r\n')
    assert.ok(cabecalho.includes('"Pagamento";"Forma recebida";'))
    assert.equal(
      linha,
      '"20/12/2026 10:00";"20/12/2026 10:30";"Concluído";"\'=HIPERLINK(""x"")";"Roberto";"Corte";"50,00";"No salão";"Pix";"";"18/12/2026 08:00"',
    )
  })
  it('lista vazia ou errada vira só o cabeçalho', () => {
    assert.equal(planilhaDeAgendamentos(null).slice(1).trimEnd().split('\r\n').length, 1)
  })
})

describe('nomeDoArquivo', () => {
  it('usa o tipo, o link e a data', () => {
    assert.equal(nomeDoArquivo('clientes', 'salao-exemplo', '2026-12-18'), 'clientes-salao-exemplo-2026-12-18.csv')
  })
  it('tira do link o que não é letra, número ou hífen', () => {
    assert.equal(nomeDoArquivo('clientes', '../x', '2026-12-18'), 'clientes-x-2026-12-18.csv')
    assert.equal(nomeDoArquivo('clientes', null, '2026-12-18'), 'clientes-salao-2026-12-18.csv')
  })
})
