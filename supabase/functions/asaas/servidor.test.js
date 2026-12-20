import { test } from 'node:test'
import assert from 'node:assert/strict'
import { configuracaoCompleta, criarAtendimento } from './servidor.js'
import { tokenConfere } from './webhook.js'

const tokenDeTeste = 'token-de-teste-do-webhook-0000000000000000'

const completa = {
  enderecoDoBanco: 'https://exemplo.supabase.co',
  chaveDoServidor: 'sb_secret_exemplo',
  tokenDoWebhook: tokenDeTeste,
  chaveDoAsaas: '$aact_hmlg_exemplo',
  ambiente: 'sandbox',
}

function espiao() {
  const chamadas = []
  async function buscar(endereco, opcoes) {
    chamadas.push({ endereco, opcoes })
    return new Response('null', { status: 200 })
  }
  return { chamadas, buscar }
}

function pedido(token, corpo = '{"id":"evt_exemplo","event":"EVENTO_DESCONHECIDO"}', metodo = 'POST') {
  const headers = token === undefined ? {} : { 'asaas-access-token': token }
  return new Request('https://exemplo.supabase.co/functions/v1/asaas', {
    method: metodo,
    headers,
    body: metodo === 'POST' ? corpo : undefined,
  })
}

const incompletas = [
  ['sem ASAAS_WEBHOOK_TOKEN', { tokenDoWebhook: undefined }],
  ['ASAAS_WEBHOOK_TOKEN vazio', { tokenDoWebhook: '' }],
  ['ASAAS_WEBHOOK_TOKEN curto', { tokenDoWebhook: 't'.repeat(31) }],
  ['ASAAS_WEBHOOK_TOKEN longo demais', { tokenDoWebhook: 't'.repeat(256) }],
  ['sem ASAAS_API_KEY', { chaveDoAsaas: undefined }],
  ['ASAAS_API_KEY vazia', { chaveDoAsaas: '' }],
  ['ASAAS_API_KEY só com o prefixo', { chaveDoAsaas: '$aact_hmlg_' }],
  ['chave de produção com ambiente sandbox', { chaveDoAsaas: '$aact_prod_exemplo', ambiente: 'sandbox' }],
  ['chave do sandbox com ambiente producao', { chaveDoAsaas: '$aact_hmlg_exemplo', ambiente: 'producao' }],
  ['sem ASAAS_AMBIENTE', { ambiente: undefined }],
  ['ASAAS_AMBIENTE desconhecido', { ambiente: 'teste' }],
  ['ASAAS_AMBIENTE herdado de objeto', { ambiente: 'constructor' }],
  ['sem endereço do banco', { enderecoDoBanco: undefined }],
  ['sem chave do servidor', { chaveDoServidor: undefined }],
]

for (const [nome, mudanca] of incompletas) {
  test('asaas: ' + nome + ' recusa todo pedido sem chamar nada', async () => {
    const configuracao = { ...completa, ...mudanca }
    assert.equal(configuracaoCompleta(configuracao), false)
    const { chamadas, buscar } = espiao()
    const atender = criarAtendimento(configuracao, { buscar })
    const tokenConfigurado = typeof configuracao.tokenDoWebhook === 'string' ? configuracao.tokenDoWebhook : ''
    for (const recebido of [tokenDeTeste, tokenConfigurado, '', undefined]) {
      const resposta = await atender(pedido(recebido))
      assert.equal(resposta.status, 503)
      assert.equal(await resposta.text(), '')
    }
    assert.equal((await atender(pedido(tokenDeTeste, '', 'GET'))).status, 503)
    assert.equal(chamadas.length, 0)
  })
}

test('asaas: token vazio nunca confere, nem com o secret vazio ou faltando', async () => {
  assert.equal(await tokenConfere('', ''), false)
  assert.equal(await tokenConfere(undefined, undefined), false)
  assert.equal(await tokenConfere(null, null), false)
  assert.equal(await tokenConfere('', undefined), false)
  assert.equal(await tokenConfere('t'.repeat(31), 't'.repeat(31)), false)
  assert.equal(await tokenConfere(tokenDeTeste, tokenDeTeste), true)
})

test('asaas: com tudo configurado, token faltando, vazio ou errado é recusado antes do banco e do Asaas', async () => {
  const { chamadas, buscar } = espiao()
  const atender = criarAtendimento(completa, { buscar })
  for (const recebido of [undefined, '', 'token-errado-do-webhook-00000000000000000', tokenDeTeste + 'x']) {
    assert.equal((await atender(pedido(recebido))).status, 401)
  }
  assert.equal(chamadas.length, 0)
})

test('asaas: com tudo configurado e o token certo, o evento é lido', async () => {
  const { buscar } = espiao()
  const atender = criarAtendimento(completa, { buscar })
  const resposta = await atender(pedido(tokenDeTeste))
  assert.equal(resposta.status, 200)
  assert.deepEqual(await resposta.json(), { resultado: 'ignorado' })
})
