import qrcode from 'qrcode-generator'

const margem = 4

function gerarCodigo(texto) {
  const codigo = qrcode(0, 'M')
  codigo.addData(texto)
  codigo.make()
  return codigo
}

export function caminhoDoQrCode(texto) {
  const codigo = gerarCodigo(texto)
  const tamanho = codigo.getModuleCount()
  let caminho = ''
  for (let linha = 0; linha < tamanho; linha++) {
    for (let coluna = 0; coluna < tamanho; coluna++) {
      if (codigo.isDark(linha, coluna)) caminho += 'M' + (coluna + margem) + ' ' + (linha + margem) + 'h1v1h-1z'
    }
  }
  return { caminho, lado: tamanho + margem * 2 }
}

const larguraDaImagem = 1200
const fonte = 'system-ui, -apple-system, "Segoe UI", Roboto, Arial, sans-serif'

function quebrarEmLinhas(contexto, texto, largura) {
  const palavras = texto.split(/\s+/).filter(Boolean)
  const linhas = []
  let atual = ''
  for (const palavra of palavras) {
    const tentativa = atual ? atual + ' ' + palavra : palavra
    if (atual && contexto.measureText(tentativa).width > largura) {
      linhas.push(atual)
      atual = palavra
    } else {
      atual = tentativa
    }
  }
  if (atual) linhas.push(atual)
  return linhas
}

function linhasDoNome(contexto, nome, largura) {
  for (const tamanho of [72, 64, 56, 48, 40]) {
    contexto.font = '700 ' + tamanho + 'px ' + fonte
    const linhas = quebrarEmLinhas(contexto, nome, largura)
    if (linhas.length <= 2 && linhas.every((linha) => contexto.measureText(linha).width <= largura)) {
      return { tamanho, linhas }
    }
  }
  contexto.font = '700 40px ' + fonte
  return { tamanho: 40, linhas: quebrarEmLinhas(contexto, nome, largura) }
}

function tamanhoDoLink(contexto, link, largura) {
  for (const tamanho of [40, 34, 28, 24]) {
    contexto.font = '400 ' + tamanho + 'px ' + fonte
    if (contexto.measureText(link).width <= largura) return tamanho
  }
  return 24
}

export function desenharImagemDoQrCode(documento, { link, nome }) {
  const codigo = gerarCodigo(link)
  const modulos = codigo.getModuleCount()
  const ladoEmModulos = modulos + margem * 2
  const escala = Math.floor(960 / ladoEmModulos)
  const ladoDoQr = ladoEmModulos * escala
  const larguraDoTexto = larguraDaImagem - 120

  const canvas = documento.createElement('canvas')
  const contexto = canvas.getContext('2d')
  const nomeMedido = linhasDoNome(contexto, nome.trim(), larguraDoTexto)
  const tamanhoDoEndereco = tamanhoDoLink(contexto, link, larguraDoTexto)
  const alturaDaLinha = Math.round(nomeMedido.tamanho * 1.2)
  const topoDoTexto = 60 + ladoDoQr + 40
  const altura = topoDoTexto + nomeMedido.linhas.length * alturaDaLinha + 24 + Math.round(tamanhoDoEndereco * 1.3) + 60

  canvas.width = larguraDaImagem
  canvas.height = altura
  contexto.fillStyle = '#ffffff'
  contexto.fillRect(0, 0, larguraDaImagem, altura)

  const inicio = Math.round((larguraDaImagem - ladoDoQr) / 2)
  contexto.fillStyle = '#000000'
  for (let linha = 0; linha < modulos; linha++) {
    for (let coluna = 0; coluna < modulos; coluna++) {
      if (codigo.isDark(linha, coluna)) {
        contexto.fillRect(inicio + (coluna + margem) * escala, 60 + (linha + margem) * escala, escala, escala)
      }
    }
  }

  contexto.textAlign = 'center'
  contexto.textBaseline = 'top'
  contexto.font = '700 ' + nomeMedido.tamanho + 'px ' + fonte
  nomeMedido.linhas.forEach((linha, indice) => {
    contexto.fillText(linha, larguraDaImagem / 2, topoDoTexto + indice * alturaDaLinha)
  })
  contexto.fillStyle = '#333333'
  contexto.font = '400 ' + tamanhoDoEndereco + 'px ' + fonte
  contexto.fillText(link, larguraDaImagem / 2, topoDoTexto + nomeMedido.linhas.length * alturaDaLinha + 24)

  return canvas
}

export function gerarPngDoQrCode(documento, dados) {
  const canvas = desenharImagemDoQrCode(documento, dados)
  return new Promise((resolver, rejeitar) => {
    canvas.toBlob((arquivo) => (arquivo ? resolver(arquivo) : rejeitar(new Error('sem_imagem'))), 'image/png')
  })
}
