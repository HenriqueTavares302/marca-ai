import { useEffect } from 'react'
import { CircleAlert, CircleCheck, MessageCircle, X } from 'lucide-react'

function CaixaDoAviso({ aviso, aoFechar, alto }) {
  const ehErro = aviso.tipo === 'erro'
  const Icone = ehErro ? CircleAlert : CircleCheck
  const corDoIcone = ehErro ? 'text-perigo' : 'text-principal'
  const corDaBorda = ehErro ? 'border-perigo' : 'border-principal'

  return (
    <div
      className={`fixed inset-x-4 ${alto ? 'bottom-[calc(9.5rem+env(safe-area-inset-bottom))]' : 'bottom-[calc(5rem+env(safe-area-inset-bottom))]'} z-20 mx-auto flex max-w-md md:left-[calc(16rem+1rem)] flex-col gap-2 rounded-2xl border-2 bg-superficie py-2 pr-2 pl-4 text-texto shadow-lg ${corDaBorda}`}
    >
      <div className="flex items-center gap-3">
        <Icone className={`size-6 shrink-0 ${corDoIcone}`} aria-hidden="true" />
        <p className="flex-1">
          <span className="font-semibold">{ehErro ? 'Erro: ' : 'Pronto: '}</span>
          {aviso.mensagem}
        </p>
        <button
          type="button"
          onClick={aoFechar}
          aria-label="Fechar aviso"
          className="flex size-12 shrink-0 items-center justify-center rounded-full"
        >
          <X className="size-5" aria-hidden="true" />
        </button>
      </div>
      {aviso.link && (
        <a
          href={aviso.link.endereco}
          target="_blank"
          rel="noopener noreferrer"
          className="mb-1 flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal bg-principal px-3 text-center font-semibold text-sobre-principal"
        >
          <MessageCircle className="size-5 shrink-0" aria-hidden="true" />
          {aviso.link.texto}
          <span className="sr-only">(abre em outra janela)</span>
        </a>
      )}
      {aviso.acao && (
        <button
          type="button"
          onClick={() => {
            aviso.acao.aoClicar()
            aoFechar()
          }}
          className="mb-1 flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal bg-principal px-3 text-center font-semibold text-sobre-principal"
        >
          {aviso.acao.texto}
        </button>
      )}
    </div>
  )
}

function Aviso({ aviso, definirAviso, duracao = 5000, alto = false }) {
  useEffect(() => {
    if (!aviso || aviso.tipo === 'erro' || aviso.link || aviso.acao) return
    const temporizador = setTimeout(() => definirAviso(null), duracao)
    return () => clearTimeout(temporizador)
  }, [aviso, definirAviso, duracao])

  function fechar() {
    definirAviso(null)
  }

  const avisoDeSucesso = aviso && aviso.tipo !== 'erro' ? aviso : null
  const avisoDeErro = aviso && aviso.tipo === 'erro' ? aviso : null

  return (
    <>
      <div role="status" aria-live="polite">
        {avisoDeSucesso && <CaixaDoAviso key={avisoDeSucesso.id} aviso={avisoDeSucesso} aoFechar={fechar} alto={alto} />}
      </div>
      <div role="alert" aria-live="assertive">
        {avisoDeErro && <CaixaDoAviso key={avisoDeErro.id} aviso={avisoDeErro} aoFechar={fechar} alto={alto} />}
      </div>
    </>
  )
}

export default Aviso
