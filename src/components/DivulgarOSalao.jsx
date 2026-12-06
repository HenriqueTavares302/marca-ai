import { Suspense, lazy, useEffect, useState } from 'react'
import { Check, Copy, Download, QrCode, Share2 } from 'lucide-react'
import Botao from './Botao.jsx'
import Esqueleto from './Esqueleto.jsx'
import PainelInferior from './PainelInferior.jsx'
import { compartilharOuCopiar, entregarImagem, nomeDoArquivoDoQrCode, textoParaCopiar, usaCompartilhamento } from '../utils/divulgar.js'

const DesenhoDoQrCode = lazy(() => import('./QrCode.jsx'))

function DivulgarOSalao({ nome, link, slug }) {
  const [compartilha] = useState(() => usaCompartilhamento())
  const [copiado, setCopiado] = useState(false)
  const [mostrarTexto, setMostrarTexto] = useState(false)
  const [qrAberto, setQrAberto] = useState(false)
  const [gerando, setGerando] = useState(false)
  const [erroDaImagem, setErroDaImagem] = useState(false)

  useEffect(() => {
    if (!copiado) return
    const temporizador = setTimeout(() => setCopiado(false), 5000)
    return () => clearTimeout(temporizador)
  }, [copiado])

  async function divulgar() {
    const resultado = await compartilharOuCopiar({ nome, link })
    if (resultado === 'copiado') {
      setCopiado(true)
      setMostrarTexto(false)
    }
    if (resultado === 'falhou') setMostrarTexto(true)
  }

  async function baixar() {
    setGerando(true)
    setErroDaImagem(false)
    try {
      const { gerarPngDoQrCode } = await import('../utils/qrCode.js')
      const arquivo = await gerarPngDoQrCode(document, { link, nome })
      await entregarImagem(arquivo, nomeDoArquivoDoQrCode(slug), nome)
    } catch {
      setErroDaImagem(true)
    }
    setGerando(false)
  }

  return (
    <div className="flex flex-col gap-2">
      <Botao larguraTotal aoClicar={divulgar}>
        {compartilha ? (
          <Share2 className="size-5" aria-hidden="true" />
        ) : copiado ? (
          <Check className="size-5" aria-hidden="true" />
        ) : (
          <Copy className="size-5" aria-hidden="true" />
        )}
        {compartilha ? 'Compartilhar link' : copiado ? 'Link copiado' : 'Copiar link'}
      </Botao>
      <p className="sr-only" role="status">
        {copiado ? 'Link copiado' : ''}
      </p>
      {mostrarTexto && (
        <label className="flex flex-col gap-1">
          <span className="font-medium">Não deu para copiar sozinho. Toque no texto e copie:</span>
          <textarea
            readOnly
            rows={3}
            value={textoParaCopiar(nome, link)}
            onFocus={(evento) => evento.target.select()}
            className="w-full rounded-xl border-2 border-texto-suave bg-superficie p-3 text-base break-all text-texto"
          />
        </label>
      )}
      <Botao variante="secundario" larguraTotal aoClicar={() => setQrAberto(true)}>
        <QrCode className="size-5" aria-hidden="true" />
        Mostrar QR Code
      </Botao>

      <PainelInferior aberto={qrAberto} titulo="QR Code do salão" aoFechar={() => setQrAberto(false)}>
        <div className="flex flex-col items-center gap-2 text-center">
          <div className="w-full max-w-72 rounded-xl bg-white">
            <Suspense fallback={<Esqueleto classes="aspect-square w-full" />}>
              <DesenhoDoQrCode texto={link} rotulo={'QR Code do link do salão ' + nome} classes="block h-auto w-full" />
            </Suspense>
          </div>
          <p className="w-full text-xl font-semibold break-words">{nome}</p>
          <p className="w-full break-all text-texto-suave">{link}</p>
        </div>
        <p className="text-texto-suave">O cliente aponta a câmera do celular para o código e abre a vitrine do salão.</p>
        <Botao larguraTotal aoClicar={baixar} carregando={gerando}>
          {!gerando && <Download className="size-5" aria-hidden="true" />}
          Baixar imagem para imprimir
        </Botao>
        <p role="alert" className="text-perigo empty:hidden">
          {erroDaImagem ? 'Não deu para gerar a imagem. Tente de novo.' : ''}
        </p>
      </PainelInferior>
    </div>
  )
}

export default DivulgarOSalao
