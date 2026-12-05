export const notas = [
  { valor: 5, nome: 'Ótimo' },
  { valor: 4, nome: 'Muito bom' },
  { valor: 3, nome: 'Bom' },
  { valor: 2, nome: 'Regular' },
  { valor: 1, nome: 'Ruim' },
]
export const limiteDoComentario = 300
export const diasParaAvaliar = 30

const umDia = 24 * 60 * 60 * 1000

export function nomeDaNota(valor) {
  const nota = notas.find((item) => item.valor === valor)
  return nota ? nota.nome : ''
}

export function podeSerAvaliado(agendamento, agora = Date.now()) {
  const fim = new Date(agendamento.fim).getTime()
  const atendido = agendamento.status === 'concluido' || (agendamento.status === 'agendado' && fim <= agora)
  return atendido && agora <= fim + diasParaAvaliar * umDia
}

export function ultimoDiaParaAvaliar(agendamento) {
  return new Date(new Date(agendamento.fim).getTime() + diasParaAvaliar * umDia).toISOString()
}

export function textoDaMedia(media) {
  return media.toFixed(1).replace('.', ',')
}

export function mediaDasAvaliacoes(dados) {
  if (!dados || typeof dados !== 'object') return null
  const total = Number(dados.total)
  const soma = Number(dados.soma)
  if (!Number.isInteger(total) || !Number.isInteger(soma) || total < 0 || soma < total || soma > total * 5) return null
  return { total, media: total > 0 ? soma / total : 0 }
}

export function textoDoTotalDeAvaliacoes(total) {
  return total + ' ' + (total === 1 ? 'avaliação' : 'avaliações')
}

export function resumirAvaliacoes(avaliacoes) {
  const total = avaliacoes.length
  const soma = avaliacoes.reduce((acumulado, avaliacao) => acumulado + avaliacao.nota, 0)
  return {
    total,
    media: total > 0 ? soma / total : 0,
    porNota: notas.map((nota) => ({
      ...nota,
      quantidade: avaliacoes.filter((avaliacao) => avaliacao.nota === nota.valor).length,
    })),
  }
}

const errosDaAvaliacao = {
  fora_do_prazo: 'O prazo para avaliar este atendimento terminou.',
  nao_atendido: 'Só dá para avaliar um atendimento que já aconteceu.',
  avaliacao_invalida: 'Escolha uma nota de 1 a 5 e use no máximo 300 letras no comentário.',
  ja_avaliado: 'Este atendimento já foi avaliado. Obrigado!',
  link_invalido: 'Este link de avaliação não vale mais.',
  link_vencido: 'O prazo para avaliar este atendimento terminou.',
  pedidos_demais: 'Este atendimento já tem 5 links de avaliação. Use um dos que já foram enviados.',
  nao_encontrado: 'Não encontramos este atendimento.',
}

export function mensagemDoErroDaAvaliacao(codigo) {
  return errosDaAvaliacao[codigo] || 'Não conseguimos enviar. Tente de novo.'
}
