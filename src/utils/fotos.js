export const limiteDaGaleria = 60
export const limitePorEnvio = 10
export const limiteDaLegenda = 120

const tamanhoGrande = { lado: 1600, bytes: 500 * 1024 }
const tamanhoMiniatura = { lado: 480, bytes: 80 * 1024 }
export const tamanhoDaFotoDoProfissional = { lado: 400, bytes: 60 * 1024 }
const ladosDaFotoDoCorte = [1280, 1080, 960]
const ladosDaMiniaturaDoCorte = [320, 240]
const bytesDaFotoDoCorte = 150 * 1024
const bytesDaMiniaturaDoCorte = 20 * 1024
const qualidades = [0.8, 0.7, 0.6, 0.5, 0.4]

export class ErroDaFoto extends Error {}

export function medidasReduzidas(largura, altura, ladoMaximo) {
  const maior = Math.max(largura, altura)
  if (maior <= ladoMaximo) return { largura, altura }
  const escala = ladoMaximo / maior
  return {
    largura: Math.max(1, Math.round(largura * escala)),
    altura: Math.max(1, Math.round(altura * escala)),
  }
}

export function recorteQuadrado(largura, altura, ladoMaximo) {
  const lado = Math.min(largura, altura)
  return {
    x: Math.floor((largura - lado) / 2),
    y: Math.floor((altura - lado) / 2),
    lado,
    saida: Math.max(1, Math.min(lado, ladoMaximo)),
  }
}

export function quantasCabem(totalNaGaleria, escolhidas) {
  return Math.max(0, Math.min(limitePorEnvio, limiteDaGaleria - totalNaGaleria) - escolhidas)
}

export function textoDoContador(total) {
  return total + ' de ' + limiteDaGaleria + (total === 1 ? ' foto' : ' fotos')
}

export function textoDoEnvio(quantidade) {
  return quantidade === 1 ? 'Enviar 1 foto' : 'Enviar ' + quantidade + ' fotos'
}

export function descricaoDaFoto(foto, nomeDoProfissional) {
  const partes = [foto.legenda || foto.servico || 'Trabalho do salão']
  if (nomeDoProfissional) partes.push('feito por ' + nomeDoProfissional)
  return partes.join(', ')
}

export function extensaoDoTipo(tipo) {
  return tipo === 'image/webp' ? 'webp' : 'jpg'
}

export function novoNomeDeArquivo() {
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  bytes[6] = (bytes[6] & 0x0f) | 0x40
  bytes[8] = (bytes[8] & 0x3f) | 0x80
  const hexa = Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('')
  return [hexa.slice(0, 8), hexa.slice(8, 12), hexa.slice(12, 16), hexa.slice(16, 20), hexa.slice(20)].join('-')
}

function paraBlob(tela, tipo, qualidade) {
  return new Promise((resolver) => tela.toBlob(resolver, tipo, qualidade))
}

async function abrirImagem(arquivo) {
  if (typeof createImageBitmap === 'function') {
    try {
      return await createImageBitmap(arquivo, { imageOrientation: 'from-image' })
    } catch {
      return abrirPelaTag(arquivo)
    }
  }
  return abrirPelaTag(arquivo)
}

async function abrirPelaTag(arquivo) {
  const endereco = URL.createObjectURL(arquivo)
  try {
    const imagem = new Image()
    imagem.src = endereco
    await imagem.decode()
    return imagem
  } catch {
    throw new ErroDaFoto('nao_abriu')
  } finally {
    URL.revokeObjectURL(endereco)
  }
}

async function gerar(imagem, largura, altura, tamanho) {
  const medidas = medidasReduzidas(largura, altura, tamanho.lado)
  const tela = document.createElement('canvas')
  tela.width = medidas.largura
  tela.height = medidas.altura
  const contexto = tela.getContext('2d')
  if (!contexto) throw new ErroDaFoto('nao_abriu')
  contexto.drawImage(imagem, 0, 0, medidas.largura, medidas.altura)
  return { blob: await menorQue(tela, tamanho.bytes), ...medidas }
}

async function menorQue(tela, bytes) {
  for (const qualidade of qualidades) {
    const webp = await paraBlob(tela, 'image/webp', qualidade)
    const blob = webp && webp.type === 'image/webp' ? webp : await paraBlob(tela, 'image/jpeg', qualidade)
    if (blob && blob.size <= bytes) return blob
  }
  throw new ErroDaFoto('grande_demais')
}

export async function comprimirFoto(arquivo) {
  if (!arquivo || (arquivo.type && !arquivo.type.startsWith('image/'))) throw new ErroDaFoto('nao_abriu')
  const imagem = await abrirImagem(arquivo)
  const largura = imagem.width || imagem.naturalWidth
  const altura = imagem.height || imagem.naturalHeight
  if (!largura || !altura) throw new ErroDaFoto('nao_abriu')
  try {
    const grande = await gerar(imagem, largura, altura, tamanhoGrande)
    const miniatura = await gerar(imagem, largura, altura, tamanhoMiniatura)
    return { grande: grande.blob, miniatura: miniatura.blob, largura: grande.largura, altura: grande.altura }
  } finally {
    if (typeof imagem.close === 'function') imagem.close()
  }
}

export async function comprimirCapa(arquivo) {
  if (!arquivo || (arquivo.type && !arquivo.type.startsWith('image/'))) throw new ErroDaFoto('nao_abriu')
  const imagem = await abrirImagem(arquivo)
  const largura = imagem.width || imagem.naturalWidth
  const altura = imagem.height || imagem.naturalHeight
  if (!largura || !altura) throw new ErroDaFoto('nao_abriu')
  try {
    return await gerar(imagem, largura, altura, tamanhoGrande)
  } finally {
    if (typeof imagem.close === 'function') imagem.close()
  }
}

async function gerarNoMaiorLado(imagem, largura, altura, lados, bytes) {
  for (const lado of lados) {
    try {
      return await gerar(imagem, largura, altura, { lado, bytes })
    } catch (problema) {
      if (problema.message !== 'grande_demais') throw problema
    }
  }
  throw new ErroDaFoto('grande_demais')
}

export async function comprimirFotoDoCorte(arquivo) {
  if (!arquivo || (arquivo.type && !arquivo.type.startsWith('image/'))) throw new ErroDaFoto('nao_abriu')
  const imagem = await abrirImagem(arquivo)
  const largura = imagem.width || imagem.naturalWidth
  const altura = imagem.height || imagem.naturalHeight
  if (!largura || !altura) throw new ErroDaFoto('nao_abriu')
  try {
    const grande = await gerarNoMaiorLado(imagem, largura, altura, ladosDaFotoDoCorte, bytesDaFotoDoCorte)
    const miniatura = await gerarNoMaiorLado(imagem, largura, altura, ladosDaMiniaturaDoCorte, bytesDaMiniaturaDoCorte)
    return { grande: grande.blob, miniatura: miniatura.blob, largura: grande.largura, altura: grande.altura }
  } finally {
    if (typeof imagem.close === 'function') imagem.close()
  }
}

export async function comprimirFotoDoProfissional(arquivo) {
  if (!arquivo || (arquivo.type && !arquivo.type.startsWith('image/'))) throw new ErroDaFoto('nao_abriu')
  const imagem = await abrirImagem(arquivo)
  const largura = imagem.width || imagem.naturalWidth
  const altura = imagem.height || imagem.naturalHeight
  if (!largura || !altura) throw new ErroDaFoto('nao_abriu')
  try {
    const recorte = recorteQuadrado(largura, altura, tamanhoDaFotoDoProfissional.lado)
    const tela = document.createElement('canvas')
    tela.width = recorte.saida
    tela.height = recorte.saida
    const contexto = tela.getContext('2d')
    if (!contexto) throw new ErroDaFoto('nao_abriu')
    contexto.drawImage(imagem, recorte.x, recorte.y, recorte.lado, recorte.lado, 0, 0, recorte.saida, recorte.saida)
    return { blob: await menorQue(tela, tamanhoDaFotoDoProfissional.bytes), lado: recorte.saida }
  } finally {
    if (typeof imagem.close === 'function') imagem.close()
  }
}
