import { formatarPreco } from './formatos.js'
import { partesEmSaoPaulo } from './fuso.js'
import { minutosDaHora } from './horariosLivres.js'

const ordemDosTipos = { aberto: 0, bloqueio: 0, intervalo: 0, atendimento: 1, livre: 2, passou: 2, fechado: 2 }

function minutosNoDia(dataIso, data) {
  const partes = partesEmSaoPaulo(dataIso)
  if (partes.data < data) return 0
  if (partes.data > data) return 24 * 60
  return partes.minutosDoDia
}

function horariosLivresDoProfissional({ data, profissionalId, agendamentos, bloqueios, turnos, intervalo }) {
  const ocupados = [
    ...agendamentos.filter((agendamento) => agendamento.profissional_id === profissionalId && agendamento.status !== 'cancelado'),
    ...bloqueios.filter((bloqueio) => bloqueio.profissional_id === profissionalId),
  ].map((item) => ({ inicio: minutosNoDia(item.inicio, data), fim: minutosNoDia(item.fim, data) }))

  const livres = []
  for (const turno of turnos.filter((item) => item.profissional_id === profissionalId)) {
    const fimDoTurno = minutosDaHora(turno.fim)
    for (let inicio = minutosDaHora(turno.inicio); inicio + intervalo <= fimDoTurno; inicio += intervalo) {
      const fim = inicio + intervalo
      if (ocupados.some((ocupado) => ocupado.inicio < fim && ocupado.fim > inicio)) continue
      livres.push(inicio)
    }
  }
  return livres
}

function horariosFechadosDoProfissional({ data, profissionalId, agendamentos, bloqueios, turnos, intervalo, faixa }) {
  const turnosDoProfissional = turnos.filter((turno) => turno.profissional_id === profissionalId)
  if (turnosDoProfissional.length === 0) return []
  const expediente = turnosDoProfissional.map((turno) => ({ inicio: minutosDaHora(turno.inicio), fim: minutosDaHora(turno.fim) }))
  const ocupados = [
    ...agendamentos.filter((agendamento) => agendamento.profissional_id === profissionalId && agendamento.status !== 'cancelado'),
    ...bloqueios.filter((bloqueio) => bloqueio.profissional_id === profissionalId),
  ].map((item) => ({ inicio: minutosNoDia(item.inicio, data), fim: minutosNoDia(item.fim, data) }))

  const fechados = []
  for (let inicio = faixa.desde; inicio + intervalo <= faixa.ate; inicio += intervalo) {
    const fim = inicio + intervalo
    if (expediente.some((turno) => turno.inicio < fim && turno.fim > inicio)) continue
    if (ocupados.some((ocupado) => ocupado.inicio < fim && ocupado.fim > inicio)) continue
    fechados.push(inicio)
  }
  return fechados
}

export function montarListaDoDia({ data, agendamentos, bloqueios, turnos, profissionais, intervalo, hoje, agoraMinutos, faixa = null, abertos = [] }) {
  const itens = []

  for (const aberto of abertos) {
    if (!profissionais.some((profissional) => profissional.id === aberto.profissional_id)) continue
    itens.push({
      tipo: 'aberto',
      chave: 'aberto-' + aberto.id,
      inicio: minutosDaHora(aberto.inicio),
      fim: minutosDaHora(aberto.fim),
      profissionalId: aberto.profissional_id,
      aberto,
    })
  }

  for (const agendamento of agendamentos) {
    itens.push({
      tipo: 'atendimento',
      chave: 'atendimento-' + agendamento.id,
      inicio: minutosNoDia(agendamento.inicio, data),
      fim: minutosNoDia(agendamento.fim, data),
      profissionalId: agendamento.profissional_id,
      agendamento,
    })
  }

  for (const bloqueio of bloqueios) {
    itens.push({
      tipo: 'bloqueio',
      chave: 'bloqueio-' + bloqueio.id,
      inicio: minutosNoDia(bloqueio.inicio, data),
      fim: minutosNoDia(bloqueio.fim, data),
      profissionalId: bloqueio.profissional_id,
      motivo: bloqueio.motivo || 'Bloqueado',
      atalho: bloqueio.motivo_para_cliente === 'ocupado',
      diaInteiro: minutosNoDia(bloqueio.inicio, data) === 0 && minutosNoDia(bloqueio.fim, data) === 24 * 60,
      bloqueio,
    })
  }

  for (const profissional of profissionais) {
    const turnosDoProfissional = turnos
      .filter((turno) => turno.profissional_id === profissional.id)
      .sort((a, b) => minutosDaHora(a.inicio) - minutosDaHora(b.inicio))
    for (let indice = 1; indice < turnosDoProfissional.length; indice++) {
      const inicio = minutosDaHora(turnosDoProfissional[indice - 1].fim)
      const fim = minutosDaHora(turnosDoProfissional[indice].inicio)
      if (fim <= inicio) continue
      const coberto = bloqueios.some(
        (bloqueio) =>
          bloqueio.profissional_id === profissional.id &&
          minutosNoDia(bloqueio.inicio, data) <= inicio &&
          minutosNoDia(bloqueio.fim, data) >= fim,
      )
      if (coberto) continue
      itens.push({
        tipo: 'intervalo',
        chave: 'intervalo-' + profissional.id + '-' + inicio,
        inicio,
        fim,
        profissionalId: profissional.id,
        motivo: 'Intervalo',
      })
    }
  }

  const livresPorHorario = new Map()
  for (const profissional of profissionais) {
    const livres = horariosLivresDoProfissional({
      data,
      profissionalId: profissional.id,
      agendamentos,
      bloqueios,
      turnos,
      intervalo,
    })
    for (const inicio of livres) {
      if (!livresPorHorario.has(inicio)) livresPorHorario.set(inicio, [])
      livresPorHorario.get(inicio).push(profissional.id)
    }
  }
  for (const [inicio, profissionalIds] of livresPorHorario) {
    const passou = data < hoje || (data === hoje && inicio < agoraMinutos)
    itens.push({
      tipo: passou ? 'passou' : 'livre',
      chave: (passou ? 'passou-' : 'livre-') + inicio,
      inicio,
      fim: inicio + intervalo,
      profissionalId: profissionalIds[0],
      profissionalIds,
    })
  }

  if (faixa) {
    const fechadosPorHorario = new Map()
    for (const profissional of profissionais) {
      if (diaInteiroBloqueado(bloqueios, profissional.id, data)) continue
      const fechados = horariosFechadosDoProfissional({
        data,
        profissionalId: profissional.id,
        agendamentos,
        bloqueios,
        turnos,
        intervalo,
        faixa,
      })
      for (const inicio of fechados) {
        if (!fechadosPorHorario.has(inicio)) fechadosPorHorario.set(inicio, [])
        fechadosPorHorario.get(inicio).push(profissional.id)
      }
    }
    for (const [inicio, profissionalIds] of fechadosPorHorario) {
      if (livresPorHorario.has(inicio)) continue
      const passou = data < hoje || (data === hoje && inicio < agoraMinutos)
      itens.push({
        tipo: passou ? 'passou' : 'fechado',
        chave: (passou ? 'passou-fechado-' : 'fechado-') + inicio,
        fechado: true,
        inicio,
        fim: inicio + intervalo,
        profissionalId: profissionalIds[0],
        profissionalIds,
      })
    }
  }

  return itens.sort(
    (a, b) => a.inicio - b.inicio || ordemDosTipos[a.tipo] - ordemDosTipos[b.tipo] || a.profissionalId - b.profissionalId,
  )
}

function diaInteiroBloqueado(bloqueios, profissionalId, data) {
  return bloqueios.some(
    (bloqueio) =>
      bloqueio.profissional_id === profissionalId &&
      minutosNoDia(bloqueio.inicio, data) === 0 &&
      minutosNoDia(bloqueio.fim, data) === 24 * 60,
  )
}

export function situacaoDoDiaNaAgenda({ data, agendamentos, bloqueios, turnos, profissionais, intervalo, hoje, agoraMinutos }) {
  const trabalham = profissionais.filter(
    (profissional) =>
      turnos.some((turno) => turno.profissional_id === profissional.id) &&
      !diaInteiroBloqueado(bloqueios, profissional.id, data),
  )
  if (trabalham.length === 0) return 'fechado'
  if (data < hoje) return 'livre'
  const lista = montarListaDoDia({ data, agendamentos, bloqueios, turnos, profissionais, intervalo, hoje, agoraMinutos })
  return lista.some((item) => item.tipo === 'livre') ? 'livre' : 'lotado'
}

export function horariosQueCabem(lista, intervalo, duracao) {
  const livres = new Set(lista.filter((item) => item.tipo === 'livre').map((item) => item.inicio))
  const passos = Math.max(1, Math.ceil(duracao / intervalo))
  return [...livres]
    .filter((inicio) => Array.from({ length: passos }, (_, indice) => inicio + indice * intervalo).every((minutos) => livres.has(minutos)))
    .sort((a, b) => a - b)
}

export function horariosQuePassaram(lista, intervalo, duracao) {
  const passaram = new Set(lista.filter((item) => item.tipo === 'passou' && !item.fechado).map((item) => item.inicio))
  const livres = new Set([...passaram, ...lista.filter((item) => item.tipo === 'livre').map((item) => item.inicio)])
  const passos = Math.max(1, Math.ceil(duracao / intervalo))
  return [...passaram]
    .filter((inicio) => Array.from({ length: passos }, (_, indice) => inicio + indice * intervalo).every((minutos) => livres.has(minutos)))
    .sort((a, b) => a - b)
}

export function textoDoValorDaLista(item) {
  if (item.status === 'concluido') return formatarPreco(item.valorTotal || 0)
  if (item.valorACombinar || item.valorTotal === null) return 'a combinar'
  return formatarPreco(item.valorTotal) + (item.temSobConsulta ? ' + a combinar' : '')
}

export function tipoDoPrecoGuardado(item) {
  if (item.preco === null) return 'consulta'
  return item.servico && item.servico.tipo_preco === 'a_partir' ? 'a_partir' : 'fixo'
}

export function valorDoAgendamento(agendamento) {
  if (agendamento.status === 'concluido' && agendamento.valor_total !== null && agendamento.valor_total !== undefined) {
    return { total: agendamento.valor_total, temValor: true, aPartir: false, aCombinar: false }
  }
  if (agendamento.status !== 'concluido' && agendamento.valor_a_combinar) {
    return { total: 0, temValor: false, aPartir: false, aCombinar: true }
  }
  if (agendamento.status !== 'concluido' && typeof agendamento.valor_combinado === 'number') {
    return { total: agendamento.valor_combinado, temValor: true, aPartir: false, aCombinar: false }
  }
  if (agendamento.servicos.length === 0) return { total: 0, temValor: false, aPartir: false, aCombinar: true }
  let total = 0
  let temValor = false
  let aPartir = false
  let aCombinar = false

  for (const item of agendamento.servicos) {
    if (item.preco === null) {
      aCombinar = true
      continue
    }
    total += item.preco
    temValor = true
    if (item.servico && item.servico.tipo_preco === 'a_partir') aPartir = true
  }

  return { total, temValor, aPartir, aCombinar }
}

export function textoDoValor({ total, temValor, aPartir, aCombinar }) {
  if (!temValor) return aCombinar ? 'a combinar' : formatarPreco(0)
  const valor = (aPartir ? 'a partir de ' : '') + formatarPreco(total)
  return aCombinar ? valor + ' + a combinar' : valor
}

export function resumirDia(agendamentos) {
  const ativos = agendamentos.filter((agendamento) => agendamento.status !== 'cancelado')
  const soma = { total: 0, temValor: false, aPartir: false, aCombinar: false }

  for (const agendamento of ativos) {
    const valor = valorDoAgendamento(agendamento)
    soma.total += valor.total
    soma.temValor = soma.temValor || valor.temValor
    soma.aPartir = soma.aPartir || valor.aPartir
    soma.aCombinar = soma.aCombinar || valor.aCombinar
  }

  return {
    atendimentos: ativos.length,
    concluidos: ativos.filter((agendamento) => agendamento.status === 'concluido').length,
    faltas: ativos.filter((agendamento) => agendamento.status === 'faltou').length,
    valor: textoDoValor(soma),
    temAgendamento: ativos.length > 0,
  }
}
