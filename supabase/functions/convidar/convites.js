export const errosConhecidos = [
  'convites_demais',
  'email_com_conta',
  'email_da_equipe',
  'email_invalido',
  'ja_tem_acesso',
  'nao_encontrado',
  'pedido_invalido',
  'profissional_desativado',
  'sem_convite',
  'sem_permissao',
]

function resposta(status, corpo) {
  return { status, corpo }
}

function erro(status, codigo) {
  return resposta(status, { erro: codigo })
}

function idValido(valor) {
  const numero = Number(valor)
  return Number.isSafeInteger(numero) && numero > 0 ? numero : null
}

async function convidar({ quemPede, profissionalId, email, chamar, auth }) {
  const preparo = await chamar('convite_preparar', { p_quem_pede: quemPede, p_profissional_id: profissionalId, p_email: email })
  if (preparo.erro) return erro(400, preparo.erro)
  const { convite, conta_antiga: contaAntiga, conta_sem_uso: contaSemUso } = preparo.dados

  for (const conta of [contaAntiga, contaSemUso]) {
    if (!conta) continue
    const apagou = await auth.apagarConta(conta)
    if (!apagou) {
      await chamar('convite_desfazer', { p_convite_id: convite })
      return erro(502, 'falha_no_envio')
    }
  }

  const envio = await auth.convidar(preparo.dados.email, { salao: preparo.dados.salao, nome: preparo.dados.nome })
  if (envio.erro) {
    await chamar('convite_desfazer', { p_convite_id: convite })
    if (envio.erro === 'email_com_conta') return erro(400, 'email_com_conta')
    if (envio.erro === 'envios_demais') return erro(429, 'envios_demais')
    return erro(502, 'falha_no_envio')
  }

  const ligacao = await chamar('convite_ligar', { p_convite_id: convite, p_conta: envio.conta })
  if (ligacao.erro) {
    await auth.apagarConta(envio.conta)
    await chamar('convite_desfazer', { p_convite_id: convite })
    return erro(400, ligacao.erro)
  }
  return resposta(200, { ok: true, email: preparo.dados.email })
}

async function cancelar({ quemPede, profissionalId, chamar, auth }) {
  const pedido = await chamar('convite_cancelar', { p_quem_pede: quemPede, p_profissional_id: profissionalId })
  if (pedido.erro) return erro(400, pedido.erro)
  const apagou = await auth.apagarConta(pedido.dados.conta)
  if (!apagou) return erro(502, 'falha_no_envio')
  return resposta(200, { ok: true })
}

export async function atenderPedido({ token, corpo, chamar, auth }) {
  if (!token) return erro(401, 'sessao_vencida')
  const usuario = await auth.usuarioDoToken(token)
  if (!usuario || !usuario.id) return erro(401, 'sessao_vencida')

  const profissionalId = idValido(corpo && corpo.profissional_id)
  if (!profissionalId) return erro(400, 'pedido_invalido')

  try {
    if (corpo.acao === 'convidar') {
      const email = typeof corpo.email === 'string' ? corpo.email.slice(0, 320) : ''
      return await convidar({ quemPede: usuario.id, profissionalId, email, chamar, auth })
    }
    if (corpo.acao === 'cancelar') {
      return await cancelar({ quemPede: usuario.id, profissionalId, chamar, auth })
    }
    return erro(400, 'pedido_invalido')
  } catch {
    return erro(500, 'falha_no_envio')
  }
}

export function codigoDoErroDoBanco(corpo) {
  const mensagem = corpo && typeof corpo.message === 'string' ? corpo.message : ''
  return errosConhecidos.includes(mensagem) ? mensagem : 'falha_no_envio'
}

export function codigoDoErroDoConvite(status, corpo) {
  const codigo = corpo && (corpo.error_code || corpo.code)
  if (status === 422 && codigo === 'email_exists') return 'email_com_conta'
  if (status === 429 || codigo === 'over_email_send_rate_limit') return 'envios_demais'
  return 'falha_no_envio'
}
