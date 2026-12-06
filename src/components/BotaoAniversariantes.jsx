import { Cake } from 'lucide-react'

function BotaoAniversariantes({ quantidade, aoAbrir }) {
  if (quantidade <= 0) return null
  return (
    <button
      type="button"
      onClick={aoAbrir}
      aria-haspopup="dialog"
      className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 font-semibold text-principal"
    >
      <Cake className="size-5" aria-hidden="true" />
      Aniversariantes ({quantidade})
    </button>
  )
}

export default BotaoAniversariantes
