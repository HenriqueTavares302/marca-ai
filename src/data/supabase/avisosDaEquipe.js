import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'

export async function buscarAvisosDaEquipe(endpoint) {
  const resultado = await executar((c) => c.rpc('avisos_da_equipe_do_aparelho', { p_endpoint: endpoint || null }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  const dados = resultado.dados || {}
  return {
    ligado: dados.ligado === true,
    aparelhos: Number.isInteger(dados.aparelhos) ? dados.aparelhos : 0,
    avisarDonoDeTodos: typeof dados.avisar_dono_de_todos === 'boolean' ? dados.avisar_dono_de_todos : null,
  }
}

export async function ligarAvisosDaEquipe(inscricao) {
  const resultado = await executar((c) =>
    c.rpc('ligar_avisos_da_equipe', { p_endpoint: inscricao.endpoint, p_p256dh: inscricao.p256dh, p_auth: inscricao.auth }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { ligado: true }
}

export async function desligarAvisosDaEquipe(endpoint) {
  const resultado = await executar((c) => c.rpc('desligar_avisos_da_equipe', { p_endpoint: endpoint }))
  if (resultado.erro) return { erro: resultado.erro }
  return { ligado: false }
}

export async function salvarAvisosDeTodos(ligado) {
  const salao = await executar((c) => c.from('salao').select('id').single())
  if (salao.erro) return { erro: salao.erro }
  const resultado = await executar((c) =>
    c.from('salao').update({ avisar_dono_de_todos: ligado === true }).eq('id', salao.dados.id).select('avisar_dono_de_todos'),
  )
  if (resultado.erro) return { erro: resultado.erro }
  if (!resultado.dados || resultado.dados.length === 0) return { erro: 'sem_permissao' }
  return { ligado: resultado.dados[0].avisar_dono_de_todos === true }
}
