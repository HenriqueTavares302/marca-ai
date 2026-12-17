import { useEffect, useRef, useState } from 'react'
import { ArrowLeft, KeyRound } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoSenha from '../../components/CampoSenha.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import VerificacaoHumana from '../../components/VerificacaoHumana.jsx'
import { useVerificacaoHumana } from '../../hooks/useVerificacaoHumana.js'
import { trocarSenhaDoAdmin } from '../../data/supabase/admin.js'
import { errosDaTrocaDeSenha, errosDoAcesso, mensagemDoAdmin, tamanhoMinimoDaSenha } from '../../utils/admin.js'
import { verificacaoConfigurada } from '../../utils/verificacaoHumana.js'

const camposVazios = { atual: '', nova: '', repetida: '' }

function TrocarSenhaDoAdmin({ aoVoltar }) {
  const titulo = useRef(null)
  const [senhas, setSenhas] = useState(camposVazios)
  const [tentou, setTentou] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [erroGeral, setErroGeral] = useState('')
  const [trocada, setTrocada] = useState(false)
  const verificacao = useVerificacaoHumana('trocar-senha-admin')

  useEffect(() => {
    titulo.current.focus()
  }, [])

  const erros = errosDaTrocaDeSenha(senhas)
  const visiveis = tentou ? erros : camposVazios

  function mudar(campo, valor) {
    setSenhas({ ...senhas, [campo]: valor })
  }

  async function aoEnviar(evento) {
    evento.preventDefault()
    if (enviando) return
    setTentou(true)
    setErroGeral('')
    setTrocada(false)
    const primeiro = ['atual', 'nova', 'repetida'].find((campo) => erros[campo])
    if (primeiro) {
      document.getElementById('admin-senha-' + primeiro).focus()
      return
    }
    setEnviando(true)
    const token = await verificacao.obterToken()
    if (verificacaoConfigurada() && !token) {
      setEnviando(false)
      setErroGeral(mensagemDoAdmin(verificacao.precisaDeToque() ? 'precisa_de_toque' : 'verificacao_indisponivel'))
      return
    }
    const resultado = await trocarSenhaDoAdmin(senhas.atual, senhas.nova, token)
    verificacao.renovar()
    setEnviando(false)
    setTentou(false)
    if (resultado.erro) {
      setSenhas({ ...senhas, atual: '' })
      if (!errosDoAcesso.includes(resultado.erro)) setErroGeral(mensagemDoAdmin(resultado.erro))
      return
    }
    setSenhas(camposVazios)
    setTrocada(true)
  }

  return (
    <section className="mx-auto flex w-full max-w-sm flex-col gap-6">
      <button
        type="button"
        onClick={aoVoltar}
        className="flex min-h-12 items-center gap-2 self-start font-semibold text-principal underline underline-offset-4"
      >
        <ArrowLeft className="size-5" aria-hidden="true" />
        Voltar para os salões
      </button>

      <h1 ref={titulo} tabIndex={-1} className="text-3xl font-semibold">
        Trocar a senha
      </h1>

      {trocada && (
        <p role="status" className="font-semibold text-principal">
          Senha trocada. Use a senha nova na próxima vez que entrar.
        </p>
      )}

      <form noValidate onSubmit={aoEnviar} className="flex flex-col gap-4">
        <CampoSenha
          id="admin-senha-atual"
          rotulo="Senha atual"
          valor={senhas.atual}
          aoMudar={(texto) => mudar('atual', texto)}
          erro={visiveis.atual}
          autoCompletar="current-password"
        />
        <CampoSenha
          id="admin-senha-nova"
          rotulo="Senha nova"
          valor={senhas.nova}
          aoMudar={(texto) => mudar('nova', texto)}
          erro={visiveis.nova}
          ajuda={'Pelo menos ' + tamanhoMinimoDaSenha + ' caracteres.'}
          autoCompletar="new-password"
        />
        <CampoSenha
          id="admin-senha-repetida"
          rotulo="Repita a senha nova"
          valor={senhas.repetida}
          aoMudar={(texto) => mudar('repetida', texto)}
          erro={visiveis.repetida}
          autoCompletar="new-password"
        />

        <VerificacaoHumana verificacao={verificacao} />

        {erroGeral && (
          <div role="alert">
            <MensagemErro texto={erroGeral} />
          </div>
        )}

        <Botao tipo="submit" larguraTotal grande carregando={enviando}>
          {!enviando && <KeyRound className="size-5" aria-hidden="true" />}
          Trocar a senha
        </Botao>
      </form>
    </section>
  )
}

export default TrocarSenhaDoAdmin
