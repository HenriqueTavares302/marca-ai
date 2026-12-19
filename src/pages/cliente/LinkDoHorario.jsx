import { useEffect, useId, useState } from 'react'
import { Navigate, useLocation, useParams } from 'react-router-dom'
import { CalendarCheck, Check, ChevronDown, Info, LogIn, MessageCircle, UserCheck } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import ConviteParaInstalar from '../../components/ConviteParaInstalar.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import VerificacaoHumana from '../../components/VerificacaoHumana.jsx'
import { useVerificacaoHumana } from '../../hooks/useVerificacaoHumana.js'
import { buscarSalao, usarLinkDoHorario } from '../../data/consultas.js'
import { contaAberta } from '../../data/supabase/contaDoCliente.js'
import { esquecerLinkDoHorario, guardarLinkDoHorario, lerLinkDoHorario, tokenDoLinkValido } from '../../data/supabase/linkDoHorario.js'
import { caminho } from '../../lib/salao.js'
import { formatarDataLonga, linkDoWhatsapp } from '../../utils/formatos.js'
import { partesEmSaoPaulo } from '../../utils/fuso.js'
import {
  avisoDentroDoWhatsapp,
  linkPedeOSalao,
  mensagemDoLinkDoHorario,
  passosParaAbrirNoNavegador,
} from '../../utils/linkDoHorario.js'
import { profissionalLogado } from '../../utils/sessao.js'

function tokenDoEndereco(hash) {
  const token = String(hash || '').replace(/^#/, '')
  return tokenDoLinkValido(token) ? token : null
}

function ComoAbrirNoNavegador() {
  const [aberto, setAberto] = useState(false)
  const idDosPassos = useId()
  return (
    <div className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
      <p className="flex items-start gap-2">
        <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
        {avisoDentroDoWhatsapp}
      </p>
      <button
        type="button"
        onClick={() => setAberto(!aberto)}
        aria-expanded={aberto}
        aria-controls={idDosPassos}
        className="flex min-h-12 items-center justify-between gap-2 text-left font-semibold text-principal"
      >
        Como abrir no navegador
        <ChevronDown className={`size-5 shrink-0 ${aberto ? 'rotate-180' : ''}`} aria-hidden="true" />
      </button>
      {aberto && (
        <ol id={idDosPassos} className="flex list-decimal flex-col gap-2 pl-5">
          {passosParaAbrirNoNavegador.map((passo) => (
            <li key={passo}>{passo}</li>
          ))}
        </ol>
      )}
    </div>
  )
}

function HorarioGuardado({ agendamento }) {
  const inicio = partesEmSaoPaulo(agendamento.inicio)
  const servicos = Array.isArray(agendamento.servicos) ? agendamento.servicos.map((item) => item.nome).join(' + ') : ''
  return (
    <li className="flex items-start gap-2">
      <CalendarCheck className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
      <span>
        <span className="block font-semibold">
          {formatarDataLonga(inicio.data)}, às {inicio.hora}
        </span>
        <span className="block">
          {servicos || 'Atendimento'}
          {agendamento.profissional && agendamento.profissional.nome ? ' · com ' + agendamento.profissional.nome : ''}
        </span>
      </span>
    </li>
  )
}

function LinkDoHorario() {
  const { slug } = useParams()
  const { hash } = useLocation()
  const doEndereco = tokenDoEndereco(hash)
  const [token] = useState(() => {
    if (doEndereco) {
      guardarLinkDoHorario(slug, doEndereco)
      return doEndereco
    }
    return lerLinkDoHorario(slug)
  })
  const [salao, setSalao] = useState(null)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState(token ? null : 'link_invalido')
  const [aviso, setAviso] = useState('')
  const [guardados, setGuardados] = useState(null)
  const [naConta, setNaConta] = useState(false)
  const [semConta, setSemConta] = useState(false)
  const verificacao = useVerificacaoHumana('usar_link')

  useEffect(() => {
    let valido = true
    buscarSalao()
      .then((dados) => {
        if (valido) setSalao(dados)
      })
      .catch(() => {
        if (valido) setSalao(null)
      })
    return () => {
      valido = false
    }
  }, [])

  useEffect(() => {
    if (!guardados || profissionalLogado() !== null) return
    let valido = true
    contaAberta().then((conta) => {
      if (valido) setSemConta(!conta)
    })
    return () => {
      valido = false
    }
  }, [guardados])

  if (hash) return <Navigate to={caminho('/horario')} replace />

  async function usar() {
    setEnviando(true)
    setAviso('')
    const tokenDaVerificacao = await verificacao.obterToken()
    if (!tokenDaVerificacao) {
      setEnviando(false)
      setAviso(
        verificacao.precisaDeToque()
          ? 'Toque no quadrado "Confirme que você é humano", acima do botão, e depois tente de novo.'
          : mensagemDoLinkDoHorario('verificacao_indisponivel'),
      )
      return
    }
    const resultado = await usarLinkDoHorario(slug, token, tokenDaVerificacao)
    verificacao.renovar()
    setEnviando(false)
    if (resultado.erro) {
      if (linkPedeOSalao(resultado.erro)) {
        if (resultado.erro !== 'muitos_pedidos') esquecerLinkDoHorario()
        setErro(resultado.erro)
      } else {
        setAviso(mensagemDoLinkDoHorario(resultado.erro))
      }
      return
    }
    esquecerLinkDoHorario()
    setNaConta(Boolean(resultado.naConta))
    setGuardados(resultado.agendamentos)
  }

  const nomeDoSalao = salao ? salao.nome : 'salão'

  if (guardados) {
    const varios = guardados.length > 1
    return (
      <>
        <section className="flex flex-col items-center gap-3 pt-4 text-center" role="status">
          <span className="flex size-20 items-center justify-center rounded-full bg-principal text-sobre-principal ring-4 ring-destaque ring-offset-4 ring-offset-fundo">
            <Check className="size-10" strokeWidth={3} aria-hidden="true" />
          </span>
          <h2 className="text-3xl font-semibold">{varios ? 'Horários guardados neste celular' : 'Horário guardado neste celular'}</h2>
        </section>

        {semConta && (
          <div className="flex flex-col gap-3 rounded-2xl border-2 border-principal bg-superficie p-4">
            <p className="font-semibold">
              {varios
                ? 'Para ver estes horários em outro celular ou no app instalado, entre com seu e-mail.'
                : 'Para ver este horário em outro celular ou no app instalado, entre com seu e-mail.'}
            </p>
            <Botao para={caminho('/entrar')} larguraTotal grande>
              <LogIn className="size-6" aria-hidden="true" />
              Entrar com e-mail
            </Botao>
          </div>
        )}

        <Card>
          <ul className="flex flex-col gap-3">
            {guardados.map((agendamento) => (
              <HorarioGuardado key={agendamento.id} agendamento={agendamento} />
            ))}
          </ul>
          {naConta && (
            <p className="flex items-start gap-2">
              <UserCheck className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
              {varios ? 'Estes horários também ficaram guardados na sua conta.' : 'Este horário também ficou guardado na sua conta.'}
            </p>
          )}
        </Card>

        <Botao para={caminho('/meus-agendamentos')} variante={semConta ? 'secundario' : 'principal'} larguraTotal grande>
          Ver meus agendamentos
        </Botao>

        <ConviteParaInstalar semConta={semConta} onde="sucesso" />
      </>
    )
  }

  if (erro) {
    return (
      <Card>
        <p className="text-xl font-semibold" role="alert">
          {mensagemDoLinkDoHorario(erro)}
        </p>
        {salao && salao.whatsapp && (
          <Botao larguraTotal linkExterno={linkDoWhatsapp(salao.whatsapp)}>
            <MessageCircle className="size-5" aria-hidden="true" />
            Chamar o salão no WhatsApp
          </Botao>
        )}
        <Botao para={caminho('/')} variante="secundario" larguraTotal>
          Ver o salão
        </Botao>
      </Card>
    )
  }

  return (
    <>
      <section className="flex flex-col gap-2">
        <h2 className="text-2xl font-semibold">Seu horário no {nomeDoSalao}</h2>
        <p>O salão mandou este link para você ver e acompanhar seu horário neste celular.</p>
        <p className="text-texto-suave">O link funciona uma vez. Depois, o horário fica em Meus agendamentos.</p>
      </section>

      <ComoAbrirNoNavegador />

      <VerificacaoHumana verificacao={verificacao} />
      {aviso && <MensagemErro texto={aviso} />}
      <Botao larguraTotal grande carregando={enviando} aoClicar={usar}>
        {!enviando && <CalendarCheck className="size-6" aria-hidden="true" />}
        Ver meu horário
      </Botao>
    </>
  )
}

export default LinkDoHorario
