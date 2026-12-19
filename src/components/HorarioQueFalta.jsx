import { useId, useState } from 'react'
import { ChevronDown, CircleHelp } from 'lucide-react'
import Card from './Card.jsx'
import { motivosDoHorarioQueFalta, perguntaDoHorarioQueFalta, tituloDoHorarioQueFalta } from '../utils/horarioQueFalta.js'

function Motivos({ comConta }) {
  return (
    <ul className="flex list-disc flex-col gap-2 pl-5">
      {motivosDoHorarioQueFalta(comConta).map((motivo) => (
        <li key={motivo}>{motivo}</li>
      ))}
    </ul>
  )
}

function HorarioQueFalta({ comConta, recolhido = false }) {
  const [aberto, setAberto] = useState(false)
  const idDosMotivos = useId()

  if (!recolhido) {
    return (
      <Card>
        <p className="flex items-center gap-2 font-semibold">
          <CircleHelp className="size-5 shrink-0 text-principal" aria-hidden="true" />
          {tituloDoHorarioQueFalta}
        </p>
        <Motivos comConta={comConta} />
      </Card>
    )
  }

  return (
    <div className="flex flex-col gap-3 rounded-2xl border-2 border-borda">
      <button
        type="button"
        onClick={() => setAberto(!aberto)}
        aria-expanded={aberto}
        aria-controls={idDosMotivos}
        className="flex min-h-12 items-center justify-between gap-2 px-3 text-left font-semibold"
      >
        <span className="flex items-center gap-2">
          <CircleHelp className="size-5 shrink-0 text-principal" aria-hidden="true" />
          {perguntaDoHorarioQueFalta}
        </span>
        <ChevronDown className={`size-5 shrink-0 ${aberto ? 'rotate-180' : ''}`} aria-hidden="true" />
      </button>
      {aberto && (
        <div id={idDosMotivos} className="flex flex-col gap-3 px-3 pb-3">
          <Motivos comConta={comConta} />
        </div>
      )}
    </div>
  )
}

export default HorarioQueFalta
