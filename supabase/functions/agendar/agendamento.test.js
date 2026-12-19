import { test } from 'node:test'
import assert from 'node:assert/strict'
import { atenderPedido, codigoDoErroDoBanco, ipDoPedido, resultadoDaVerificacao, resumoDoIp } from './agendamento.js'

const segredo = 'segredo-de-teste-que-nao-e-real-0123456789'
const codigo = (letra) => letra.repeat(64)

function verificacaoReal(acao, hostname = 'marca-ai-nine.vercel.app') {
  return { success: true, hostname, action: acao }
}

function verificacaoDeTeste(hostname = 'example.com') {
  return { success: true, hostname, metadata: { result_with_testing_key: true } }
}

function pedidoDeAgendamento(extra = {}) {
  return {
    acao: 'agendar',
    token: 'token-de-teste',
    chave: codigo('a'),
    dados: {
      slug: 'salao-exemplo',
      itens: [{ servico_id: 1 }],
      profissional_id: null,
      inicio: '2026-12-20T13:00:00.000Z',
      nome: 'Cliente Exemplo',
      telefone: '00900000001',
      forma_pagamento: 'salao',
    },
    ...extra,
  }
}

function pedidoDeEspera(dados = {}) {
  return {
    acao: 'esperar',
    token: 'token-de-teste',
    dados: {
      slug: 'salao-exemplo',
      itens: [{ servico_id: 1 }],
      profissional_id: null,
      data: '2026-12-20',
      periodo: 'qualquer',
      nome: 'Cliente Exemplo',
      telefone: '00900000001',
      ...dados,
    },
  }
}

function montar({ verificacao, respostaDoBanco = { dados: { ok: true } }, modoTeste = false, cabecalhos = {} } = {}) {
  const chamadas = { verificar: [], banco: [] }
  return {
    chamadas,
    rodar: (corpo) =>
      atenderPedido({
        corpo,
        cabecalhos: new Headers(cabecalhos),
        segredo,
        modoTeste,
        verificar: async (dados) => {
          chamadas.verificar.push(dados)
          return typeof verificacao === 'function' ? verificacao(corpo.acao) : verificacao
        },
        chamar: async (funcao, parametros) => {
          chamadas.banco.push({ funcao, parametros })
          return respostaDoBanco
        },
      }),
  }
}

test('a action do Turnstile tem de ser a do pedido', () => {
  assert.equal(resultadoDaVerificacao(verificacaoReal('agendar'), false, 'agendar'), null)
  assert.equal(resultadoDaVerificacao(verificacaoReal('esperar'), false, 'esperar'), null)
  assert.equal(resultadoDaVerificacao(verificacaoReal('esperar'), false, 'agendar'), 'verificacao_falhou')
  assert.equal(resultadoDaVerificacao(verificacaoReal('entrar-salao'), false, 'esperar'), 'verificacao_falhou')
  assert.equal(resultadoDaVerificacao({ success: true, hostname: 'marca-ai-nine.vercel.app' }, false, 'agendar'), 'verificacao_falhou')
})

test('o token de uma tela não serve para a outra ação', async () => {
  const { rodar, chamadas } = montar({ verificacao: verificacaoReal('agendar') })
  const resposta = await rodar(pedidoDeEspera())
  assert.equal(resposta.status, 400)
  assert.deepEqual(resposta.corpo, { erro: 'verificacao_falhou' })
  assert.equal(chamadas.banco.length, 0)
})

test('localhost só vale no modo de teste', () => {
  assert.equal(resultadoDaVerificacao(verificacaoReal('agendar', 'localhost'), false, 'agendar'), 'verificacao_falhou')
  assert.equal(resultadoDaVerificacao(verificacaoReal('agendar', 'localhost'), true, 'agendar'), null)
  assert.equal(resultadoDaVerificacao(verificacaoReal('agendar', 'marca-ai-nine.vercel.app'), true, 'agendar'), null)
  assert.equal(resultadoDaVerificacao(verificacaoReal('agendar', 'outro-site.exemplo.com'), true, 'agendar'), 'verificacao_falhou')
  assert.equal(resultadoDaVerificacao(verificacaoReal('agendar', 'localhost'), true, 'esperar'), 'verificacao_falhou')
})

test('a chave de teste da Cloudflare só vale no modo de teste e com o hostname dela', () => {
  assert.equal(resultadoDaVerificacao(verificacaoDeTeste(), true, 'agendar'), null)
  assert.equal(resultadoDaVerificacao(verificacaoDeTeste(), false, 'agendar'), 'verificacao_falhou')
  assert.equal(resultadoDaVerificacao(verificacaoDeTeste('marca-ai-nine.vercel.app'), true, 'agendar'), 'verificacao_falhou')
  assert.equal(resultadoDaVerificacao(verificacaoDeTeste('localhost'), true, 'agendar'), 'verificacao_falhou')
})

test('verificação que falha ou não responde', () => {
  assert.equal(resultadoDaVerificacao(null, false, 'agendar'), 'verificacao_indisponivel')
  assert.equal(resultadoDaVerificacao({ success: false, hostname: 'marca-ai-nine.vercel.app', action: 'agendar' }, false, 'agendar'), 'verificacao_falhou')
})

test('sem resposta da Cloudflare, 503 e nada no banco', async () => {
  const { rodar, chamadas } = montar({ verificacao: null })
  const resposta = await rodar(pedidoDeAgendamento())
  assert.equal(resposta.status, 503)
  assert.deepEqual(resposta.corpo, { erro: 'verificacao_indisponivel' })
  assert.equal(chamadas.banco.length, 0)
})

test('o IP vem só do cf-connecting-ip', () => {
  assert.equal(ipDoPedido(new Headers({ 'cf-connecting-ip': '203.0.113.7' })), '203.0.113.7')
  assert.equal(ipDoPedido(new Headers({ 'cf-connecting-ip': ' 2001:db8::1 ' })), '2001:db8::1')
  assert.equal(ipDoPedido(new Headers({ 'x-forwarded-for': '203.0.113.7' })), null)
  assert.equal(ipDoPedido(new Headers({ 'x-real-ip': '203.0.113.7' })), null)
  assert.equal(ipDoPedido(new Headers({ 'cf-connecting-ip': '203.0.113.7; drop' })), null)
  assert.equal(ipDoPedido(new Headers({})), null)
})

test('o banco recebe só o resumo do IP, que depende do segredo', async () => {
  const resumo = await resumoDoIp('203.0.113.7', segredo)
  assert.match(resumo, /^[0-9a-f]{64}$/)
  assert.notEqual(resumo, await resumoDoIp('203.0.113.7', segredo + 'x'))
  assert.notEqual(resumo, await resumoDoIp('203.0.113.8', segredo))
  assert.equal(await resumoDoIp(null, segredo), null)

  const { rodar, chamadas } = montar({
    verificacao: verificacaoReal('agendar'),
    cabecalhos: { 'cf-connecting-ip': '203.0.113.7', 'x-forwarded-for': '198.51.100.1' },
  })
  await rodar(pedidoDeAgendamento())
  assert.equal(chamadas.verificar[0].ip, '203.0.113.7')
  assert.equal(chamadas.banco[0].funcao, 'agendar_pela_vitrine')
  assert.equal(chamadas.banco[0].parametros.p_ip_hash, resumo)
  assert.ok(!JSON.stringify(chamadas.banco).includes('203.0.113.7'))
  assert.ok(!JSON.stringify(chamadas.banco).includes('198.51.100.1'))
})

test('os erros de limite voltam com 429', async () => {
  for (const codigoDoErro of ['muitos_pedidos', 'agenda_movimentada', 'lista_movimentada']) {
    const { rodar } = montar({ verificacao: verificacaoReal('esperar'), respostaDoBanco: { erro: codigoDoErro } })
    const resposta = await rodar(pedidoDeEspera())
    assert.equal(resposta.status, 429)
    assert.deepEqual(resposta.corpo, { erro: codigoDoErro })
  }
})

test('o ja_na_lista volta com 400 e é um erro conhecido', async () => {
  const { rodar } = montar({ verificacao: verificacaoReal('esperar'), respostaDoBanco: { dados: { erro: 'ja_na_lista' } } })
  const resposta = await rodar(pedidoDeEspera())
  assert.equal(resposta.status, 400)
  assert.deepEqual(resposta.corpo, { erro: 'ja_na_lista' })
  const outro = montar({ verificacao: verificacaoReal('agendar'), respostaDoBanco: { dados: { erro: 'outra_coisa', id: 1 } } })
  const aceito = await outro.rodar(pedidoDeAgendamento())
  assert.equal(aceito.status, 200)
  assert.equal(codigoDoErroDoBanco({ message: 'ja_na_lista' }), 'ja_na_lista')
  assert.equal(codigoDoErroDoBanco({ message: 'lista_movimentada' }), 'lista_movimentada')
  assert.equal(codigoDoErroDoBanco({ message: 'agendamentos_pausados' }), 'agendamentos_pausados')
  assert.equal(codigoDoErroDoBanco({ message: 'duplicate key value violates unique constraint' }), 'erro_inesperado')
  assert.equal(codigoDoErroDoBanco(null), 'erro_inesperado')
})

test('a lista de espera manda os códigos do aparelho para o banco', async () => {
  const { rodar, chamadas } = montar({ verificacao: verificacaoReal('esperar') })
  const resposta = await rodar(pedidoDeEspera({ codigos: [codigo('1'), codigo('2'), codigo('1')] }))
  assert.equal(resposta.status, 200)
  assert.equal(chamadas.banco[0].funcao, 'esperar_pela_vitrine')
  assert.deepEqual(chamadas.banco[0].parametros.p_codigos, [codigo('1'), codigo('2')])
})

test('sem códigos, a lista de espera não manda p_codigos, para valer também com o banco de antes do 51', async () => {
  for (const codigos of [undefined, null, []]) {
    const { rodar, chamadas } = montar({ verificacao: verificacaoReal('esperar') })
    const resposta = await rodar(pedidoDeEspera(codigos === undefined ? {} : { codigos }))
    assert.equal(resposta.status, 200)
    assert.equal('p_codigos' in chamadas.banco[0].parametros, false)
  }
})

test('códigos fora do formato ou demais são recusados antes da verificação', async () => {
  const errados = [
    Array.from({ length: 21 }, (_, i) => i.toString(16).padStart(64, '0')),
    ['ABC'],
    [codigo('A')],
    [null],
    [123],
    'nao-e-lista',
  ]
  for (const codigos of errados) {
    const { rodar, chamadas } = montar({ verificacao: verificacaoReal('esperar') })
    const resposta = await rodar(pedidoDeEspera({ codigos }))
    assert.equal(resposta.status, 400)
    assert.deepEqual(resposta.corpo, { erro: 'pedido_invalido' })
    assert.equal(chamadas.verificar.length, 0)
    assert.equal(chamadas.banco.length, 0)
  }
})

test('20 códigos ainda são aceitos', async () => {
  const codigos = Array.from({ length: 20 }, (_, i) => i.toString(16).padStart(64, '0'))
  const { rodar, chamadas } = montar({ verificacao: verificacaoReal('esperar') })
  const resposta = await rodar(pedidoDeEspera({ codigos }))
  assert.equal(resposta.status, 200)
  assert.equal(chamadas.banco[0].parametros.p_codigos.length, 20)
})

test('o agendamento não leva códigos da lista de espera', async () => {
  const { rodar, chamadas } = montar({ verificacao: verificacaoReal('agendar') })
  const resposta = await rodar(pedidoDeAgendamento())
  assert.equal(resposta.status, 200)
  assert.equal('p_codigos' in chamadas.banco[0].parametros, false)
})

test('ação desconhecida e pedido sem token', async () => {
  const { rodar, chamadas } = montar({ verificacao: verificacaoReal('agendar') })
  assert.deepEqual((await rodar(pedidoDeAgendamento({ acao: 'apagar' }))).corpo, { erro: 'pedido_invalido' })
  assert.deepEqual((await rodar(pedidoDeAgendamento({ token: '' }))).corpo, { erro: 'verificacao_falhou' })
  assert.equal(chamadas.banco.length, 0)
})

function pedidoDoLink(dados = {}) {
  return { acao: 'usar_link', token: 'token-de-teste', dados: { slug: 'salao-exemplo', token: codigo('e'), ...dados } }
}

test('o link do horário chama usar_link_do_horario com o slug, o token e o resumo do IP', async () => {
  const { rodar, chamadas } = montar({
    verificacao: verificacaoReal('usar_link'),
    respostaDoBanco: { dados: { agendamentos: [], reuso: false } },
    cabecalhos: { 'cf-connecting-ip': '203.0.113.7' },
  })
  const resposta = await rodar(pedidoDoLink())
  assert.equal(resposta.status, 200)
  assert.equal(chamadas.banco[0].funcao, 'usar_link_do_horario')
  assert.deepEqual(Object.keys(chamadas.banco[0].parametros).sort(), ['p_ip_hash', 'p_slug', 'p_token'])
  assert.equal(chamadas.banco[0].parametros.p_token, codigo('e'))
  assert.equal(chamadas.banco[0].parametros.p_ip_hash, await resumoDoIp('203.0.113.7', segredo))
})

test('o link do horário exige a action usar_link do Turnstile', async () => {
  const { rodar, chamadas } = montar({ verificacao: verificacaoReal('agendar') })
  const resposta = await rodar(pedidoDoLink())
  assert.deepEqual(resposta.corpo, { erro: 'verificacao_falhou' })
  assert.equal(chamadas.banco.length, 0)
})

test('token do link fora do formato é recusado antes da verificação', async () => {
  for (const token of ['', 'abc', codigo('E'), codigo('e') + '0', null, 123]) {
    const { rodar, chamadas } = montar({ verificacao: verificacaoReal('usar_link') })
    const resposta = await rodar(pedidoDoLink({ token }))
    assert.deepEqual(resposta.corpo, { erro: 'pedido_invalido' })
    assert.equal(chamadas.verificar.length, 0)
    assert.equal(chamadas.banco.length, 0)
  }
})

test('link_usado e link_invalido voltam com 400 e muitos_pedidos com 429', async () => {
  for (const codigoDoErro of ['link_usado', 'link_invalido']) {
    const { rodar } = montar({ verificacao: verificacaoReal('usar_link'), respostaDoBanco: { dados: { erro: codigoDoErro } } })
    const resposta = await rodar(pedidoDoLink())
    assert.equal(resposta.status, 400)
    assert.deepEqual(resposta.corpo, { erro: codigoDoErro })
    assert.equal(codigoDoErroDoBanco({ message: codigoDoErro }), codigoDoErro)
  }
  const limite = montar({ verificacao: verificacaoReal('usar_link'), respostaDoBanco: { erro: 'muitos_pedidos' } })
  const resposta = await limite.rodar(pedidoDoLink())
  assert.equal(resposta.status, 429)
})
