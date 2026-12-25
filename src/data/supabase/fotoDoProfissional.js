import { supabase } from '../../lib/supabase.js'
import { caminhoDaFotoDoProfissional } from '../../utils/fotoDoProfissional.js'
import { novoNomeDeArquivo } from '../../utils/fotos.js'
import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'
import { quemSouEu } from './salao.js'
import { limparCacheDaVitrine } from './vitrine.js'

const bucket = 'galeria'

export function enderecoDaFotoDoProfissional(caminho) {
  if (!supabase || !caminho) return null
  return supabase.storage.from(bucket).getPublicUrl(caminho).data.publicUrl
}

export async function apagarFotoAntiga(caminho) {
  if (!supabase || !caminho) return
  try {
    await supabase.storage.from(bucket).remove([caminho])
  } catch {
    return
  }
}

export async function buscarMinhaFoto() {
  const eu = await quemSouEu()
  const resultado = await executar((c) => c.from('profissionais').select('id, nome, foto_url').eq('id', eu.id).maybeSingle())
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  if (!resultado.dados) throw new ErroDosDados('sem_permissao')
  return resultado.dados
}

async function trocarNoBanco(profissionalId, caminho) {
  const resultado = await executar((c) =>
    c.rpc('salvar_foto_do_profissional', { p_profissional_id: profissionalId, p_caminho: caminho }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  limparCacheDaVitrine()
  const anterior = resultado.dados && typeof resultado.dados.anterior === 'string' ? resultado.dados.anterior : null
  await apagarFotoAntiga(anterior)
  return { caminho }
}

export async function salvarFotoDoProfissional(profissionalId, blob) {
  let eu
  try {
    eu = await quemSouEu()
  } catch (problema) {
    return { erro: problema.codigo || 'erro_inesperado' }
  }
  const caminho = caminhoDaFotoDoProfissional(eu.salao_id, novoNomeDeArquivo(), blob.type)
  if (!caminho) return { erro: 'erro_inesperado' }

  const conteudo = await blob.arrayBuffer()
  const envio = await executar((c) =>
    c.storage.from(bucket).upload(caminho, conteudo, { contentType: blob.type, cacheControl: '3600', upsert: false }),
  )
  if (envio.erro) return { erro: envio.erro }

  const resultado = await trocarNoBanco(profissionalId, caminho)
  if (resultado.erro) await apagarFotoAntiga(caminho)
  return resultado
}

export async function tirarFotoDoProfissional(profissionalId) {
  return trocarNoBanco(profissionalId, null)
}
