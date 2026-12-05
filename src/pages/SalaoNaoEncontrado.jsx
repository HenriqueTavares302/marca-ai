import { useEffect } from 'react'
import { SearchX } from 'lucide-react'
import BotaoTema from '../components/BotaoTema.jsx'
import Cabecalho from '../components/Cabecalho.jsx'

function SalaoNaoEncontrado() {
  useEffect(() => {
    document.title = 'Salão não encontrado · Marca Aí'
  }, [])

  return (
    <div className="min-h-screen">
      <Cabecalho titulo="Salão não encontrado" acao={<BotaoTema />} />
      <main className="mx-auto flex max-w-lg flex-col items-center gap-4 p-6 text-center">
        <SearchX className="size-16 text-destaque" aria-hidden="true" />
        <p className="text-lg">Não encontramos este salão. Confira o link que o salão mandou para você.</p>
      </main>
    </div>
  )
}

export default SalaoNaoEncontrado
