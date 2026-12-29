export const limiteDoCorpo = 8192
export const limiteDeCodigos = 100
export const validadeDoLink = 300
export const arquivosPorVez = 500

const formatoDoCodigo = /^[0-9a-f]{64}$/
const formatoDoArquivo = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/(equipe|cliente)-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(-mini)?\.(webp|jpg)$/

const recusa = { status: 400, corpo: { erro: 'pedido_invalido' } }

export async function lerCorpo(pedido) {
  const anunciado = Number(pedido.headers.get('content-length') || 0)
  if (anunciado > limiteDoCorpo || !pedido.body) return null
  const leitor = pedido.body.getReader()
  const partes = []
  let total = 0
  while (true) {
    const { done, value } = await leitor.read()
    if (done) break
    total += value.byteLength
    if (total > limiteDoCorpo) {
      await leitor.cancel()
      return null
    }
    partes.push(value)
  }
  const bytes = new Uint8Array(total)
  let posicao = 0
  for (const parte of partes) {
    bytes.set(parte, posicao)
    posicao += parte.byteLength
  }
  return new TextDecoder().decode(bytes)
}

export function lerCodigos(texto) {
  if (typeof texto !== 'string') return null
  let corpo = null
  try {
    corpo = JSON.parse(texto)
  } catch {
    return null
  }
  const codigos = corpo && typeof corpo === 'object' ? corpo.codigos : null
  if (!Array.isArray(codigos) || codigos.length === 0 || codigos.length > limiteDeCodigos) return null
  if (!codigos.every((codigo) => typeof codigo === 'string' && formatoDoCodigo.test(codigo))) return null
  return codigos
}

function fotoValida(foto, quantidade) {
  return (
    foto !== null &&
    typeof foto === 'object' &&
    Number.isInteger(foto.posicao) &&
    foto.posicao >= 0 &&
    foto.posicao < quantidade &&
    formatoDoArquivo.test(foto.caminho) &&
    formatoDoArquivo.test(foto.caminho_miniatura)
  )
}

export async function atenderPedido({ texto, chamar, assinar }) {
  const codigos = lerCodigos(texto)
  if (!codigos) return recusa
  try {
    const lista = await chamar('fotos_do_corte_pelos_codigos', { p_codigos: codigos })
    const fotos = Array.isArray(lista) ? lista.filter((foto) => fotoValida(foto, codigos.length)) : []
    if (fotos.length === 0) return { status: 200, corpo: { fotos: [] } }

    const caminhos = [...new Set(fotos.flatMap((foto) => [foto.caminho, foto.caminho_miniatura]))]
    const links = new Map()
    for (let inicio = 0; inicio < caminhos.length; inicio += arquivosPorVez) {
      const assinados = await assinar(caminhos.slice(inicio, inicio + arquivosPorVez), validadeDoLink)
      for (const item of assinados) {
        if (item && !item.error && item.path && item.signedURL) links.set(item.path, item.signedURL)
      }
    }

    return {
      status: 200,
      corpo: {
        fotos: fotos
          .filter((foto) => links.has(foto.caminho) && links.has(foto.caminho_miniatura))
          .map((foto) => ({
            posicao: foto.posicao,
            url: links.get(foto.caminho),
            urlMiniatura: links.get(foto.caminho_miniatura),
            largura: foto.largura,
            altura: foto.altura,
          })),
      },
    }
  } catch {
    return { status: 502, corpo: { erro: 'falha_nas_fotos' } }
  }
}
