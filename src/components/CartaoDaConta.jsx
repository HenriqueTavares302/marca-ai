import { LogIn, LogOut, UserRound } from 'lucide-react'
import Botao from './Botao.jsx'
import Card from './Card.jsx'
import { caminho } from '../lib/salao.js'

function CartaoDaConta({ conta, saindo, aoSair }) {
  if (!conta) {
    return (
      <Card>
        <p className="font-semibold">Quer ver seus agendamentos em outro celular ou no computador?</p>
        <p className="text-texto-suave">Entre com seu e-mail. Não precisa de senha.</p>
        <Botao para={caminho('/entrar')} variante="secundario" larguraTotal>
          <LogIn className="size-5" aria-hidden="true" />
          Entrar com e-mail
        </Botao>
      </Card>
    )
  }

  return (
    <Card>
      <p className="flex items-start gap-2">
        <UserRound className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
        <span>
          <span className="block font-semibold">Sua conta</span>
          <span className="block break-all">{conta.email}</span>
        </span>
      </p>
      <Botao variante="secundario" larguraTotal carregando={saindo} aoClicar={aoSair}>
        {!saindo && <LogOut className="size-5" aria-hidden="true" />}
        Sair da conta
      </Botao>
    </Card>
  )
}

export default CartaoDaConta
