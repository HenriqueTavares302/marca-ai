import { useEffect, useState } from 'react'
import { TriangleAlert } from 'lucide-react'
import Botao from './Botao.jsx'
import { buscarAvisoDoFusivel } from '../data/consultas.js'
import { avisoDoFusivelVisto, marcarAvisoDoFusivelVisto, textoDoAvisoDoFusivel } from '../utils/avisoDoFusivel.js'
import { hojeEmSaoPaulo } from '../utils/fuso.js'

function AvisoDoFusivel() {
  const [avisadoEm, setAvisadoEm] = useState(null)

  useEffect(() => {
    let ativo = true
    buscarAvisoDoFusivel()
      .then((resposta) => {
        if (ativo && resposta && !avisoDoFusivelVisto(resposta)) setAvisadoEm(resposta)
      })
      .catch(() => {})
    return () => {
      ativo = false
    }
  }, [])

  if (!avisadoEm) return null

  function entendi() {
    marcarAvisoDoFusivelVisto(avisadoEm)
    setAvisadoEm(null)
  }

  return (
    <section aria-labelledby="aviso-do-fusivel" className="flex flex-col gap-3 rounded-2xl border-2 border-perigo bg-superficie p-4">
      <h2 id="aviso-do-fusivel" className="flex items-start gap-2 text-xl font-semibold">
        <TriangleAlert className="mt-1 size-5 shrink-0 text-perigo" aria-hidden="true" />
        Muitos agendamentos pela vitrine
      </h2>
      <p>{textoDoAvisoDoFusivel(avisadoEm, hojeEmSaoPaulo())}</p>
      <p className="text-texto-suave">Confira os agendamentos na agenda e cancele os que não forem de clientes de verdade.</p>
      <Botao variante="secundario" larguraTotal aoClicar={entendi}>
        Entendi
      </Botao>
    </section>
  )
}

export default AvisoDoFusivel
