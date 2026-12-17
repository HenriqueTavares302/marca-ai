import { executar } from './executar.js'

export async function buscarMinhaAssinatura() {
  const resultado = await executar((c) => c.rpc('minha_assinatura'))
  if (resultado.erro || !resultado.dados || typeof resultado.dados !== 'object') return null
  return resultado.dados
}
