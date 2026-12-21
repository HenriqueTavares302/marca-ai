import { test } from 'node:test'
import assert from 'node:assert/strict'
import { processarCobrancas, horaDoChamadoDiario } from './cobrancas.js'
import { readFileSync } from 'node:fs'
import {
  chamadaDoAsaas,
  codigoDoErro,
  criarAsaas,
  exigirSucesso,
  formatoDoCliente,
  formatoDoPagamento,
  horaDoAsaas,
  linkDoAsaas,
  pagamentoParaOBanco,
  situacaoDaChave,
} from './asaas.js'

const salao = '00000000-0000-4000-8000-0000000000a1'
const cobranca = '00000000-0000-4000-8000-0000000000c1'
const foraDoChamado = new Date(Date.UTC(2027, 0, 10, horaDoChamadoDiario + 2))
const naHoraDoChamado = new Date(Date.UTC(2027, 0, 10, horaDoChamadoDiario, 15))

function asaasFalso(rotas) {
  const chamadas = []
  const pedir = async (metodo, caminho, corpo) => {
    chamadas.push({ metodo, caminho, corpo })
    const resposta = rotas[metodo + ' ' + caminho]
    if (typeof resposta === 'function') return resposta(corpo)
    return resposta ?? { status: 404, dados: null }
  }
  return { pedir, chamadas }
}

function bancoFalso(respostas) {
  const chamadas = []
  const chamar = async (funcao, parametros) => {
    chamadas.push({ funcao, parametros })
    const resposta = respostas[funcao]
    return typeof resposta === 'function' ? resposta(parametros) : (resposta ?? null)
  }
  const de = (funcao) => chamadas.filter((c) => c.funcao === funcao).map((c) => c.parametros)
  return { chamar, chamadas, de }
}

function reservaCom(lista) {
  return {
    asaas_pendencias: { pendencias: [] },
    asaas_reservar_cobrancas: { ligada: true, cobrancas: lista },
    asaas_cobrancas_para_conferir: { cobrancas: [] },
    asaas_guardar_cobranca: { resultado: 'ok' },
  }
}

const cobrancaNova = {
  cobranca,
  valor: 29.9,
  vence_em: '2027-01-15',
  descricao: 'Mensalidade Marca Aí: plano Individual mensal do salão Salão Exemplo, de 15/01/2027 a 14/02/2027',
  cliente: { salao, asaas_cliente: null, atualizar: true, versao: 1, nome: 'Dono Exemplo', documento: '00000000191' },
}

function rotasDaCriacao(extra = {}) {
  return {
    ['GET /customers?externalReference=' + salao]: { status: 200, dados: { data: [] } },
    'POST /customers': { status: 200, dados: { id: 'cus_novo1' } },
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [] } },
    'POST /payments': {
      status: 200,
      dados: { id: 'pay_novo1', bankSlipUrl: 'https://sandbox.asaas.com/b/pdf/1', invoiceUrl: 'https://sandbox.asaas.com/i/1' },
    },
    'GET /payments/pay_novo1/pixQrCode': { status: 200, dados: { payload: '00020101exemplo', expirationDate: '2028-01-15 23:59:59' } },
    'GET /payments/pay_novo1/identificationField': { status: 200, dados: { identificationField: '00190000090000000000000000000000000000000000000' } },
    ...extra,
  }
}

test('a chave precisa ser do ambiente escolhido', () => {
  assert.equal(situacaoDaChave('$aact_hmlg_exemplo', 'sandbox'), 'ok')
  assert.equal(situacaoDaChave('$aact_prod_exemplo', 'producao'), 'ok')
  assert.equal(situacaoDaChave('$aact_prod_exemplo', 'sandbox'), 'chave_de_outro_ambiente')
  assert.equal(situacaoDaChave('$aact_hmlg_exemplo', 'producao'), 'chave_de_outro_ambiente')
  assert.equal(situacaoDaChave('', 'sandbox'), 'sem_chave')
  assert.equal(situacaoDaChave(undefined, 'sandbox'), 'sem_chave')
  assert.equal(situacaoDaChave('$aact_hmlg_exemplo', 'teste'), 'ambiente_invalido')
  assert.equal(situacaoDaChave('$aact_hmlg_exemplo', 'toString'), 'ambiente_invalido')
})

test('o cliente do Asaas manda a chave no access_token, o User-Agent e o endereço do ambiente', async () => {
  let recebido
  const buscar = async (endereco, opcoes) => {
    recebido = { endereco, opcoes }
    return new Response(JSON.stringify({ id: 'cus_1' }), { status: 200 })
  }
  const pedir = criarAsaas({ chave: '$aact_hmlg_exemplo', ambiente: 'sandbox', buscar })
  const resposta = await pedir('POST', '/customers', { name: 'Exemplo' })
  assert.equal(recebido.endereco, 'https://api-sandbox.asaas.com/v3/customers')
  assert.equal(recebido.opcoes.headers.access_token, '$aact_hmlg_exemplo')
  assert.equal(recebido.opcoes.headers['User-Agent'], 'marca-ai')
  assert.equal(recebido.opcoes.body, '{"name":"Exemplo"}')
  assert.deepEqual(resposta, { status: 200, dados: { id: 'cus_1' }, problema: null })
  const producao = criarAsaas({ chave: '$aact_prod_exemplo', ambiente: 'producao', buscar })
  await producao('GET', '/payments/pay_1')
  assert.equal(recebido.endereco, 'https://api.asaas.com/v3/payments/pay_1')
})

test('o código do erro do Asaas sai sem a descrição, que pode ter dados', () => {
  const resposta = { status: 400, dados: { errors: [{ code: 'invalid_cpfCnpj', description: 'O CPF 000.000.001-91 é inválido' }] } }
  assert.equal(codigoDoErro({ ...resposta, chamada: 'POST /customers' }), 'POST /customers 400 invalid_cpfCnpj')
  assert.equal(codigoDoErro({ status: 500, dados: null, chamada: 'GET /payments/:id' }), 'GET /payments/:id 500 erro')
  assert.equal(codigoDoErro({ status: 400, dados: { errors: [{ code: 'a b<c>' }] }, chamada: 'PUT /customers/:id' }), 'PUT /customers/:id 400 abc')
})

test('a chamada do erro sai sem ids, sem consulta e sem dados', () => {
  assert.equal(chamadaDoAsaas('GET', '/customers?externalReference=' + salao), 'GET /customers')
  assert.equal(chamadaDoAsaas('POST', '/payments'), 'POST /payments')
  assert.equal(chamadaDoAsaas('GET', '/payments/pay_0_9exemplo00000a/pixQrCode'), 'GET /payments/:id/pixQrCode')
  assert.equal(chamadaDoAsaas('PUT', '/customers/cus_000000000060'), 'PUT /customers/:id')
  assert.equal(chamadaDoAsaas('DELETE', '/payments/pay_<x>@exemplo.com'), 'DELETE /payments/:id')
})

test('os ids do Asaas aceitam sublinhado e hífen, com limite de tamanho', () => {
  for (const id of ['pay_0_9exemplo00000a', 'pay_080225913252', 'pay_abc-def', 'pay_' + 'a'.repeat(60)]) {
    assert.equal(formatoDoPagamento.test(id), true, id)
  }
  for (const id of ['pay_', 'pay_' + 'a'.repeat(61), 'pay_a b', 'pay_a/b', 'pay_a.b', 'cus_1', 'pay_1\n', '../pay_1']) {
    assert.equal(formatoDoPagamento.test(id), false, id)
  }
  for (const id of ['cus_000000000060', 'cus_G7Dvo4iphUNk', 'cus_0_ab-c']) assert.equal(formatoDoCliente.test(id), true, id)
  for (const id of ['cus_', 'pay_1', 'cus_a/b', 'cus_' + 'a'.repeat(61)]) assert.equal(formatoDoCliente.test(id), false, id)
})

test('os links do boleto e da fatura só valem com https e o domínio do Asaas do ambiente', () => {
  assert.equal(linkDoAsaas('https://sandbox.asaas.com/b/pdf/0_9exemplo00000a', 'sandbox'), 'https://sandbox.asaas.com/b/pdf/0_9exemplo00000a')
  assert.equal(linkDoAsaas('https://sandbox.asaas.com/i/0_9exemplo00000a', 'sandbox'), 'https://sandbox.asaas.com/i/0_9exemplo00000a')
  assert.equal(linkDoAsaas('https://www.asaas.com/i/0_9exemplo00000a', 'producao'), 'https://www.asaas.com/i/0_9exemplo00000a')
  assert.equal(linkDoAsaas('https://asaas.com/b/pdf/080225913252', 'producao'), 'https://asaas.com/b/pdf/080225913252')
  for (const [link, ambiente] of [
    ['https://sandbox.asaas.com/i/1', 'producao'],
    ['https://www.asaas.com/i/1', 'sandbox'],
    ['http://sandbox.asaas.com/i/1', 'sandbox'],
    ['https://sandbox.asaas.com.exemplo.com/i/1', 'sandbox'],
    ['https://exemplo.com/sandbox.asaas.com/i/1', 'sandbox'],
    ['https://outro.asaas.com/i/1', 'producao'],
    ['https://sandbox.asaas.com:8443/i/1', 'sandbox'],
    ['https://usuario@sandbox.asaas.com/i/1', 'sandbox'],
    ['https://SANDBOX.asaas.com/i/1', 'sandbox'],
    ['https://sandbox.asaas.com/i/1"><script>', 'sandbox'],
    ['javascript:alert(1)', 'sandbox'],
    ['https://sandbox.asaas.com/' + 'a'.repeat(300), 'sandbox'],
    [null, 'sandbox'],
    ['https://sandbox.asaas.com/i/1', 'toString'],
  ]) {
    assert.equal(linkDoAsaas(link, ambiente), null, String(link) + ' ' + ambiente)
  }
})

test('as duas funções usam o mesmo asaas.js', () => {
  const daCobranca = readFileSync(new URL('./asaas.js', import.meta.url), 'utf8')
  const doWebhook = readFileSync(new URL('../asaas/asaas.js', import.meta.url), 'utf8')
  assert.equal(daCobranca, doWebhook)
})

test('o prazo da leitura do corpo é separado do prazo do pedido', async () => {
  const lento = async (endereco, opcoes) => new Response(new ReadableStream({
    start(controle) {
      controle.enqueue(new TextEncoder().encode('{"id":'))
      opcoes.signal.addEventListener('abort', () => controle.error(new Error('cortado')))
    },
  }), { status: 200 })
  const pedir = criarAsaas({ chave: '$aact_hmlg_exemplo', ambiente: 'sandbox', buscar: lento, prazoDoPedido: 5000, prazoDoCorpo: 30 })
  const resposta = await pedir('POST', '/payments', {})
  assert.deepEqual(resposta, { status: 200, dados: null, problema: 'sem_corpo' })
  assert.throws(() => exigirSucesso({ ...resposta, chamada: 'POST /payments' }), { codigo: 'POST /payments 200 sem_corpo' })
  const quebrado = async () => new Response('<html>', { status: 200 })
  const outro = criarAsaas({ chave: '$aact_hmlg_exemplo', ambiente: 'sandbox', buscar: quebrado })
  const invalido = await outro('GET', '/payments/pay_1')
  assert.deepEqual(invalido, { status: 200, dados: null, problema: 'corpo_invalido' })
  const parado = async (endereco, opcoes) => new Promise((resolver, recusar) => {
    opcoes.signal.addEventListener('abort', () => recusar(new Error('cortado')))
  })
  const semResposta = criarAsaas({ chave: '$aact_hmlg_exemplo', ambiente: 'sandbox', buscar: parado, prazoDoPedido: 30 })
  await assert.rejects(semResposta('GET', '/payments/pay_1'), { codigo: 'sem_resposta' })
})

test('a hora do Pix do Asaas vira horário de Brasília', () => {
  assert.equal(horaDoAsaas('2028-01-15 23:59:59'), '2028-01-15T23:59:59-03:00')
  assert.equal(horaDoAsaas('ontem'), null)
  assert.equal(horaDoAsaas(null), null)
})

test('o pagamento para o banco: forma, data e o que identifica a cobrança', () => {
  const agora = new Date(Date.UTC(2027, 0, 10, 12))
  assert.deepEqual(
    pagamentoParaOBanco({ id: 'pay_1', status: 'RECEIVED', value: 29.9, billingType: 'BOLETO', pixTransaction: 'x',
      externalReference: cobranca, customer: 'cus_1', paymentDate: '2027-01-09' }, agora),
    { id: 'pay_1', status: 'RECEIVED', value: 29.9, externalReference: cobranca, customer: 'cus_1', deleted: false, forma: 'pix', paymentDate: '2027-01-09' })
  const boleto = pagamentoParaOBanco({ id: 'pay_2', status: 'CONFIRMED', value: 29.9, billingType: 'BOLETO', confirmedDate: '2027-01-08' }, agora)
  assert.equal(boleto.forma, 'boleto')
  assert.equal(boleto.paymentDate, '2027-01-08')
  assert.equal(boleto.externalReference, null)
  assert.equal(pagamentoParaOBanco({ id: 'pay_3', status: 'RECEIVED', billingType: 'PIX', clientPaymentDate: '2027-01-07' }, agora).forma, 'pix')
  assert.equal(pagamentoParaOBanco({ id: 'pay_4', status: 'RECEIVED', billingType: 'BOLETO' }, new Date(Date.UTC(2027, 0, 10, 1))).paymentDate, '2027-01-09')
})

test('sem nada para fazer, não chama o Asaas fora da hora do chamado diário', async () => {
  const banco = bancoFalso({ ...reservaCom([]), asaas_reservar_cobrancas: { ligada: false, cobrancas: [] } })
  const asaas = asaasFalso({})
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.length, 0)
  assert.equal(resumo.ligada, false)
  assert.deepEqual(banco.de('asaas_reservar_cobrancas'), [{ p_ambiente: 'sandbox', p_salao: null, p_limite: 20 }])
})

test('uma vez por dia chama o Asaas para a chave não parar por falta de uso, mesmo com a cobrança desligada', async () => {
  const banco = bancoFalso({ ...reservaCom([]), asaas_reservar_cobrancas: { ligada: false, cobrancas: [] } })
  const asaas = asaasFalso({ 'GET /customers?limit=1': { status: 200, dados: { data: [] } } })
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: naHoraDoChamado })
  assert.deepEqual(asaas.chamadas.map((c) => c.caminho), ['/customers?limit=1'])
  assert.equal(resumo.chamado_diario, 'ok')
})

test('cria o cliente e a cobrança, sem notificação do Asaas, e guarda Pix, boleto e linha', async () => {
  const banco = bancoFalso(reservaCom([cobrancaNova]))
  const asaas = asaasFalso(rotasDaCriacao())
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(resumo.criadas, 1)
  assert.equal(resumo.falhas, 0)
  const criarCliente = asaas.chamadas.find((c) => c.metodo === 'POST' && c.caminho === '/customers')
  assert.deepEqual(criarCliente.corpo, { name: 'Dono Exemplo', cpfCnpj: '00000000191', notificationDisabled: true, externalReference: salao })
  assert.deepEqual(banco.de('asaas_guardar_cliente'), [{ p_salao: salao, p_ambiente: 'sandbox', p_cliente: 'cus_novo1', p_versao: 1 }])
  const criarCobranca = asaas.chamadas.find((c) => c.metodo === 'POST' && c.caminho === '/payments')
  assert.deepEqual(criarCobranca.corpo, {
    customer: 'cus_novo1',
    billingType: 'BOLETO',
    value: 29.9,
    dueDate: '2027-01-15',
    description: cobrancaNova.descricao,
    externalReference: cobranca,
    daysAfterDueDateToRegistrationCancellation: 30,
  })
  assert.deepEqual(banco.de('asaas_guardar_cobranca'), [{
    p_cobranca: cobranca,
    p_asaas_id: 'pay_novo1',
    p_cliente: 'cus_novo1',
    p_pix: '00020101exemplo',
    p_pix_vence_em: '2028-01-15T23:59:59-03:00',
    p_boleto_url: 'https://sandbox.asaas.com/b/pdf/1',
    p_fatura_url: 'https://sandbox.asaas.com/i/1',
    p_linha: '00190000090000000000000000000000000000000000000',
  }])
})

test('procura antes de criar: reaproveita o cliente e a cobrança que já existem no Asaas', async () => {
  const banco = bancoFalso(reservaCom([cobrancaNova]))
  const asaas = asaasFalso(rotasDaCriacao({
    ['GET /customers?externalReference=' + salao]: { status: 200, dados: { data: [{ id: 'cus_velho', deleted: true }, { id: 'cus_existe' }] } },
    'PUT /customers/cus_existe': { status: 200, dados: { id: 'cus_existe' } },
    ['GET /payments?externalReference=' + cobranca]: {
      status: 200,
      dados: { data: [{ id: 'pay_outro', customer: 'cus_outro' }, { id: 'pay_novo1', customer: 'cus_existe', externalReference: cobranca, status: 'PENDING', value: 29.9, dueDate: '2027-01-15', bankSlipUrl: 'https://sandbox.asaas.com/b/pdf/1' }] },
    },
  }))
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.some((c) => c.metodo === 'POST'), false)
  assert.deepEqual(asaas.chamadas.find((c) => c.metodo === 'PUT').corpo, { name: 'Dono Exemplo', cpfCnpj: '00000000191', notificationDisabled: true })
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_asaas_id, 'pay_novo1')
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_cliente, 'cus_existe')
})

const idComSublinhado = 'pay_0_9exemplo00000a'
const clienteDoSandbox = 'cus_000000000060'
const cobrancaReaberta = {
  ...cobrancaNova,
  valor: 49.9,
  vence_em: '2026-12-25',
  cliente: { salao, asaas_cliente: clienteDoSandbox, atualizar: false, versao: 1, nome: null, documento: null },
}
const pagamentoDoSandbox = {
  object: 'payment',
  id: idComSublinhado,
  customer: clienteDoSandbox,
  status: 'PENDING',
  value: 49.9,
  dueDate: '2026-12-25',
  billingType: 'BOLETO',
  externalReference: cobranca,
  deleted: false,
  invoiceUrl: 'https://sandbox.asaas.com/i/0_9exemplo00000a',
  bankSlipUrl: 'https://sandbox.asaas.com/b/pdf/0_9exemplo00000a',
}

function rotasDoSandbox(extra = {}) {
  return {
    ['GET /payments/' + idComSublinhado + '/pixQrCode']: { status: 200, dados: { payload: '00020101exemplo', expirationDate: '2026-12-26 23:59:59' } },
    ['GET /payments/' + idComSublinhado + '/identificationField']: { status: 200, dados: { identificationField: '00190000090000000000000000000000000000000000000' } },
    ...extra,
  }
}

test('a resposta de hoje do Asaas, com sublinhado no id, é guardada com Pix, boleto e fatura', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [] } },
    'POST /payments': { status: 200, dados: pagamentoDoSandbox },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(resumo.criadas, 1)
  assert.equal(resumo.reaproveitadas, 0)
  assert.equal(resumo.falhas, 0)
  const guardada = banco.de('asaas_guardar_cobranca')[0]
  assert.equal(guardada.p_asaas_id, idComSublinhado)
  assert.equal(guardada.p_cliente, clienteDoSandbox)
  assert.equal(guardada.p_boleto_url, 'https://sandbox.asaas.com/b/pdf/0_9exemplo00000a')
  assert.equal(guardada.p_fatura_url, 'https://sandbox.asaas.com/i/0_9exemplo00000a')
  assert.equal(guardada.p_pix, '00020101exemplo')
})

test('falhou depois do POST: a nova tentativa acha a cobrança pelo externalReference e não cria outra', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { object: 'list', hasMore: false, totalCount: 1, data: [pagamentoDoSandbox] } },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.deepEqual(asaas.chamadas.map((c) => c.metodo + ' ' + c.caminho), [
    'GET /payments?externalReference=' + cobranca,
    'GET /payments/' + idComSublinhado + '/pixQrCode',
    'GET /payments/' + idComSublinhado + '/identificationField',
  ])
  assert.equal(asaas.chamadas.some((c) => c.metodo === 'POST' || c.metodo === 'DELETE'), false)
  assert.equal(resumo.criadas, 1)
  assert.equal(resumo.reaproveitadas, 1)
  assert.equal(resumo.chamadas_ao_asaas, 3)
  assert.deepEqual(banco.de('asaas_guardar_cobranca'), [{
    p_cobranca: cobranca,
    p_asaas_id: idComSublinhado,
    p_cliente: clienteDoSandbox,
    p_pix: '00020101exemplo',
    p_pix_vence_em: '2026-12-26T23:59:59-03:00',
    p_boleto_url: 'https://sandbox.asaas.com/b/pdf/0_9exemplo00000a',
    p_fatura_url: 'https://sandbox.asaas.com/i/0_9exemplo00000a',
    p_linha: '00190000090000000000000000000000000000000000000',
  }])
  assert.equal(banco.de('asaas_falhou').length, 0)
})

test('a busca pelo externalReference ignora cobrança apagada, de outro cliente ou com outra referência', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [
      { ...pagamentoDoSandbox, id: 'pay_apagada', deleted: true },
      { ...pagamentoDoSandbox, id: 'pay_outro_cliente', customer: 'cus_outro' },
      { ...pagamentoDoSandbox, id: 'pay_outra_ref', externalReference: '00000000-0000-4000-8000-0000000000c9' },
    ] } },
    'POST /payments': { status: 200, dados: pagamentoDoSandbox },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.filter((c) => c.metodo === 'POST').length, 1)
  assert.equal(asaas.chamadas.some((c) => c.metodo === 'DELETE'), false)
  assert.equal(resumo.reaproveitadas, 0)
})

test('cobrança aberta no Asaas com outro valor ou vencimento: cancela a antiga e cria a certa', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const antiga = { ...pagamentoDoSandbox, id: 'pay_valor_antigo', value: 29.9 }
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [antiga] } },
    'DELETE /payments/pay_valor_antigo': { status: 200, dados: { deleted: true } },
    'POST /payments': { status: 200, dados: pagamentoDoSandbox },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  const ordem = asaas.chamadas.map((c) => c.metodo + ' ' + c.caminho)
  assert.ok(ordem.indexOf('DELETE /payments/pay_valor_antigo') < ordem.indexOf('POST /payments'))
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_asaas_id, idComSublinhado)
  assert.equal(resumo.reaproveitadas, 0)
})

test('se não consegue cancelar a antiga, não cria outra e guarda a falha', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [{ ...pagamentoDoSandbox, id: 'pay_valor_antigo', dueDate: '2026-12-20' }] } },
    'DELETE /payments/pay_valor_antigo': { status: 400, dados: { errors: [{ code: 'invalid_action' }] } },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.some((c) => c.metodo === 'POST'), false)
  assert.equal(resumo.falhas, 1)
  assert.deepEqual(banco.de('asaas_falhou'), [{ p_cobranca: cobranca, p_erro: 'DELETE /payments/:id 400 invalid_action' }])
})

test('cobrança já paga no Asaas é reaproveitada mesmo com outro valor, e nada é cancelado', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [{ ...pagamentoDoSandbox, status: 'RECEIVED', value: 29.9 }] } },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.some((c) => c.metodo === 'POST' || c.metodo === 'DELETE'), false)
  assert.equal(resumo.reaproveitadas, 1)
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_asaas_id, idComSublinhado)
})

test('duas cobranças abertas iguais no Asaas: fica uma e a sobra é cancelada', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [pagamentoDoSandbox, { ...pagamentoDoSandbox, id: 'pay_repetida' }] } },
    'DELETE /payments/pay_repetida': { status: 200, dados: { deleted: true } },
  }))
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.deepEqual(asaas.chamadas.filter((c) => c.metodo === 'DELETE').map((c) => c.caminho), ['/payments/pay_repetida'])
  assert.equal(asaas.chamadas.some((c) => c.metodo === 'POST'), false)
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_asaas_id, idComSublinhado)
})

test('o último erro diz a chamada, o status e o motivo, sem id nem dados', async () => {
  const casos = [
    [{ 'POST /payments': { status: 200, dados: { ...pagamentoDoSandbox, id: 'pay_a/b' } } }, 'POST /payments 200 id_fora_do_formato'],
    [{ 'POST /payments': { status: 200, dados: null, problema: 'sem_corpo' } }, 'POST /payments 200 sem_corpo'],
    [{ 'POST /payments': { status: 200, dados: null, problema: 'corpo_invalido' } }, 'POST /payments 200 corpo_invalido'],
    [{ 'POST /payments': { status: 400, dados: { errors: [{ code: 'invalid_value', description: 'Dono Exemplo 00000000191' }] } } }, 'POST /payments 400 invalid_value'],
    [{ 'POST /payments': () => { throw new Error('rede') } }, 'POST /payments sem_resposta'],
    [{ ['GET /payments?externalReference=' + cobranca]: { status: 503, dados: null } }, 'GET /payments 503 erro'],
  ]
  for (const [rotas, esperado] of casos) {
    const banco = bancoFalso(reservaCom([cobrancaReaberta]))
    const asaas = asaasFalso(rotasDoSandbox({ ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [] } }, ...rotas }))
    await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
    assert.deepEqual(banco.de('asaas_falhou'), [{ p_cobranca: cobranca, p_erro: esperado }], esperado)
  }
  const banco = bancoFalso(reservaCom([cobrancaNova]))
  const asaas = asaasFalso(rotasDaCriacao({ 'POST /customers': { status: 200, dados: { id: 'cus_a b' } } }))
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.deepEqual(banco.de('asaas_falhou'), [{ p_cobranca: cobranca, p_erro: 'POST /customers 200 id_fora_do_formato' }])
})

test('link do boleto de outro ambiente ou de outro domínio não é guardado', async () => {
  const banco = bancoFalso(reservaCom([cobrancaReaberta]))
  const asaas = asaasFalso(rotasDoSandbox({
    ['GET /payments?externalReference=' + cobranca]: { status: 200, dados: { data: [{
      ...pagamentoDoSandbox, bankSlipUrl: 'https://www.asaas.com/b/pdf/0_9exemplo00000a', invoiceUrl: 'https://exemplo.com/i/1',
    }] } },
  }))
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_boleto_url, null)
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_fatura_url, null)
})

test('cliente já guardado e sem mudança: não manda o CPF de novo', async () => {
  const banco = bancoFalso(reservaCom([{ ...cobrancaNova, cliente: { salao, asaas_cliente: 'cus_novo1', atualizar: false, versao: 1, nome: null, documento: null } }]))
  const asaas = asaasFalso(rotasDaCriacao())
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.some((c) => c.caminho.startsWith('/customers')), false)
  assert.equal(banco.de('asaas_guardar_cliente').length, 0)
})

test('dados novos do dono: atualiza o cliente com PUT', async () => {
  const banco = bancoFalso(reservaCom([{ ...cobrancaNova, cliente: { salao, asaas_cliente: 'cus_novo1', atualizar: true, versao: 2, nome: 'Dono Exemplo', documento: '12ABC34501DE35' } }]))
  const asaas = asaasFalso(rotasDaCriacao({ 'PUT /customers/cus_novo1': { status: 200, dados: { id: 'cus_novo1' } } }))
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.find((c) => c.metodo === 'PUT').corpo.cpfCnpj, '12ABC34501DE35')
  assert.deepEqual(banco.de('asaas_guardar_cliente'), [{ p_salao: salao, p_ambiente: 'sandbox', p_cliente: 'cus_novo1', p_versao: 2 }])
})

test('sem chave Pix no Asaas, a cobrança é guardada só com o boleto', async () => {
  const banco = bancoFalso(reservaCom([cobrancaNova]))
  const asaas = asaasFalso(rotasDaCriacao({ 'GET /payments/pay_novo1/pixQrCode': { status: 404, dados: null } }))
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_pix, null)
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_boleto_url, 'https://sandbox.asaas.com/b/pdf/1')
})

test('quando o banco manda apagar, a cobrança criada sai do Asaas', async () => {
  const banco = bancoFalso({ ...reservaCom([cobrancaNova]), asaas_guardar_cobranca: { resultado: 'apagar' } })
  const asaas = asaasFalso(rotasDaCriacao({ 'DELETE /payments/pay_novo1': { status: 200, dados: { deleted: true } } }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.ok(asaas.chamadas.some((c) => c.metodo === 'DELETE' && c.caminho === '/payments/pay_novo1'))
  assert.equal(resumo.criadas, 0)
})

test('a falha do Asaas vai para o banco só com o código, sem CPF nem nome', async () => {
  const banco = bancoFalso(reservaCom([cobrancaNova]))
  const asaas = asaasFalso(rotasDaCriacao({
    'POST /customers': { status: 400, dados: { errors: [{ code: 'invalid_cpfCnpj', description: 'CPF 00000000191 de Dono Exemplo' }] } },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(resumo.falhas, 1)
  assert.deepEqual(banco.de('asaas_falhou'), [{ p_cobranca: cobranca, p_erro: 'POST /customers 400 invalid_cpfCnpj' }])
  assert.equal(JSON.stringify(resumo).includes('00000000191'), false)
})

test('o Asaas fora do ar vira falha da cobrança, e as outras seguem', async () => {
  const outra = { ...cobrancaNova, cobranca: '00000000-0000-4000-8000-0000000000c2', cliente: { ...cobrancaNova.cliente, asaas_cliente: 'cus_novo1', atualizar: false } }
  const banco = bancoFalso(reservaCom([cobrancaNova, outra]))
  const asaas = asaasFalso(rotasDaCriacao({
    ['GET /customers?externalReference=' + salao]: () => { throw new Error('rede') },
    ['GET /payments?externalReference=' + outra.cobranca]: { status: 200, dados: { data: [] } },
  }))
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(resumo.falhas, 1)
  assert.equal(resumo.criadas, 1)
  assert.equal(banco.de('asaas_falhou')[0].p_erro, 'GET /customers sem_resposta')
})

test('chave recusada (401): avisa o admin e para a rodada', async () => {
  const banco = bancoFalso(reservaCom([cobrancaNova, { ...cobrancaNova, cobranca: '00000000-0000-4000-8000-0000000000c2' }]))
  const asaas = asaasFalso({ ['GET /customers?externalReference=' + salao]: { status: 401, dados: null } })
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(resumo.erro, 'chave_recusada')
  assert.deepEqual(banco.de('asaas_chave_recusada'), [{ p_ambiente: 'sandbox' }])
  assert.equal(banco.de('asaas_falhou').length, 0)
  assert.equal(asaas.chamadas.length, 1)
})

test('pendências: remove a cobrança e o cliente no Asaas, e 404 também conta como feito', async () => {
  const banco = bancoFalso({
    ...reservaCom([]),
    asaas_pendencias: { pendencias: [
      { id: 1, tipo: 'cancelar_cobranca', asaas_id: 'pay_cancelar' },
      { id: 2, tipo: 'apagar_cliente', asaas_id: 'cus_apagar' },
      { id: 3, tipo: 'cancelar_cobranca', asaas_id: 'pay_sumiu' },
      { id: 4, tipo: 'cancelar_cobranca', asaas_id: '../customers/cus_1' },
      { id: 5, tipo: 'cancelar_cobranca', asaas_id: 'pay_erro' },
    ] },
  })
  const asaas = asaasFalso({
    'DELETE /payments/pay_cancelar': { status: 200, dados: { deleted: true } },
    'DELETE /customers/cus_apagar': { status: 200, dados: { deleted: true } },
    'DELETE /payments/pay_erro': { status: 500, dados: null },
  })
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.deepEqual(banco.de('asaas_pendencia_feita'), [
    { p_pendencia: 1, p_ok: true, p_erro: null },
    { p_pendencia: 2, p_ok: true, p_erro: null },
    { p_pendencia: 3, p_ok: true, p_erro: null },
    { p_pendencia: 4, p_ok: false, p_erro: 'id_invalido' },
    { p_pendencia: 5, p_ok: false, p_erro: 'DELETE /payments/:id 500 erro' },
  ])
  assert.equal(resumo.pendencias, 3)
  assert.equal(asaas.chamadas.some((c) => c.caminho.includes('..')), false)
})

test('conferência: aplica o pagamento pelo que o Asaas diz agora, com a forma e a data', async () => {
  const banco = bancoFalso({
    ...reservaCom([]),
    asaas_cobrancas_para_conferir: { cobrancas: [{ cobranca, asaas_id: 'pay_novo1', cliente: 'cus_novo1', status: 'pendente' }] },
    asaas_aplicar: { resultado: 'aplicado' },
  })
  const asaas = asaasFalso({
    'GET /payments/pay_novo1': { status: 200, dados: { id: 'pay_novo1', status: 'RECEIVED', value: 29.9, billingType: 'BOLETO',
      pixTransaction: 'tx', externalReference: cobranca, customer: 'cus_novo1', paymentDate: '2027-01-12' } },
  })
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(resumo.conferidas, 1)
  assert.deepEqual(banco.de('asaas_aplicar'), [{
    p_evento: null,
    p_tipo: 'PAYMENT_CONFERIDO',
    p_ambiente: 'sandbox',
    p_pagamento: { id: 'pay_novo1', status: 'RECEIVED', value: 29.9, externalReference: cobranca, customer: 'cus_novo1',
      deleted: false, forma: 'pix', paymentDate: '2027-01-12' },
  }])
  assert.equal(banco.de('asaas_guardar_cobranca').length, 0)
})

test('pago no Asaas sem nenhum aviso: a conferência da hora seguinte aplica', async () => {
  const banco = bancoFalso({
    ...reservaCom([]),
    asaas_cobrancas_para_conferir: { cobrancas: [{ cobranca, asaas_id: idComSublinhado, cliente: clienteDoSandbox, status: 'pendente' }] },
    asaas_aplicar: { resultado: 'aplicado' },
  })
  const asaas = asaasFalso({
    ['GET /payments/' + idComSublinhado]: { status: 200, dados: { ...pagamentoDoSandbox, status: 'RECEIVED', billingType: 'PIX',
      paymentDate: '2026-12-20', clientPaymentDate: '2026-12-20' } },
  })
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.deepEqual(asaas.chamadas.map((c) => c.metodo + ' ' + c.caminho), ['GET /payments/' + idComSublinhado])
  assert.equal(resumo.conferidas, 1)
  assert.equal(resumo.falhas_na_conferencia, 0)
  assert.deepEqual(banco.de('asaas_aplicar'), [{
    p_evento: null,
    p_tipo: 'PAYMENT_CONFERIDO',
    p_ambiente: 'sandbox',
    p_pagamento: { id: idComSublinhado, status: 'RECEIVED', value: 49.9, externalReference: cobranca, customer: clienteDoSandbox,
      deleted: false, forma: 'pix', paymentDate: '2026-12-20' },
  }])
  assert.deepEqual(banco.de('asaas_cobrancas_para_conferir'), [{ p_ambiente: 'sandbox', p_limite: 50 }])
})

test('conferência: busca outra página enquanto vier cheia, até 4 páginas por rodada', async () => {
  const pagina = (quantas, inicio) => Array.from({ length: quantas }, (_, i) => ({
    cobranca, asaas_id: 'pay_conferir' + (inicio + i), cliente: 'cus_novo1', status: 'pendente' }))
  const asaasQueResponde = () => asaasFalso(new Proxy({}, {
    get: (_, rota) => (typeof rota === 'string' && rota.startsWith('GET /payments/pay_conferir') && !rota.endsWith('pixQrCode')
      ? { status: 200, dados: { id: rota.slice('GET /payments/'.length), status: 'PENDING', value: 29.9, billingType: 'BOLETO' } }
      : undefined),
  }))
  const paginas = [pagina(50, 0), pagina(10, 50)]
  const banco = bancoFalso({ ...reservaCom([]), asaas_cobrancas_para_conferir: () => ({ cobrancas: paginas.shift() || [] }), asaas_aplicar: { resultado: 'ignorado' } })
  const resumo = await processarCobrancas({ chamar: banco.chamar, pedir: asaasQueResponde().pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(banco.de('asaas_cobrancas_para_conferir').length, 2)
  assert.equal(resumo.conferidas, 60)
  let rodada = 0
  const cheio = bancoFalso({ ...reservaCom([]), asaas_cobrancas_para_conferir: () => ({ cobrancas: pagina(50, 100 * rodada++) }), asaas_aplicar: { resultado: 'ignorado' } })
  const outro = await processarCobrancas({ chamar: cheio.chamar, pedir: asaasQueResponde().pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(cheio.de('asaas_cobrancas_para_conferir').length, 4)
  assert.equal(outro.conferidas, 200)
})

test('conferência: cobrança que sumiu do Asaas vai como apagada, com o nosso id e o cliente guardado', async () => {
  const banco = bancoFalso({
    ...reservaCom([]),
    asaas_cobrancas_para_conferir: { cobrancas: [{ cobranca, asaas_id: 'pay_sumiu', cliente: 'cus_novo1', status: 'cancelando' }] },
    asaas_aplicar: { resultado: 'cancelada' },
  })
  const asaas = asaasFalso({})
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.deepEqual(banco.de('asaas_aplicar')[0].p_pagamento,
    { id: 'pay_sumiu', status: 'DELETED', deleted: true, externalReference: cobranca, customer: 'cus_novo1' })
})

test('conferência: cobrança aberta renova o Pix perto de vencer', async () => {
  const banco = bancoFalso({
    ...reservaCom([]),
    asaas_cobrancas_para_conferir: { cobrancas: [{ cobranca, asaas_id: 'pay_novo1', cliente: 'cus_novo1', status: 'pendente' }] },
    asaas_aplicar: { resultado: 'ignorado' },
  })
  const asaas = asaasFalso({
    'GET /payments/pay_novo1': { status: 200, dados: { id: 'pay_novo1', status: 'PENDING', value: 29.9, billingType: 'BOLETO', externalReference: cobranca, customer: 'cus_novo1' } },
    'GET /payments/pay_novo1/pixQrCode': { status: 200, dados: { payload: '00020101novo', expirationDate: '2028-02-15 23:59:59' } },
  })
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.deepEqual(banco.de('asaas_guardar_cobranca'), [{
    p_cobranca: cobranca, p_asaas_id: 'pay_novo1', p_cliente: 'cus_novo1', p_pix: '00020101novo',
    p_pix_vence_em: '2028-02-15T23:59:59-03:00', p_boleto_url: null, p_fatura_url: null, p_linha: null,
  }])
})

test('chamada logo depois de salvar os dados: só o salão pedido e sem a conferência', async () => {
  const banco = bancoFalso(reservaCom([]))
  const asaas = asaasFalso({})
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao, agora: naHoraDoChamado })
  assert.deepEqual(banco.de('asaas_reservar_cobrancas'), [{ p_ambiente: 'sandbox', p_salao: salao, p_limite: 20 }])
  assert.equal(banco.de('asaas_cobrancas_para_conferir').length, 0)
  assert.equal(asaas.chamadas.length, 0)
})

test('salão fora do formato vale como rodada geral, sem levar o texto ao banco', async () => {
  const banco = bancoFalso(reservaCom([]))
  const asaas = asaasFalso({})
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: "x' or 1=1", agora: foraDoChamado })
  assert.equal(banco.de('asaas_reservar_cobrancas')[0].p_salao, null)
})
