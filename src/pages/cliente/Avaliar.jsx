import { useEffect, useState } from 'react'
import { Navigate, useParams } from 'react-router-dom'
import { CalendarPlus, CircleCheck } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import FormularioDeAvaliacao from '../../components/FormularioDeAvaliacao.jsx'
import { avaliarPeloLink, buscarAtendimentoDoLink } from '../../data/consultas.js'
import { esquecerTokenDoLink, guardarTokenDoLink, lerTokenDoLink, tokenValido } from '../../data/supabase/avaliacoes.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { mensagemDoErroDaAvaliacao } from '../../utils/avaliacao.js'
import { formatarDiaComData } from '../../utils/formatos.js'
import { caminho, caminhoDoSalao, slugDoEndereco, slugValido } from '../../lib/salao.js'

const errosDoLink = ['link_invalido', 'link_vencido', 'nao_encontrado']

function Avaliar() {
  const { token: tokenDoEndereco } = useParams()
  const [token] = useState(() => {
    if (tokenValido(tokenDoEndereco)) guardarTokenDoLink(tokenDoEndereco)
    else if (tokenDoEndereco) esquecerTokenDoLink()
    return tokenDoEndereco ? (tokenValido(tokenDoEndereco) ? tokenDoEndereco : null) : lerTokenDoLink()
  })
  const [atendimento, setAtendimento] = useState(null)
  const [problema, setProblema] = useState(null)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const [enviado, setEnviado] = useState(false)
  const [versao, setVersao] = useState(0)

  useEffect(() => {
    if (tokenDoEndereco) return
    let ativo = true
    async function carregar() {
      try {
        const dados = await buscarAtendimentoDoLink(token)
        if (ativo) {
          setAtendimento(dados)
          setProblema(null)
        }
      } catch (falha) {
        if (ativo) setProblema(codigoDoProblema(falha))
      }
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [token, tokenDoEndereco, versao])

  if (tokenDoEndereco) return <Navigate to={caminho('/avaliar')} replace />

  async function enviar(nota, comentario) {
    setEnviando(true)
    const resultado = await avaliarPeloLink(token, nota, comentario)
    setEnviando(false)
    if (resultado.erro) {
      setErro(mensagemDoErroDaAvaliacao(resultado.erro))
      if (resultado.erro === 'ja_avaliado') setAtendimento((atual) => ({ ...atual, avaliado: true }))
      return
    }
    esquecerTokenDoLink()
    setEnviado(true)
  }

  if (problema && !errosDoLink.includes(problema)) {
    return <ErroAoCarregar codigo={problema} aoTentarDeNovo={() => setVersao((atual) => atual + 1)} />
  }

  if (problema || !token) {
    return (
      <Card>
        <p className="font-semibold">{mensagemDoErroDaAvaliacao(problema || 'link_invalido')}</p>
        <p className="text-texto-suave">Se quiser, fale com o salão pelo WhatsApp.</p>
        <Botao para={caminho('/')} variante="secundario" larguraTotal>
          Ver o salão
        </Botao>
      </Card>
    )
  }

  if (!atendimento) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando o atendimento
        </p>
        <Esqueleto classes="h-24 w-full" />
        <Esqueleto classes="h-64 w-full" />
      </>
    )
  }

  if (slugValido(atendimento.slug) && atendimento.slug !== slugDoEndereco()) {
    return <Navigate to={caminhoDoSalao(atendimento.slug, '/avaliar')} replace />
  }

  if (enviado || atendimento.avaliado) {
    return (
      <Card>
        <p className="flex items-center gap-2 text-xl font-semibold">
          <CircleCheck className="size-6 shrink-0 text-principal" aria-hidden="true" />
          {enviado ? 'Obrigado! Sua avaliação foi enviada.' : 'Este atendimento já foi avaliado. Obrigado!'}
        </p>
        <p className="text-texto-suave">Quando quiser voltar ao {atendimento.salao}, é só agendar por aqui.</p>
        <Botao para={caminho('/servicos')} larguraTotal grande>
          <CalendarPlus className="size-6" aria-hidden="true" />
          Agendar horário
        </Botao>
      </Card>
    )
  }

  return (
    <>
      <section className="flex flex-col gap-1">
        <h2 className="text-2xl font-semibold">Como foi o seu atendimento?</h2>
        <p>
          {atendimento.servicos || 'Atendimento'} com {atendimento.profissional.split(' ')[0]}
        </p>
        <p className="text-texto-suave">
          {atendimento.salao} · {formatarDiaComData(atendimento.dia)}, às {atendimento.hora}
        </p>
      </section>
      <FormularioDeAvaliacao enviando={enviando} erro={erro} aoEnviar={enviar} />
    </>
  )
}

export default Avaliar
