import { test } from 'node:test'
import assert from 'node:assert/strict'
import { processarCobrancas, horaDoChamadoDiario } from './cobrancas.js'
import { codigoDoErro, criarAsaas, horaDoAsaas, pagamentoParaOBanco, situacaoDaChave } from './asaas.js'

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
  assert.deepEqual(resposta, { status: 200, dados: { id: 'cus_1' } })
  const producao = criarAsaas({ chave: '$aact_prod_exemplo', ambiente: 'producao', buscar })
  await producao('GET', '/payments/pay_1')
  assert.equal(recebido.endereco, 'https://api.asaas.com/v3/payments/pay_1')
})

test('o código do erro do Asaas sai sem a descrição, que pode ter dados', () => {
  const resposta = { status: 400, dados: { errors: [{ code: 'invalid_cpfCnpj', description: 'O CPF 000.000.001-91 é inválido' }] } }
  assert.equal(codigoDoErro(resposta), 'asaas_400:invalid_cpfCnpj')
  assert.equal(codigoDoErro({ status: 500, dados: null }), 'asaas_500')
  assert.equal(codigoDoErro({ status: 400, dados: { errors: [{ code: 'a b<c>' }] } }), 'asaas_400:abc')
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
      dados: { data: [{ id: 'pay_outro', customer: 'cus_outro' }, { id: 'pay_novo1', customer: 'cus_existe', bankSlipUrl: 'https://sandbox.asaas.com/b/pdf/1' }] },
    },
  }))
  await processarCobrancas({ chamar: banco.chamar, pedir: asaas.pedir, ambiente: 'sandbox', salao: null, agora: foraDoChamado })
  assert.equal(asaas.chamadas.some((c) => c.metodo === 'POST'), false)
  assert.deepEqual(asaas.chamadas.find((c) => c.metodo === 'PUT').corpo, { name: 'Dono Exemplo', cpfCnpj: '00000000191', notificationDisabled: true })
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_asaas_id, 'pay_novo1')
  assert.equal(banco.de('asaas_guardar_cobranca')[0].p_cliente, 'cus_existe')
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
  assert.deepEqual(banco.de('asaas_falhou'), [{ p_cobranca: cobranca, p_erro: 'asaas_400:invalid_cpfCnpj' }])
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
  assert.equal(banco.de('asaas_falhou')[0].p_erro, 'erro_inesperado')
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
    { p_pendencia: 5, p_ok: false, p_erro: 'asaas_500' },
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
