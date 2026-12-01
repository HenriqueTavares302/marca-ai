import { useEffect, useState } from 'react'
import { Check, MessageCircle } from 'lucide-react'
import ErroAoCarregar from './ErroAoCarregar.jsx'
import Esqueleto from './Esqueleto.jsx'
import PainelInferior from './PainelInferior.jsx'
import { listarAgendaDoDia } from '../data/consultas.js'
import { codigoDoProblema } from '../data/supabase/erros.js'
import { apenasDigitosDoCelular } from '../utils/cliente.js'
import { formatarDataLonga, linkDoWhatsapp } from '../utils/formatos.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'
import { mensagemDeLembrete } from '../utils/mensagens.js'

const chaveDosEnviados = 'marca-ai:lembretes-enviados'

function lerEnviados(data) {
  try {
    const salvo = JSON.parse(localStorage.getItem(chaveDosEnviados))
    if (!salvo || salvo.data !== data || !Array.isArray(salvo.ids)) return []
    return salvo.ids.filter((id) => Number.isInteger(id))
  } catch {
    return []
  }
}

function guardarEnviados(data, ids) {
  try {
    localStorage.setItem(chaveDosEnviados, JSON.stringify({ data, ids }))
  } catch {
    return
  }
}

function nomeDosServicos(agendamento) {
  if (agendamento.servicos.length === 0) return 'Sem serviço'
  return agendamento.servicos
    .map((item) => (item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome))
    .join(' + ')
}

function LembretesDeAmanha({ aberto, amanha, filtro, nomeDoSalao, mostrarProfissional, aoFechar }) {
  const [lista, setLista] = useState(null)
  const [erro, setErro] = useState(null)
  const [enviados, setEnviados] = useState(() => lerEnviados(amanha))
  const [versao, setVersao] = useState(0)

  useEffect(() => {
    if (!aberto) return
    let ativo = true
    async function carregar() {
      try {
        const dia = await listarAgendaDoDia(amanha, filtro)
        const agendados = dia.agendamentos
          .filter((agendamento) => agendamento.status === 'agendado' && !agendamento.cliente.removido_em)
          .sort((a, b) => a.inicio.localeCompare(b.inicio))
        if (ativo) {
          setLista(agendados)
          setErro(null)
          setEnviados(lerEnviados(amanha))
        }
      } catch (problema) {
        if (ativo) setErro(codigoDoProblema(problema))
      }
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [aberto, amanha, filtro, versao])

  function marcarEnviado(id) {
    if (enviados.includes(id)) return
    const novos = [...enviados, id]
    guardarEnviados(amanha, novos)
    setEnviados(novos)
  }

  const comCelular = lista ? lista.filter((agendamento) => apenasDigitosDoCelular(agendamento.cliente.telefone || '')) : []
  const semCelular = lista ? lista.filter((agendamento) => !comCelular.includes(agendamento)) : []
  const quantosEnviados = comCelular.filter((agendamento) => enviados.includes(agendamento.id)).length

  return (
    <PainelInferior
      aberto={aberto}
      titulo="Lembrar os clientes de amanhã"
      subtitulo={formatarDataLonga(amanha)}
      aoFechar={aoFechar}
    >
      {erro && (
        <ErroAoCarregar
          codigo={erro}
          aoTentarDeNovo={() => {
            setErro(null)
            setLista(null)
            setVersao(versao + 1)
          }}
        />
      )}
      {!erro && !lista && (
        <>
          <p className="sr-only" role="status">
            Carregando os clientes de amanhã
          </p>
          <Esqueleto classes="h-20 w-full" />
          <Esqueleto classes="h-20 w-full" />
        </>
      )}
      {!erro && lista && lista.length === 0 && <p>Nenhum cliente agendado para amanhã.</p>}
      {!erro && comCelular.length > 0 && (
        <>
          <p className="text-texto-suave" role="status">
            {quantosEnviados} de {comCelular.length} {comCelular.length === 1 ? 'lembrete enviado' : 'lembretes enviados'}
          </p>
          <ul className="flex max-h-[55vh] flex-col gap-2 overflow-y-auto">
            {comCelular.map((agendamento) => {
              const enviado = enviados.includes(agendamento.id)
              const hora = partesEmSaoPaulo(agendamento.inicio).hora
              const telefone = apenasDigitosDoCelular(agendamento.cliente.telefone)
              return (
                <li key={agendamento.id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
                  <div className="flex items-start justify-between gap-2">
                    <p>
                      <span className="block font-semibold">
                        {hora} · {agendamento.cliente.nome}
                      </span>
                      <span className="block text-texto-suave">
                        {nomeDosServicos(agendamento)}
                        {mostrarProfissional && agendamento.profissional ? ' · com ' + agendamento.profissional.nome : ''}
                      </span>
                    </p>
                    {enviado && (
                      <span className="inline-flex shrink-0 items-center gap-1 rounded-full border-2 border-principal px-2 py-0.5 text-base font-semibold text-principal">
                        <Check className="size-4" aria-hidden="true" />
                        Enviado
                      </span>
                    )}
                  </div>
                  <a
                    href={linkDoWhatsapp('55' + telefone, mensagemDeLembrete(agendamento, nomeDoSalao))}
                    target="_blank"
                    rel="noopener noreferrer"
                    onClick={() => marcarEnviado(agendamento.id)}
                    className={`flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal px-4 font-semibold ${
                      enviado ? 'bg-superficie text-principal' : 'bg-principal text-sobre-principal'
                    }`}
                  >
                    <MessageCircle className="size-5 shrink-0" aria-hidden="true" />
                    {enviado ? 'Enviar de novo' : 'Lembrar pelo WhatsApp'}
                    <span className="sr-only">
                      {' '}
                      {agendamento.cliente.nome} (abre em outra janela)
                    </span>
                  </a>
                </li>
              )
            })}
          </ul>
        </>
      )}
      {!erro && semCelular.length > 0 && (
        <div className="flex flex-col gap-1">
          <p className="font-semibold">Sem celular</p>
          <ul className="flex flex-col gap-1 text-texto-suave">
            {semCelular.map((agendamento) => (
              <li key={agendamento.id}>
                {partesEmSaoPaulo(agendamento.inicio).hora} · {agendamento.cliente.nome}
              </li>
            ))}
          </ul>
        </div>
      )}
    </PainelInferior>
  )
}

export default LembretesDeAmanha
