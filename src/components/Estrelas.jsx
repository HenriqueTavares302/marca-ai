import { Star } from 'lucide-react'
import Chip from './Chip.jsx'
import { nomeDaNota, notas } from '../utils/avaliacao.js'

export function EstrelasDaNota({ nota, pequenas = false }) {
  const tamanho = pequenas ? 'size-4' : 'size-5'
  return (
    <span className="inline-flex items-center gap-0.5" role="img" aria-label={'Nota ' + nota + ' de 5, ' + nomeDaNota(nota)}>
      {[1, 2, 3, 4, 5].map((posicao) => (
        <Star
          key={posicao}
          className={`${tamanho} ${posicao <= nota ? 'fill-destaque text-destaque' : 'text-texto-suave'}`}
          aria-hidden="true"
        />
      ))}
    </span>
  )
}

export function ChipDaNota({ nota }) {
  return (
    <Chip variante="principal" icone={Star}>
      {nota}
      <span className="sr-only"> de 5 na avaliação</span>
    </Chip>
  )
}

export function EscolhaDaNota({ valor, aoMudar, nome }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="mb-1 font-medium">Sua nota</legend>
      <div className="flex items-center gap-1">
        {[1, 2, 3, 4, 5].map((posicao) => (
          <label
            key={posicao}
            className="flex size-12 cursor-pointer items-center justify-center rounded-xl has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-principal"
          >
            <input
              type="radio"
              name={nome}
              value={posicao}
              checked={valor === posicao}
              onChange={() => aoMudar(posicao)}
              className="sr-only"
            />
            <Star
              className={`size-9 ${valor && posicao <= valor ? 'fill-destaque text-destaque' : 'text-texto-suave'}`}
              aria-hidden="true"
            />
            <span className="sr-only">
              {posicao} de 5, {notas.find((nota) => nota.valor === posicao).nome}
            </span>
          </label>
        ))}
      </div>
      <p className="min-h-6 font-semibold" aria-live="polite">
        {valor ? valor + ' · ' + nomeDaNota(valor) : 'Toque nas estrelas'}
      </p>
    </fieldset>
  )
}
