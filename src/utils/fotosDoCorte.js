import { extensaoDoTipo } from './fotos.js'

const formatoDoNome = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

export const limiteDeFotosDoCorte = 5
export const linhaDoPrazo = 'As fotos ficam guardadas por 1 ano.'
export const avisoDoLimite = 'Este atendimento já tem as 5 fotos. Para colocar outra, tire uma.'

export function caminhosDaFotoDoCorte(salaoId, nome, tipo, tipoDaMiniatura) {
  if (!formatoDoNome.test(String(salaoId || '')) || !formatoDoNome.test(String(nome || ''))) return null
  const base = salaoId + '/equipe-' + nome
  return { grande: base + '.' + extensaoDoTipo(tipo), miniatura: base + '-mini.' + extensaoDoTipo(tipoDaMiniatura) }
}

export function mexeNasFotosDoCorte(agendamento, { papel, profissionalId }) {
  return papel === 'dono' || (Boolean(profissionalId) && agendamento.profissional_id === profissionalId)
}

export function recebeFotoDoCorte(agendamento, { papel, profissionalId, agora }) {
  if (agendamento.cliente && agendamento.cliente.removido_em) return false
  if (!mexeNasFotosDoCorte(agendamento, { papel, profissionalId })) return false
  if (agendamento.status !== 'agendado' && agendamento.status !== 'concluido') return false
  return new Date(agendamento.inicio).getTime() <= agora
}

export function chegouNoLimite(fotos) {
  return fotos.filter((foto) => foto.origem === 'equipe').length >= limiteDeFotosDoCorte
}

export function textoDasOutras(total) {
  return total > 1 ? '+' + (total - 1) : ''
}

export function textoDaQuantidade(total) {
  return total === 1 ? '1 foto' : total + ' fotos'
}

export function descricaoDaFotoDoCorte(posicao, total) {
  return 'Foto do corte, ' + (posicao + 1) + ' de ' + total
}

export function primeirasPorAtendimento(fotos) {
  const porAtendimento = new Map()
  for (const foto of fotos) {
    const atual = porAtendimento.get(foto.agendamento_id)
    if (atual) atual.total += 1
    else porAtendimento.set(foto.agendamento_id, { agendamento_id: foto.agendamento_id, total: 1, primeira: foto })
  }
  return [...porAtendimento.values()]
}

const mensagens = {
  nao_abriu: 'Não conseguimos abrir esta foto. Tente outra.',
  grande_demais: 'Esta foto continua grande demais mesmo reduzida. Tente outra.',
  fotos_demais: avisoDoLimite,
  sem_permissao: 'Você só mexe nas fotos dos seus atendimentos. O dono mexe nas de qualquer um.',
  ainda_nao_comecou: 'O atendimento ainda não começou. Coloque a foto depois do horário.',
  atendimento_cancelado: 'Este atendimento foi cancelado ou marcado como falta.',
  atendimento_mudou: 'Este atendimento acabou de mudar. Abra de novo e tente outra vez.',
  cliente_nao_encontrado: 'Os dados deste cliente foram removidos. Não dá para guardar fotos.',
  nao_encontrado: 'Não encontramos mais. A tela foi atualizada.',
  foto_invalida: 'Não conseguimos usar esta foto. Tente de novo.',
  arquivo_nao_encontrado: 'A foto não terminou de subir. Tente de novo.',
}

export function mensagemDasFotosDoCorte(codigo) {
  return mensagens[codigo] || null
}
