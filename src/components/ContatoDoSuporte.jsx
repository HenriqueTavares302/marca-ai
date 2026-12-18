import { Mail, MessageCircle } from 'lucide-react'
import Botao from './Botao.jsx'

function ContatoDoSuporte({ contato, variante = 'secundario' }) {
  if (!contato || (!contato.linkDoWhatsapp && !contato.linkDoEmail)) return null
  return (
    <div className="flex flex-col gap-3">
      {contato.linkDoWhatsapp && (
        <Botao linkExterno={contato.linkDoWhatsapp} variante={variante} larguraTotal>
          <MessageCircle className="size-5" aria-hidden="true" />
          Falar pelo WhatsApp
        </Botao>
      )}
      {contato.linkDoEmail && (
        <Botao linkExterno={contato.linkDoEmail} variante="secundario" larguraTotal>
          <Mail className="size-5" aria-hidden="true" />
          Mandar e-mail
        </Botao>
      )}
    </div>
  )
}

export default ContatoDoSuporte
