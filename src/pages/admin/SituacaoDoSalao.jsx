import Chip from '../../components/Chip.jsx'
import { faseAtrasada, linhasDoSalao, textoDaFase, textoDoPagamento, textoDoStatus } from '../../utils/admin.js'

function varianteDoStatus(salao) {
  if (salao.status === 'atrasada' || faseAtrasada(salao.fase)) return 'perigo'
  if (salao.status === 'ativa' || salao.status === 'teste') return 'principal'
  return 'neutro'
}

function SituacaoDoSalao({ salao }) {
  const fase = textoDaFase(salao.fase)
  return (
    <span className="flex flex-col gap-1">
      <span className="flex flex-wrap items-center gap-2">
        <Chip variante={varianteDoStatus(salao)}>{textoDoStatus(salao.status)}</Chip>
        {fase && <span className={faseAtrasada(salao.fase) ? 'font-semibold text-perigo' : 'text-texto-suave'}>{fase}</span>}
      </span>
      {linhasDoSalao(salao).map((linha) => (
        <span key={linha}>{linha}</span>
      ))}
      {salao.ultimo_pagamento && <span className="text-texto-suave">Último pagamento: {textoDoPagamento(salao.ultimo_pagamento)}</span>}
    </span>
  )
}

export default SituacaoDoSalao
