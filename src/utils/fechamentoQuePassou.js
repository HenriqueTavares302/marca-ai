import { primeiroDiaParaRegistrar } from './calendarioDoMes.js'
import { formatarDataCurta } from './formatos.js'
import { partesEmSaoPaulo } from './fuso.js'
import { formatarMinutos } from './horariosLivres.js'

export function ehFechamentoDaAgenda(bloqueio) {
  return Boolean(bloqueio) && bloqueio.motivo_para_cliente === 'ocupado'
}

export function ultimoDiaDoFechamento(bloqueio) {
  return partesEmSaoPaulo(new Date(bloqueio.fim).getTime() - 1).data
}

export function podeAbrirDeNovo(bloqueio, agora, hoje) {
  if (new Date(bloqueio.fim).getTime() > agora) return true
  return ehFechamentoDaAgenda(bloqueio) && ultimoDiaDoFechamento(bloqueio) >= primeiroDiaParaRegistrar(hoje)
}

export function avisoDeAbrirDeNovo(bloqueio, agora) {
  if (new Date(bloqueio.fim).getTime() <= agora) return 'Horário que já passou não fica livre para os clientes.'
  if (new Date(bloqueio.inicio).getTime() < agora) return 'Os horários que ainda não passaram voltam a ficar livres para os clientes.'
  return 'Os horários voltam a ficar livres para os clientes.'
}

export function horariosDoFechamento(bloqueio, agora, hoje, intervalo) {
  if (!ehFechamentoDaAgenda(bloqueio)) return []
  const passo = Math.max(5, Number(intervalo) || 30) * 60000
  const fim = Math.min(new Date(bloqueio.fim).getTime(), agora + 1)
  const primeiroDia = primeiroDiaParaRegistrar(hoje)
  const lista = []
  for (let instante = new Date(bloqueio.inicio).getTime(); instante < fim; instante += passo) {
    const partes = partesEmSaoPaulo(instante)
    if (partes.data >= primeiroDia) lista.push({ data: partes.data, minutos: partes.minutosDoDia, instante })
  }
  return lista
}

export function podeRegistrarNoFechado(bloqueio, agora, hoje, intervalo) {
  return horariosDoFechamento(bloqueio, agora, hoje, intervalo).length > 0
}

export function enderecoDoRegistroNoFechado(bloqueio, agora, hoje, intervalo) {
  const primeiro = horariosDoFechamento(bloqueio, agora, hoje, intervalo)[0]
  if (!primeiro) return null
  return (
    '/salao/novo?data=' +
    primeiro.data +
    '&hora=' +
    formatarMinutos(primeiro.minutos) +
    '&profissional=' +
    bloqueio.profissional_id +
    '&fechamento=' +
    bloqueio.id
  )
}

export function textoDoFechamento(bloqueio) {
  const inicio = partesEmSaoPaulo(bloqueio.inicio)
  const fim = partesEmSaoPaulo(bloqueio.fim)
  const ultimo = ultimoDiaDoFechamento(bloqueio)
  const horaDoFim = fim.data !== ultimo ? '24:00' : fim.hora
  if (ultimo !== inicio.data) {
    return 'Horário fechado: ' + formatarDataCurta(inicio.data) + ' às ' + inicio.hora + ' até ' + formatarDataCurta(ultimo) + ' às ' + horaDoFim + '.'
  }
  return 'Horário fechado: ' + formatarDataCurta(inicio.data) + ', das ' + inicio.hora + ' às ' + horaDoFim + '.'
}

export function avisoDePassarDoFechamento(bloqueio, instanteDoInicio, duracaoMin) {
  if (!ehFechamentoDaAgenda(bloqueio)) return ''
  const fim = new Date(bloqueio.fim).getTime()
  const fimDoAtendimento = instanteDoInicio + (Number(duracaoMin) || 0) * 60000
  if (instanteDoInicio >= fim || fimDoAtendimento <= fim) return ''
  const partesDoFim = partesEmSaoPaulo(fim)
  const horaDoFim = partesDoFim.data !== ultimoDiaDoFechamento(bloqueio) ? '24:00' : partesDoFim.hora
  const horaDoAtendimento = partesEmSaoPaulo(fimDoAtendimento).hora
  return (
    'Com esses serviços, o atendimento vai até ' + horaDoAtendimento + ' e passa do fim do fechamento (' + horaDoFim + '). ' +
    'Das ' + horaDoFim + ' às ' + horaDoAtendimento + ' a agenda precisa estar livre: se tiver outro atendimento ou bloqueio, o registro não é feito.'
  )
}
