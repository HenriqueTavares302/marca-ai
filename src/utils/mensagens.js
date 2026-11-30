import { formatarDataCurta, formatarDataLonga, formatarDiaComData } from './formatos.js'
import { partesEmSaoPaulo } from './fuso.js'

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

export function mensagemParaOCliente(agendamento, nomeDoSalao) {
  const inicio = partesEmSaoPaulo(agendamento.inicio)
  return (
    'Olá, ' +
    agendamento.cliente.nome.split(' ')[0] +
    '! Aqui é do ' +
    nomeDoSalao +
    '. Sobre o seu horário de ' +
    formatarDataLonga(inicio.data).toLowerCase() +
    ', às ' +
    inicio.hora +
    ': '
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
    formatarDataCurta(inicio.data).toLowerCase() +
    ' às ' +
    inicio.hora +
    '. Qual outro horário fica bom para você?'
  )
}

export function mensagemDeConfirmacaoDoBalcao({ nomeDoCliente, salao, inicio, servicos, linkDaVitrine }) {
  const quando = partesEmSaoPaulo(inicio)
  const linhas = [
    'Olá, ' +
      primeiroNome(nomeDoCliente) +
      '! Seu horário no ' +
      salao.nome +
      ' está marcado para ' +
      formatarDiaComData(quando.data) +
      ', às ' +
      quando.hora +
      (servicos.length > 0 ? ' (' + servicos.join(' + ') + ')' : '') +
      '.',
  ]
  if (salao.endereco) linhas.push('Endereço: ' + salao.endereco)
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
      ' pelo Marca Aí.',
  ]
  if (nomeDoCliente && nomeDoCliente.trim()) linhas.push('Meu nome: ' + nomeDoCliente.trim() + '.')
  return linhas.join('\n')
}

export function mensagemDaFicha(primeiroNomeDoCliente, nomeDoSalao) {
  return 'Olá, ' + primeiroNomeDoCliente + '! Aqui é do ' + nomeDoSalao + '. '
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
  return (
    'Olá, ' +
    primeiroNome(espera.nome) +
    '! Abriu um horário no ' +
    nomeDoSalao +
    ' em ' +
    formatarDiaComData(espera.data) +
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
