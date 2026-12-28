import { apenasDigitosDoCelular, erroDeTelefoneFixo, erroDoCelular, formatarCelular } from './cliente.js'
import { limiteDoNomeCurto, nomeCurtoComprido } from './appsDosSaloes.js'
import { limparEspacos } from './pix.js'

export const erroDeTelefoneFixoDoSalao = 'Esse parece um telefone fixo. Coloque um celular, para os clientes chamarem o salão no WhatsApp.'

export const limiteDoNomeDoSalao = 80
export const limiteDaDescricao = 300
export const limiteDoEndereco = 200
export { limiteDoNomeCurto }

export function avisoDoNomeCurto(texto) {
  return limparEspacos(texto).length >= nomeCurtoComprido ? 'Com 12 letras ou mais, alguns celulares cortam o nome embaixo do ícone.' : null
}

function textoDosMinutos(minutos) {
  if (minutos === 0) return 'Sem prazo'
  if (minutos < 60) return minutos + ' minutos'
  if (minutos % 1440 === 0) return minutos === 1440 ? '1 dia' : minutos / 1440 + ' dias'
  const horas = minutos / 60
  if (Number.isInteger(horas)) return horas === 1 ? '1 hora' : horas + ' horas'
  return Math.floor(horas) + ' h ' + (minutos % 60) + ' min'
}

function montarOpcoes(valores, atual, texto = textoDosMinutos) {
  const lista = atual !== null && !valores.includes(atual) ? [...valores, atual].sort((a, b) => a - b) : valores
  return lista.map((valor) => ({ valor, texto: texto(valor) }))
}

export function opcoesDoIntervalo(atual) {
  return montarOpcoes([10, 15, 20, 30, 45, 60], atual, (minutos) => 'A cada ' + textoDosMinutos(minutos))
}

export function opcoesDaAntecedencia(atual) {
  return montarOpcoes([0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 120, 240, 720, 1440], atual, (minutos) => (minutos === 0 ? 'Sem antecedência (até a hora do horário)' : textoDosMinutos(minutos) + ' antes'))
}

function textoDoPrazo(dias) {
  if (dias === 7) return '1 semana'
  if (dias === 365) return '1 ano'
  if (dias % 30 === 0) return dias === 30 ? '1 mês' : dias / 30 + ' meses'
  return dias + ' dias'
}

export function opcoesDoPrazoParaAgendar(atual) {
  return montarOpcoes([7, 15, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330, 365], atual, textoDoPrazo)
}

export function opcoesDoCancelamento(atual) {
  return montarOpcoes([0, 30, 60, 120, 240, 720, 1440, 2880], atual, (minutos) => (minutos === 0 ? 'Até a hora do horário' : textoDosMinutos(minutos) + ' antes'))
}

const valoresDoLimiteDeAgendamentos = [1, 2, 3, 5, 10]

export const opcoesDoLimiteDeAgendamentos = [
  { valor: 0, texto: 'Sem limite' },
  ...valoresDoLimiteDeAgendamentos.map((valor) => ({ valor, texto: valor === 1 ? '1 horário' : valor + ' horários' })),
]

export function limiteDeAgendamentosValido(valor) {
  return valoresDoLimiteDeAgendamentos.includes(valor) ? valor : null
}

export const faixaPadraoDaAgenda = { desde: 6 * 60, ate: 23 * 60 }

export const opcoesDoConcluirSozinho = [
  { valor: '1h', texto: '1 hora depois do fim' },
  { valor: '3h', texto: '3 horas depois do fim' },
  { valor: 'fim_do_dia', texto: 'No fim do dia (23:59)' },
]

export const concluirSozinhoPadrao = '1h'

export function concluirSozinhoValido(valor) {
  return opcoesDoConcluirSozinho.some((opcao) => opcao.valor === valor) ? valor : null
}

function textoDaHora(minutos) {
  return String(Math.floor(minutos / 60)).padStart(2, '0') + ':' + String(minutos % 60).padStart(2, '0')
}

function horasDeMeiaEmMeiaHora(primeira, ultima) {
  const lista = []
  for (let minutos = primeira; minutos <= ultima; minutos += 30) lista.push({ valor: minutos, texto: textoDaHora(minutos) })
  return lista
}

export function opcoesDoInicioDaAgenda() {
  return horasDeMeiaEmMeiaHora(0, 23 * 60 + 30)
}

export function opcoesDoFimDaAgenda() {
  return horasDeMeiaEmMeiaHora(30, 24 * 60)
}

export function whatsappParaOFormulario(whatsapp) {
  return whatsapp ? formatarCelular(String(whatsapp).replace(/^55/, '')) : ''
}

export function whatsappParaOBanco(texto) {
  return '55' + apenasDigitosDoCelular(texto)
}

export function errosDosDadosDoSalao(dados) {
  const erros = {}
  const nome = limparEspacos(dados.nome)
  if (nome.length < 2 || nome.length > limiteDoNomeDoSalao) erros.nome = 'Escreva o nome do salão, de 2 a ' + limiteDoNomeDoSalao + ' letras.'
  const nomeCurto = limparEspacos(dados.nomeCurto)
  if (nomeCurto.length < 1 || nomeCurto.length > limiteDoNomeCurto) erros.nomeCurto = 'Escreva o nome embaixo do ícone, de 1 a ' + limiteDoNomeCurto + ' letras.'
  if (limparEspacos(dados.descricao).length > limiteDaDescricao) erros.descricao = 'Use até ' + limiteDaDescricao + ' letras.'
  if (limparEspacos(dados.endereco).length > limiteDoEndereco) erros.endereco = 'Use até ' + limiteDoEndereco + ' letras.'
  const erroDoWhatsapp = erroDoCelular(dados.whatsapp)
  if (erroDoWhatsapp === erroDeTelefoneFixo) erros.whatsapp = erroDeTelefoneFixoDoSalao
  else if (erroDoWhatsapp) erros.whatsapp = erroDoWhatsapp.replace('Digite seu celular', 'Digite o WhatsApp do salão')
  if (dados.agendaDesde !== null && dados.agendaAte !== null && dados.agendaAte <= dados.agendaDesde) {
    erros.agendaAte = 'Escolha um horário depois de ' + textoDaHora(dados.agendaDesde) + '.'
  }
  return erros
}

export function dadosParaOBanco(dados) {
  return {
    nome: limparEspacos(dados.nome),
    nome_curto: limparEspacos(dados.nomeCurto),
    descricao: limparEspacos(dados.descricao) || null,
    endereco: limparEspacos(dados.endereco) || null,
    whatsapp: whatsappParaOBanco(dados.whatsapp),
    intervalo_minutos: Number(dados.intervalo),
    antecedencia_minima_minutos: Number(dados.antecedencia),
    cancelamento_minimo_minutos: Number(dados.cancelamento),
    prazo_para_agendar_dias: Number(dados.prazoParaAgendar),
    limite_de_agendamentos_futuros: limiteDeAgendamentosValido(Number(dados.limiteDeAgendamentos)),
    mostrar_avaliacoes: dados.mostrarAvaliacoes === true,
    agenda_desde: dados.agendaDesde === null ? null : textoDaHora(dados.agendaDesde),
    agenda_ate: dados.agendaDesde === null ? null : textoDaHora(dados.agendaAte),
    concluir_sozinho: concluirSozinhoValido(dados.concluirSozinho),
    oferecer_lista_de_espera: dados.listaDeEspera !== false,
  }
}

export function camposQueMudaram(campos, salvos) {
  return Object.fromEntries(Object.entries(campos).filter(([campo, valor]) => !salvos || valor !== salvos[campo]))
}

export function situacaoDosPrimeirosPassos({ whatsapp, servicos, horarios, profissionais }) {
  const passos = [
    { chave: 'dados', feito: Boolean(whatsapp) },
    { chave: 'servicos', feito: servicos > 0 },
    { chave: 'horarios', feito: horarios > 0 },
    { chave: 'equipe', feito: profissionais > 1, opcional: true },
  ]
  const obrigatorios = passos.filter((passo) => !passo.opcional)
  return { passos, terminou: obrigatorios.every((passo) => passo.feito), feitos: obrigatorios.filter((passo) => passo.feito).length, total: obrigatorios.length }
}
