import { supabase } from '../../lib/supabase.js'
import { apenasDigitosDoCelular } from '../../utils/cliente.js'
import { errosDoProfissional, limparNome, ordenarEquipe } from '../../utils/equipe.js'
import { sair } from '../../utils/sessao.js'
import { ErroDosDados, traduzirErro } from './erros.js'
import { executar } from './executar.js'
import { apagarFotoAntiga, enderecoDaFotoDoProfissional } from './fotoDoProfissional.js'
import { quemSouEu } from './salao.js'
import { limparCacheDaVitrine } from './vitrine.js'

export async function listarEquipe() {
  const resultado = await executar((c) => c.rpc('equipe_do_salao'))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  const lista = Array.isArray(resultado.dados) ? resultado.dados : []
  return ordenarEquipe(lista.map((profissional) => ({ ...profissional, fotoUrl: enderecoDaFotoDoProfissional(profissional.foto_url) })))
}

export async function salvarProfissional(dados) {
  const erros = errosDoProfissional(dados, dados.telefoneAtual)
  if (Object.keys(erros).length > 0) return { erro: 'invalido', erros }

  const eu = await quemSouEu()
  const campos = {
    nome: limparNome(dados.nome),
    telefone: apenasDigitosDoCelular(dados.celular) || null,
  }
  if (dados.id !== eu.id) {
    campos.papel = dados.papel
    campos.ativo = Boolean(dados.ativo)
  }
  const resultado = await executar((c) =>
    dados.id
      ? c.from('profissionais').update(campos).eq('id', dados.id).select('id').single()
      : c.from('profissionais').insert({ ...campos, salao_id: eu.salao_id }).select('id').single(),
  )
  if (resultado.erro) return { erro: resultado.erro }
  limparCacheDaVitrine()
  if (campos.ativo === false && dados.fotoAtual) await apagarFotoAntiga(dados.fotoAtual)
  return { profissional: resultado.dados }
}

async function chamarConvite(corpo) {
  if (!supabase) return { erro: 'sem_configuracao' }
  try {
    const { data, error } = await supabase.functions.invoke('convidar', { body: corpo })
    if (!error) return { dados: data }
    const resposta = error.context
    if (resposta && typeof resposta.json === 'function') {
      if (resposta.status === 401) {
        await sair()
        return { erro: 'sessao_vencida' }
      }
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

export async function convidarProfissional(id, email) {
  return chamarConvite({ acao: 'convidar', profissional_id: id, email: String(email || '').trim() })
}

export async function cancelarConvite(id) {
  return chamarConvite({ acao: 'cancelar', profissional_id: id })
}
