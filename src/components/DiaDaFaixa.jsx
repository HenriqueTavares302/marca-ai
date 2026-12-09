import { Check } from 'lucide-react'
import { formatarDataLonga, nomeCurtoDoDia, numeroDoDia } from '../utils/formatos.js'
import { somarDias } from '../utils/fuso.js'

function DiaDaFaixa({
  data,
  hoje,
  aberto,
  lotado = false,
  encerrado = false,
  fechadoTocavel = false,
  lotadoTocavel = false,
  listaDeEspera = true,
  selecionado,
  aoEscolher,
}) {
  let rotulo = nomeCurtoDoDia(data)
  if (data === hoje) rotulo = 'Hoje'
  if (data === somarDias(hoje, 1)) rotulo = 'Amanhã'
  if (data === somarDias(hoje, -1)) rotulo = 'Ontem'

  if (!aberto && fechadoTocavel && !lotado && !encerrado) {
    const coresDoFechado = selecionado
      ? 'border-solid border-principal bg-principal text-sobre-principal'
      : 'border-dashed border-texto-suave bg-fundo text-texto-suave'
    return (
      <button
        id={'dia-' + data}
        type="button"
        onClick={aoEscolher}
        aria-pressed={selecionado}
        aria-label={formatarDataLonga(data) + ', fechado'}
        className={`flex min-h-20 w-[4.75rem] shrink-0 flex-col items-center justify-center rounded-2xl border-2 px-1 ${coresDoFechado}`}
      >
        <span>{rotulo}</span>
        <span className="text-lg font-semibold">{numeroDoDia(data)}</span>
        <span>Fechado</span>
      </button>
    )
  }

  if (aberto && lotado && lotadoTocavel && !encerrado) {
    const coresDoLotado = selecionado
      ? 'border-solid border-principal bg-principal text-sobre-principal'
      : 'border-dashed border-texto-suave bg-fundo text-texto-suave'
    return (
      <button
        id={'dia-' + data}
        type="button"
        onClick={aoEscolher}
        aria-pressed={selecionado}
        aria-label={formatarDataLonga(data) + (listaDeEspera ? ', lotado, com lista de espera' : ', lotado')}
        className={`flex min-h-20 w-[4.75rem] shrink-0 flex-col items-center justify-center rounded-2xl border-2 px-1 ${coresDoLotado}`}
      >
        <span>{rotulo}</span>
        <span className="text-lg font-semibold">{numeroDoDia(data)}</span>
        <span>Lotado</span>
      </button>
    )
  }

  if (!aberto || lotado || encerrado) {
    return (
      <span
        id={'dia-' + data}
        className={`flex min-h-20 ${encerrado ? 'min-w-[4.75rem]' : 'w-[4.75rem]'} shrink-0 flex-col items-center justify-center rounded-2xl border-2 border-dashed border-texto-suave ${encerrado ? 'px-2' : 'px-1'} text-texto-suave`}
      >
        <span>{rotulo}</span>
        <span className="text-lg font-semibold">{numeroDoDia(data)}</span>
        <span>{encerrado ? 'Encerrado' : lotado ? 'Lotado' : 'Fechado'}</span>
      </span>
    )
  }

  const cores = selecionado
    ? 'border-principal bg-principal text-sobre-principal'
    : 'border-texto-suave bg-superficie text-texto'

  return (
    <button
      id={'dia-' + data}
      type="button"
      onClick={aoEscolher}
      aria-pressed={selecionado}
      aria-label={formatarDataLonga(data) + (rotulo === 'Hoje' || rotulo === 'Amanhã' || rotulo === 'Ontem' ? ', ' + rotulo.toLowerCase() : '')}
      className={`flex min-h-20 w-[4.75rem] shrink-0 flex-col items-center justify-center rounded-2xl border-2 px-1 ${cores}`}
    >
      <span>{rotulo}</span>
      <span className="text-lg font-semibold">{numeroDoDia(data)}</span>
      <span className="flex h-6 items-center">{selecionado && <Check className="size-5" aria-hidden="true" />}</span>
    </button>
  )
}

export default DiaDaFaixa
