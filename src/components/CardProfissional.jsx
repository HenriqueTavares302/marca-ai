import { Check, Users } from 'lucide-react'
import PrecoDoServico from './PrecoDoServico.jsx'
import RetratoDoProfissional from './RetratoDoProfissional.jsx'

function CardProfissional({ nome, detalhe, fotoUrl, itens, total, semPreferencia = false, escolhido, aoEscolher }) {
  const corDaBorda = escolhido ? 'border-principal' : 'border-borda'

  return (
    <button
      type="button"
      onClick={aoEscolher}
      aria-pressed={escolhido}
      className={`flex min-h-20 w-full flex-wrap items-start gap-4 rounded-2xl border-2 bg-superficie p-4 text-left ${corDaBorda}`}
    >
      {semPreferencia ? (
        <span className="flex size-14 shrink-0 items-center justify-center overflow-hidden rounded-full bg-capa text-lg font-semibold text-sobre-capa ring-2 ring-destaque ring-offset-2 ring-offset-superficie">
          <Users className="size-6" aria-hidden="true" />
        </span>
      ) : (
        <RetratoDoProfissional
          nome={nome}
          fotoUrl={fotoUrl}
          classes="size-14 ring-2 ring-destaque ring-offset-2 ring-offset-superficie"
          classesDoTexto="text-lg font-semibold"
        />
      )}

      <span className="flex min-w-[10rem] flex-1 flex-col gap-2">
        <span className="text-lg font-semibold">{nome}</span>
        {detalhe && <span className="text-texto-suave">{detalhe}</span>}
        <span className="flex flex-col divide-y divide-borda rounded-xl border border-borda px-3">
          {itens.map((item) => (
            <span key={item.chave} className="flex flex-wrap items-start justify-between gap-x-3 py-2">
              <span className="min-w-0 break-words">{item.nome}</span>
              <PrecoDoServico tipoPreco={item.tipoPreco} preco={item.preco} />
            </span>
          ))}
          {itens.length > 1 && (
            <span className="flex flex-wrap items-start justify-between gap-x-3 py-2">
              <span className="font-semibold">Total</span>
              <span className="text-right font-semibold">{total}</span>
            </span>
          )}
        </span>
        {escolhido && (
          <span className="inline-flex w-fit items-center gap-1 rounded-full border-2 border-principal bg-principal px-3 py-0.5 font-semibold text-sobre-principal">
            <Check className="size-4" aria-hidden="true" />
            Escolhido
          </span>
        )}
      </span>
    </button>
  )
}

export default CardProfissional
