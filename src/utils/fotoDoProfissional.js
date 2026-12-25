import { extensaoDoTipo } from './fotos.js'

const formatoDoNome = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

export const linhaDaPaginaDoSalao = 'A foto aparece para os clientes na página do salão. Você pode tirar quando quiser.'

export function caminhoDaFotoDoProfissional(salaoId, nome, tipo) {
  if (!formatoDoNome.test(String(salaoId || '')) || !formatoDoNome.test(String(nome || ''))) return null
  return salaoId + '/equipe-' + nome + '.' + extensaoDoTipo(tipo)
}

export function iniciaisDoNome(nome) {
  const partes = String(nome || '').trim().split(/\s+/).filter(Boolean)
  if (partes.length === 0) return ''
  const primeira = partes[0].charAt(0)
  const ultima = partes.length > 1 ? partes[partes.length - 1].charAt(0) : ''
  return (primeira + ultima).toUpperCase()
}

export function textoDaSituacaoDaFoto({ temFoto, temPrevia }) {
  if (temPrevia) return 'Prévia: a foto ainda não foi salva.'
  if (temFoto) return 'Esta é a foto que aparece hoje.'
  return 'Sem foto: aparecem as iniciais do nome.'
}

const mensagens = {
  nao_abriu: 'Não conseguimos abrir esta foto. Tente outra.',
  grande_demais: 'Esta foto continua grande demais mesmo reduzida. Tente outra.',
  sem_permissao: 'Você só muda a sua foto. O dono muda a de qualquer um do salão.',
  profissional_inativo: 'Este profissional está desativado. Ative de novo para pôr uma foto.',
  foto_invalida: 'Não conseguimos usar esta foto. Tente de novo.',
  arquivo_nao_encontrado: 'A foto não terminou de subir. Tente de novo.',
  sem_mudanca: 'A foto já estava assim. A tela foi atualizada.',
}

export function mensagemDaFotoDoProfissional(codigo) {
  return mensagens[codigo] || null
}

export function avisoDepoisDaFoto(acao) {
  if (acao === 'tirar') return 'Foto tirada. Agora aparecem as iniciais do nome.'
  return 'Foto salva. Ela já aparece na página do salão.'
}
