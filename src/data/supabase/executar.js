import { supabase } from '../../lib/supabase.js'
import { sair } from '../../utils/sessao.js'
import { traduzirErro } from './erros.js'

export async function executar(pedido) {
  if (!supabase) return { erro: 'sem_configuracao' }
  try {
    const resposta = await pedido(supabase)
    if (resposta.error) {
      const erro = traduzirErro(resposta)
      if (erro === 'sessao_vencida') await sair()
      return { erro }
    }
    return { dados: resposta.data }
  } catch (problema) {
    return { erro: traduzirErro(problema) }
  }
}

export const linhasPorPagina = 1000

export async function executarTodas(pedido) {
  const linhas = []
  let pagina = []
  do {
    const inicio = linhas.length
    const resultado = await executar((cliente) => pedido(cliente).range(inicio, inicio + linhasPorPagina - 1))
    if (resultado.erro) return resultado
    pagina = Array.isArray(resultado.dados) ? resultado.dados : []
    linhas.push(...pagina)
  } while (pagina.length === linhasPorPagina)
  return { dados: linhas }
}
