import { supabase } from '../../lib/supabase.js'
import { novoNomeDeArquivo } from '../../utils/fotos.js'
import { caminhosDaFotoDoCorte, primeirasPorAtendimento } from '../../utils/fotosDoCorte.js'
import { codigosProntos } from './contaDoCliente.js'
import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'
import { lerMeusCodigos } from './meusCodigos.js'
import { quemSouEu } from './salao.js'

const bucket = 'cortes'
const validadeDoLink = 300
const codigosPorPedido = 100
const colunasDaFoto = 'id, agendamento_id, origem, vaga, caminho, caminho_miniatura, largura, altura'

async function ler(pedido) {
  const resultado = await executar(pedido)
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return Array.isArray(resultado.dados) ? resultado.dados : []
}

function lerRegistros(ids) {
  return ler((c) =>
    c.from('fotos_do_corte').select(colunasDaFoto).in('agendamento_id', ids).order('criado_em').order('id'),
  )
}

async function assinar(caminhos) {
  if (caminhos.length === 0) return new Map()
  const lista = await ler((c) => c.storage.from(bucket).createSignedUrls(caminhos, validadeDoLink))
  return new Map(lista.filter((item) => !item.error && item.signedUrl).map((item) => [item.path, item.signedUrl]))
}

export async function listarFotosDoCorte(agendamentoId) {
  const fotos = await lerRegistros([agendamentoId])
  const links = await assinar(fotos.flatMap((foto) => [foto.caminho, foto.caminho_miniatura]))
  return fotos.map((foto) => ({
    ...foto,
    url: links.get(foto.caminho) || '',
    urlMiniatura: links.get(foto.caminho_miniatura) || '',
  }))
}

export async function listarAtendimentosComFoto(ids) {
  if (ids.length === 0) return []
  const grupos = primeirasPorAtendimento(await lerRegistros(ids))
  const links = await assinar(grupos.map((grupo) => grupo.primeira.caminho_miniatura))
  return grupos.map((grupo) => ({
    agendamento_id: grupo.agendamento_id,
    total: grupo.total,
    urlMiniatura: links.get(grupo.primeira.caminho_miniatura) || '',
  }))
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
    c.storage.from(bucket).upload(caminho, conteudo, {
      contentType: blob.type,
      cacheControl: String(validadeDoLink),
      upsert: false,
    }),
  )
}

export async function adicionarFotoDoCorte(agendamentoId, foto) {
  let eu
  try {
    eu = await quemSouEu()
  } catch (problema) {
    return { erro: problema.codigo || 'erro_inesperado' }
  }
  const caminhos = caminhosDaFotoDoCorte(eu.salao_id, novoNomeDeArquivo(), foto.grande.type, foto.miniatura.type)
  if (!caminhos) return { erro: 'erro_inesperado' }

  const grande = await subir(caminhos.grande, foto.grande)
  if (grande.erro) return { erro: grande.erro }
  const miniatura = await subir(caminhos.miniatura, foto.miniatura)
  if (miniatura.erro) {
    await apagarArquivos([caminhos.grande])
    return { erro: miniatura.erro }
  }

  const resultado = await executar((c) =>
    c.rpc('registrar_foto_do_corte', {
      p_agendamento_id: agendamentoId,
      p_dados: {
        caminho: caminhos.grande,
        caminho_miniatura: caminhos.miniatura,
        largura: foto.largura,
        altura: foto.altura,
      },
    }),
  )
  if (resultado.erro) {
    await apagarArquivos([caminhos.grande, caminhos.miniatura])
    return { erro: resultado.erro }
  }
  return { adicionada: true }
}

export async function tirarFotoDoCorte(id) {
  const resultado = await executar((c) => c.rpc('tirar_foto_do_corte', { p_id: id }))
  if (resultado.erro) return { erro: resultado.erro }
  await apagarArquivos(Array.isArray(resultado.dados) ? resultado.dados : [])
  return { tirada: true }
}

async function pedirFotosPelosCodigos(codigos) {
  if (!supabase) throw new ErroDosDados('sem_configuracao')
  const { data, error } = await supabase.functions.invoke('fotos', { body: { codigos } }).catch((erro) => ({ error: erro }))
  if (error || !data || !Array.isArray(data.fotos)) {
    throw new ErroDosDados(typeof navigator !== 'undefined' && navigator.onLine === false ? 'sem_internet' : 'servidor_indisponivel')
  }
  return data.fotos
}

export async function listarMeusAtendimentosComFoto() {
  await codigosProntos()
  const meus = lerMeusCodigos().slice(0, codigosPorPedido)
  if (meus.length === 0) return []
  const contagem = await ler((c) => c.rpc('minhas_fotos_do_corte', { p_codigos: meus.map((item) => item.codigo) }))
  if (contagem.length === 0) return []
  const comFoto = meus.filter((item) => contagem.some((linha) => linha.agendamento_id === item.id))
  const fotos = await pedirFotosPelosCodigos(comFoto.map((item) => item.codigo)).catch(() => [])
  return comFoto.map((item, posicao) => {
    const primeira = fotos.find((foto) => foto.posicao === posicao)
    return {
      agendamento_id: item.id,
      total: contagem.find((linha) => linha.agendamento_id === item.id).quantidade,
      urlMiniatura: primeira ? primeira.urlMiniatura : '',
    }
  })
}

export async function listarFotosDoMeuAtendimento(agendamentoId) {
  await codigosProntos()
  const guardado = lerMeusCodigos().find((item) => item.id === agendamentoId)
  if (!guardado) throw new ErroDosDados('nao_encontrado')
  return pedirFotosPelosCodigos([guardado.codigo])
}
