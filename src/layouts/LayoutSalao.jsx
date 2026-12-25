import { useEffect, useState } from 'react'
import { Navigate, useLocation } from 'react-router-dom'
import { CalendarDays, Scissors, Settings, Users } from 'lucide-react'
import AceiteDosTermos from '../components/AceiteDosTermos.jsx'
import TelaDoPainelBloqueado from '../components/TelaDoPainelBloqueado.jsx'
import LayoutDaArea from '../components/LayoutDaArea.jsx'
import { buscarSituacaoDoPainel, buscarTermosPendentes } from '../data/consultas.js'
import { eventoDoPainel } from '../data/supabase/assinatura.js'
import { guardarUltimoSalao } from '../lib/salao.js'
import { documentosPendentes } from '../utils/termos.js'
import { aoSairDaConta, conferirSessao, profissionalLogado, sair } from '../utils/sessao.js'

const itensDoSalao = [
  { caminho: '/salao', rotulo: 'Agenda', titulo: 'Agenda', icone: CalendarDays, exato: true, largo: true },
  { caminho: '/salao/servicos', rotulo: 'Serviços', titulo: 'Serviços do salão', icone: Scissors },
  { caminho: '/salao/clientes', rotulo: 'Clientes', titulo: 'Clientes', icone: Users, largo: true },
  { caminho: '/salao/configuracoes', rotulo: 'Ajustes', titulo: 'Configurações', icone: Settings },
  {
    caminho: '/salao/novo',
    titulo: 'Novo agendamento',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao',
  },
  {
    caminho: '/salao/fechar-horarios',
    titulo: 'Fechar horários',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: () => {
      const data = new URLSearchParams(window.location.search).get('data') || ''
      return /^\d{4}-\d{2}-\d{2}$/.test(data) ? '/salao?data=' + data : '/salao'
    },
  },
  {
    caminho: '/salao/abrir-horario',
    titulo: 'Abrir horário',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: () => {
      const data = new URLSearchParams(window.location.search).get('data') || ''
      return /^\d{4}-\d{2}-\d{2}$/.test(data) ? '/salao?data=' + data : '/salao'
    },
  },
  {
    caminho: '/salao/resumo',
    titulo: 'Resumo',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao',
  },
  {
    caminho: '/salao/despesas',
    titulo: 'Despesas',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/comissoes',
    titulo: 'Comissões',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/servicos/novo',
    titulo: 'Novo serviço',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/servicos',
  },
  {
    caminho: '/salao/servicos/:id',
    titulo: 'Editar serviço',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/servicos',
  },
  {
    caminho: '/salao/clientes/novo',
    titulo: 'Novo cliente',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/clientes',
  },
  {
    caminho: '/salao/clientes/:id/editar',
    titulo: 'Editar cliente',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/clientes',
  },
  {
    caminho: '/salao/clientes/:id',
    titulo: 'Cliente',
    foraDaBarra: true,
    largo: true,
    comVoltar: true,
    voltarPara: '/salao/clientes',
  },
  {
    caminho: '/salao/configuracoes/horarios',
    titulo: 'Horários',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/configuracoes/horarios-especiais',
    titulo: 'Horários especiais',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/configuracoes/salao',
    titulo: 'Dados do salão',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/configuracoes/divulgar',
    titulo: 'Divulgar o salão',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/configuracoes/minha-foto',
    titulo: 'Minha foto',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/assinatura',
    titulo: 'Assinatura',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/assinatura/excluir',
    titulo: 'Excluir o salão',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/assinatura',
  },
  {
    caminho: '/salao/configuracoes/pix',
    titulo: 'Pagamento pelo Pix',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/configuracoes/equipe',
    titulo: 'Equipe',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/configuracoes/equipe/novo',
    titulo: 'Novo profissional',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes/equipe',
  },
  {
    caminho: '/salao/configuracoes/equipe/:id',
    titulo: 'Profissional',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes/equipe',
  },
  {
    caminho: '/salao/configuracoes/equipe/:id/comissao',
    titulo: 'Comissão',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: () => window.location.pathname.replace(/\/comissao\/?$/, ''),
  },
  {
    caminho: '/salao/configuracoes/bloqueios',
    titulo: 'Folgas e bloqueios',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/galeria',
    titulo: 'Galeria',
    foraDaBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes',
  },
  {
    caminho: '/salao/galeria/enviar',
    titulo: 'Enviar fotos',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/galeria',
  },
  {
    caminho: '/salao/configuracoes/bloqueios/novo',
    titulo: 'Novo bloqueio',
    foraDaBarra: true,
    semBarra: true,
    comVoltar: true,
    voltarPara: '/salao/configuracoes/bloqueios',
  },
]

function LayoutSalao() {
  const { pathname } = useLocation()
  const [semSessao, setSemSessao] = useState(profissionalLogado() === null)
  const [pendentes, setPendentes] = useState([])
  const [painel, setPainel] = useState(null)

  useEffect(() => {
    let ativo = true
    async function conferirPainel() {
      const situacao = await buscarSituacaoDoPainel()
      if (ativo && situacao) setPainel(situacao)
    }
    async function conferir() {
      const perfil = await conferirSessao()
      if (perfil) guardarUltimoSalao(perfil.slug)
      if (ativo && !perfil) setSemSessao(true)
      if (!perfil) return
      await conferirPainel()
      if (perfil.papel !== 'dono') return
      const resposta = await buscarTermosPendentes()
      if (ativo) setPendentes(documentosPendentes(resposta))
    }
    conferir()
    const pararDeOuvir = aoSairDaConta(() => {
      if (ativo) setSemSessao(true)
    })
    window.addEventListener(eventoDoPainel, conferirPainel)
    return () => {
      ativo = false
      pararDeOuvir()
      window.removeEventListener(eventoDoPainel, conferirPainel)
    }
  }, [])

  if (semSessao || profissionalLogado() === null) {
    return <Navigate to="/salao/entrar" replace state={{ voltarPara: pathname }} />
  }

  if (painel && painel.bloqueado === true) {
    return <TelaDoPainelBloqueado situacao={painel} aoSair={sair} />
  }

  if (pendentes.length > 0) {
    return <AceiteDosTermos pendentes={pendentes} aoAceitar={() => setPendentes([])} aoSair={sair} />
  }

  return <LayoutDaArea itens={itensDoSalao} />
}

export default LayoutSalao
