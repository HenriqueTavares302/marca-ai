import { useEffect, useRef, useState } from 'react'
import { Navigate, useNavigate } from 'react-router-dom'
import { LogIn, MailCheck, RotateCcw, Send } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import TelaDeAcesso from '../../components/TelaDeAcesso.jsx'
import VerificacaoHumana from '../../components/VerificacaoHumana.jsx'
import { confirmarCodigo, contaAberta, pedirCodigo } from '../../data/supabase/contaDoCliente.js'
import { useVerificacaoHumana } from '../../hooks/useVerificacaoHumana.js'
import {
  apenasDigitosDoCodigo,
  erroDoCodigo,
  mensagemDaConta,
  segundosQueFaltam,
} from '../../utils/contaDoCliente.js'
import { erroDoEmail, profissionalLogado } from '../../utils/sessao.js'
import { verificacaoConfigurada } from '../../utils/verificacaoHumana.js'
import { caminho, caminhoDoLoginDoSalao, slugDoEndereco } from '../../lib/salao.js'

function AreaDoSalaoAberta() {
  return (
    <div className="flex flex-col gap-4 rounded-2xl border-2 border-borda bg-superficie p-4">
      <p className="font-semibold">Você está na área do salão neste aparelho.</p>
      <p>Para entrar como cliente, saia da área do salão primeiro (Ajustes → Sair).</p>
      <Botao para="/salao" larguraTotal>
        Ir para a área do salão
      </Botao>
    </div>
  )
}

function EntrarCliente() {
  const navegar = useNavigate()
  const [conferindo, setConferindo] = useState(true)
  const [jaEntrou, setJaEntrou] = useState(false)
  const [etapa, setEtapa] = useState('email')
  const [email, setEmail] = useState('')
  const [codigo, setCodigo] = useState('')
  const [tocado, setTocado] = useState(false)
  const [tentou, setTentou] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [entrando, setEntrando] = useState(false)
  const [erro, setErro] = useState('')
  const [daEquipe, setDaEquipe] = useState(false)
  const [enviadoEm, setEnviadoEm] = useState(null)
  const [agora, setAgora] = useState(Date.now)
  const tituloDoCodigo = useRef(null)
  const verificacao = useVerificacaoHumana('entrar-cliente')
  const areaDoSalao = profissionalLogado() !== null

  useEffect(() => {
    let ativo = true
    contaAberta().then((conta) => {
      if (!ativo) return
      setJaEntrou(Boolean(conta))
      setConferindo(false)
    })
    return () => {
      ativo = false
    }
  }, [])

  const faltam = segundosQueFaltam(enviadoEm, agora)

  useEffect(() => {
    if (faltam === 0) return
    const relogio = setTimeout(() => setAgora(Date.now()), 1000)
    return () => clearTimeout(relogio)
  }, [faltam, agora])

  useEffect(() => {
    if (etapa === 'codigo' && tituloDoCodigo.current) tituloDoCodigo.current.focus()
  }, [etapa])

  if (jaEntrou) {
    return <Navigate to={caminho('/meus-agendamentos')} replace />
  }

  const erroEmail = erroDoEmail(email)
  const erroEmailVisivel = tocado || tentou ? erroEmail : ''
  const erroCodigo = erroDoCodigo(codigo)
  const erroCodigoVisivel = tentou ? erroCodigo : ''

  async function enviarCodigo() {
    setErro('')
    setDaEquipe(false)
    setEnviando(true)
    const token = await verificacao.obterToken()
    if (verificacaoConfigurada() && !token) {
      setEnviando(false)
      const toque = verificacao.precisaDeToque()
      setErro(mensagemDaConta(toque ? 'precisa_de_toque' : 'verificacao_indisponivel'))
      if (!toque) verificacao.renovar()
      return false
    }
    const resultado = await pedirCodigo(email.trim(), token)
    verificacao.renovar()
    setEnviando(false)
    if (resultado.erro) {
      setErro(mensagemDaConta(resultado.erro))
      return false
    }
    setEnviadoEm(Date.now())
    setAgora(Date.now())
    return true
  }

  async function aoEnviarEmail(evento) {
    evento.preventDefault()
    if (enviando) return
    setTentou(true)
    if (erroEmail) {
      document.getElementById('campo-email').focus()
      return
    }
    if (await enviarCodigo()) {
      setTentou(false)
      setCodigo('')
      setEtapa('codigo')
    }
  }

  async function aoEntrar(evento) {
    evento.preventDefault()
    if (entrando) return
    setTentou(true)
    setErro('')
    setDaEquipe(false)
    if (erroCodigo) {
      document.getElementById('campo-codigo').focus()
      return
    }
    setEntrando(true)
    const resultado = await confirmarCodigo(email, apenasDigitosDoCodigo(codigo))
    setEntrando(false)
    if (resultado.erro) {
      setCodigo('')
      setTentou(false)
      if (resultado.erro === 'conta_da_equipe') {
        setDaEquipe(true)
        setEtapa('email')
      }
      setErro(mensagemDaConta(resultado.erro))
      return
    }
    navegar(caminho('/meus-agendamentos'), { replace: true, state: { aviso: 'Pronto! Seus agendamentos estão na sua conta.' } })
  }

  async function reenviar() {
    if (enviando || faltam > 0) return
    setCodigo('')
    setTentou(false)
    await enviarCodigo()
  }

  function usarOutroEmail() {
    setEtapa('email')
    setCodigo('')
    setErro('')
    setTentou(false)
    setEnviadoEm(null)
  }

  const mensagemDeErro = erro && (
    <div role="alert" className="flex flex-col gap-3">
      <MensagemErro texto={erro} />
      {daEquipe && (
        <Botao para={caminhoDoLoginDoSalao(slugDoEndereco())} variante="secundario" larguraTotal>
          Entrar como profissional
        </Botao>
      )}
    </div>
  )

  return (
    <TelaDeAcesso titulo="Entrar" voltarPara={caminho('/')} textoDoVoltar="Voltar para a vitrine">
      {areaDoSalao ? (
        <AreaDoSalaoAberta />
      ) : conferindo ? (
        <p role="status" className="text-center text-texto-suave">
          Carregando
        </p>
      ) : etapa === 'email' ? (
        <form noValidate onSubmit={aoEnviarEmail} className="flex flex-col gap-4">
          <p>
            Entre com seu e-mail para ver seus agendamentos em qualquer celular ou computador. Não precisa de senha:
            mandamos um código.
          </p>
          <p className="text-texto-suave">Para agendar, não precisa entrar.</p>
          <CampoTexto
            id="campo-email"
            rotulo="E-mail"
            tipo="email"
            valor={email}
            aoMudar={setEmail}
            aoSair={() => setTocado(true)}
            erro={erroEmailVisivel}
            placeholder="nome@exemplo.com"
            obrigatorio
            modoDeEntrada="email"
            autoCompletar="email"
            limite={120}
          />

          <VerificacaoHumana verificacao={verificacao} />

          {mensagemDeErro}

          <Botao tipo="submit" larguraTotal grande carregando={enviando}>
            {!enviando && <Send className="size-5" aria-hidden="true" />}
            {enviando ? 'Enviando...' : 'Enviar código'}
          </Botao>
        </form>
      ) : (
        <>
          <form noValidate onSubmit={aoEntrar} className="flex flex-col gap-4">
            <h2 ref={tituloDoCodigo} tabIndex={-1} className="flex items-center gap-2 text-2xl font-semibold">
              <MailCheck className="size-6 shrink-0 text-principal" aria-hidden="true" />
              Confira seu e-mail
            </h2>
            <p>
              Digite o código de 6 números que enviamos para{' '}
              <span className="font-semibold break-all">{email.trim()}</span>. Ele vale por 1 hora.
            </p>
            <CampoTexto
              id="campo-codigo"
              rotulo="Código"
              valor={codigo}
              aoMudar={(texto) => setCodigo(apenasDigitosDoCodigo(texto))}
              erro={erroCodigoVisivel}
              placeholder="000000"
              obrigatorio
              modoDeEntrada="numeric"
              autoCompletar="one-time-code"
            />

            {mensagemDeErro}

            <Botao tipo="submit" larguraTotal grande carregando={entrando}>
              {!entrando && <LogIn className="size-5" aria-hidden="true" />}
              {entrando ? 'Entrando...' : 'Entrar'}
            </Botao>
          </form>

          <section className="flex flex-col gap-3" aria-label="Não recebeu o código?">
            <p className="text-texto-suave">Não chegou? Veja no lixo eletrônico (spam).</p>
            <VerificacaoHumana verificacao={verificacao} />
            <Botao variante="secundario" larguraTotal desabilitado={faltam > 0} carregando={enviando} aoClicar={reenviar}>
              {!enviando && <RotateCcw className="size-5" aria-hidden="true" />}
              {faltam > 0 ? 'Reenviar código em ' + faltam + ' s' : 'Reenviar código'}
            </Botao>
            <p className="sr-only" role="status">
              {enviadoEm && faltam === 0 ? 'Você já pode pedir outro código.' : ''}
            </p>
            <Botao variante="secundario" larguraTotal aoClicar={usarOutroEmail}>
              Usar outro e-mail
            </Botao>
          </section>
        </>
      )}
    </TelaDeAcesso>
  )
}

export default EntrarCliente
