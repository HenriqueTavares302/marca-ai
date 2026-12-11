import { partesEmSaoPaulo } from './fuso.js'

const textoDaOrigem = { app: 'pelo app', balcao: 'pelo balcão' }

function diaMesEHora(instante) {
  if (typeof instante !== 'string' || instante === '') return null
  const momento = new Date(instante)
  if (Number.isNaN(momento.getTime())) return null
  const partes = partesEmSaoPaulo(momento)
  const [, mes, dia] = partes.data.split('-')
  return dia + '/' + mes + ' às ' + partes.hora
}

export function textoDoMarcadoEm(criadoEm, origem = null) {
  const quando = diaMesEHora(criadoEm)
  if (!quando) return null
  const deOnde = textoDaOrigem[origem]
  return 'Marcado em ' + quando + (deOnde ? ' ' + deOnde : '')
}

export function textoDoRemarcadoEm(remarcadoEm) {
  const quando = diaMesEHora(remarcadoEm)
  return quando ? 'Remarcado em ' + quando : null
}
