import { apenasDigitosDoCelular, erroDoCelular, erroDoNome } from './cliente.js'
import { partesEmSaoPaulo } from './fuso.js'
import { erroDoEmail } from './sessao.js'

export const papeisDaEquipe = [
  { valor: 'profissional', titulo: 'Profissional', explicacao: 'Vê a própria agenda e os clientes que atendeu.' },
  { valor: 'dono', titulo: 'Dono', explicacao: 'Vê e muda tudo no salão, inclusive a equipe.' },
]

export function limparNome(texto) {
  return String(texto || '').trim().replace(/\s+/g, ' ')
}

export function nomeDoPapel(papel) {
  return papel === 'dono' ? 'Dono' : 'Profissional'
}

export function situacaoNaEquipe(profissional) {
  if (!profissional.ativo) return 'desativado'
  if (profissional.acesso === 'ativo') return 'ativo'
  if (profissional.acesso === 'convite') return 'convite'
  return 'sem_acesso'
}

export function textoDaSituacao(profissional) {
  const situacao = situacaoNaEquipe(profissional)
  if (situacao === 'desativado') return 'Desativado'
  if (situacao === 'ativo') return 'Entra no app'
  if (situacao === 'convite') {
    if (!profissional.convidado_em) return 'Convite enviado'
    const [, mes, dia] = partesEmSaoPaulo(profissional.convidado_em).data.split('-')
    return 'Convite enviado em ' + dia + '/' + mes
  }
  return 'Ainda sem acesso ao app'
}

export function ordenarEquipe(lista) {
  return [...lista].sort((a, b) => {
    if (a.ativo !== b.ativo) return a.ativo ? -1 : 1
    return a.nome.localeCompare(b.nome, 'pt-BR') || a.id - b.id
  })
}

export function errosDoProfissional(dados, telefoneAtual = '') {
  const erros = {}
  const erroNome = erroDoNome(dados.nome)
  if (erroNome) erros.nome = erroNome === 'Digite seu nome.' ? 'Digite o nome do profissional.' : erroNome
  else if (limparNome(dados.nome).length > 80) erros.nome = 'O nome pode ter até 80 letras.'
  const digitos = apenasDigitosDoCelular(dados.celular)
  if (digitos && digitos !== (telefoneAtual || '')) {
    const erroCelular = erroDoCelular(dados.celular)
    if (erroCelular) erros.celular = erroCelular
  }
  if (!papeisDaEquipe.some((papel) => papel.valor === dados.papel)) erros.papel = 'Escolha o papel.'
  return erros
}

export function erroDoEmailDoConvite(texto) {
  const erro = erroDoEmail(texto)
  if (erro === 'Digite seu e-mail.') return 'Digite o e-mail do profissional.'
  return erro
}

const mensagensDaEquipe = {
  convites_demais: 'Limite de convites de hoje: até 3 por profissional e 10 no salão. Tente de novo amanhã.',
  email_com_conta:
    'Este e-mail já tem uma conta no app, talvez de cliente. Peça para a pessoa apagar a conta em Meus agendamentos ou use outro e-mail.',
  email_da_equipe: 'Este e-mail já tem acesso ao salão.',
  email_invalido: 'Confira o e-mail: ele precisa ter @ e um domínio, como nome@exemplo.com.',
  envios_demais: 'O salão chegou ao limite de e-mails desta hora. Tente de novo mais tarde.',
  falha_no_envio: 'Não conseguimos enviar o convite. Tente de novo.',
  ja_tem_acesso: 'Este profissional já entra no app.',
  nao_encontrado: 'Profissional não encontrado.',
  profissional_desativado: 'Ative o profissional antes de convidar.',
  sem_convite: 'Este profissional não tem convite para cancelar.',
  ultimo_dono: 'O salão precisa de pelo menos um dono ativo.',
}

export const errosDoEmailDoConvite = ['email_com_conta', 'email_da_equipe', 'email_invalido']

export function mensagemDoErroDaEquipe(codigo, mensagemPadrao) {
  return mensagensDaEquipe[codigo] || mensagemPadrao(codigo)
}
