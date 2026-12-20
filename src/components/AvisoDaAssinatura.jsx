import { useEffect, useState } from 'react'
import { BadgeCheck, TriangleAlert } from 'lucide-react'
import Botao from './Botao.jsx'
import ContatoDoSuporte from './ContatoDoSuporte.jsx'
import { buscarMinhaAssinatura, buscarMinhaCobranca } from '../data/consultas.js'
import { avisoDaAssinatura } from '../utils/assinatura.js'
import { etapaDaCobranca } from '../utils/cobranca.js'

function AvisoDaAssinatura() {
  const [aviso, setAviso] = useState(null)

  useEffect(() => {
    let ativo = true
    async function carregar() {
      const assinatura = await buscarMinhaAssinatura()
      if (!ativo || !avisoDaAssinatura(assinatura)) return
      const cobranca = await buscarMinhaCobranca()
      if (ativo) setAviso(avisoDaAssinatura(assinatura, etapaDaCobranca(cobranca) !== 'desligada'))
    }
    carregar().catch(() => {})
    return () => {
      ativo = false
    }
  }, [])

  if (!aviso) return null
  const atraso = aviso.tipo === 'atraso'
  const Icone = atraso ? TriangleAlert : BadgeCheck

  return (
    <section
      aria-labelledby="aviso-da-assinatura"
      className={`flex flex-col gap-3 rounded-2xl border-2 bg-superficie p-4 ${atraso ? 'border-perigo' : 'border-destaque'}`}
    >
      <h2 id="aviso-da-assinatura" className="flex items-start gap-2 text-xl font-semibold">
        <Icone className={`mt-1 size-5 shrink-0 ${atraso ? 'text-perigo' : 'text-destaque'}`} aria-hidden="true" />
        {aviso.titulo}
      </h2>
      {aviso.linhas.map((linha) => (
        <p key={linha}>{linha}</p>
      ))}
      <ContatoDoSuporte contato={aviso.contato} />
      <Botao para="/salao/assinatura" variante="secundario" larguraTotal>
        Ver assinatura
      </Botao>
    </section>
  )
}

export default AvisoDaAssinatura
