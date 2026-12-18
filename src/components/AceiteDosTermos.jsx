import { useEffect, useRef, useState } from 'react'
import { FileText, LogOut, ShieldCheck } from 'lucide-react'
import Botao from './Botao.jsx'
import BotaoTema from './BotaoTema.jsx'
import Cabecalho from './Cabecalho.jsx'
import MensagemErro from './MensagemErro.jsx'
import { aceitarTermos } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import {
  mensagemDoErroDoAceite,
  rotuloDaCaixaDoAceite,
  textoDaVersao,
  textoDoAceite,
  tituloDoAceite,
  versaoDaPrivacidade,
  versaoDosTermos,
} from '../utils/termos.js'
import { nomeDaMarca, tituloDaPagina } from '../utils/marca.js'

function AceiteDosTermos({ pendentes, aoAceitar, aoSair }) {
  const [marcado, setMarcado] = useState(false)
  const [faltaMarcar, setFaltaMarcar] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const titulo = useRef(null)

  useEffect(() => {
    document.title = tituloDaPagina(tituloDoAceite(pendentes))
    titulo.current?.focus()
  }, [pendentes])

  async function aceitar() {
    if (!marcado) {
      setFaltaMarcar(true)
      return
    }
    setEnviando(true)
    setErro('')
    const resultado = await aceitarTermos(versaoDosTermos, versaoDaPrivacidade)
    setEnviando(false)
    if (resultado.erro) {
      setErro(mensagemDoErroDoAceite(resultado.erro, mensagemDoErro(resultado.erro)))
      return
    }
    aoAceitar()
  }

  return (
    <div className="min-h-screen">
      <Cabecalho titulo={nomeDaMarca} acao={<BotaoTema />} />
      <main className="mx-auto flex max-w-lg flex-col gap-5 p-4 pb-12">
        <ShieldCheck className="size-12 text-destaque" aria-hidden="true" />
        <h2 ref={titulo} tabIndex={-1} className="text-2xl font-semibold outline-none">
          {tituloDoAceite(pendentes)}
        </h2>
        <p>{textoDoAceite(pendentes)}</p>
        <div className="flex flex-col gap-3">
          {pendentes.includes('termos') && (
            <Botao variante="secundario" larguraTotal linkExterno="/termos">
              <FileText className="size-5" aria-hidden="true" />
              Ler os termos de uso
            </Botao>
          )}
          {pendentes.includes('termos') && <p className="text-center text-texto-suave">{textoDaVersao(versaoDosTermos)}</p>}
          {pendentes.includes('privacidade') && (
            <Botao variante="secundario" larguraTotal linkExterno="/privacidade">
              <FileText className="size-5" aria-hidden="true" />
              Ler a política de privacidade
            </Botao>
          )}
          {pendentes.includes('privacidade') && (
            <p className="text-center text-texto-suave">{textoDaVersao(versaoDaPrivacidade)}</p>
          )}
        </div>
        <label className="flex min-h-12 cursor-pointer items-center gap-3">
          <input
            type="checkbox"
            checked={marcado}
            onChange={(evento) => {
              setMarcado(evento.target.checked)
              if (evento.target.checked) setFaltaMarcar(false)
            }}
            aria-invalid={faltaMarcar ? true : undefined}
            aria-describedby={faltaMarcar ? 'falta-marcar-o-aceite' : undefined}
            className="size-6 shrink-0 accent-principal"
          />
          {rotuloDaCaixaDoAceite(pendentes)}
        </label>
        {faltaMarcar && <MensagemErro id="falta-marcar-o-aceite" texto="Marque a caixa para aceitar e continuar." />}
        {erro && (
          <div role="alert">
            <MensagemErro texto={erro} />
          </div>
        )}
        <Botao larguraTotal grande carregando={enviando} aoClicar={aceitar}>
          Aceitar e continuar
        </Botao>
        <Botao variante="secundario" larguraTotal aoClicar={aoSair}>
          <LogOut className="size-5" aria-hidden="true" />
          Sair
        </Botao>
      </main>
    </div>
  )
}

export default AceiteDosTermos
