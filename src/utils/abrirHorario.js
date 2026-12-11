import { duracaoDoOutro } from './fecharHorarios.js'
import { instanteEmSaoPaulo, partesEmSaoPaulo, somarDias } from './fuso.js'
import { formatarMinutos, minutosDaHora } from './horariosLivres.js'

export const limiteDaAbertura = 12 * 60
export const ultimoMinutoDaAbertura = 23 * 60 + 55
export const limiteDeDiasDaAbertura = 365
export const abertosPorDia = 6

export const duracoesDaAbertura = [
  { minutos: 30, nome: '30 min' },
  { minutos: 60, nome: '1 h' },
  { minutos: 120, nome: '2 h' },
  { minutos: 180, nome: '3 h' },
]

const formatoDaData = /^\d{4}-\d{2}-\d{2}$/
const formatoDaHora = /^([01]\d|2[0-3]):[0-5]\d$/

function horaDosMinutos(minutos) {
  return minutos >= 24 * 60 ? '24:00' : formatarMinutos(minutos)
}

export function juntarTurnosComAbertos(turnos, abertos) {
  if (!abertos || abertos.length === 0) return turnos
  const faixas = [...turnos, ...abertos]
    .map((item) => ({ inicio: minutosDaHora(item.inicio), fim: minutosDaHora(item.fim) }))
    .sort((a, b) => a.inicio - b.inicio)
  const juntas = []
  for (const faixa of faixas) {
    const ultima = juntas[juntas.length - 1]
    if (ultima && faixa.inicio <= ultima.fim) ultima.fim = Math.max(ultima.fim, faixa.fim)
    else juntas.push({ ...faixa })
  }
  return juntas.map((faixa) => ({ inicio: horaDosMinutos(faixa.inicio), fim: horaDosMinutos(faixa.fim) }))
}

export function abertosDoProfissional(abertos, profissionalId, data) {
  return (abertos || []).filter((aberto) => aberto.profissional_id === profissionalId && aberto.data === data)
}

export function duracaoDaAbertura(formulario) {
  if (formulario.duracao === 'outro') return duracaoDoOutro(formulario.horas, formulario.minutos)
  return typeof formulario.duracao === 'number' ? formulario.duracao : null
}

export function fimDaAbertura(hora, duracao) {
  return minutosDaHora(hora) + duracao
}

export function jaEstaAberto(turnos, hora, duracao) {
  const inicio = minutosDaHora(hora)
  const fim = inicio + duracao
  return (turnos || []).some((turno) => minutosDaHora(turno.inicio) <= inicio && minutosDaHora(turno.fim) >= fim)
}

export function errosDaAbertura(formulario, turnos, agora) {
  const erros = {}
  const hoje = partesEmSaoPaulo(agora).data
  if (!formulario.profissionalId) erros.profissional = 'Escolha de quem abrir o horário.'
  if (!formatoDaData.test(formulario.data || '')) erros.data = 'Escolha o dia.'
  else if (formulario.data < hoje) erros.data = 'Escolha hoje ou um dia depois.'
  else if (formulario.data > somarDias(hoje, limiteDeDiasDaAbertura)) erros.data = 'Escolha um dia até 1 ano à frente.'
  if (!formatoDaHora.test(formulario.hora || '')) erros.hora = 'Escolha a hora de início.'
  else if (minutosDaHora(formulario.hora) % 5 !== 0) erros.hora = 'Use um horário de 5 em 5 minutos (ex.: 19:00, 19:05).'

  if (formulario.duracao === null) {
    erros.duracao = 'Escolha por quanto tempo abrir.'
  } else if (formulario.duracao === 'outro') {
    const duracao = duracaoDoOutro(formulario.horas, formulario.minutos)
    if (duracao === null) erros.outro = 'Use horas de 0 a 12 e minutos de 5 em 5 (0 a 55).'
    else if (duracao < 5 || duracao > limiteDaAbertura) erros.outro = 'Escolha de 5 min a 12 h.'
  }

  if (Object.keys(erros).length === 0) {
    const duracao = duracaoDaAbertura(formulario)
    if (fimDaAbertura(formulario.hora, duracao) > ultimoMinutoDaAbertura) erros.duracao = 'O horário precisa terminar até as 23:55.'
    else if (instanteEmSaoPaulo(formulario.data, minutosDaHora(formulario.hora)) <= agora) erros.hora = 'Esse horário já passou.'
    else if (jaEstaAberto(turnos, formulario.hora, duracao)) erros.duracao = 'Esse período já está aberto para os clientes.'
  }

  return erros
}

export function textoDaAbertura(hora, duracao) {
  return 'Abrir das ' + hora + ' às ' + formatarMinutos(fimDaAbertura(hora, duracao)) + ' para os clientes'
}

export function textoDoExpediente(turnos, nome) {
  if (!turnos || turnos.length === 0) return 'Neste dia, ' + nome + ' não atende.'
  const faixas = turnos.map((turno) => turno.inicio.slice(0, 5) + ' às ' + turno.fim.slice(0, 5))
  const lista = faixas.length === 1 ? faixas[0] : faixas.slice(0, -1).join(', ') + ' e ' + faixas[faixas.length - 1]
  return 'Neste dia, ' + nome + ' atende: ' + lista + '.'
}

export function textoDosBloqueios(bloqueios) {
  if (!bloqueios || bloqueios.length === 0) return ''
  const itens = bloqueios.map((bloqueio) => {
    const inicio = partesEmSaoPaulo(bloqueio.inicio)
    const fim = partesEmSaoPaulo(bloqueio.fim)
    const horario = inicio.data === fim.data ? inicio.hora + ' às ' + fim.hora : 'dia inteiro'
    return (bloqueio.motivo || 'Bloqueio') + ', ' + horario
  })
  if (itens.length === 1) {
    return 'Há um bloqueio nesse período (' + itens[0] + '). Nele os clientes continuam sem horário; o bloqueio não sai.'
  }
  return 'Há ' + itens.length + ' bloqueios nesse período (' + itens.join('; ') + '). Neles os clientes continuam sem horário; os bloqueios não saem.'
}

export function mensagemDoErroDaAbertura(codigo) {
  const mensagens = {
    ja_esta_aberto: 'Esse período já está aberto para os clientes.',
    horarios_abertos_demais: 'Esse dia já tem ' + abertosPorDia + ' horários abertos. Feche um antes de abrir outro.',
    passa_do_dia: 'O horário precisa terminar até as 23:55.',
    ja_passou: 'Esse horário já passou.',
    muito_distante: 'Escolha um dia até 1 ano à frente.',
    duracao_invalida: 'Escolha de 5 min a 12 h, de 5 em 5 minutos.',
    horario_invalido: 'Use um horário de 5 em 5 minutos.',
    profissional_invalido: 'Esse profissional não está ativo.',
    sem_permissao: 'Você só pode abrir horários na sua agenda.',
  }
  return mensagens[codigo] || 'Não conseguimos abrir o horário. Tente de novo.'
}

export function mensagemDoErroAoFechar(codigo) {
  const mensagens = {
    ja_passou: 'Esse horário aberto já terminou.',
    nao_encontrado: 'Esse horário aberto não existe mais. A agenda vai ser atualizada.',
    sem_permissao: 'Você só pode fechar horários da sua agenda.',
  }
  return mensagens[codigo] || 'Não conseguimos fechar o horário. Tente de novo.'
}

export function horaDoAberto(aberto) {
  return aberto.inicio.slice(0, 5) + ' às ' + aberto.fim.slice(0, 5)
}

export function pedacosQueFecham(aberto, turnosSemEle) {
  let pedacos = [{ inicio: minutosDaHora(aberto.inicio), fim: minutosDaHora(aberto.fim) }]
  for (const turno of turnosSemEle || []) {
    const inicio = minutosDaHora(turno.inicio)
    const fim = minutosDaHora(turno.fim)
    pedacos = pedacos.flatMap((pedaco) => {
      if (fim <= pedaco.inicio || inicio >= pedaco.fim) return [pedaco]
      const sobra = []
      if (inicio > pedaco.inicio) sobra.push({ inicio: pedaco.inicio, fim: inicio })
      if (fim < pedaco.fim) sobra.push({ inicio: fim, fim: pedaco.fim })
      return sobra
    })
  }
  return pedacos
}

export function clientesQueImpedem(agendamentos, aberto, pedacos, agora) {
  return agendamentos.filter((agendamento) => {
    if (agendamento.status !== 'agendado' || agendamento.profissional_id !== aberto.profissional_id) return false
    const fim = new Date(agendamento.fim).getTime()
    if (fim <= agora) return false
    const inicio = new Date(agendamento.inicio).getTime()
    return pedacos.some(
      (pedaco) => inicio < instanteEmSaoPaulo(aberto.data, pedaco.fim) && fim > instanteEmSaoPaulo(aberto.data, pedaco.inicio),
    )
  })
}
