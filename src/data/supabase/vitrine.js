import { ehAreaDoSalao, slugDoSalao } from '../../lib/salao.js'
import { supabase } from '../../lib/supabase.js'
import { executar } from './executar.js'
import { quemSouEu } from './salao.js'
import { traduzirVitrine } from './traducoes.js'

const validadeEmMs = 60000
const guardadas = new Map()
const emAndamento = new Map()

function enderecoDaCapa(caminho) {
  return supabase ? supabase.storage.from('galeria').getPublicUrl(caminho).data.publicUrl : null
}

async function slugDaVitrine() {
  if (!ehAreaDoSalao()) return { slug: slugDoSalao() }
  try {
    const eu = await quemSouEu()
    return { slug: eu.slug || null }
  } catch (falha) {
    return { erro: falha && falha.codigo ? falha.codigo : 'erro_inesperado' }
  }
}

async function pedirAoBanco(slug) {
  const resultado = await executar((cliente) => cliente.rpc('vitrine', { p_slug: slug }))
  if (resultado.erro) return resultado

  const vitrine = traduzirVitrine(resultado.dados, enderecoDaCapa)
  if (!vitrine) return { erro: 'erro_inesperado' }
  guardadas.set(slug, { vitrine, em: Date.now() })
  return { dados: vitrine }
}

export async function buscarVitrineDoSalao(slug) {
  if (!slug) return { erro: 'sem_configuracao' }
  const guardada = guardadas.get(slug)
  if (guardada && Date.now() - guardada.em < validadeEmMs) return { dados: guardada.vitrine }
  if (!emAndamento.has(slug)) {
    emAndamento.set(
      slug,
      pedirAoBanco(slug).finally(() => {
        emAndamento.delete(slug)
      }),
    )
  }
  return emAndamento.get(slug)
}

export async function buscarVitrine() {
  const { slug, erro } = await slugDaVitrine()
  if (erro) return { erro }
  return buscarVitrineDoSalao(slug)
}

export function limparCacheDaVitrine() {
  guardadas.clear()
}
