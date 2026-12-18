import { useEffect } from 'react'
import { Store } from 'lucide-react'
import Botao from '../components/Botao.jsx'
import BotaoTema from '../components/BotaoTema.jsx'
import Cabecalho from '../components/Cabecalho.jsx'
import { nomeDaMarca } from '../utils/marca.js'

function SemSalao() {
  useEffect(() => {
    document.title = nomeDaMarca
  }, [])

  return (
    <div className="min-h-screen">
      <Cabecalho titulo={nomeDaMarca} acao={<BotaoTema />} />
      <main className="mx-auto flex max-w-lg flex-col items-center gap-4 p-6 text-center">
        <Store className="size-16 text-destaque" aria-hidden="true" />
        <p className="text-lg">Para agendar, abra o link que o seu salão mandou para você.</p>
        <Botao para="/salao/entrar" variante="secundario" larguraTotal>
          Entrar como profissional
        </Botao>
      </main>
    </div>
  )
}

export default SemSalao
