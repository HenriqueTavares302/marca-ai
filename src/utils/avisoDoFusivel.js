import { partesEmSaoPaulo, somarDias } from './fuso.js'

const chave = 'marca-ai:aviso-do-fusivel-visto'

export function textoDoAvisoDoFusivel(avisadoEm, hoje) {
  const partes = partesEmSaoPaulo(avisadoEm)
  let quando = 'Em ' + partes.data.slice(8, 10) + '/' + partes.data.slice(5, 7)
  if (partes.data === hoje) quando = 'Hoje'
  else if (partes.data === somarDias(hoje, -1)) quando = 'Ontem'
  return (
    quando +
    ' às ' +
    partes.hora +
    ', o app recebeu 100 agendamentos em uma hora e passou a recusar novos pedidos até o movimento baixar.'
  )
}

export function avisoDoFusivelVisto(avisadoEm) {
  try {
    return localStorage.getItem(chave) === avisadoEm
  } catch {
    return false
  }
}

export function marcarAvisoDoFusivelVisto(avisadoEm) {
  try {
    localStorage.setItem(chave, avisadoEm)
  } catch {
    return
  }
}
