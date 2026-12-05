import { mediaDasAvaliacoes } from '../../utils/avaliacao.js'
import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'
import { codigosProntos } from './contaDoCliente.js'
import { lerMeusCodigos } from './meusCodigos.js'

const chaveDoLink = 'marca-ai:link-de-avaliacao'
const formatoDoToken = /^[0-9a-f]{64}$/

export function tokenValido(token) {
  return formatoDoToken.test(String(token || ''))
}

export function guardarTokenDoLink(token) {
  try {
    sessionStorage.setItem(chaveDoLink, token)
  } catch {
    return
  }
}

export function lerTokenDoLink() {
  try {
    const token = sessionStorage.getItem(chaveDoLink)
    return tokenValido(token) ? token : null
  } catch {
    return null
  }
}

export function esquecerTokenDoLink() {
  try {
    sessionStorage.removeItem(chaveDoLink)
  } catch {
    return
  }
}

export async function listarMinhasAvaliacoes() {
  await codigosProntos()
  const codigos = lerMeusCodigos()
  if (codigos.length === 0) return []
  const resultado = await executar((c) => c.rpc('minhas_avaliacoes', { p_codigos: codigos.map((item) => item.codigo) }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return Array.isArray(resultado.dados) ? resultado.dados : []
}

export async function avaliarAtendimento(id, nota, comentario) {
  await codigosProntos()
  const guardado = lerMeusCodigos().find((item) => item.id === id)
  if (!guardado) return { erro: 'nao_encontrado' }
  const resultado = await executar((c) =>
    c.rpc('avaliar_atendimento', { p_agendamento_id: id, p_codigo: guardado.codigo, p_nota: nota, p_comentario: comentario }),
  )
  return resultado.erro ? { erro: resultado.erro } : { avaliacao: resultado.dados }
}

export async function buscarAtendimentoDoLink(token) {
  if (!tokenValido(token)) throw new ErroDosDados('link_invalido')
  const resultado = await executar((c) => c.rpc('atendimento_do_link', { p_token: token }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados
}

export async function avaliarPeloLink(token, nota, comentario) {
  if (!tokenValido(token)) return { erro: 'link_invalido' }
  const resultado = await executar((c) => c.rpc('avaliar_pelo_link', { p_token: token, p_nota: nota, p_comentario: comentario }))
  return resultado.erro ? { erro: resultado.erro } : { avaliacao: resultado.dados }
}

export async function pedirAvaliacao(agendamentoId) {
  const resultado = await executar((c) => c.rpc('pedir_avaliacao', { p_agendamento_id: agendamentoId }))
  if (resultado.erro) return { erro: resultado.erro }
  return tokenValido(resultado.dados) ? { token: resultado.dados } : { erro: 'erro_inesperado' }
}

export async function buscarAvaliacoesParaAVitrine() {
  const resultado = await executar((c) => c.rpc('avaliacoes_para_a_vitrine'))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  const contagem = mediaDasAvaliacoes(resultado.dados)
  const minimo = Number(resultado.dados && resultado.dados.minimo)
  if (!contagem || !Number.isInteger(minimo) || minimo < 1) throw new ErroDosDados('erro_inesperado')
  return { ...contagem, minimo }
}

export async function buscarAvaliacaoDoAtendimento(agendamentoId) {
  const resultado = await executar((c) =>
    c.from('avaliacoes').select('agendamento_id, nota, comentario, atualizado_em').eq('agendamento_id', agendamentoId).maybeSingle(),
  )
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados || null
}
