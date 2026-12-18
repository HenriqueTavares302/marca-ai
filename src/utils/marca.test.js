import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { nomeDaEquipe, nomeDaMarca, tituloDaPagina } from './marca.js'

describe('marca', () => {
  it('os nomes de hoje', () => {
    assert.equal(nomeDaMarca, 'Marca Aí')
    assert.equal(nomeDaEquipe, 'Marca Aí Equipe')
  })
  it('título da página com a marca no fim', () => {
    assert.equal(tituloDaPagina('Agenda'), 'Agenda · Marca Aí')
    assert.equal(tituloDaPagina('Marca Aí'), 'Marca Aí')
    assert.equal(tituloDaPagina(''), 'Marca Aí')
  })
})
