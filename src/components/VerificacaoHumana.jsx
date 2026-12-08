import { ShieldCheck } from 'lucide-react'

function VerificacaoHumana({ verificacao }) {
  return (
    <div className="flex flex-col gap-2">
      {verificacao.estado === 'interacao' && (
        <p role="status" className="flex items-start gap-2 font-semibold">
          <ShieldCheck className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          Confirme que você não é um robô: toque no quadrado abaixo.
        </p>
      )}
      {verificacao.conferindo && verificacao.estado !== 'interacao' && (
        <p role="status" className="flex items-start gap-2">
          <ShieldCheck className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          Conferindo que você não é um robô…
        </p>
      )}
      <div ref={verificacao.caixa} className="max-w-full" />
    </div>
  )
}

export default VerificacaoHumana
