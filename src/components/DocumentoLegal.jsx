import { useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import BotaoTema from './BotaoTema.jsx'
import Cabecalho from './Cabecalho.jsx'
import { textoDaVersao } from '../utils/termos.js'
import { tituloDaPagina } from '../utils/marca.js'

function DocumentoLegal({ titulo, versao, secoes }) {
  const navegar = useNavigate()
  const temVolta = typeof window !== 'undefined' && window.history.length > 1

  useEffect(() => {
    document.title = tituloDaPagina(titulo)
  }, [titulo])

  return (
    <div className="min-h-screen">
      <Cabecalho titulo={titulo} aoVoltar={temVolta ? () => navegar(-1) : undefined} acao={<BotaoTema />} />
      <main className="mx-auto flex max-w-2xl flex-col gap-6 p-4 pb-12">
        <div className="flex flex-col gap-1">
          <p className="text-texto-suave">{textoDaVersao(versao)}</p>
          <p className="rounded-xl border-2 border-borda bg-superficie p-4">
            Texto provisório. A versão definitiva será publicada depois da revisão, e o salão será avisado para ler e
            aceitar.
          </p>
        </div>
        {secoes.map((secao) => (
          <section key={secao.titulo} className="flex flex-col gap-2">
            <h2 className="text-xl font-semibold">{secao.titulo}</h2>
            {secao.paragrafos.map((paragrafo) => (
              <p key={paragrafo}>{paragrafo}</p>
            ))}
          </section>
        ))}
      </main>
    </div>
  )
}

export default DocumentoLegal
