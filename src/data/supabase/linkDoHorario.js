import { executar } from './executar.js'
import { guardarNaConta } from './contaDoCliente.js'
import { guardarMeuCodigo } from './meusCodigos.js'
import { chamarVitrineProtegida } from './vitrineProtegida.js'

const chaveDoLink = 'marca-ai:link-do-horario'
const formato = /^[0-9a-f]{64}$/

export function tokenDoLinkValido(token) {
  return formato.test(String(token || ''))
}

export function guardarLinkDoHorario(slug, token) {
  try {
    sessionStorage.setItem(chaveDoLink, JSON.stringify({ slug, token }))
  } catch {
    return
  }
}

export function lerLinkDoHorario(slug) {
  try {
    const salvo = JSON.parse(sessionStorage.getItem(chaveDoLink))
    return salvo && salvo.slug === slug && tokenDoLinkValido(salvo.token) ? salvo.token : null
  } catch {
    return null
  }
}

export function esquecerLinkDoHorario() {
  try {
    sessionStorage.removeItem(chaveDoLink)
  } catch {
    return
  }
}

export async function gerarLinkDoHorario(agendamentoId) {
  const resultado = await executar((c) => c.rpc('gerar_link_do_horario', { p_agendamento_id: agendamentoId }))
  if (resultado.erro) return { erro: resultado.erro }
  return tokenDoLinkValido(resultado.dados) ? { token: resultado.dados } : { erro: 'erro_inesperado' }
}

export async function buscarSituacaoDoLink(agendamentoId) {
  const resultado = await executar((c) => c.rpc('situacao_do_link', { p_agendamento_id: agendamentoId }))
  if (resultado.erro) return { erro: resultado.erro }
  return { situacao: resultado.dados || null }
}

export async function usarLinkDoHorario(slug, token, verificacao) {
  if (!tokenDoLinkValido(token)) return { erro: 'link_invalido' }
  const resultado = await chamarVitrineProtegida({ acao: 'usar_link', token: verificacao || '', dados: { slug, token } })
  if (resultado.erro) return { erro: resultado.erro }
  const lista = resultado.dados && Array.isArray(resultado.dados.agendamentos) ? resultado.dados.agendamentos : []
  const validos = lista.filter((item) => item && Number.isInteger(item.id) && tokenDoLinkValido(item.codigo))
  if (validos.length === 0) return { erro: 'link_invalido' }
  for (const item of validos) guardarMeuCodigo(item.id, item.codigo)
  const naConta = await guardarNaConta(validos.map((item) => item.codigo)).catch(() => false)
  return {
    agendamentos: validos.map((item) => {
      const copia = { ...item }
      delete copia.codigo
      return copia
    }),
    naConta,
  }
}
