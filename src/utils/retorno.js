export const prazosDeRetorno = [15, 21, 30, 45, 60, 90]
export const menorPrazoDeRetorno = 7
export const maiorPrazoDeRetorno = 365

export function textoDeDias(quantidade) {
  return quantidade === 1 ? '1 dia' : quantidade + ' dias'
}

export function textoDoPrazoDeRetorno(dias) {
  return dias ? 'Retorno em ' + textoDeDias(dias) : 'Sem lembrete de retorno'
}

export function textoDoAtraso(retorno) {
  return 'Faz ' + textoDeDias(retorno.dias) + ' (prazo de ' + retorno.prazo + ')'
}

export function retornosParaAvisar(retornos) {
  return retornos.filter((retorno) => !retorno.avisado_em)
}

export function erroDoPrazoDeRetorno(dias) {
  if (dias === null) return ''
  if (Number.isNaN(dias) || dias < menorPrazoDeRetorno || dias > maiorPrazoDeRetorno) {
    return 'O retorno vai de ' + menorPrazoDeRetorno + ' a ' + maiorPrazoDeRetorno + ' dias.'
  }
  return ''
}

export function lerPrazoDeRetorno(texto) {
  const limpo = String(texto).trim()
  if (limpo === '') return null
  return /^\d{1,3}$/.test(limpo) ? Number(limpo) : NaN
}
