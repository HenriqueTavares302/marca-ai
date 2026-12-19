export const errosConhecidos = [
  'agenda_movimentada',
  'agendamentos_pausados',
  'antecedencia_minima',
  'data_invalida',
  'fora_do_expediente',
  'forma_de_pagamento_invalida',
  'horario_bloqueado',
  'horario_invalido',
  'horario_ocupado',
  'inscricao_invalida',
  'ja_na_lista',
  'ja_passou',
  'limite_da_lista',
  'limite_de_agendamentos_1',
  'limite_de_agendamentos_10',
  'limite_de_agendamentos_2',
  'limite_de_agendamentos_3',
  'limite_de_agendamentos_5',
  'link_invalido',
  'link_usado',
  'lista_cheia',
  'lista_de_espera_desligada',
  'lista_movimentada',
  'muito_distante',
  'muitos_pedidos',
  'nome_invalido',
  'observacoes_invalidas',
  'pedido_invalido',
  'periodo_invalido',
  'profissional_invalido',
  'profissional_nao_faz_o_servico',
  'salao_nao_encontrado',
  'sem_profissional_livre',
  'servicos_invalidos',
  'tamanho_invalido',
  'telefone_invalido',
]

export const hostnamesPermitidos = ['marca-ai-nine.vercel.app']
const hostnamesDoModoTeste = ['localhost']
const hostnameDasChavesDeTeste = 'example.com'
const errosDeLimite = ['muitos_pedidos', 'agenda_movimentada', 'lista_movimentada']
const errosNaResposta = ['ja_na_lista', 'link_invalido', 'link_usado']

function resposta(status, corpo) {
  return { status, corpo }
}

function erro(status, codigo) {
  return resposta(status, { erro: codigo })
}

function texto(valor, maximo) {
  return typeof valor === 'string' && valor.length <= maximo ? valor : null
}

function inteiroOuNulo(valor) {
  if (valor === null || valor === undefined) return { ok: true, valor: null }
  return Number.isSafeInteger(valor) && valor > 0 ? { ok: true, valor } : { ok: false }
}

function itensValidos(itens) {
  if (!Array.isArray(itens) || itens.length === 0 || itens.length > 20) return null
  const lista = []
  for (const item of itens) {
    if (!item || typeof item !== 'object') return null
    const servico = inteiroOuNulo(item.servico_id)
    const variacao = inteiroOuNulo(item.variacao_id)
    if (!servico.ok || servico.valor === null || !variacao.ok) return null
    lista.push({ servico_id: servico.valor, variacao_id: variacao.valor })
  }
  return lista
}

export function ipDoPedido(cabecalhos) {
  const valor = String(cabecalhos.get('cf-connecting-ip') || '').trim()
  return /^[0-9a-fA-F:.]{3,45}$/.test(valor) ? valor : null
}

export async function resumoDoIp(ip, segredo) {
  if (!ip) return null
  const chave = await crypto.subtle.importKey('raw', new TextEncoder().encode(segredo), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  const assinatura = await crypto.subtle.sign('HMAC', chave, new TextEncoder().encode(ip))
  return [...new Uint8Array(assinatura)].map((byte) => byte.toString(16).padStart(2, '0')).join('')
}

export function resultadoDaVerificacao(resultado, modoTeste, acao) {
  if (!resultado || typeof resultado !== 'object') return 'verificacao_indisponivel'
  if (resultado.success !== true) return 'verificacao_falhou'
  const deTeste = Boolean(resultado.metadata && resultado.metadata.result_with_testing_key === true)
  if (deTeste) return modoTeste && resultado.hostname === hostnameDasChavesDeTeste ? null : 'verificacao_falhou'
  if (resultado.action !== acao) return 'verificacao_falhou'
  if (hostnamesPermitidos.includes(resultado.hostname)) return null
  return modoTeste && hostnamesDoModoTeste.includes(resultado.hostname) ? null : 'verificacao_falhou'
}

function codigosValidos(codigos) {
  if (codigos === null || codigos === undefined) return []
  if (!Array.isArray(codigos) || codigos.length > 20) return null
  for (const codigo of codigos) {
    if (typeof codigo !== 'string' || !/^[0-9a-f]{64}$/.test(codigo)) return null
  }
  return [...new Set(codigos)]
}

function parametrosDoAgendamento(dados, chave) {
  if (!dados || typeof dados !== 'object') return null
  const slug = texto(dados.slug, 60)
  const itens = itensValidos(dados.itens)
  const profissional = inteiroOuNulo(dados.profissional_id)
  const inicio = texto(dados.inicio, 40)
  const nome = texto(dados.nome, 200)
  const telefone = texto(dados.telefone, 20)
  const observacoes = dados.observacoes === null || dados.observacoes === undefined ? null : texto(dados.observacoes, 400)
  const forma = dados.forma_pagamento === 'pix' ? 'pix' : dados.forma_pagamento === 'salao' || dados.forma_pagamento === undefined ? 'salao' : null
  if (!slug || !itens || !profissional.ok || !inicio || nome === null || telefone === null || forma === null) return null
  if (observacoes === null && dados.observacoes !== null && dados.observacoes !== undefined) return null
  if (typeof chave !== 'string' || !/^[0-9a-f]{64}$/.test(chave)) return null
  return {
    p_chave_envio: chave,
    p_slug: slug,
    p_itens: itens,
    p_profissional_id: profissional.valor,
    p_inicio: inicio,
    p_nome: nome,
    p_telefone: telefone,
    p_observacoes: observacoes,
    p_forma_pagamento: forma,
  }
}

function parametrosDaEspera(dados) {
  if (!dados || typeof dados !== 'object') return null
  const slug = texto(dados.slug, 60)
  const itens = itensValidos(dados.itens)
  const profissional = inteiroOuNulo(dados.profissional_id)
  const data = typeof dados.data === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(dados.data) ? dados.data : null
  const periodo = texto(dados.periodo, 20)
  const nome = texto(dados.nome, 200)
  const telefone = texto(dados.telefone, 20)
  const opcional = (valor, maximo) => (valor === null || valor === undefined ? { ok: true, valor: null } : texto(valor, maximo) === null ? { ok: false } : { ok: true, valor })
  const endpoint = opcional(dados.endpoint, 600)
  const p256dh = opcional(dados.p256dh, 200)
  const auth = opcional(dados.auth, 100)
  const codigos = codigosValidos(dados.codigos)
  if (!slug || !itens || !profissional.ok || !data || periodo === null || nome === null || telefone === null) return null
  if (!endpoint.ok || !p256dh.ok || !auth.ok || !codigos) return null
  return {
    p_slug: slug,
    p_itens: itens,
    p_profissional_id: profissional.valor,
    p_data: data,
    p_periodo: periodo,
    p_nome: nome,
    p_telefone: telefone,
    p_endpoint: endpoint.valor,
    p_p256dh: p256dh.valor,
    p_auth: auth.valor,
    ...(codigos.length > 0 ? { p_codigos: codigos } : {}),
  }
}

function parametrosDoLink(dados) {
  if (!dados || typeof dados !== 'object') return null
  const slug = texto(dados.slug, 60)
  const token = typeof dados.token === 'string' && /^[0-9a-f]{64}$/.test(dados.token) ? dados.token : null
  if (!slug || !token) return null
  return { p_slug: slug, p_token: token }
}

export async function atenderPedido({ corpo, cabecalhos, segredo, modoTeste, verificar, chamar }) {
  if (!segredo) return erro(500, 'configuracao_incompleta')
  if (!corpo || typeof corpo !== 'object') return erro(400, 'pedido_invalido')

  let funcao = null
  let parametros = null
  const acao = corpo.acao
  if (acao === 'agendar') {
    funcao = 'agendar_pela_vitrine'
    parametros = parametrosDoAgendamento(corpo.dados, corpo.chave)
  } else if (acao === 'esperar') {
    funcao = 'esperar_pela_vitrine'
    parametros = parametrosDaEspera(corpo.dados)
  } else if (acao === 'usar_link') {
    funcao = 'usar_link_do_horario'
    parametros = parametrosDoLink(corpo.dados)
  }
  if (!funcao || !parametros) return erro(400, 'pedido_invalido')

  const token = texto(corpo.token, 2048)
  if (!token) return erro(400, 'verificacao_falhou')

  try {
    const ip = ipDoPedido(cabecalhos)
    const verificacao = await verificar({ token, ip })
    const problema = resultadoDaVerificacao(verificacao, modoTeste, acao)
    if (problema === 'verificacao_indisponivel') return erro(503, problema)
    if (problema) return erro(400, problema)

    const resultado = await chamar(funcao, { p_ip_hash: await resumoDoIp(ip, segredo), ...parametros })
    if (resultado.erro) return erro(errosDeLimite.includes(resultado.erro) ? 429 : 400, resultado.erro)
    if (resultado.dados && errosNaResposta.includes(resultado.dados.erro)) return erro(400, resultado.dados.erro)
    return resposta(200, resultado.dados)
  } catch {
    return erro(500, 'erro_inesperado')
  }
}

export function codigoDoErroDoBanco(corpo) {
  const mensagem = corpo && typeof corpo.message === 'string' ? corpo.message : ''
  return errosConhecidos.includes(mensagem) ? mensagem : 'erro_inesperado'
}
