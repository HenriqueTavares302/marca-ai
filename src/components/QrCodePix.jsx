import qrcode from 'qrcode-generator'

const margem = 4

function caminhoDoQrCode(texto) {
  const codigo = qrcode(0, 'M')
  codigo.addData(texto)
  codigo.make()
  const tamanho = codigo.getModuleCount()
  let caminho = ''
  for (let linha = 0; linha < tamanho; linha++) {
    for (let coluna = 0; coluna < tamanho; coluna++) {
      if (codigo.isDark(linha, coluna)) caminho += 'M' + (coluna + margem) + ' ' + (linha + margem) + 'h1v1h-1z'
    }
  }
  return { caminho, lado: tamanho + margem * 2 }
}

function QrCodePix({ texto }) {
  const { caminho, lado } = caminhoDoQrCode(texto)
  return (
    <svg
      viewBox={'0 0 ' + lado + ' ' + lado}
      role="img"
      aria-label="QR Code do Pix"
      shapeRendering="crispEdges"
      className="size-56 rounded-xl"
    >
      <rect width={lado} height={lado} fill="#ffffff" />
      <path d={caminho} fill="#000000" />
    </svg>
  )
}

export default QrCodePix
