export const validadeDaAssinatura = 300
export const adiantamentoAceito = 60
export const tamanhoMaximoDoCorpo = 1024

const formatoDoHorario = /^[0-9]{1,12}$/
const formatoDoNonce = /^[0-9a-f]{32}$/
const formatoDaAssinatura = /^[0-9a-f]{64}$/

const codificador = new TextEncoder()

function paraHex(bytes) {
  return Array.from(new Uint8Array(bytes), (b) => b.toString(16).padStart(2, '0')).join('')
}

export async function hashDoCorpo(corpo) {
  return paraHex(await crypto.subtle.digest('SHA-256', corpo))
}

export async function assinar(chave, horario, nonce, corpo) {
  const chaveHmac = await crypto.subtle.importKey('raw', codificador.encode(chave), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  const mensagem = 'marca-ai-lembretes.v1.' + horario + '.' + nonce + '.' + (await hashDoCorpo(corpo))
  return paraHex(await crypto.subtle.sign('HMAC', chaveHmac, codificador.encode(mensagem)))
}

export function iguaisEmTempoConstante(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== 64 || b.length !== 64) return false
  let diferenca = 0
  for (let i = 0; i < 64; i++) diferenca |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diferenca === 0
}

export async function conferirAssinatura({ horario, nonce, assinatura, corpo, chave, agora }) {
  if (typeof chave !== 'string' || chave.length < 32) return false
  if (!(corpo instanceof Uint8Array) || corpo.length > tamanhoMaximoDoCorpo) return false
  if (typeof horario !== 'string' || !formatoDoHorario.test(horario)) return false
  if (typeof nonce !== 'string' || !formatoDoNonce.test(nonce)) return false
  if (typeof assinatura !== 'string' || !formatoDaAssinatura.test(assinatura)) return false
  const segundos = Number(horario)
  if (segundos < agora - validadeDaAssinatura || segundos > agora + adiantamentoAceito) return false
  return iguaisEmTempoConstante(await assinar(chave, horario, nonce, corpo), assinatura)
}

export async function autorizarPedido({ cabecalhos, corpo, chave, agora, usarNonce }) {
  const nonce = cabecalhos.get('x-lembretes-nonce')
  const valida = await conferirAssinatura({
    horario: cabecalhos.get('x-lembretes-horario'),
    nonce,
    assinatura: cabecalhos.get('x-lembretes-assinatura'),
    corpo,
    chave,
    agora,
  })
  if (!valida) return 'recusado'
  try {
    return (await usarNonce(nonce)) === true ? 'ok' : 'recusado'
  } catch {
    return 'erro'
  }
}
