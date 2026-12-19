import { formatarDataCurta, formatarDiaComData } from './formatos.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo, somarDias } from './fuso.js'
import { nomeDaMarca } from './marca.js'

export function diaDaMensagem(data, formatar = formatarDiaComData) {
  const hoje = hojeEmSaoPaulo()
  const dia = formatar(data)
  if (data === hoje) return 'hoje (' + dia + ')'
  if (data === somarDias(hoje, 1)) return 'amanhã (' + dia + ')'
  return dia
}

function primeiroNome(nome) {
  return nome.trim().split(' ')[0]
}

export function mensagemParaOSalao(salao, diaPorExtenso, hora, servicos) {
  return (
    'Olá! Tenho um horário marcado no ' +
    salao.nome +
    ': ' +
    diaPorExtenso.toLowerCase() +
    ', às ' +
    hora +
    ' (' +
    servicos +
    ').'
  )
}

export function mensagemDeRemarcacao(agendamento, nomeDoSalao) {
  const inicio = partesEmSaoPaulo(agendamento.inicio)
  return (
    'Olá, ' +
    agendamento.cliente.nome.split(' ')[0] +
    '! Aqui é do ' +
    nomeDoSalao +
    '. Precisamos remarcar seu horário de ' +
    diaDaMensagem(inicio.data, (data) => formatarDataCurta(data).toLowerCase()) +
    ' às ' +
    inicio.hora +
    '. Qual outro horário fica bom para você?'
  )
}

export function mensagemDeConfirmacaoDoBalcao({ nomeDoCliente, salao, inicio, servicos, linkDaVitrine, proximos = [], linkDoHorario = null }) {
  const quando = partesEmSaoPaulo(inicio)
  const linhas = [
    'Olá, ' +
      primeiroNome(nomeDoCliente) +
      '! Seu horário no ' +
      salao.nome +
      ' está marcado para ' +
      diaDaMensagem(quando.data) +
      ', às ' +
      quando.hora +
      (servicos.length > 0 ? ' (' + servicos.join(' + ') + ')' : '') +
      '.',
  ]
  if (proximos.length > 0) {
    linhas.push('Também ficaram marcados:')
    linhas.push(...linhasDosHorarios(proximos))
  }
  if (salao.endereco) linhas.push('Endereço: ' + salao.endereco)
  if (linkDoHorario) {
    linhas.push(
      'Para ver ' +
        (proximos.length > 0 ? 'seus horários' : 'seu horário') +
        ' no app (o link funciona uma vez, só no seu celular): ' +
        linkDoHorario,
    )
  }
  linhas.push('Para agendar das próximas vezes: ' + linkDaVitrine)
  return linhas.join('\n')
}

export function mensagemDeQuemAgendou({ servicos, profissional, inicio, nomeDoCliente, remarcado }) {
  const quando = partesEmSaoPaulo(inicio)
  const linhas = [
    'Olá! Acabei de ' +
      (remarcado ? 'remarcar ' : 'agendar ') +
      servicos.join(' + ') +
      ' com ' +
      profissional +
      ' para ' +
      formatarDiaComData(quando.data) +
      ', às ' +
      quando.hora +
      ' pelo ' + nomeDaMarca + '.',
  ]
  if (nomeDoCliente && nomeDoCliente.trim()) linhas.push('Meu nome: ' + nomeDoCliente.trim() + '.')
  return linhas.join('\n')
}

export function mensagemDeLembrete(agendamento, nomeDoSalao) {
  const quando = partesEmSaoPaulo(agendamento.inicio)
  return (
    'Olá, ' +
    primeiroNome(agendamento.cliente.nome) +
    '! Passando para lembrar do seu horário amanhã, ' +
    formatarDiaComData(quando.data) +
    ', às ' +
    quando.hora +
    ' no ' +
    nomeDoSalao +
    '. Até lá!'
  )
}

export function mensagemDeVagaNaEspera(espera, nomeDoSalao, linkDaVitrine) {
  const dia = diaDaMensagem(espera.data)
  return (
    'Olá, ' +
    primeiroNome(espera.nome) +
    '! Abriu um horário no ' +
    nomeDoSalao +
    (dia === formatarDiaComData(espera.data) ? ' em ' : ' ') +
    dia +
    '. Para agendar: ' +
    linkDaVitrine
  )
}

export function mensagemDeRetorno(retorno, nomeDoSalao, linkDaVitrine) {
  return (
    'Olá, ' +
    primeiroNome(retorno.nome) +
    '! Já faz ' +
    (retorno.dias === 1 ? '1 dia' : retorno.dias + ' dias') +
    ' do seu último atendimento no ' +
    nomeDoSalao +
    (retorno.servicos ? ' (' + retorno.servicos + ')' : '') +
    '. Que tal agendar o próximo? Para agendar: ' +
    linkDaVitrine
  )
}

export function mensagemDeAniversario(nomeDoCliente, nomeDoSalao, linkDaVitrine) {
  return (
    'Olá, ' +
    primeiroNome(nomeDoCliente) +
    '! Feliz aniversário! A equipe do ' +
    nomeDoSalao +
    ' deseja um dia muito especial para você. Quando quiser se cuidar, é só agendar: ' +
    linkDaVitrine
  )
}

export function mensagemDePedidoDeAvaliacao(nomeDoCliente, nomeDoSalao, link) {
  return (
    'Olá, ' +
    primeiroNome(nomeDoCliente) +
    '! Obrigado pela visita ao ' +
    nomeDoSalao +
    '. Conte para a gente como foi o seu atendimento, leva menos de um minuto: ' +
    link
  )
}

function diaEHora(instante) {
  const quando = partesEmSaoPaulo(instante)
  return diaDaMensagem(quando.data) + ', às ' + quando.hora
}

function rodapeDoSalao(salao, convite, linkDaVitrine) {
  const linhas = []
  if (salao.endereco) linhas.push('Endereço: ' + salao.endereco)
  linhas.push(convite + linkDaVitrine)
  return linhas
}

export const maximoDeHorariosNaMensagem = 6

function linhasDosHorarios(horarios) {
  const ordenados = [...horarios].sort((a, b) => new Date(a) - new Date(b))
  const linhas = ordenados.slice(0, maximoDeHorariosNaMensagem).map((horario) => '- ' + diaEHora(horario))
  const resto = ordenados.length - maximoDeHorariosNaMensagem
  if (resto > 0) linhas.push(resto === 1 ? 'e mais 1 horário.' : 'e mais ' + resto + ' horários.')
  return linhas
}

export function mensagemDeRemarcacaoPelaEquipe({ nomeDoCliente, salao, horarios, linkDaVitrine }) {
  const ordenados = [...horarios].sort((a, b) => new Date(a) - new Date(b))
  const inicio = 'Olá, ' + primeiroNome(nomeDoCliente) + '! '
  const linhas = []
  if (ordenados.length === 1) {
    linhas.push(inicio + 'Seu horário no ' + salao.nome + ' foi remarcado para ' + diaEHora(ordenados[0]) + '.')
  } else {
    linhas.push(inicio + 'Seus próximos horários no ' + salao.nome + ' foram remarcados:')
    linhas.push(...linhasDosHorarios(ordenados))
  }
  return linhas.concat(rodapeDoSalao(salao, 'Se precisar de outro horário: ', linkDaVitrine)).join('\n')
}

export function mensagemDeCancelamentoPelaEquipe({ nomeDoCliente, salao, inicio, quantidade, linkDaVitrine }) {
  const abertura = 'Olá, ' + primeiroNome(nomeDoCliente) + '! '
  const primeiraLinha =
    quantidade > 1
      ? abertura + 'Seus horários no ' + salao.nome + ' a partir de ' + diaEHora(inicio) + ' foram cancelados (' + quantidade + ' horários).'
      : abertura + 'Seu horário no ' + salao.nome + ' de ' + diaEHora(inicio) + ' foi cancelado.'
  return [primeiraLinha].concat(rodapeDoSalao(salao, 'Para marcar outro horário: ', linkDaVitrine)).join('\n')
}

export function mensagemDosProximosHorarios({ nomeDoCliente, salao, horarios, linkDaVitrine }) {
  const linhas = ['Olá, ' + primeiroNome(nomeDoCliente) + '! Seus próximos horários no ' + salao.nome + ' ficaram marcados:']
  linhas.push(...linhasDosHorarios(horarios))
  return linhas.concat(rodapeDoSalao(salao, 'Para agendar das próximas vezes: ', linkDaVitrine)).join('\n')
}

export function mensagemDaEdicaoPelaEquipe({ nomeDoCliente, salao, inicio, fim, servicos, valor, mudou, linkDaVitrine }) {
  const linhas = ['Olá, ' + primeiroNome(nomeDoCliente) + '! Seu horário no ' + salao.nome + ' de ' + diaEHora(inicio) + ' foi atualizado:']
  if (mudou.includes('servicos') && servicos.length > 0) linhas.push('- Serviços: ' + servicos.join(' + '))
  if (mudou.includes('duracao')) linhas.push('- Termina às ' + partesEmSaoPaulo(fim).hora)
  if (mudou.includes('valor') || mudou.includes('servicos')) linhas.push('- Valor: ' + valor)
  if (mudou.includes('pix_removido')) linhas.push('- Pagamento: no salão')
  return linhas.concat(rodapeDoSalao(salao, 'Se precisar de outro horário: ', linkDaVitrine)).join('\n')
}
