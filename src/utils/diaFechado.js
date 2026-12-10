import { semAcento } from './cliente.js'
import { diaDaSemana } from './fuso.js'

const nosDias = ['aos domingos', 'às segundas', 'às terças', 'às quartas', 'às quintas', 'às sextas', 'aos sábados']

export const textoDoDiaCheio = 'Este dia está com a agenda cheia. Chame no WhatsApp para um possível encaixe.'

export const textoEmbaixoDaGrade = 'Não encontrou nenhum horário adequado? Chame no WhatsApp para um possível encaixe.'

export function nosDiasDaSemana(data) {
  return nosDias[diaDaSemana(data)]
}

export const motivosParaOCliente = [
  { valor: 'folga', nome: 'Folga', vitrine: 'O salão não atende neste dia (folga).' },
  { valor: 'ferias', nome: 'Férias', vitrine: 'O salão não atende neste dia (férias).' },
  { valor: 'feriado', nome: 'Feriado', vitrine: 'Fechado neste dia (feriado).' },
  { valor: 'compromisso', nome: 'Compromisso', vitrine: 'O profissional não está atendendo neste dia.' },
  { valor: 'curso', nome: 'Curso', vitrine: 'O profissional não está atendendo neste dia.' },
  { valor: 'outro', nome: 'Outro', vitrine: 'Fechado neste dia.' },
]

export function mensagemDoDiaFechado(motivo, data, nomeDoProfissional = null) {
  const daLista = motivosParaOCliente.find((item) => item.valor === motivo)
  if (daLista) return daLista.vitrine
  if (motivo === 'sem_expediente') return 'O salão não abre ' + nosDiasDaSemana(data) + '.'
  if (motivo === 'profissional_sem_expediente') {
    return nomeDoProfissional
      ? nomeDoProfissional + ' não atende ' + nosDiasDaSemana(data) + '.'
      : 'Nenhum profissional que faz esses serviços atende ' + nosDiasDaSemana(data) + '.'
  }
  return 'Fechado neste dia.'
}

export function mensagemDoProfissionalAusente(motivo, data, nomeDoProfissional) {
  if (motivo === 'profissional_sem_expediente') return nomeDoProfissional + ' não atende ' + nosDiasDaSemana(data) + '.'
  return nomeDoProfissional + ' não atende neste dia.'
}

export function motivoParaOClienteDoTexto(texto) {
  const limpo = semAcento(String(texto || '').trim())
  const achado = motivosParaOCliente.find((motivo) => motivo.valor === limpo)
  return achado ? achado.valor : 'outro'
}

export function nomeDoMotivoParaOCliente(valor) {
  if (valor === 'ocupado') return 'horário ocupado'
  const achado = motivosParaOCliente.find((motivo) => motivo.valor === valor)
  return achado ? achado.nome : 'Outro'
}
