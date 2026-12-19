import { extensaoDoTipo } from './fotos.js'

const formatoDoNome = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

export function caminhoDaCapa(salaoId, nome, tipo) {
  if (!formatoDoNome.test(String(salaoId || '')) || !formatoDoNome.test(String(nome || ''))) return null
  return salaoId + '/capa-' + nome + '.' + extensaoDoTipo(tipo)
}

export function textoDaSituacaoDaCapa({ temFoto, temPrevia }) {
  if (temPrevia) return 'Prévia: a foto ainda não foi salva.'
  if (temFoto) return 'A vitrine mostra esta foto, escurecida para o nome continuar fácil de ler.'
  return 'Sem foto: a vitrine mostra a capa verde.'
}

const mensagens = {
  nao_abriu: 'Não conseguimos abrir esta foto. Tente outra.',
  grande_demais: 'Esta foto continua grande demais mesmo reduzida. Tente outra.',
  sem_permissao: 'Só o dono muda a foto da capa.',
  foto_invalida: 'Não conseguimos usar esta foto. Tente de novo.',
  arquivo_nao_encontrado: 'A foto não terminou de subir. Tente de novo.',
  sem_mudanca: 'A capa já estava assim. A tela foi atualizada.',
}

export function mensagemDaCapa(codigo) {
  return mensagens[codigo] || null
}

export function avisoDepoisDaCapa(acao) {
  if (acao === 'tirar') return 'Foto tirada. A vitrine voltou para a capa verde.'
  return 'Foto da capa salva. A vitrine já mostra a foto nova.'
}
