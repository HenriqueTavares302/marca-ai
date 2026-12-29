import { useState } from 'react'
import { ChevronRight, Images } from 'lucide-react'
import { textoDaQuantidade, textoDasOutras } from '../utils/fotosDoCorte.js'

function BotaoDasFotos({ texto, total, urlMiniatura, aoAbrir }) {
  const [falhou, setFalhou] = useState(null)
  const outras = textoDasOutras(total)
  const mostrarFoto = urlMiniatura && falhou !== urlMiniatura

  return (
    <button
      type="button"
      onClick={aoAbrir}
      aria-label={texto + ': ' + textoDaQuantidade(total)}
      className="flex w-full items-center gap-3 rounded-2xl border-2 border-borda bg-superficie p-2 text-left"
    >
      <span className="relative flex size-16 shrink-0 items-center justify-center overflow-hidden rounded-xl bg-borda">
        {mostrarFoto ? (
          <img src={urlMiniatura} alt="" decoding="async" className="size-full object-cover" onError={() => setFalhou(urlMiniatura)} />
        ) : (
          <Images className="size-6 text-texto-suave" aria-hidden="true" />
        )}
        {outras && (
          <span className="absolute right-1 bottom-1 rounded-lg bg-capa px-1.5 font-semibold text-sobre-capa">{outras}</span>
        )}
      </span>
      <span className="min-w-0 flex-1 font-semibold text-principal">{texto}</span>
      <ChevronRight className="size-5 shrink-0 text-principal" aria-hidden="true" />
    </button>
  )
}

export default BotaoDasFotos
