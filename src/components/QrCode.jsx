import { caminhoDoQrCode } from '../utils/qrCode.js'

function QrCode({ texto, rotulo, classes = 'size-56' }) {
  const { caminho, lado } = caminhoDoQrCode(texto)
  return (
    <svg
      viewBox={'0 0 ' + lado + ' ' + lado}
      role="img"
      aria-label={rotulo}
      shapeRendering="crispEdges"
      className={classes + ' rounded-xl'}
    >
      <rect width={lado} height={lado} fill="#ffffff" />
      <path d={caminho} fill="#000000" />
    </svg>
  )
}

export default QrCode
