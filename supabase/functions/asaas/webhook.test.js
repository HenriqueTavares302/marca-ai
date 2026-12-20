import { test } from 'node:test'
import assert from 'node:assert/strict'
import { lerEvento, processarEvento, tamanhoMaximoDoCorpo, tokenConfere } from './webhook.js'

const cobranca = '00000000-0000-4000-8000-0000000000c1'
const agora = new Date(Date.UTC(2027, 0, 12, 15))
const token = 'token-de-teste-do-webhook-0000000000000'

function asaasFalso(rotas) {
  const chamadas = []
  const pedir = async (metodo, caminho) => {
    chamadas.push({ metodo, caminho })
    const resposta = rotas[metodo + ' ' + caminho]
    if (typeof resposta === 'function') return resposta()
    return resposta ?? { status: 404, dados: null }
  }
  return { pedir, chamadas }
}

function bancoFalso(respostas = {}) {
  const chamadas = []
  const chamar = async (funcao, parametros) => {
    chamadas.push({ funcao, parametros })
    const resposta = respostas[funcao]
    return typeof resposta === 'function' ? resposta(parametros) : (resposta ?? { resultado: 'ok' })
  }
  return { chamar, chamadas }
}

function eventoDePagamento(tipo, extra = {}) {
  return { id: 'evt_exemplo&1', event: tipo, payment: { id: 'pay_novo1', status: 'PENDING', value: 1, externalReference: cobranca, customer: 'cus_novo1', ...extra } }
}

test('o token confere só quando é igual, e o token curto do nosso lado nunca vale', async () => {
  assert.equal(await tokenConfere(token, token), true)
  assert.equal(await tokenConfere(token + 'x', token), false)
  assert.equal(await tokenConfere(token.slice(1), token), false)
  assert.equal(await tokenConfere(null, token), false)
  assert.equal(await tokenConfere('', token), false)
  assert.equal(await tokenConfere('x'.repeat(256), 'x'.repeat(256)), false)
  assert.equal(await tokenConfere('curto', 'curto'), false)
  assert.equal(await tokenConfere(undefined, undefined), false)
})

test('lê só JSON de objeto e dentro do tamanho', () => {
  const codificar = (texto) => new TextEncoder().encode(texto)
  assert.deepEqual(lerEvento(codificar('{"id":"evt_1"}')), { id: 'evt_1' })
  assert.equal(lerEvento(codificar('[1]')), null)
  assert.equal(lerEvento(codificar('null')), null)
  assert.equal(lerEvento(codificar('{quebrado')), null)
  assert.equal(lerEvento(new Uint8Array(0)), null)
  assert.equal(lerEvento(new Uint8Array(tamanhoMaximoDoCorpo + 1)), null)
})

test('não acredita no corpo do aviso: confere o pagamento no Asaas e manda ao banco o que o Asaas diz', async () => {
  const banco = bancoFalso({ asaas_aplicar: { resultado: 'aplicado' } })
  const asaas = asaasFalso({
    'GET /payments/pay_novo1': { status: 200, dados: { id: 'pay_novo1', status: 'RECEIVED', value: 29.9, billingType: 'PIX',
      externalReference: cobranca, customer: 'cus_novo1', paymentDate: '2027-01-12' } },
  })
  const evento = eventoDePagamento('PAYMENT_RECEIVED', { value: 1000, status: 'RECEIVED' })
  const resposta = await processarEvento({ evento, chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.deepEqual(resposta, { status: 200, corpo: { resultado: 'aplicado' } })
  assert.deepEqual(banco.chamadas, [{ funcao: 'asaas_aplicar', parametros: {
    p_evento: 'evt_exemplo&1',
    p_tipo: 'PAYMENT_RECEIVED',
    p_ambiente: 'sandbox',
    p_pagamento: { id: 'pay_novo1', status: 'RECEIVED', value: 29.9, externalReference: cobranca, customer: 'cus_novo1',
      deleted: false, forma: 'pix', paymentDate: '2027-01-12' },
  } }])
})

test('o boleto pago (confirmado) vai como boleto', async () => {
  const banco = bancoFalso()
  const asaas = asaasFalso({
    'GET /payments/pay_novo1': { status: 200, dados: { id: 'pay_novo1', status: 'CONFIRMED', value: 29.9, billingType: 'BOLETO', confirmedDate: '2027-01-11' } },
  })
  await processarEvento({ evento: eventoDePagamento('PAYMENT_CONFIRMED'), chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.equal(banco.chamadas[0].parametros.p_pagamento.forma, 'boleto')
  assert.equal(banco.chamadas[0].parametros.p_pagamento.paymentDate, '2027-01-11')
})

test('cobrança removida no Asaas (404) vai como apagada, com a referência e o cliente do aviso', async () => {
  const banco = bancoFalso()
  const asaas = asaasFalso({})
  await processarEvento({ evento: eventoDePagamento('PAYMENT_DELETED'), chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.deepEqual(banco.chamadas[0].parametros.p_pagamento,
    { id: 'pay_novo1', status: 'DELETED', deleted: true, externalReference: cobranca, customer: 'cus_novo1' })
})

test('Asaas fora do ar ou banco fora do ar: responde 500 para o Asaas mandar de novo', async () => {
  const semAsaas = asaasFalso({ 'GET /payments/pay_novo1': () => { throw new Error('rede') } })
  const r1 = await processarEvento({ evento: eventoDePagamento('PAYMENT_RECEIVED'), chamar: bancoFalso().chamar, pedir: semAsaas.pedir, ambiente: 'sandbox', agora })
  assert.equal(r1.status, 500)
  const erroDoAsaas = asaasFalso({ 'GET /payments/pay_novo1': { status: 503, dados: null } })
  const r2 = await processarEvento({ evento: eventoDePagamento('PAYMENT_RECEIVED'), chamar: bancoFalso().chamar, pedir: erroDoAsaas.pedir, ambiente: 'sandbox', agora })
  assert.equal(r2.status, 500)
  const asaas = asaasFalso({ 'GET /payments/pay_novo1': { status: 200, dados: { id: 'pay_novo1', status: 'PENDING' } } })
  const semBanco = bancoFalso({ asaas_aplicar: () => { throw new Error('banco_503') } })
  const r3 = await processarEvento({ evento: eventoDePagamento('PAYMENT_UPDATED'), chamar: semBanco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.equal(r3.status, 500)
})

test('o banco recusando os dados responde 200, para não travar a fila do Asaas', async () => {
  const asaas = asaasFalso({ 'GET /payments/pay_novo1': { status: 200, dados: { id: 'pay_novo1', status: 'PENDING' } } })
  const banco = bancoFalso({ asaas_aplicar: () => { throw new Error('banco_400') } })
  const resposta = await processarEvento({ evento: eventoDePagamento('PAYMENT_UPDATED'), chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.deepEqual(resposta, { status: 200, corpo: { resultado: 'recusado' } })
})

test('o Asaas devolvendo outro pagamento não chega ao banco', async () => {
  const banco = bancoFalso()
  const asaas = asaasFalso({ 'GET /payments/pay_novo1': { status: 200, dados: { id: 'pay_outro', status: 'RECEIVED' } } })
  const resposta = await processarEvento({ evento: eventoDePagamento('PAYMENT_RECEIVED'), chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.equal(resposta.status, 500)
  assert.equal(banco.chamadas.length, 0)
})

test('chave recusada ao conferir: avisa o admin e responde 500', async () => {
  const banco = bancoFalso()
  const asaas = asaasFalso({ 'GET /payments/pay_novo1': { status: 401, dados: null } })
  const resposta = await processarEvento({ evento: eventoDePagamento('PAYMENT_RECEIVED'), chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.equal(resposta.status, 500)
  assert.deepEqual(banco.chamadas, [{ funcao: 'asaas_chave_recusada', parametros: { p_ambiente: 'sandbox' } }])
})

test('eventos fora da lista, id de pagamento estranho ou sem id do evento são ignorados sem chamar ninguém', async () => {
  const banco = bancoFalso()
  const asaas = asaasFalso({})
  const casos = [
    { id: 'evt_1', event: 'TRANSFER_DONE', transfer: { id: 'tra_1' } },
    { id: 'evt_2', event: 'PAYMENT_RECEIVED', payment: { id: '../customers' } },
    { id: 'evt_3', event: 'PAYMENT_RECEIVED' },
    { event: 'PAYMENT_RECEIVED', payment: { id: 'pay_1' } },
    { id: 'evt com espaço', event: 'PAYMENT_RECEIVED', payment: { id: 'pay_1' } },
    { id: 'evt_4', event: 'ACCESS_TOKEN_OUTRO' },
  ]
  for (const evento of casos) {
    const resposta = await processarEvento({ evento, chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
    assert.deepEqual(resposta, { status: 200, corpo: { resultado: 'ignorado' } })
  }
  assert.equal(banco.chamadas.length, 0)
  assert.equal(asaas.chamadas.length, 0)
})

test('evento que não é JSON de objeto dá 400', async () => {
  const resposta = await processarEvento({ evento: null, chamar: bancoFalso().chamar, pedir: asaasFalso({}).pedir, ambiente: 'sandbox', agora })
  assert.equal(resposta.status, 400)
})

test('avisos da chave vão para o banco com os dados da chave, sem chamar o Asaas', async () => {
  const banco = bancoFalso({ asaas_evento_da_chave: { resultado: 'registrado' } })
  const asaas = asaasFalso({})
  const evento = {
    id: 'evt_chave1',
    event: 'ACCESS_TOKEN_EXPIRING_SOON',
    accessToken: { id: 'tok_1', name: 'Marca Aí', enabled: true, projectedExpirationDateByLackOfUse: '2027-06-01' },
  }
  const resposta = await processarEvento({ evento, chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'producao', agora })
  assert.deepEqual(resposta, { status: 200, corpo: { resultado: 'registrado' } })
  assert.deepEqual(banco.chamadas, [{ funcao: 'asaas_evento_da_chave', parametros: {
    p_evento: 'evt_chave1', p_tipo: 'ACCESS_TOKEN_EXPIRING_SOON', p_ambiente: 'producao', p_chave: evento.accessToken,
  } }])
  assert.equal(asaas.chamadas.length, 0)
})

test('o id de hoje do Asaas, com sublinhado, é conferido e vai ao banco', async () => {
  const banco = bancoFalso({ asaas_aplicar: { resultado: 'aplicado' } })
  const asaas = asaasFalso({
    'GET /payments/pay_0_9exemplo00000a': { status: 200, dados: { id: 'pay_0_9exemplo00000a', status: 'RECEIVED', value: 49.9, billingType: 'PIX',
      externalReference: cobranca, customer: 'cus_000000000060', paymentDate: '2026-12-21' } },
  })
  const evento = eventoDePagamento('PAYMENT_RECEIVED', { id: 'pay_0_9exemplo00000a', customer: 'cus_000000000060' })
  const resposta = await processarEvento({ evento, chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
  assert.deepEqual(resposta, { status: 200, corpo: { resultado: 'aplicado' } })
  assert.deepEqual(asaas.chamadas, [{ metodo: 'GET', caminho: '/payments/pay_0_9exemplo00000a' }])
  assert.equal(banco.chamadas[0].parametros.p_pagamento.id, 'pay_0_9exemplo00000a')
})

test('id fora do formato no aviso não chega ao Asaas nem ao banco', async () => {
  for (const id of ['pay_a/b', 'pay_../x', 'pay_' + 'a'.repeat(61), 'cus_1']) {
    const banco = bancoFalso()
    const asaas = asaasFalso({})
    const resposta = await processarEvento({ evento: eventoDePagamento('PAYMENT_RECEIVED', { id }), chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', agora })
    assert.deepEqual(resposta, { status: 200, corpo: { resultado: 'ignorado' } }, id)
    assert.equal(asaas.chamadas.length + banco.chamadas.length, 0, id)
  }
})
