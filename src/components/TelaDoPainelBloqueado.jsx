import { useEffect, useRef, useState } from 'react'
import { Lock, LogOut, RotateCcw, Undo2 } from 'lucide-react'
import AgendaDoPainelBloqueado from './AgendaDoPainelBloqueado.jsx'
import BaixarDadosDoSalao from './BaixarDadosDoSalao.jsx'
import Botao from './Botao.jsx'
import BotaoTema from './BotaoTema.jsx'
import Cabecalho from './Cabecalho.jsx'
import ContatoDoSuporte from './ContatoDoSuporte.jsx'
import MensagemErro from './MensagemErro.jsx'
import PagarPeloApp from './PagarPeloApp.jsx'
import { desistirDaExclusao, reativarAssinatura } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import { mensagemDaAssinatura, textosDoBloqueio } from '../utils/assinatura.js'
import { nomeDaMarca, tituloDaPagina } from '../utils/marca.js'
import { slugLogado } from '../utils/sessao.js'

function TelaDoPainelBloqueado({ situacao, aoSair }) {
  const [pagaPeloApp, setPagaPeloApp] = useState(false)
  const textos = textosDoBloqueio(situacao, pagaPeloApp)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const titulo = useRef(null)

  useEffect(() => {
    document.title = tituloDaPagina(textos ? textos.titulo : 'Painel fechado')
    titulo.current?.focus()
  }, [textos])

  if (!textos) return null
  const dono = situacao.dono === true

  async function executarAcao(acao) {
    setEnviando(true)
    setErro('')
    const resultado = await acao()
    setEnviando(false)
    if (resultado.erro) setErro(mensagemDaAssinatura(resultado.erro, mensagemDoErro(resultado.erro)))
  }

  return (
    <div className="min-h-screen">
      <Cabecalho titulo={nomeDaMarca} acao={<BotaoTema />} />
      <main className="mx-auto flex max-w-lg flex-col gap-5 p-4 pb-12">
        <Lock className="size-12 text-destaque" aria-hidden="true" />
        <h2 ref={titulo} tabIndex={-1} className="text-2xl font-semibold outline-none">
          {textos.titulo}
        </h2>
        <div className="flex flex-col gap-2">
          {textos.linhas.map((linha) => (
            <p key={linha}>{linha}</p>
          ))}
        </div>

        {dono && situacao.motivo === 'cancelada' && (
          <Botao larguraTotal grande carregando={enviando} aoClicar={() => executarAcao(reativarAssinatura)}>
            {!enviando && <RotateCcw className="size-5" aria-hidden="true" />}
            Reativar a assinatura
          </Botao>
        )}
        {dono && situacao.motivo === 'exclusao' && (
          <Botao larguraTotal grande carregando={enviando} aoClicar={() => executarAcao(desistirDaExclusao)}>
            {!enviando && <Undo2 className="size-5" aria-hidden="true" />}
            Desistir da exclusão
          </Botao>
        )}
        {erro && (
          <div role="alert">
            <MensagemErro texto={erro} />
          </div>
        )}
        {dono && situacao.motivo === 'atraso' && <PagarPeloApp aoCarregar={(etapa) => setPagaPeloApp(etapa !== 'desligada')} />}
        {dono && <ContatoDoSuporte contato={textos.contato} variante={situacao.motivo === 'atraso' && !pagaPeloApp ? 'principal' : 'secundario'} />}
        <AgendaDoPainelBloqueado dono={dono} />
        {dono && <BaixarDadosDoSalao slug={slugLogado()} />}

        <Botao variante="secundario" larguraTotal aoClicar={aoSair}>
          <LogOut className="size-5" aria-hidden="true" />
          Sair
        </Botao>
      </main>
    </div>
  )
}

export default TelaDoPainelBloqueado
