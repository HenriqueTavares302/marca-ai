import { partesEmSaoPaulo } from './fuso.js'

export const avisoDentroDoWhatsapp = 'Abriu dentro do WhatsApp? Toque em ⋯ e em Abrir no navegador.'

export const passosParaAbrirNoNavegador = [
  'No iPhone: toque em ⋯ ou no ícone da bússola, no canto da tela, e escolha Abrir no Safari.',
  'No Android: toque em ⋮, no canto de cima, e escolha Abrir no Chrome (ou no seu navegador).',
  'Depois, toque em Ver meu horário no navegador.',
]

const mensagens = {
  link_usado: 'Este link já foi usado. Fale com o salão.',
  link_invalido: 'Este link não vale mais. Fale com o salão.',
  muitos_pedidos: 'Muitas tentativas. Tente de novo mais tarde.',
  verificacao_falhou: 'Não conseguimos confirmar que você não é um robô. Tente de novo.',
  verificacao_indisponivel: 'A verificação contra robôs não respondeu. Tente de novo em instantes.',
  sem_internet: 'Sem internet. Confira a conexão e tente de novo.',
}

const pedemOSalao = ['link_usado', 'link_invalido', 'muitos_pedidos']

export function mensagemDoLinkDoHorario(codigo) {
  return mensagens[codigo] || 'Não conseguimos abrir o link agora. Tente de novo.'
}

export function linkPedeOSalao(codigo) {
  return pedemOSalao.includes(codigo)
}

function diaMesEHora(instante) {
  if (typeof instante !== 'string' || instante === '') return null
  const momento = new Date(instante)
  if (Number.isNaN(momento.getTime())) return null
  const partes = partesEmSaoPaulo(momento)
  const [, mes, dia] = partes.data.split('-')
  return dia + '/' + mes + ' às ' + partes.hora
}

export function textoDaSituacaoDoLink(situacao, agora = Date.now()) {
  if (!situacao || !diaMesEHora(situacao.criado_em)) return 'Link do horário: ainda não enviado'
  const usado = diaMesEHora(situacao.usado_em)
  if (usado) {
    const usos = Number(situacao.usos) || 1
    return 'Link do horário: usado em ' + usado + (usos > 1 ? ' (aberto ' + usos + ' vezes)' : '')
  }
  if (new Date(situacao.vence_em).getTime() <= agora) return 'Link do horário: venceu sem ser usado'
  return 'Link do horário: criado em ' + diaMesEHora(situacao.criado_em) + ', ainda não usado'
}

export function horarioRecebeLink(agendamento) {
  return Boolean(agendamento) && agendamento.origem !== 'app'
}
