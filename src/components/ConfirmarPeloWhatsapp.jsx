import { useEffect, useState } from 'react'
import { Link2, MessageCircle, Send } from 'lucide-react'
import Botao from './Botao.jsx'
import { buscarSituacaoDoLink, gerarLinkDoHorario } from '../data/consultas.js'
import { linkDoHorario } from '../lib/salao.js'
import { linkDoWhatsapp } from '../utils/formatos.js'
import { horarioRecebeLink, textoDaSituacaoDoLink } from '../utils/linkDoHorario.js'

function ConfirmarPeloWhatsapp({ agendamento, telefone, montarMensagem }) {
  const recebeLink = horarioRecebeLink(agendamento)
  const [situacao, setSituacao] = useState(undefined)
  const [mensagem, setMensagem] = useState(null)
  const [preparando, setPreparando] = useState(false)
  const [semLink, setSemLink] = useState(false)
  const [versao, setVersao] = useState(0)

  useEffect(() => {
    if (!recebeLink) return
    let valido = true
    buscarSituacaoDoLink(agendamento.id)
      .then((resultado) => {
        if (valido) setSituacao(resultado.erro ? undefined : resultado.situacao)
      })
      .catch(() => {
        if (valido) setSituacao(undefined)
      })
    return () => {
      valido = false
    }
  }, [agendamento.id, recebeLink, versao])

  if (!recebeLink) {
    return (
      <Botao variante="secundario" larguraTotal linkExterno={linkDoWhatsapp('55' + telefone, montarMensagem(null))}>
        <Send className="size-5" aria-hidden="true" />
        Confirmar pelo WhatsApp
      </Botao>
    )
  }

  async function preparar() {
    setPreparando(true)
    const resultado = await gerarLinkDoHorario(agendamento.id).catch(() => ({ erro: 'erro_inesperado' }))
    setPreparando(false)
    setSemLink(Boolean(resultado.erro))
    setMensagem(montarMensagem(resultado.erro ? null : linkDoHorario(resultado.token)))
    if (!resultado.erro) setVersao((atual) => atual + 1)
  }

  return (
    <div className="flex flex-col gap-2">
      {situacao !== undefined && (
        <p className="flex items-start gap-2 text-texto-suave">
          <Link2 className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
          {textoDaSituacaoDoLink(situacao)}
        </p>
      )}
      {mensagem ? (
        <>
          <p className="text-texto-suave">
            {semLink
              ? 'Não conseguimos criar o link do horário. A mensagem vai sem ele.'
              : 'Link pronto. Funciona uma vez e vale por 7 dias. Um novo envio anula o anterior.'}
          </p>
          <Botao larguraTotal linkExterno={linkDoWhatsapp('55' + telefone, mensagem)}>
            <MessageCircle className="size-5" aria-hidden="true" />
            Abrir o WhatsApp
          </Botao>
        </>
      ) : (
        <Botao variante="secundario" larguraTotal carregando={preparando} aoClicar={preparar}>
          {!preparando && <Send className="size-5" aria-hidden="true" />}
          Confirmar pelo WhatsApp
        </Botao>
      )}
    </div>
  )
}

export default ConfirmarPeloWhatsapp
