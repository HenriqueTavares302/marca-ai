import { Suspense, lazy, useEffect, useState } from 'react'
import { Check, Copy, QrCode } from 'lucide-react'
import Botao from './Botao.jsx'
import Card from './Card.jsx'
import Esqueleto from './Esqueleto.jsx'
import { formatarPreco } from '../utils/formatos.js'
import { montarBrCode } from '../utils/pix.js'

const DesenhoDoQrCode = lazy(() => import('./QrCode.jsx'))

function BlocoDoPix({ pix, valor, detalhe, txid, titulo = 'Falta pagar o Pix', rodape }) {
  const [copiado, setCopiado] = useState(false)
  const [mostrarCodigo, setMostrarCodigo] = useState(false)
  const codigo = montarBrCode({ chave: pix.chave, nome: pix.nome, cidade: pix.cidade, valor, txid })

  useEffect(() => {
    if (!copiado) return
    const temporizador = setTimeout(() => setCopiado(false), 5000)
    return () => clearTimeout(temporizador)
  }, [copiado])

  async function copiar() {
    try {
      await navigator.clipboard.writeText(codigo)
      setCopiado(true)
    } catch {
      setMostrarCodigo(true)
    }
  }

  return (
    <Card>
      {titulo && (
        <h2 className="flex items-center gap-2 text-2xl font-semibold">
          <QrCode className="size-6 shrink-0 text-principal" aria-hidden="true" />
          {titulo}
        </h2>
      )}
      <p>
        <span className="block text-3xl font-semibold">{formatarPreco(valor)}</span>
        {detalhe && <span className="block text-texto-suave">{detalhe}</span>}
      </p>
      <p>
        Para: <span className="font-semibold">{pix.nome}</span>
      </p>

      <Botao larguraTotal grande aoClicar={copiar}>
        {copiado ? <Check className="size-5" aria-hidden="true" /> : <Copy className="size-5" aria-hidden="true" />}
        {copiado ? 'Código copiado' : 'Copiar código Pix'}
      </Botao>
      <p className="sr-only" role="status">
        {copiado ? 'Código Pix copiado' : ''}
      </p>
      {mostrarCodigo && (
        <label className="flex flex-col gap-1">
          <span className="font-medium">Não deu para copiar sozinho. Toque no código e copie:</span>
          <textarea
            readOnly
            rows={4}
            value={codigo}
            onFocus={(evento) => evento.target.select()}
            className="w-full rounded-xl border-2 border-texto-suave bg-superficie p-3 font-mono text-base break-all text-texto"
          />
        </label>
      )}

      <ol className="flex list-decimal flex-col gap-1 pl-6">
        <li>Abra o app do seu banco e entre em Pix.</li>
        <li>Escolha "Pix copia e cola" e cole o código.</li>
        <li>Confira o nome e o valor e confirme.</li>
      </ol>

      <div className="flex flex-col items-center gap-2 pt-2">
        <p className="text-texto-suave">Ou leia o QR Code com outro aparelho:</p>
        <Suspense fallback={<Esqueleto classes="size-56" />}>
          <DesenhoDoQrCode texto={codigo} rotulo="QR Code do Pix" />
        </Suspense>
      </div>

      {rodape !== null && (
        <p className="text-texto-suave">{rodape || 'O salão confere o pagamento e confirma no app.'}</p>
      )}
    </Card>
  )
}

export default BlocoDoPix
