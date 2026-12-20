import { test } from 'node:test'
import assert from 'node:assert/strict'
import { assinar, conferirAssinatura } from './assinatura.js'
import { configuracaoCompleta, criarAtendimento } from './servidor.js'

const chaveDeTeste = 'chave-de-teste-das-cobrancas-000000000000'
const agora = new Date('2027-01-15T12:00:00Z')
const segundos = Math.floor(agora.getTime() / 1000)
const nonce = '0123456789abcdef0123456789abcdef'

const completa = {
  enderecoDoBanco: 'https://exemplo.supabase.co',
  chaveDoServidor: 'sb_secret_exemplo',
  chaveDasCobrancas: chaveDeTeste,
  chaveDoAsaas: '$aact_hmlg_exemplo',
  ambiente: 'sandbox',
}

function espiao() {
  const chamadas = []
  async function buscar(endereco, opcoes) {
    chamadas.push({ endereco, opcoes })
    if (endereco.endsWith('/rpc/usar_nonce_dos_lembretes')) return new Response('true', { status: 200 })
    return new Response('null', { status: 200 })
  }
  return { chamadas, buscar }
}

async function pedidoAssinado(chave, corpoEmTexto = '{}') {
  const corpo = new TextEncoder().encode(corpoEmTexto)
  return new Request('https://exemplo.supabase.co/functions/v1/cobrancas', {
    method: 'POST',
    headers: {
      'x-cobrancas-horario': String(segundos),
      'x-cobrancas-nonce': nonce,
      'x-cobrancas-assinatura': chave ? await assinar(chave, String(segundos), nonce, corpo) : '0'.repeat(64),
    },
    body: corpo,
  })
}

const incompletas = [
  ['sem COBRANCAS_CHAVE', { chaveDasCobrancas: undefined }],
  ['COBRANCAS_CHAVE vazia', { chaveDasCobrancas: '' }],
  ['COBRANCAS_CHAVE curta', { chaveDasCobrancas: 'c'.repeat(31) }],
  ['sem ASAAS_API_KEY', { chaveDoAsaas: undefined }],
  ['ASAAS_API_KEY vazia', { chaveDoAsaas: '' }],
  ['ASAAS_API_KEY só com o prefixo', { chaveDoAsaas: '$aact_hmlg_' }],
  ['chave de produção com ambiente sandbox', { chaveDoAsaas: '$aact_prod_exemplo', ambiente: 'sandbox' }],
  ['chave do sandbox com ambiente producao', { chaveDoAsaas: '$aact_hmlg_exemplo', ambiente: 'producao' }],
  ['sem ASAAS_AMBIENTE', { ambiente: undefined }],
  ['ASAAS_AMBIENTE desconhecido', { ambiente: 'teste' }],
  ['ASAAS_AMBIENTE herdado de objeto', { ambiente: 'toString' }],
  ['sem endereço do banco', { enderecoDoBanco: undefined }],
  ['sem chave do servidor', { chaveDoServidor: undefined }],
]

for (const [nome, mudanca] of incompletas) {
  test('cobrancas: ' + nome + ' recusa todo pedido sem chamar nada', async () => {
    const configuracao = { ...completa, ...mudanca }
    assert.equal(configuracaoCompleta(configuracao), false)
    const { chamadas, buscar } = espiao()
    const atender = criarAtendimento(configuracao, { buscar, relogio: () => agora })
    const chaveUsada = typeof configuracao.chaveDasCobrancas === 'string' ? configuracao.chaveDasCobrancas : ''
    const pedidos = [
      await pedidoAssinado(chaveDeTeste),
      await pedidoAssinado(chaveUsada),
      new Request('https://exemplo.supabase.co/functions/v1/cobrancas', { method: 'POST', body: '{}' }),
      new Request('https://exemplo.supabase.co/functions/v1/cobrancas', { method: 'GET' }),
    ]
    for (const pedido of pedidos) {
      const resposta = await atender(pedido)
      assert.equal(resposta.status, 503)
      assert.equal(await resposta.text(), '')
    }
    assert.equal(chamadas.length, 0)
  })
}

test('cobrancas: chave vazia nunca assina nem confere', async () => {
  const corpo = new TextEncoder().encode('{}')
  await assert.rejects(assinar('', String(segundos), nonce, corpo))
  const curta = 'c'.repeat(31)
  const daCurta = await assinar(curta, String(segundos), nonce, corpo)
  for (const [chave, assinatura] of [['', '0'.repeat(64)], [undefined, '0'.repeat(64)], [null, '0'.repeat(64)], [curta, daCurta]]) {
    assert.equal(await conferirAssinatura({ horario: String(segundos), nonce, assinatura, corpo, chave, agora: segundos }), false)
  }
})

test('cobrancas: com tudo configurado, pedido sem assinatura ou com outra chave é recusado antes do banco', async () => {
  const { chamadas, buscar } = espiao()
  const atender = criarAtendimento(completa, { buscar, relogio: () => agora })
  const semAssinatura = await atender(new Request('https://exemplo.supabase.co/functions/v1/cobrancas', { method: 'POST', body: '{}' }))
  assert.equal(semAssinatura.status, 401)
  const outraChave = await atender(await pedidoAssinado('outra-chave-de-teste-das-cobrancas-0000000'))
  assert.equal(outraChave.status, 401)
  const comChaveVazia = await atender(await pedidoAssinado(''))
  assert.equal(comChaveVazia.status, 401)
  assert.equal(chamadas.length, 0)
})

test('cobrancas: com tudo configurado, o pedido assinado passa e gasta o nonce primeiro', async () => {
  const { chamadas, buscar } = espiao()
  const atender = criarAtendimento(completa, { buscar, relogio: () => agora })
  const resposta = await atender(await pedidoAssinado(chaveDeTeste))
  assert.notEqual(resposta.status, 401)
  assert.notEqual(resposta.status, 503)
  assert.ok(chamadas[0].endereco.endsWith('/rest/v1/rpc/usar_nonce_dos_lembretes'))
})
