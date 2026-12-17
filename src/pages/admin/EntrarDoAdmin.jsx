import { useState } from 'react'
import { LogIn } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoSenha from '../../components/CampoSenha.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import VerificacaoHumana from '../../components/VerificacaoHumana.jsx'
import { useVerificacaoHumana } from '../../hooks/useVerificacaoHumana.js'
import { entrarComoAdmin } from '../../data/supabase/admin.js'
import { mensagemDoAdmin } from '../../utils/admin.js'
import { erroDoEmail } from '../../utils/sessao.js'
import { verificacaoConfigurada } from '../../utils/verificacaoHumana.js'

function EntrarDoAdmin({ aviso, aoEntrar }) {
  const [email, setEmail] = useState('')
  const [senha, setSenha] = useState('')
  const [tentou, setTentou] = useState(false)
  const [entrando, setEntrando] = useState(false)
  const [erroGeral, setErroGeral] = useState('')
  const verificacao = useVerificacaoHumana('entrar-admin')

  const erroEmail = tentou ? erroDoEmail(email) : ''
  const erroSenha = tentou && senha.length === 0 ? 'Digite sua senha.' : ''

  async function aoEnviar(evento) {
    evento.preventDefault()
    if (entrando) return
    setTentou(true)
    setErroGeral('')
    if (erroDoEmail(email)) {
      document.getElementById('admin-email').focus()
      return
    }
    if (senha.length === 0) {
      document.getElementById('admin-senha').focus()
      return
    }
    setEntrando(true)
    const token = await verificacao.obterToken()
    if (verificacaoConfigurada() && !token) {
      setEntrando(false)
      setErroGeral(mensagemDoAdmin(verificacao.precisaDeToque() ? 'precisa_de_toque' : 'verificacao_indisponivel'))
      return
    }
    const resultado = await entrarComoAdmin(email, senha, token)
    verificacao.renovar()
    setSenha('')
    setEntrando(false)
    if (resultado.erro) {
      setTentou(false)
      setErroGeral(mensagemDoAdmin(resultado.erro))
      return
    }
    aoEntrar()
  }

  return (
    <section className="mx-auto flex w-full max-w-sm flex-col gap-6">
      <h1 className="text-3xl font-semibold">Entrar</h1>

      {aviso && (
        <div role="alert">
          <MensagemErro texto={aviso} />
        </div>
      )}

      <form noValidate onSubmit={aoEnviar} className="flex flex-col gap-4">
        <CampoTexto
          id="admin-email"
          rotulo="E-mail"
          tipo="email"
          valor={email}
          aoMudar={setEmail}
          erro={erroEmail}
          obrigatorio
          modoDeEntrada="email"
          autoCompletar="username"
          limite={120}
        />

        <CampoSenha
          id="admin-senha"
          rotulo="Senha"
          valor={senha}
          aoMudar={setSenha}
          erro={erroSenha}
          autoCompletar="current-password"
        />

        <VerificacaoHumana verificacao={verificacao} />

        {erroGeral && (
          <div role="alert">
            <MensagemErro texto={erroGeral} />
          </div>
        )}

        <Botao tipo="submit" larguraTotal grande carregando={entrando}>
          {!entrando && <LogIn className="size-5" aria-hidden="true" />}
          {entrando ? 'Entrando...' : 'Entrar'}
        </Botao>
      </form>
    </section>
  )
}

export default EntrarDoAdmin
