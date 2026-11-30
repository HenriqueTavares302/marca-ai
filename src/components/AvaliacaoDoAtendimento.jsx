import { useEffect, useState } from 'react'
import { MessageCircle, Star } from 'lucide-react'
import Botao from './Botao.jsx'
import MensagemErro from './MensagemErro.jsx'
import { EstrelasDaNota } from './Estrelas.jsx'
import { buscarAvaliacaoDoAtendimento, pedirAvaliacao } from '../data/consultas.js'
import { linkDeAvaliacao } from '../lib/salao.js'
import { apenasDigitosDoCelular } from '../utils/cliente.js'
import { formatarDataCurta, linkDoWhatsapp } from '../utils/formatos.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'
import { mensagemDePedidoDeAvaliacao } from '../utils/mensagens.js'
import { mensagemDoErroDaAvaliacao, nomeDaNota, podeSerAvaliado, ultimoDiaParaAvaliar } from '../utils/avaliacao.js'
import { papelLogado, profissionalLogado } from '../utils/sessao.js'

function jaPassou(agendamento) {
  return agendamento.status === 'concluido' || (agendamento.status === 'agendado' && new Date(agendamento.fim).getTime() <= Date.now())
}

function AvaliacaoDoAtendimento({ agendamento, nomeDoSalao }) {
  const [avaliacao, setAvaliacao] = useState(undefined)
  const [link, setLink] = useState(null)
  const [pedindo, setPedindo] = useState(false)
  const [erro, setErro] = useState('')
  const deveLer = jaPassou(agendamento)

  useEffect(() => {
    if (!deveLer) return
    let ativo = true
    buscarAvaliacaoDoAtendimento(agendamento.id)
      .then((dados) => {
        if (ativo) setAvaliacao(dados)
      })
      .catch(() => {
        if (ativo) setAvaliacao(null)
      })
    return () => {
      ativo = false
    }
  }, [agendamento.id, deveLer])

  if (!deveLer || avaliacao === undefined) return null

  if (avaliacao) {
    return (
      <section className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3" aria-label="Avaliação do cliente">
        <p className="font-semibold">Avaliação do cliente</p>
        <p className="flex flex-wrap items-center gap-2">
          <EstrelasDaNota nota={avaliacao.nota} />
          <span>
            {avaliacao.nota} · {nomeDaNota(avaliacao.nota)}
          </span>
        </p>
        {avaliacao.comentario && <p className="whitespace-pre-line">"{avaliacao.comentario}"</p>}
      </section>
    )
  }

  const telefone = agendamento.cliente.telefone ? apenasDigitosDoCelular(agendamento.cliente.telefone) : ''
  const podePedir =
    telefone &&
    !agendamento.cliente.removido_em &&
    podeSerAvaliado(agendamento) &&
    (papelLogado() === 'dono' || agendamento.profissional_id === profissionalLogado())
  if (!podePedir) return null

  async function pedir() {
    setPedindo(true)
    setErro('')
    const resultado = await pedirAvaliacao(agendamento.id)
    setPedindo(false)
    if (resultado.erro) {
      setErro(mensagemDoErroDaAvaliacao(resultado.erro))
      return
    }
    setLink(linkDeAvaliacao(resultado.token))
  }

  return (
    <section className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3" aria-label="Avaliação do cliente">
      <p className="font-semibold">Avaliação do cliente</p>
      {link ? (
        <>
          <p className="text-texto-suave">
            Link pronto. Vale até {formatarDataCurta(partesEmSaoPaulo(ultimoDiaParaAvaliar(agendamento)).data)} e só pode ser
            usado uma vez.
          </p>
          <Botao
            larguraTotal
            linkExterno={linkDoWhatsapp('55' + telefone, mensagemDePedidoDeAvaliacao(agendamento.cliente.nome, nomeDoSalao, link))}
          >
            <MessageCircle className="size-5" aria-hidden="true" />
            Enviar pelo WhatsApp
          </Botao>
        </>
      ) : (
        <>
          <p className="text-texto-suave">Ainda sem avaliação.</p>
          <Botao variante="secundario" larguraTotal carregando={pedindo} aoClicar={pedir}>
            {!pedindo && <Star className="size-5" aria-hidden="true" />}
            Pedir avaliação pelo WhatsApp
          </Botao>
        </>
      )}
      {erro && <MensagemErro texto={erro} />}
    </section>
  )
}

export default AvaliacaoDoAtendimento
