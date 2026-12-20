import { test } from 'node:test'
import assert from 'node:assert/strict'
import { assinar, autorizarPedido, conferirAssinatura } from './assinatura.js'

const chave = 'chave-de-teste-das-cobrancas-0000000'
const horario = '1800000000'
const nonce = '0123456789abcdef0123456789abcdef'
const corpo = new TextEncoder().encode('{"salao": "00000000-0000-4000-8000-000000000001"}')
const esperada = '856f39ae7129a13105be8959394e3b003af5ba77c4fae6df0b26b82f054e432d'
const agora = 1800000000

function pedido(mudancas = {}) {
  return { horario, nonce, assinatura: esperada, corpo, chave, agora, ...mudancas }
}

function assinados(extra = {}) {
  return new Headers({ 'x-cobrancas-horario': horario, 'x-cobrancas-nonce': nonce, 'x-cobrancas-assinatura': esperada, ...extra })
}

test('o vetor fixo bate com o do SQL', async () => {
  assert.equal(await assinar(chave, horario, nonce, corpo), esperada)
})

test('aceita a assinatura certa dentro do prazo e recusa fora dele', async () => {
  assert.equal(await conferirAssinatura(pedido()), true)
  assert.equal(await conferirAssinatura(pedido({ agora: agora + 301 })), false)
  assert.equal(await conferirAssinatura(pedido({ agora: agora - 61 })), false)
})

test('recusa corpo, nonce ou chave diferentes e chave curta', async () => {
  assert.equal(await conferirAssinatura(pedido({ corpo: new TextEncoder().encode('{}') })), false)
  assert.equal(await conferirAssinatura(pedido({ nonce: '0123456789abcdef0123456789abcdee' })), false)
  assert.equal(await conferirAssinatura(pedido({ chave: chave + 'x' })), false)
  assert.equal(await conferirAssinatura(pedido({ chave: 'curta' })), false)
  assert.equal(await conferirAssinatura(pedido({ chave: undefined })), false)
})

test('recusa a assinatura dos lembretes com a mesma chave', async () => {
  const dosLembretes = new Headers({ 'x-lembretes-horario': horario, 'x-lembretes-nonce': nonce, 'x-lembretes-assinatura': esperada })
  const resultado = await autorizarPedido({ cabecalhos: dosLembretes, corpo, chave, agora, usarNonce: async () => true })
  assert.equal(resultado, 'recusado')
})

test('usa o nonce só depois da assinatura e recusa o repetido', async () => {
  let usados = 0
  const usarNonce = async () => {
    usados++
    return usados === 1
  }
  assert.equal(await autorizarPedido({ cabecalhos: assinados({ 'x-cobrancas-assinatura': '0'.repeat(64) }), corpo, chave, agora, usarNonce }), 'recusado')
  assert.equal(usados, 0)
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora, usarNonce }), 'ok')
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora, usarNonce }), 'recusado')
})

test('o banco fora do ar no nonce vira erro', async () => {
  const usarNonce = async () => {
    throw new Error('banco_503')
  }
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora, usarNonce }), 'erro')
})
