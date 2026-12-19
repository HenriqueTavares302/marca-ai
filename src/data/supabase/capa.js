import { supabase } from '../../lib/supabase.js'
import { caminhoDaCapa } from '../../utils/capa.js'
import { novoNomeDeArquivo } from '../../utils/fotos.js'
import { executar } from './executar.js'
import { quemSouEu } from './salao.js'
import { limparCacheDaVitrine } from './vitrine.js'

const bucket = 'galeria'

export function enderecoDaCapa(caminho) {
  if (!supabase || !caminho) return ''
  return supabase.storage.from(bucket).getPublicUrl(caminho).data.publicUrl
}

async function apagarArquivo(caminho) {
  if (!supabase || !caminho) return
  try {
    await supabase.storage.from(bucket).remove([caminho])
  } catch {
    return
  }
}

async function trocarNoBanco(caminho) {
  const resultado = await executar((c) => c.rpc('salvar_foto_da_capa', { p_caminho: caminho }))
  if (resultado.erro) return { erro: resultado.erro }
  limparCacheDaVitrine()
  const anterior = resultado.dados && typeof resultado.dados.anterior === 'string' ? resultado.dados.anterior : null
  await apagarArquivo(anterior)
  return { caminho }
}

export async function salvarFotoDaCapa(blob) {
  let eu
  try {
    eu = await quemSouEu()
  } catch (problema) {
    return { erro: problema.codigo || 'erro_inesperado' }
  }
  const caminho = caminhoDaCapa(eu.salao_id, novoNomeDeArquivo(), blob.type)
  if (!caminho) return { erro: 'erro_inesperado' }

  const conteudo = await blob.arrayBuffer()
  const envio = await executar((c) =>
    c.storage.from(bucket).upload(caminho, conteudo, { contentType: blob.type, cacheControl: '3600', upsert: false }),
  )
  if (envio.erro) return { erro: envio.erro }

  const resultado = await trocarNoBanco(caminho)
  if (resultado.erro) await apagarArquivo(caminho)
  return resultado
}

export async function tirarFotoDaCapa() {
  return trocarNoBanco(null)
}
