export const errosConhecidos = ['conta_da_equipe', 'pedido_invalido', 'sem_conta']

function resposta(status, corpo) {
  return { status, corpo }
}

function erro(status, codigo) {
  return resposta(status, { erro: codigo })
}

const formatoDoId = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

export function codigoDoErroDoBanco(corpo) {
  const mensagem = corpo && typeof corpo.message === 'string' ? corpo.message : ''
  return errosConhecidos.includes(mensagem) ? mensagem : 'falha_no_banco'
}

export async function atenderPedido({ token, corpo, chamar, auth }) {
  if (!corpo || typeof corpo !== 'object' || corpo.acao !== 'apagar') return erro(400, 'pedido_invalido')
  if (!token) return erro(401, 'sem_conta')

  const usuario = await auth.usuarioDoToken(token)
  if (!usuario || typeof usuario.id !== 'string' || !formatoDoId.test(usuario.id)) return erro(401, 'sem_conta')

  const conferencia = await chamar('conta_pode_ser_apagada', { p_conta: usuario.id })
  if (conferencia.erro) return erro(502, conferencia.erro)
  if (conferencia.dados !== true) return erro(403, 'conta_da_equipe')

  const apagou = await auth.apagarConta(usuario.id)
  if (!apagou) return erro(502, 'falha_ao_apagar')
  return resposta(200, { apagada: true })
}
