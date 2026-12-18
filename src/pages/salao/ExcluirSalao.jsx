import { useEffect, useState } from 'react'
import { Trash2, TriangleAlert } from 'lucide-react'
import BaixarDadosDoSalao from '../../components/BaixarDadosDoSalao.jsx'
import Botao from '../../components/Botao.jsx'
import CampoSenha from '../../components/CampoSenha.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import VerificacaoHumana from '../../components/VerificacaoHumana.jsx'
import { buscarMinhaAssinatura, pedirExclusaoDoSalao } from '../../data/consultas.js'
import { mensagemDoErro } from '../../data/supabase/erros.js'
import { useVerificacaoHumana } from '../../hooks/useVerificacaoHumana.js'
import { linkDigitadoConfere, mensagemDaAssinatura } from '../../utils/assinatura.js'
import { papelLogado, slugLogado } from '../../utils/sessao.js'
import { verificacaoConfigurada } from '../../utils/verificacaoHumana.js'

function ExcluirSalao() {
  const slug = slugLogado()
  const dono = papelLogado() === 'dono'
  const [status, setStatus] = useState(null)
  const [link, setLink] = useState('')
  const [senha, setSenha] = useState('')
  const [tentou, setTentou] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const verificacao = useVerificacaoHumana('excluir-salao')

  useEffect(() => {
    if (!dono) return
    let ativo = true
    buscarMinhaAssinatura()
      .then((assinatura) => {
        if (ativo) setStatus(assinatura ? assinatura.status : 'desconhecido')
      })
      .catch(() => {
        if (ativo) setStatus('desconhecido')
      })
    return () => {
      ativo = false
    }
  }, [dono])

  if (!dono) return <p className="text-texto-suave">Só o dono do salão pode pedir a exclusão.</p>
  if (status === null) return <Esqueleto classes="h-64 w-full" />
  if (status === 'isenta') return <p>Este salão é isento. Para excluir, fale com o suporte.</p>

  const erroDoLink = !link.trim() ? 'Digite o link do salão.' : linkDigitadoConfere(link, slug) ? '' : 'O link digitado não é o do seu salão.'
  const erroDaSenha = senha.length === 0 ? 'Digite sua senha.' : ''

  async function aoEnviar(evento) {
    evento.preventDefault()
    if (enviando) return
    setTentou(true)
    setErro('')
    if (erroDoLink) {
      document.getElementById('campo-link-do-salao').focus()
      return
    }
    if (erroDaSenha) {
      document.getElementById('campo-senha-da-exclusao').focus()
      return
    }
    setEnviando(true)
    const token = await verificacao.obterToken()
    if (verificacaoConfigurada() && !token) {
      setEnviando(false)
      setErro(mensagemDaAssinatura(verificacao.precisaDeToque() ? 'precisa_de_toque' : 'verificacao_indisponivel'))
      return
    }
    const resultado = await pedirExclusaoDoSalao(link.trim().toLowerCase(), senha, token)
    verificacao.renovar()
    setEnviando(false)
    setSenha('')
    setTentou(false)
    if (resultado.erro) setErro(mensagemDaAssinatura(resultado.erro, mensagemDoErro(resultado.erro)))
  }

  return (
    <div className="flex flex-col gap-5">
      <section aria-labelledby="titulo-antes" className="flex flex-col gap-3 rounded-2xl border-2 border-perigo bg-superficie p-4">
        <h2 id="titulo-antes" className="flex items-start gap-2 text-xl font-semibold">
          <TriangleAlert className="mt-1 size-5 shrink-0 text-perigo" aria-hidden="true" />
          Antes de continuar
        </h2>
        <ul className="flex list-disc flex-col gap-2 pl-6">
          <li>Assim que você pedir, o painel e a vitrine fecham.</li>
          <li>Você tem 30 dias para desistir.</li>
          <li>Depois disso, o salão, a agenda, os clientes, os serviços e as fotos são apagados. Não dá para desfazer.</li>
          <li>Se quiser guardar uma cópia, baixe os dados antes.</li>
        </ul>
      </section>

      <BaixarDadosDoSalao slug={slug} />

      <form noValidate onSubmit={aoEnviar} className="flex flex-col gap-4">
        <CampoTexto
          id="campo-link-do-salao"
          rotulo="Digite o link do salão para confirmar"
          ajuda={'O link do seu salão é: ' + slug}
          valor={link}
          aoMudar={setLink}
          erro={tentou ? erroDoLink : ''}
          autoCompletar="off"
          limite={60}
        />
        <CampoSenha
          id="campo-senha-da-exclusao"
          rotulo="Sua senha"
          ajuda="A mesma que você usa para entrar no app."
          valor={senha}
          aoMudar={setSenha}
          erro={tentou ? erroDaSenha : ''}
          autoCompletar="current-password"
        />
        <VerificacaoHumana verificacao={verificacao} />
        {erro && (
          <div role="alert">
            <MensagemErro texto={erro} />
          </div>
        )}
        <Botao tipo="submit" variante="perigo" larguraTotal grande carregando={enviando}>
          {!enviando && <Trash2 className="size-5" aria-hidden="true" />}
          Pedir a exclusão do salão
        </Botao>
      </form>
    </div>
  )
}

export default ExcluirSalao
