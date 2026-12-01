const chave = 'marca-ai:chave-de-envio'

function novaChave() {
  const bytes = new Uint8Array(32)
  crypto.getRandomValues(bytes)
  return [...bytes].map((byte) => byte.toString(16).padStart(2, '0')).join('')
}

export function assinaturaDoEnvio({ inicio, profissionalId, telefone, itens, formaPagamento }) {
  return JSON.stringify([
    inicio,
    profissionalId ?? null,
    telefone,
    itens.map((item) => [item.servico_id, item.variacao_id ?? null]),
    formaPagamento,
  ])
}

export function chaveDeEnvio(assinatura) {
  try {
    const guardada = JSON.parse(sessionStorage.getItem(chave) || 'null')
    if (guardada && guardada.assinatura === assinatura && /^[0-9a-f]{64}$/.test(guardada.chave)) return guardada.chave
  } catch {
    sessionStorage.removeItem(chave)
  }
  const nova = novaChave()
  try {
    sessionStorage.setItem(chave, JSON.stringify({ chave: nova, assinatura }))
  } catch {
    return nova
  }
  return nova
}

export function temEnvioPendente() {
  try {
    return sessionStorage.getItem(chave) !== null
  } catch {
    return false
  }
}

export function esquecerChaveDeEnvio() {
  try {
    sessionStorage.removeItem(chave)
  } catch {
    return
  }
}
