import { useState } from 'react'
import { MailPlus, MailX, Send } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import Dialogo from './Dialogo.jsx'
import MensagemErro from './MensagemErro.jsx'
import { cancelarConvite, convidarProfissional } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import {
  erroDoEmailDoConvite,
  errosDoEmailDoConvite,
  mensagemDoErroDaEquipe,
  situacaoNaEquipe,
  textoDaSituacao,
} from '../utils/equipe.js'

function AcessoDoProfissional({ profissional, aoMudar }) {
  const situacao = situacaoNaEquipe(profissional)
  const [escrevendo, setEscrevendo] = useState(false)
  const [email, setEmail] = useState('')
  const [erroDoCampo, setErroDoCampo] = useState('')
  const [erro, setErro] = useState('')
  const [enviando, setEnviando] = useState(false)
  const [confirmandoCancelamento, setConfirmandoCancelamento] = useState(false)
  const [cancelando, setCancelando] = useState(false)

  function abrir(emailInicial) {
    setEmail(emailInicial)
    setErroDoCampo('')
    setErro('')
    setEscrevendo(true)
  }

  async function enviar() {
    const problema = erroDoEmailDoConvite(email)
    setErroDoCampo(problema)
    setErro('')
    if (problema) {
      document.getElementById('email-do-convite').focus()
      return
    }
    setEnviando(true)
    const resultado = await convidarProfissional(profissional.id, email)
    setEnviando(false)
    if (resultado.erro) {
      if (errosDoEmailDoConvite.includes(resultado.erro)) setErroDoCampo(mensagemDoErroDaEquipe(resultado.erro, mensagemDoErro))
      else setErro(mensagemDoErroDaEquipe(resultado.erro, mensagemDoErro))
      return
    }
    setEscrevendo(false)
    aoMudar('Convite enviado para ' + resultado.dados.email + '. O link vale por 1 hora.')
  }

  async function cancelar() {
    setCancelando(true)
    setErro('')
    const resultado = await cancelarConvite(profissional.id)
    setCancelando(false)
    setConfirmandoCancelamento(false)
    if (resultado.erro) {
      setErro(mensagemDoErroDaEquipe(resultado.erro, mensagemDoErro))
      return
    }
    aoMudar('Convite cancelado.')
  }

  return (
    <section className="flex flex-col gap-3 rounded-2xl border-2 border-borda p-3" aria-labelledby="titulo-do-acesso">
      <h2 id="titulo-do-acesso" className="text-lg font-semibold">
        Acesso ao app
      </h2>

      {situacao === 'desativado' && <p className="text-texto-suave">Profissional desativado não entra no app. Ative para convidar.</p>}
      {situacao === 'ativo' && (
        <p>
          Entra no app com
          <span className="block font-semibold break-all">{profissional.email}</span>
        </p>
      )}
      {situacao === 'convite' && (
        <>
          <p>
            {textoDaSituacao(profissional)} para
            <span className="block font-semibold break-all">{profissional.email}</span>
          </p>
          <p className="text-texto-suave">O link vale por 1 hora. Se venceu, reenvie.</p>
        </>
      )}
      {situacao === 'sem_acesso' && (
        <p className="text-texto-suave">Ainda não entra no app. Convide pelo e-mail que a pessoa usa no celular.</p>
      )}

      {escrevendo && (
        <>
          <CampoTexto
            id="email-do-convite"
            rotulo="E-mail do profissional"
            tipo="email"
            valor={email}
            aoMudar={(valor) => {
              setEmail(valor)
              setErroDoCampo('')
            }}
            erro={erroDoCampo}
            placeholder="nome@exemplo.com"
            modoDeEntrada="email"
            autoCompletar="off"
            limite={254}
            ajuda="Chega um e-mail com o link para criar a senha. Vale por 1 hora e só uma vez."
          />
          <Botao larguraTotal carregando={enviando} aoClicar={enviar}>
            {!enviando && <Send className="size-5" aria-hidden="true" />}
            {enviando ? 'Enviando...' : 'Enviar convite'}
          </Botao>
          <Botao variante="secundario" larguraTotal aoClicar={() => setEscrevendo(false)}>
            Voltar
          </Botao>
        </>
      )}

      {!escrevendo && situacao === 'sem_acesso' && (
        <Botao variante="secundario" larguraTotal aoClicar={() => abrir('')}>
          <MailPlus className="size-5" aria-hidden="true" />
          Convidar por e-mail
        </Botao>
      )}
      {!escrevendo && situacao === 'convite' && (
        <>
          <Botao variante="secundario" larguraTotal aoClicar={() => abrir(profissional.email || '')}>
            <Send className="size-5" aria-hidden="true" />
            Reenviar convite
          </Botao>
          <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoCancelamento(true)}>
            <MailX className="size-5" aria-hidden="true" />
            Cancelar convite
          </Botao>
        </>
      )}

      {erro && <MensagemErro texto={erro} />}

      <Dialogo aberto={confirmandoCancelamento} titulo="Cancelar o convite?" aoFechar={() => setConfirmandoCancelamento(false)}>
        <p className="text-texto-suave">O link enviado para {profissional.email} deixa de valer. Você pode convidar de novo depois.</p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoCancelamento(false)}>
            Manter o convite
          </Botao>
          <Botao variante="perigo" larguraTotal carregando={cancelando} aoClicar={cancelar}>
            Sim, cancelar
          </Botao>
        </div>
      </Dialogo>
    </section>
  )
}

export default AcessoDoProfissional
