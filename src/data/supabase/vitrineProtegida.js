import { supabase } from '../../lib/supabase.js'
import { traduzirErro } from './erros.js'

export async function chamarVitrineProtegida(corpo) {
  if (!supabase) return { erro: 'sem_configuracao' }
  try {
    const { data, error } = await supabase.functions.invoke('agendar', { body: corpo })
    if (!error) return { dados: data }
    const resposta = error.context
    if (resposta && typeof resposta.json === 'function') {
      const conteudo = await resposta.json().catch(() => null)
      if (conteudo && typeof conteudo.erro === 'string') return { erro: conteudo.erro }
      return { erro: traduzirErro({ status: resposta.status }) }
    }
    const codigo = traduzirErro(error)
    return { erro: codigo === 'sem_internet' ? codigo : 'servidor_indisponivel' }
  } catch (problema) {
    return { erro: traduzirErro(problema) }
  }
}
