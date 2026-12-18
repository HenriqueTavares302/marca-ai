import { CalendarOff, MessageCircle } from 'lucide-react'
import Botao from './Botao.jsx'
import { linkDoWhatsapp } from '../utils/formatos.js'

function AgendamentosPausados({ whatsapp }) {
  return (
    <section aria-labelledby="agendamentos-pausados" className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
      <h2 id="agendamentos-pausados" className="flex items-start gap-2 text-xl font-semibold">
        <CalendarOff className="mt-1 size-5 shrink-0 text-destaque" aria-hidden="true" />
        Agendamento pelo app indisponível
      </h2>
      <p>No momento, este salão não está recebendo agendamentos pelo app.</p>
      <p>{whatsapp ? 'Para marcar um horário, fale com o salão pelo WhatsApp.' : 'Para marcar um horário, fale direto com o salão.'}</p>
      <p className="text-texto-suave">Já tem horário marcado? Ele continua valendo. Veja em Meus agendamentos.</p>
      {whatsapp && (
        <Botao linkExterno={linkDoWhatsapp(whatsapp)} larguraTotal grande>
          <MessageCircle className="size-6" aria-hidden="true" />
          Chamar no WhatsApp
        </Botao>
      )}
    </section>
  )
}

export default AgendamentosPausados
