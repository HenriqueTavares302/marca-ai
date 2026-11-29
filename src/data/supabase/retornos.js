import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'

export async function listarRetornos() {
  const resultado = await executar((c) => c.rpc('retornos_para_avisar'))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return Array.isArray(resultado.dados) ? resultado.dados : []
}

export async function buscarRetornoDoCliente(clienteId) {
  const resultado = await executar((c) => c.rpc('retorno_do_cliente', { p_cliente_id: clienteId }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados || null
}

export async function marcarRetornoAvisado(agendamentoId) {
  const resultado = await executar((c) => c.rpc('marcar_retorno_avisado', { p_agendamento_id: agendamentoId }))
  if (resultado.erro) return { erro: resultado.erro }
  return { marcado: true }
}

export async function mudarLembreteDeRetorno(clienteId, ligado) {
  const resultado = await executar((c) => c.rpc('lembrete_de_retorno', { p_cliente_id: clienteId, p_ligado: ligado }))
  if (resultado.erro) return { erro: resultado.erro }
  return { ligado: resultado.dados === true }
}
