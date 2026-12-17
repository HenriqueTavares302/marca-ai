import { useEffect, useState } from 'react'
import { BadgeCheck } from 'lucide-react'
import { buscarMinhaAssinatura } from '../data/consultas.js'
import { linhasDaAssinatura } from '../utils/assinatura.js'

function CartaoDaAssinatura() {
  const [linhas, setLinhas] = useState(null)

  useEffect(() => {
    let ativo = true
    async function carregar() {
      const assinatura = await buscarMinhaAssinatura()
      if (ativo) setLinhas(linhasDaAssinatura(assinatura))
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [])

  if (!linhas) return null

  return (
    <section aria-labelledby="titulo-da-assinatura" className="flex gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
      <span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-capa text-destaque">
        <BadgeCheck className="size-6" aria-hidden="true" />
      </span>
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <h2 id="titulo-da-assinatura" className="font-semibold">
          Assinatura
        </h2>
        <p>{linhas.plano}</p>
        {linhas.situacao && (
          <p className={linhas.atrasada ? 'font-semibold text-perigo' : 'text-texto-suave'}>{linhas.situacao}</p>
        )}
        {linhas.aviso && <p className="font-semibold">{linhas.aviso}</p>}
      </div>
    </section>
  )
}

export default CartaoDaAssinatura
