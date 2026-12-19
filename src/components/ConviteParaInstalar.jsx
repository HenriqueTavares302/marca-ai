import { useState } from 'react'
import { Download, LogIn } from 'lucide-react'
import Botao from './Botao.jsx'
import PainelParaInstalar from './PainelParaInstalar.jsx'
import { useInstalacao } from '../hooks/useInstalacao.js'
import { conviteParaInstalarDispensado, dispensarConviteParaInstalar, pedirInstalacao } from '../utils/instalar.js'
import { avisoAntesDeInstalar } from '../utils/horarioQueFalta.js'
import { nomeDaMarca } from '../utils/marca.js'

function ConviteParaInstalar({ semConta = false, onde = 'meus' }) {
  const situacao = useInstalacao()
  const [dispensado, setDispensado] = useState(conviteParaInstalarDispensado)
  const [painelAberto, setPainelAberto] = useState(false)
  const [instalando, setInstalando] = useState(false)

  if (dispensado || situacao === 'instalado' || situacao === 'computador') return null

  const aviso = avisoAntesDeInstalar(situacao, semConta, onde)

  async function instalar() {
    setInstalando(true)
    await pedirInstalacao()
    setInstalando(false)
  }

  function dispensar() {
    dispensarConviteParaInstalar()
    setDispensado(true)
  }

  return (
    <section className="flex flex-col gap-3 rounded-2xl border border-borda bg-superficie p-4" aria-labelledby="convite-para-instalar">
      <div className="flex items-center gap-3">
        <img src="/icones/icone-192.png" alt="" width="48" height="48" className="size-12 shrink-0 rounded-xl" />
        <div className="flex min-w-0 flex-col">
          <h2 id="convite-para-instalar" className="font-sans text-lg font-semibold">
            Instale o {nomeDaMarca}
          </h2>
          <p className="text-texto-suave">Seus horários a um toque, direto da tela inicial.</p>
        </div>
      </div>
      {aviso && (
        <p className="flex items-start gap-2 font-semibold">
          <LogIn className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          {aviso}
        </p>
      )}
      {situacao === 'botao' ? (
        <Botao larguraTotal carregando={instalando} aoClicar={instalar}>
          <Download className="size-5" aria-hidden="true" />
          Instalar o app
        </Botao>
      ) : (
        <Botao larguraTotal aoClicar={() => setPainelAberto(true)}>
          <Download className="size-5" aria-hidden="true" />
          Como instalar
        </Botao>
      )}
      <button type="button" onClick={dispensar} className="min-h-12 font-semibold text-principal underline underline-offset-4">
        Agora não
      </button>
      <PainelParaInstalar aberto={painelAberto} aoFechar={() => setPainelAberto(false)} />
    </section>
  )
}

export default ConviteParaInstalar
