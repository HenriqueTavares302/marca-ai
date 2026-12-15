import { test } from 'node:test'
import assert from 'node:assert/strict'
import { assinar, autorizarPedido, conferirAssinatura, hashDoCorpo, iguaisEmTempoConstante } from './assinatura.js'

const chave = 'chave-de-teste-dos-lembretes-00000000'
const horario = '1800000000'
const nonce = '0123456789abcdef0123456789abcdef'
const corpo = new TextEncoder().encode('{"avisos": true}')
const esperada = 'ab52f5b88f7bd8f6d9e78587f2c5af4313d752eec39a745fc9c791d160b2dbf5'
const agora = 1800000000

function pedido(mudancas = {}) {
  return { horario, nonce, assinatura: esperada, corpo, chave, agora, ...mudancas }
}

function cabecalhos(lista) {
  return new Headers(lista)
}

function assinados(extra = {}) {
  return cabecalhos({ 'x-lembretes-horario': horario, 'x-lembretes-nonce': nonce, 'x-lembretes-assinatura': esperada, ...extra })
}

test('o vetor fixo bate com o do SQL', async () => {
  assert.equal(await hashDoCorpo(corpo), '9e0e4faf8f305f6509a67be2d161cddab8afa629b958ab983449043cc6ca3396')
  assert.equal(await assinar(chave, horario, nonce, corpo), esperada)
})

test('aceita a assinatura certa dentro do prazo', async () => {
  assert.equal(await conferirAssinatura(pedido()), true)
  assert.equal(await conferirAssinatura(pedido({ agora: agora + 300 })), true)
  assert.equal(await conferirAssinatura(pedido({ agora: agora - 60 })), true)
})

test('recusa a assinatura vencida ou adiantada demais', async () => {
  assert.equal(await conferirAssinatura(pedido({ agora: agora + 301 })), false)
  assert.equal(await conferirAssinatura(pedido({ agora: agora - 61 })), false)
})

test('recusa quando o corpo, o nonce, o horário ou a chave mudam', async () => {
  assert.equal(await conferirAssinatura(pedido({ corpo: new TextEncoder().encode('{}') })), false)
  assert.equal(await conferirAssinatura(pedido({ corpo: new TextEncoder().encode('{"avisos":true}') })), false)
  assert.equal(await conferirAssinatura(pedido({ nonce: '0123456789abcdef0123456789abcdee' })), false)
  assert.equal(await conferirAssinatura(pedido({ horario: '1800000001', agora: 1800000001 })), false)
  assert.equal(await conferirAssinatura(pedido({ chave: chave + 'x' })), false)
})

test('recusa cabeçalhos faltando ou fora do formato', async () => {
  assert.equal(await conferirAssinatura(pedido({ horario: null })), false)
  assert.equal(await conferirAssinatura(pedido({ nonce: null })), false)
  assert.equal(await conferirAssinatura(pedido({ assinatura: null })), false)
  assert.equal(await conferirAssinatura(pedido({ horario: '18e8' })), false)
  assert.equal(await conferirAssinatura(pedido({ horario: ' 1800000000' })), false)
  assert.equal(await conferirAssinatura(pedido({ nonce: nonce.toUpperCase() })), false)
  assert.equal(await conferirAssinatura(pedido({ nonce: nonce.slice(1) })), false)
  assert.equal(await conferirAssinatura(pedido({ assinatura: esperada.toUpperCase() })), false)
  assert.equal(await conferirAssinatura(pedido({ assinatura: esperada.slice(2) })), false)
  assert.equal(await conferirAssinatura(pedido({ assinatura: esperada + '00' })), false)
})

test('recusa sem chave, com chave curta e com corpo grande', async () => {
  assert.equal(await conferirAssinatura(pedido({ chave: undefined })), false)
  assert.equal(await conferirAssinatura(pedido({ chave: 'x'.repeat(31) })), false)
  assert.equal(await conferirAssinatura(pedido({ corpo: new Uint8Array(1025) })), false)
})

test('compara em tempo constante só textos de 64 letras', () => {
  assert.equal(iguaisEmTempoConstante(esperada, esperada), true)
  assert.equal(iguaisEmTempoConstante(esperada, esperada.slice(0, 63) + '0'), false)
  assert.equal(iguaisEmTempoConstante(esperada.slice(1), esperada.slice(1)), false)
  assert.equal(iguaisEmTempoConstante(null, esperada), false)
})

test('autoriza a assinatura certa e gasta o nonce', async () => {
  const usados = []
  const usarNonce = async (n) => {
    if (usados.includes(n)) return false
    usados.push(n)
    return true
  }
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora, usarNonce }), 'ok')
  assert.deepEqual(usados, [nonce])
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora, usarNonce }), 'recusado')
})

test('não chama o banco quando a assinatura não vale', async () => {
  let chamadas = 0
  const usarNonce = async () => {
    chamadas++
    return true
  }
  assert.equal(await autorizarPedido({ cabecalhos: cabecalhos({}), corpo, chave, agora, usarNonce }), 'recusado')
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora: agora + 301, usarNonce }), 'recusado')
  assert.equal(chamadas, 0)
})

test('o banco fora do ar vira erro, sem detalhe', async () => {
  const usarNonce = async () => {
    throw new Error('banco_500')
  }
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora, usarNonce }), 'erro')
  assert.equal(await autorizarPedido({ cabecalhos: assinados(), corpo, chave, agora, usarNonce: async () => 'true' }), 'recusado')
})

test('o cabeçalho antigo sozinho é recusado, mesmo igual à chave', async () => {
  const usarNonce = async () => true
  const antigo = cabecalhos({ 'x-segredo-dos-lembretes': chave })
  assert.equal(await autorizarPedido({ cabecalhos: antigo, corpo, chave, agora, usarNonce }), 'recusado')
  const comAssinaturaErrada = assinados({ 'x-segredo-dos-lembretes': chave, 'x-lembretes-assinatura': '0'.repeat(64) })
  assert.equal(await autorizarPedido({ cabecalhos: comAssinaturaErrada, corpo, chave, agora, usarNonce }), 'recusado')
})
