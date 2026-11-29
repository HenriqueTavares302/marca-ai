import { supabase } from '../../lib/supabase.js'
import { slugDoSalao } from '../../lib/salao.js'
import { extensaoDoTipo, novoNomeDeArquivo } from '../../utils/fotos.js'
import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'
import { colunasDoAgendamento, quemSouEu } from './salao.js'

const bucket = 'galeria'
const colunasDaFoto =
  'id, caminho, caminho_miniatura, largura, altura, legenda, servico_id, profissional_id, enviado_por, agendamento_id, escondida, criado_em'

export function enderecoDaFoto(caminho) {
  if (!supabase || !caminho) return ''
  return supabase.storage.from(bucket).getPublicUrl(caminho).data.publicUrl
}

function comEnderecos(foto) {
  return { ...foto, url: enderecoDaFoto(foto.caminho), urlMiniatura: enderecoDaFoto(foto.caminho_miniatura) }
}

async function ler(pedido) {
  const resultado = await executar(pedido)
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados
}

export async function listarGaleriaDaVitrine() {
  const slug = slugDoSalao()
  if (!slug) throw new ErroDosDados('sem_configuracao')
  const fotos = await ler((c) => c.rpc('galeria_da_vitrine', { p_slug: slug }))
  return Array.isArray(fotos) ? fotos.map(comEnderecos) : []
}

export async function listarGaleriaDoSalao() {
  const fotos = await ler((c) =>
    c.from('fotos_da_galeria').select(colunasDaFoto).order('criado_em', { ascending: false }).order('id', { ascending: false }),
  )
  return fotos.map(comEnderecos)
}

export async function buscarAtendimentoDaFoto(id) {
  return ler((c) => c.from('agendamentos').select(colunasDoAgendamento).eq('id', id).maybeSingle())
}

async function apagarArquivos(caminhos) {
  if (!supabase || caminhos.length === 0) return
  try {
    await supabase.storage.from(bucket).remove(caminhos)
  } catch {
    return
  }
}

async function subir(caminho, blob) {
  const conteudo = await blob.arrayBuffer()
  return executar((c) =>
    c.storage.from(bucket).upload(caminho, conteudo, { contentType: blob.type, cacheControl: '3600', upsert: false }),
  )
}

export async function enviarFotoDaGaleria(foto, dados) {
  let eu
  try {
    eu = await quemSouEu()
  } catch (problema) {
    return { erro: problema.codigo || 'erro_inesperado' }
  }
  const nome = novoNomeDeArquivo()
  const caminho = eu.salao_id + '/' + nome + '.' + extensaoDoTipo(foto.grande.type)
  const caminhoMiniatura = eu.salao_id + '/' + nome + '-mini.' + extensaoDoTipo(foto.miniatura.type)

  const grande = await subir(caminho, foto.grande)
  if (grande.erro) return { erro: grande.erro }
  const miniatura = await subir(caminhoMiniatura, foto.miniatura)
  if (miniatura.erro) {
    await apagarArquivos([caminho])
    return { erro: miniatura.erro }
  }

  const resultado = await executar((c) =>
    c.rpc('registrar_foto_da_galeria', {
      p_dados: {
        caminho,
        caminho_miniatura: caminhoMiniatura,
        largura: foto.largura,
        altura: foto.altura,
        legenda: dados.legenda || null,
        servico_id: dados.servicoId || null,
        profissional_id: dados.profissionalId || null,
        agendamento_id: dados.agendamentoId || null,
        autorizada: dados.autorizada === true,
      },
    }),
  )
  if (resultado.erro) {
    await apagarArquivos([caminho, caminhoMiniatura])
    return { erro: resultado.erro }
  }
  return { foto: comEnderecos(resultado.dados) }
}

export async function apagarFotoDaGaleria(id) {
  const resultado = await executar((c) => c.rpc('apagar_foto_da_galeria', { p_id: id }))
  if (resultado.erro) return { erro: resultado.erro }
  await apagarArquivos(Array.isArray(resultado.dados) ? resultado.dados : [])
  return { apagada: true }
}

export async function esconderFotoDaGaleria(id, escondida) {
  const resultado = await executar((c) => c.rpc('esconder_foto_da_galeria', { p_id: id, p_escondida: escondida }))
  if (resultado.erro) return { erro: resultado.erro }
  return { escondida: resultado.dados }
}
