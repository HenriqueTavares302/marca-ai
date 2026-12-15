import { test } from 'node:test'
import assert from 'node:assert/strict'
import { atenderPedido } from './convites.js'

const dono = 'c0000000-0000-4000-8000-000000000001'
const contaAntiga = 'c0000000-0000-4000-8000-000000000002'
const contaSemUso = 'c0000000-0000-4000-8000-000000000003'
const contaNova = 'c0000000-0000-4000-8000-000000000004'

function montar({ preparo, apagar = () => true, convite = { conta: contaNova }, ligacao = { dados: { ok: true } } } = {}) {
  const passos = []
  const chamar = async (funcao, parametros) => {
    passos.push([funcao, parametros])
    if (funcao === 'convite_preparar') return preparo
    if (funcao === 'convite_ligar') return ligacao
    return { dados: null }
  }
  const auth = {
    usuarioDoToken: async () => ({ id: dono }),
    apagarConta: async (conta) => {
      passos.push(['apagar', conta])
      return apagar(conta)
    },
    convidar: async (email) => {
      passos.push(['convidar', email])
      return convite
    },
  }
  const rodar = (corpo) => atenderPedido({ token: 'token-de-teste', corpo, chamar, auth })
  return { passos, rodar }
}

function preparoCom(extra) {
  return {
    dados: { convite: 7, email: 'pessoa@exemplo.com', nome: 'Profissional Exemplo', salao: 'Salão Exemplo', conta_antiga: null, conta_sem_uso: null, ...extra },
  }
}

const pedido = { acao: 'convidar', profissional_id: 2, email: 'pessoa@exemplo.com' }

test('a conta que nunca foi usada é apagada antes do convite', async () => {
  const { passos, rodar } = montar({ preparo: preparoCom({ conta_sem_uso: contaSemUso }) })
  const resposta = await rodar(pedido)
  assert.equal(resposta.status, 200)
  const nomes = passos.map((p) => p[0])
  assert.deepEqual(nomes, ['convite_preparar', 'apagar', 'convidar', 'convite_ligar'])
  assert.equal(passos[1][1], contaSemUso)
})

test('a conta antiga do profissional e a conta sem uso são apagadas', async () => {
  const { passos, rodar } = montar({ preparo: preparoCom({ conta_antiga: contaAntiga, conta_sem_uso: contaSemUso }) })
  const resposta = await rodar(pedido)
  assert.equal(resposta.status, 200)
  assert.deepEqual(passos.filter((p) => p[0] === 'apagar').map((p) => p[1]), [contaAntiga, contaSemUso])
  assert.ok(passos.findIndex((p) => p[0] === 'convidar') > passos.findLastIndex((p) => p[0] === 'apagar'))
})

test('sem conta para apagar, convida direto', async () => {
  const { passos, rodar } = montar({ preparo: preparoCom({}) })
  const resposta = await rodar(pedido)
  assert.equal(resposta.status, 200)
  assert.equal(passos.some((p) => p[0] === 'apagar'), false)
})

test('se não conseguir apagar a conta sem uso, desfaz e não convida', async () => {
  const { passos, rodar } = montar({ preparo: preparoCom({ conta_sem_uso: contaSemUso }), apagar: () => false })
  const resposta = await rodar(pedido)
  assert.equal(resposta.status, 502)
  assert.deepEqual(resposta.corpo, { erro: 'falha_no_envio' })
  assert.equal(passos.some((p) => p[0] === 'convidar'), false)
  assert.deepEqual(passos.at(-1), ['convite_desfazer', { p_convite_id: 7 }])
})

test('conta usada continua recusada pelo banco', async () => {
  const { passos, rodar } = montar({ preparo: { erro: 'email_com_conta' } })
  const resposta = await rodar(pedido)
  assert.equal(resposta.status, 400)
  assert.deepEqual(resposta.corpo, { erro: 'email_com_conta' })
  assert.deepEqual(passos.map((p) => p[0]), ['convite_preparar'])
})

test('o id de quem pede vem do token, nunca do corpo', async () => {
  const { passos, rodar } = montar({ preparo: preparoCom({}) })
  await rodar({ ...pedido, quem_pede: contaAntiga, p_quem_pede: contaAntiga })
  assert.equal(passos[0][1].p_quem_pede, dono)
})
