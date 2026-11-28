import { CircleCheck, Hourglass } from 'lucide-react'
import Chip from './Chip.jsx'

function ChipDoPix({ agendamento }) {
  if (agendamento.forma_pagamento !== 'pix' || agendamento.status === 'cancelado') return null
  if (agendamento.pago) {
    return (
      <Chip variante="principal" icone={CircleCheck}>
        Pix pago
      </Chip>
    )
  }
  return (
    <Chip variante="neutro" icone={Hourglass}>
      Pix a confirmar
    </Chip>
  )
}

export default ChipDoPix
