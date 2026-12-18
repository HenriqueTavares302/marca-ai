import { useState } from 'react'
import { KeyRound, LogOut, QrCode as IconeDoQrCode } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import QrCode from '../../components/QrCode.jsx'
import { confirmarCodigo, prepararAutenticador } from '../../data/supabase/admin.js'
import { erroDoCodigoDigitado, mensagemDoAdmin, segredoEmGrupos } from '../../utils/admin.js'
import { nomeDaMarca } from '../../utils/marca.js'

function CodigoDoAutenticador({ cadastrar, fatorId, aoConfirmar, aoSair }) {
  const [autenticador, setAutenticador] = useState(null)
  const [preparando, setPreparando] = useState(false)
  const [codigo, setCodigo] = useState('')
  const [erroDoCampo, setErroDoCampo] = useState('')
  const [erroGeral, setErroGeral] = useState('')
  const [enviando, setEnviando] = useState(false)

  async function mostrarQrCode() {
    if (preparando) return
    setPreparando(true)
    setErroGeral('')
    const resultado = await prepararAutenticador()
    setPreparando(false)
    if (resultado.erro) {
      setErroGeral(mensagemDoAdmin(resultado.erro))
      return
    }
    setAutenticador(resultado)
  }

  async function aoEnviar(evento) {
    evento.preventDefault()
    if (enviando) return
    setErroGeral('')
    const erro = erroDoCodigoDigitado(codigo)
    setErroDoCampo(erro)
    if (erro) {
      document.getElementById('admin-codigo').focus()
      return
    }
    const fator = cadastrar ? autenticador && autenticador.fatorId : fatorId
    if (!fator) return
    setEnviando(true)
    const resultado = await confirmarCodigo(fator, codigo)
    setCodigo('')
    setEnviando(false)
    if (resultado.erro) {
      setErroGeral(mensagemDoAdmin(resultado.erro))
      return
    }
    setAutenticador(null)
    aoConfirmar()
  }

  function sair() {
    setAutenticador(null)
    setCodigo('')
    aoSair()
  }

  const podeDigitar = !cadastrar || autenticador

  return (
    <section className="mx-auto flex w-full max-w-sm flex-col gap-6">
      <h1 className="text-3xl font-semibold">{cadastrar ? 'Cadastrar o autenticador' : 'Código do autenticador'}</h1>

      {cadastrar && !autenticador && (
        <div className="flex flex-col gap-4">
          <p className="text-texto-suave">
            Esta conta ainda não tem autenticador. Tenha à mão um app autenticador no celular e toque no botão para ver o QR Code.
          </p>
          <p className="font-semibold">
            Esta área é só da conta de administração do {nomeDaMarca}. Se você é de um salão, saia e entre pela área do salão.
          </p>
          <Botao larguraTotal carregando={preparando} aoClicar={mostrarQrCode}>
            {!preparando && <IconeDoQrCode className="size-5" aria-hidden="true" />}
            Mostrar o QR Code
          </Botao>
        </div>
      )}

      {cadastrar && autenticador && (
        <div className="flex flex-col items-center gap-4">
          <p className="text-texto-suave">No app autenticador, leia o QR Code e depois digite abaixo os 6 números que ele mostrar.</p>
          <QrCode texto={autenticador.endereco} rotulo="QR Code do autenticador" classes="size-64" />
          <div className="flex w-full flex-col gap-1">
            <p className="font-medium">Ou digite este código no app:</p>
            <p className="rounded-xl border-2 border-borda bg-superficie p-3 font-mono text-lg break-all">
              {segredoEmGrupos(autenticador.segredo)}
            </p>
          </div>
        </div>
      )}

      {!cadastrar && <p className="text-texto-suave">Digite os 6 números que aparecem agora no app autenticador.</p>}

      {podeDigitar && (
        <form noValidate onSubmit={aoEnviar} className="flex flex-col gap-4">
          <CampoTexto
            id="admin-codigo"
            rotulo="Código de 6 números"
            valor={codigo}
            aoMudar={(texto) => setCodigo(texto.replace(/\D/g, '').slice(0, 6))}
            erro={erroDoCampo}
            obrigatorio
            modoDeEntrada="numeric"
            autoCompletar="one-time-code"
            limite={6}
          />
          <Botao tipo="submit" larguraTotal grande carregando={enviando}>
            {!enviando && <KeyRound className="size-5" aria-hidden="true" />}
            Confirmar
          </Botao>
        </form>
      )}

      {erroGeral && (
        <div role="alert">
          <MensagemErro texto={erroGeral} />
        </div>
      )}

      <Botao variante="secundario" larguraTotal aoClicar={sair}>
        <LogOut className="size-5" aria-hidden="true" />
        Sair
      </Botao>
    </section>
  )
}

export default CodigoDoAutenticador
