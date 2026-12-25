import { useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { BadgeCheck, CalendarClock, CalendarOff, ChartColumn, ChevronRight, CircleUserRound, Clock, HandCoins, Images, LogOut, QrCode, Share2, Smartphone, SquarePen, Store, UsersRound, Wallet } from 'lucide-react'
import AvisosNoCelular from '../../components/AvisosNoCelular.jsx'
import Botao from '../../components/Botao.jsx'
import CartaoDaAssinatura from '../../components/CartaoDaAssinatura.jsx'
import Creditos from '../../components/Creditos.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import LinksLegais from '../../components/LinksLegais.jsx'
import PainelParaInstalar from '../../components/PainelParaInstalar.jsx'
import { useInstalacao } from '../../hooks/useInstalacao.js'
import { caminhoDoSalao, slugDaEquipe } from '../../lib/salao.js'
import { papelLogado, sair } from '../../utils/sessao.js'

const itensDoMenu = [
  {
    caminho: '/salao/configuracoes/salao',
    titulo: 'Dados do salão',
    explicacao: 'Nome, endereço, WhatsApp e regras do agendamento.',
    icone: SquarePen,
    soDono: true,
  },
  {
    caminho: '/salao/configuracoes/divulgar',
    titulo: 'Divulgar o salão',
    explicacao: 'Compartilhe o link e o QR Code com os clientes.',
    icone: Share2,
  },
  {
    caminho: '/salao/resumo',
    titulo: 'Resumo do salão',
    explicacao: 'Faturamento, faltas e serviços mais pedidos.',
    icone: ChartColumn,
  },
  {
    caminho: '/salao/despesas',
    titulo: 'Despesas',
    explicacao: 'O que o salão pagou e quanto sobrou.',
    icone: Wallet,
    soDono: true,
  },
  {
    caminho: '/salao/comissoes',
    titulo: 'Comissões',
    explicacao: 'Quanto cada profissional ganhou e o que já foi pago.',
    explicacaoDoProfissional: 'Quanto você ganhou de comissão.',
    icone: HandCoins,
  },
  {
    caminho: '/salao/configuracoes/equipe',
    titulo: 'Equipe',
    explicacao: 'Profissionais, papéis e convites para o app.',
    icone: UsersRound,
    soDono: true,
  },
  {
    caminho: '/salao/configuracoes/minha-foto',
    titulo: 'Minha foto',
    explicacao: 'A sua foto na página do salão, na escolha do profissional.',
    icone: CircleUserRound,
  },
  {
    caminho: '/salao/configuracoes/horarios',
    titulo: 'Horários de trabalho',
    explicacao: 'Dias e horas que cada profissional atende.',
    icone: Clock,
  },
  {
    caminho: '/salao/configuracoes/horarios-especiais',
    titulo: 'Horários especiais',
    explicacao: 'Abrir um dia fechado ou mudar o horário de um dia só.',
    icone: CalendarClock,
  },
  {
    caminho: '/salao/configuracoes/bloqueios',
    titulo: 'Folgas e bloqueios',
    explicacao: 'Férias, folgas e compromissos.',
    icone: CalendarOff,
  },
  {
    caminho: '/salao/galeria',
    titulo: 'Galeria de trabalhos',
    explicacao: 'Fotos dos cortes que aparecem na vitrine.',
    icone: Images,
  },
  {
    caminho: '/salao/assinatura',
    titulo: 'Assinatura',
    explicacao: 'Plano, cancelar, baixar os dados e excluir o salão.',
    icone: BadgeCheck,
    soDono: true,
  },
  {
    caminho: '/salao/configuracoes/pix',
    titulo: 'Pagamento pelo Pix',
    explicacao: 'Chave Pix, sinal e QR Code de teste.',
    icone: QrCode,
    soDono: true,
  },
  {
    caminho: '/',
    titulo: 'Ver como cliente',
    explicacao: 'Abre a vitrine do salão.',
    icone: Store,
  },
]

function Configuracoes() {
  const navegar = useNavigate()
  const [confirmandoSaida, setConfirmandoSaida] = useState(false)
  const [instalarAberto, setInstalarAberto] = useState(false)
  const instalacao = useInstalacao()

  async function confirmarSaida() {
    navegar(caminhoDoSalao(slugDaEquipe()), { replace: true })
    await sair()
  }

  return (
    <>
      <nav aria-label="Ajustes">
        <ul className="flex flex-col gap-3 lg:grid lg:grid-cols-2">
          {itensDoMenu.filter((item) => !item.soDono || papelLogado() === 'dono').map((item) => (
            <li key={item.caminho}>
              <Link
                to={item.caminho === '/' ? caminhoDoSalao(slugDaEquipe()) : item.caminho}
                className="flex min-h-16 items-center gap-3 rounded-2xl border-2 border-borda bg-superficie p-3 lg:h-full"
              >
                <span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-capa text-destaque">
                  <item.icone className="size-6" aria-hidden="true" />
                </span>
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="font-semibold">{item.titulo}</span>
                  <span className="text-texto-suave">
                    {papelLogado() !== 'dono' && item.explicacaoDoProfissional ? item.explicacaoDoProfissional : item.explicacao}
                  </span>
                </span>
                <ChevronRight className="size-5 shrink-0 text-texto-suave" aria-hidden="true" />
              </Link>
            </li>
          ))}
          {instalacao !== 'instalado' && (
            <li>
              <button
                type="button"
                onClick={() => setInstalarAberto(true)}
                className="flex min-h-16 w-full items-center gap-3 rounded-2xl border-2 border-borda bg-superficie p-3 text-left lg:h-full"
              >
                <span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-capa text-destaque">
                  <Smartphone className="size-6" aria-hidden="true" />
                </span>
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="font-semibold">Instalar o app no celular</span>
                  <span className="text-texto-suave">Abra a agenda direto da tela inicial.</span>
                </span>
                <ChevronRight className="size-5 shrink-0 text-texto-suave" aria-hidden="true" />
              </button>
            </li>
          )}
        </ul>
      </nav>

      {papelLogado() === 'dono' && <CartaoDaAssinatura />}

      <AvisosNoCelular dono={papelLogado() === 'dono'} />

      <PainelParaInstalar aberto={instalarAberto} aoFechar={() => setInstalarAberto(false)} area="salao" />

      <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoSaida(true)}>
        <LogOut className="size-5" aria-hidden="true" />
        Sair
      </Botao>

      <LinksLegais />

      <Creditos />

      <Dialogo aberto={confirmandoSaida} titulo="Sair da área do salão?" aoFechar={() => setConfirmandoSaida(false)}>
        <p className="text-texto-suave">Para voltar, você vai precisar entrar de novo.</p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoSaida(false)}>
            Continuar no salão
          </Botao>
          <Botao larguraTotal aoClicar={confirmarSaida}>
            <LogOut className="size-5" aria-hidden="true" />
            Sim, sair
          </Botao>
        </div>
      </Dialogo>
    </>
  )
}

export default Configuracoes
