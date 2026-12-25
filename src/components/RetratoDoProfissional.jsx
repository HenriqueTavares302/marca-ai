import { useState } from 'react'
import { iniciaisDoNome } from '../utils/fotoDoProfissional.js'

function RetratoDoProfissional({ nome, fotoUrl, classes = 'size-12', classesDoTexto = 'font-semibold' }) {
  const [falhou, setFalhou] = useState(null)
  const mostrarFoto = fotoUrl && falhou !== fotoUrl

  return (
    <span
      className={`flex shrink-0 items-center justify-center overflow-hidden rounded-full bg-capa text-sobre-capa ${classes}`}
      aria-hidden="true"
    >
      {mostrarFoto ? (
        <img src={fotoUrl} alt="" className="size-full object-cover" onError={() => setFalhou(fotoUrl)} />
      ) : (
        <span className={classesDoTexto}>{iniciaisDoNome(nome)}</span>
      )}
    </span>
  )
}

export default RetratoDoProfissional
