import { diaDaSemana, instanteEmSaoPaulo, partesEmSaoPaulo } from './fuso.js'
import { minutosDaHora } from './horariosLivres.js'

export const limiteDoFechamento = 20 * 60

export const duracoesProntas = [
  { minutos: 15, nome: '15 min' },
  { minutos: 30, nome: '30 min' },
  { minutos: 60, nome: '1 h' },
  { minutos: 120, nome: '2 h' },
  { minutos: 180, nome: '3 h' },
  { minutos: 240, nome: '4 h' },
]

const diasAbreviados = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb']
const formatoDaData = /^\d{4}-\d{2}-\d{2}$/
const formatoDaHora = /^([01]\d|2[0-3]):[0-5]\d$/

export function diaAbreviado(data) {
  const [, mes, dia] = data.split('-')
  return diasAbreviados[diaDaSemana(data)] + ' ' + dia + '/' + mes
}

export function fimDoExpediente(turnos) {
  if (!turnos || turnos.length === 0) return null
  return Math.max(...turnos.map((turno) => minutosDaHora(turno.fim)))
}

export function minutosAteOFimDoDia(turnos, hora) {
  const fim = fimDoExpediente(turnos)
  if (fim === null || !formatoDaHora.test(hora || '')) return null
  const minutos = fim - minutosDaHora(hora)
  return minutos > 0 ? minutos : null
}

export function duracaoDoOutro(horas, minutos) {
  const textoDasHoras = String(horas).trim()
  const textoDosMinutos = String(minutos).trim()
  if (!/^\d{1,2}$/.test(textoDasHoras || '0') || !/^\d{1,2}$/.test(textoDosMinutos || '0')) return null
  const h = Number(textoDasHoras || '0')
  const m = Number(textoDosMinutos || '0')
  if (m > 55 || m % 5 !== 0) return null
  return h * 60 + m
}

export function duracaoEscolhida(formulario, turnos) {
  if (formulario.duracao === 'fim') return minutosAteOFimDoDia(turnos, formulario.hora)
  if (formulario.duracao === 'outro') return duracaoDoOutro(formulario.horas, formulario.minutos)
  return typeof formulario.duracao === 'number' ? formulario.duracao : null
}

export function periodoDoFechamento(data, hora, duracao) {
  const inicio = instanteEmSaoPaulo(data, minutosDaHora(hora))
  return { inicio, fim: inicio + duracao * 60000 }
}

export function textoDoFechamento(data, hora, duracao) {
  const periodo = periodoDoFechamento(data, hora, duracao)
  const fim = partesEmSaoPaulo(periodo.fim)
  return 'Fechar das ' + hora + ' às ' + fim.hora + (fim.data === data ? '' : ' de ' + diaAbreviado(fim.data))
}

export function errosDoFechamento(formulario, turnos, agora) {
  const erros = {}
  if (!formulario.profissionalId) erros.profissional = 'Escolha de quem fechar os horários.'
  if (!formatoDaData.test(formulario.data || '')) erros.data = 'Escolha o dia.'
  if (!formatoDaHora.test(formulario.hora || '')) erros.hora = 'Escolha a hora de início.'

  if (formulario.duracao === null) {
    erros.duracao = 'Escolha por quanto tempo fechar.'
  } else if (formulario.duracao === 'outro') {
    const duracao = duracaoDoOutro(formulario.horas, formulario.minutos)
    if (duracao === null) erros.outro = 'Use horas de 0 a 20 e minutos de 5 em 5 (0 a 55).'
    else if (duracao < 5 || duracao > limiteDoFechamento) erros.outro = 'Escolha de 5 min a 20 h.'
  } else if (formulario.duracao === 'fim' && !erros.hora && minutosAteOFimDoDia(turnos, formulario.hora) === null) {
    erros.duracao = 'O expediente desse dia já terminou nesse horário. Escolha outra duração.'
  }

  if (Object.keys(erros).length === 0) {
    const duracao = duracaoEscolhida(formulario, turnos)
    if (duracao > limiteDoFechamento) erros.duracao = 'Escolha no máximo 20 h.'
    else if (periodoDoFechamento(formulario.data, formulario.hora, duracao).fim <= agora) erros.hora = 'Esse horário já passou.'
  }

  return erros
}

export function listaDosClientesMarcados(agendamentos, dataDeReferencia = null) {
  const ordenados = [...agendamentos].sort((a, b) => new Date(a.inicio) - new Date(b.inicio))
  const textos = ordenados.slice(0, 5).map((agendamento) => {
    const partes = partesEmSaoPaulo(agendamento.inicio)
    return partes.data === dataDeReferencia ? partes.hora : diaAbreviado(partes.data) + ' ' + partes.hora
  })
  const resto = ordenados.length - textos.length
  if (resto > 0) return textos.join(', ') + ' e mais ' + resto
  if (textos.length === 1) return textos[0]
  return textos.slice(0, -1).join(', ') + ' e ' + textos[textos.length - 1]
}

export function textoDosClientesMarcados(agendamentos, dataDeReferencia, depoisDe) {
  const comeco = agendamentos.length === 1 ? 'Já tem um cliente marcado nesse período: ' : 'Já tem clientes marcados nesse período: '
  return comeco + listaDosClientesMarcados(agendamentos, dataDeReferencia) + '. Remarque ou cancele antes de ' + depoisDe + '.'
}
