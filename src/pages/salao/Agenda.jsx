import { useEffect, useRef, useState } from 'react'
import { Link, useLocation, useSearchParams } from 'react-router-dom'
import {
  CalendarClock,
  CalendarDays,
  ChartColumn,
  ChevronLeft,
  ChevronRight,
  CircleCheck,
  ClipboardList,
  Clock,
  Eye,
  EyeOff,
  History,
  BellRing,
  Cake,
  Hourglass,
  Lock,
  LockOpen,
  MessageCircle,
  MessageSquareText,
  Phone,
  Plus,
  Repeat,
} from 'lucide-react'
import AgendaEmLista from '../../components/AgendaEmLista.jsx'
import Aniversariantes from '../../components/Aniversariantes.jsx'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import CalendarioDoMes from '../../components/CalendarioDoMes.jsx'
import Card from '../../components/Card.jsx'
import Chip from '../../components/Chip.jsx'
import ChipDeStatus from '../../components/ChipDeStatus.jsx'
import ChipDoPix from '../../components/ChipDoPix.jsx'
import { ChipDaNota } from '../../components/Estrelas.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import BotaoAniversariantes from '../../components/BotaoAniversariantes.jsx'
import BotaoHoraDeVoltar from '../../components/BotaoHoraDeVoltar.jsx'
import HoraDeVoltar from '../../components/HoraDeVoltar.jsx'
import LembretesDeAmanha from '../../components/LembretesDeAmanha.jsx'
import PrimeirosPassos from '../../components/PrimeirosPassos.jsx'
import AvisoDaAssinatura from '../../components/AvisoDaAssinatura.jsx'
import AvisoDoFusivel from '../../components/AvisoDoFusivel.jsx'
import ListaDeEsperaDoDia from '../../components/ListaDeEsperaDoDia.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import PainelDoAtendimento from '../../components/PainelDoAtendimento.jsx'
import PainelInferior from '../../components/PainelInferior.jsx'
import ParaConcluir, { BotaoParaConcluir } from '../../components/ParaConcluir.jsx'
import {
  buscarSalao,
  fecharHorarioAberto,
  listarAgendaDoDia,
  listarListaDeEsperaDoDia,
  listarParaConcluir,
  listarProfissionaisAtivos,
  listarSituacaoDosDiasDaAgenda,
  removerBloqueio,
  removerDaAgenda,
} from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { useAniversariantes } from '../../hooks/useAniversariantes.js'
import { mudouAEquipe, useAvisosDoSalao } from '../../hooks/useAvisosDoSalao.js'
import { useRetornos } from '../../hooks/useRetornos.js'
import { useTelaGrande } from '../../hooks/useTelaGrande.js'
import {
  abertosDoProfissional,
  clientesQueImpedem,
  horaDoAberto,
  juntarTurnosComAbertos,
  mensagemDoErroAoFechar,
  pedacosQueFecham,
} from '../../utils/abrirHorario.js'
import { montarListaDoDia, resumirDia, textoDoValor, valorDoAgendamento } from '../../utils/agenda.js'
import { aniversariantes, fazAniversarioHoje } from '../../utils/aniversario.js'
import { limiteDoBalcao, limiteParaTras, primeiroDiaParaRegistrar } from '../../utils/calendarioDoMes.js'
import { apenasDigitosDoCelular } from '../../utils/cliente.js'
import { nomeDoMotivoParaOCliente } from '../../utils/diaFechado.js'
import { descreverBloqueio } from '../../utils/expediente.js'
import {
  avisoDeAbrirDeNovo,
  enderecoDoRegistroNoFechado,
  podeAbrirDeNovo,
  podeRegistrarNoFechado,
} from '../../utils/fechamentoQuePassou.js'
import { textoDosClientesMarcados } from '../../utils/fecharHorarios.js'
import { formatarDataCurta, formatarDataLonga, linkDoWhatsapp } from '../../utils/formatos.js'
import { instanteEmSaoPaulo, partesEmSaoPaulo, somarDias } from '../../utils/fuso.js'
import { formatarMinutos } from '../../utils/horariosLivres.js'
import { textoDaQuantidadeNaEspera } from '../../utils/listaDeEspera.js'
import { retornosParaAvisar } from '../../utils/retorno.js'
import { mostrarEscolhaDeProfissional, papelLogado, profissionalLogado } from '../../utils/sessao.js'

function plural(quantidade, singular, pluralDaPalavra) {
  return quantidade + ' ' + (quantidade === 1 ? singular : pluralDaPalavra)
}

function nomeDosServicos(agendamento) {
  if (agendamento.servicos.length === 0) return 'Sem serviço'
  return agendamento.servicos
    .map((item) => (item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome))
    .join(' + ')
}

function primeiroNome(nome) {
  return nome.split(' ')[0]
}

function enderecoDoNovo(data, minutos, profissionalId, encaixe = false) {
  return '/salao/novo?data=' + data + '&hora=' + formatarMinutos(minutos) + '&profissional=' + profissionalId + (encaixe ? '&encaixe=1' : '')
}

function ItemDeAtendimento({ item, dia, ehHoje, mostrarProfissional, aoAbrir, aoRemover, selecionado = false }) {
  const agendamento = item.agendamento
  const cancelado = agendamento.status === 'cancelado'
  const nome = agendamento.cliente.nome
  const telefone = agendamento.cliente.telefone ? apenasDigitosDoCelular(agendamento.cliente.telefone) : ''
  const divisoria = cancelado ? 'border-dashed border-texto-suave' : 'border-borda'
  const estiloDaAcao = 'flex min-h-12 w-full items-center justify-center gap-2 px-3 font-semibold text-principal'

  let acoes = null
  if (cancelado && aoRemover) {
    acoes = (
      <button type="button" onClick={aoRemover} className={`${estiloDaAcao} rounded-b-2xl border-t-2 ${divisoria}`}>
        <EyeOff className="size-5" aria-hidden="true" />
        Remover da agenda
        <span className="sr-only">
          : {nome}, {formatarMinutos(item.inicio)}
        </span>
      </button>
    )
  } else if (!cancelado && telefone) {
    acoes = (
      <div className={`grid grid-cols-2 border-t-2 ${divisoria}`}>
        <a href={'tel:+55' + telefone} aria-label={'Ligar para ' + nome} className={`${estiloDaAcao} rounded-bl-2xl`}>
          <Phone className="size-5" aria-hidden="true" />
          Ligar
        </a>
        <a
          href={linkDoWhatsapp('55' + telefone)}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={'WhatsApp de ' + nome + ' (abre em outra janela)'}
          className={`${estiloDaAcao} rounded-br-2xl border-l-2 ${divisoria}`}
        >
          <MessageCircle className="size-5" aria-hidden="true" />
          WhatsApp
        </a>
      </div>
    )
  }

  return (
    <div
      className={`flex flex-col rounded-2xl border-2 ${cancelado ? 'border-dashed border-texto-suave bg-fundo' : 'border-borda bg-superficie'}${selecionado ? ' ring-4 ring-principal' : ''}`}
    >
      <ConteudoDoAtendimento
        item={item}
        dia={dia}
        ehHoje={ehHoje}
        mostrarProfissional={mostrarProfissional}
        aoAbrir={aoAbrir}
        selecionado={selecionado}
        classes={acoes ? 'rounded-t-2xl' : 'rounded-2xl'}
      />
      {acoes}
    </div>
  )
}

function ConteudoDoAtendimento({ item, dia, ehHoje, mostrarProfissional, aoAbrir, classes, selecionado }) {
  const agendamento = item.agendamento
  const aniversario = agendamento.status !== 'cancelado' && fazAniversarioHoje(agendamento.cliente, dia)

  return (
    <button type="button" onClick={aoAbrir} aria-current={selecionado ? 'true' : undefined} className={`flex w-full flex-col gap-1 p-3 text-left ${classes}`}>
      <span className="flex flex-col">
        <span className="text-[1.75rem] leading-tight font-semibold">{formatarMinutos(item.inicio)}</span>
        <span className="sr-only">, </span>
        <span className="text-lg text-texto-suave">até {formatarMinutos(item.fim)}</span>
      </span>
      <span className="flex items-start justify-between gap-2">
        <span className="text-[1.375rem] leading-tight font-semibold">{agendamento.cliente.nome}</span>
        {agendamento.observacoes && (
          <MessageSquareText className="mt-0.5 size-6 shrink-0 text-principal" aria-label="Tem observação" />
        )}
      </span>
      <span className="text-texto-suave">{nomeDosServicos(agendamento)}</span>
      {mostrarProfissional && <span className="text-texto-suave">com {primeiroNome(agendamento.profissional.nome)}</span>}
      {agendamento.status === 'concluido' && agendamento.concluido_sozinho_em && (
        <span className="text-texto-suave">concluído automaticamente</span>
      )}
      <span className="mt-1 flex flex-wrap items-center justify-between gap-2">
        <span className="flex flex-wrap items-center gap-2">
          <ChipDeStatus valor={agendamento.status} />
          <ChipDoPix agendamento={agendamento} />
          {agendamento.serie_id && (
            <Chip variante="principal" icone={Repeat}>
              Repete
            </Chip>
          )}
          {aniversario && (
            <Chip icone={Cake}>{ehHoje ? 'Aniversário hoje' : 'Aniversário'}</Chip>
          )}
          {agendamento.tem_ficha && (
            <Chip variante="principal" icone={ClipboardList}>
              Ficha
            </Chip>
          )}
          {agendamento.nota && <ChipDaNota nota={agendamento.nota} />}
        </span>
        <span className="font-semibold">{textoDoValor(valorDoAgendamento(agendamento))}</span>
      </span>
    </button>
  )
}

function LinhaLivre({ item, nomes, mostrarNomes, aoAbrir }) {
  const hora = formatarMinutos(item.inicio)
  const quem = item.profissionalIds.map((id) => nomes[id]).join(', ')
  const varios = item.profissionalIds.length > 1
  return (
    <button
      type="button"
      onClick={() => aoAbrir(item)}
      aria-haspopup="dialog"
      aria-label={'Livre às ' + hora + (mostrarNomes ? ': ' + quem : '') + '. Agendar ou fechar'}
      className="flex min-h-14 w-full items-center gap-4 rounded-2xl border-2 border-livre-borda bg-livre-fundo px-4 text-left"
    >
      <span className="text-2xl font-semibold">{hora}</span>
      <span className="flex min-w-0 flex-1 items-center gap-2 text-lg text-livre">
        <CircleCheck className="size-5 shrink-0" aria-hidden="true" />
        <span className="min-w-0">{mostrarNomes ? (varios ? 'Livres: ' : 'Livre: ') + quem : 'Livre'}</span>
      </span>
      <Plus className="size-8 shrink-0 text-principal" aria-hidden="true" />
    </button>
  )
}

function LinhaFechada({ item, nomes, mostrarNomes, aoAbrir }) {
  const hora = formatarMinutos(item.inicio)
  const quem = item.profissionalIds.map((id) => nomes[id]).join(', ')
  return (
    <button
      type="button"
      onClick={() => aoAbrir(item)}
      aria-haspopup="dialog"
      aria-label={'Fechado para clientes às ' + hora + (mostrarNomes ? ': ' + quem : '') + '. Encaixar ou fechar'}
      className="flex min-h-12 w-full items-center gap-4 rounded-2xl border-2 border-fechado-borda bg-fechado-fundo px-4 text-left text-fechado"
    >
      <span className="text-xl font-semibold text-texto">{hora}</span>
      <span className="flex min-w-0 flex-1 items-center gap-2">
        <Lock className="size-5 shrink-0" aria-hidden="true" />
        <span className="min-w-0">Fechado para clientes</span>
      </span>
    </button>
  )
}

function enderecoDoFechar(data, minutos, profissionalId) {
  return '/salao/fechar-horarios?data=' + data + (minutos === null ? '' : '&hora=' + formatarMinutos(minutos)) + (profissionalId ? '&profissional=' + profissionalId : '')
}

function enderecoDoAbrir(data, minutos, profissionalId) {
  return '/salao/abrir-horario?data=' + data + (minutos === null ? '' : '&hora=' + formatarMinutos(minutos)) + (profissionalId ? '&profissional=' + profissionalId : '')
}

function inicioParaAbrir(item, ehHoje, agoraMinutos) {
  if (!ehHoje || item.inicio > agoraMinutos) return item.inicio
  return Math.ceil((agoraMinutos + 1) / 5) * 5
}

function LinhaAberta({ item, nomeDoProfissional, aoAbrir }) {
  const quem = nomeDoProfissional ? ' · ' + nomeDoProfissional : ''
  return (
    <button
      type="button"
      onClick={() => aoAbrir(item)}
      aria-haspopup="dialog"
      className="flex min-h-12 w-full items-center gap-2 rounded-2xl border-2 border-livre-borda bg-livre-fundo px-4 py-2 text-left text-lg text-texto"
    >
      <CircleCheck className="size-5 shrink-0 text-livre" aria-hidden="true" />
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="font-semibold text-livre">Aberto para clientes</span>
        <span className="sr-only"> · </span>
        <span>
          {horaDoAberto(item.aberto)}
          {quem}
        </span>
      </span>
      <ChevronRight className="size-5 shrink-0" aria-hidden="true" />
    </button>
  )
}

function nomeDoBloqueio(item) {
  if (!item.atalho) return item.motivo
  return item.motivo === 'Fechado pela agenda' ? 'Fechado pela agenda' : 'Fechado pela agenda · ' + item.motivo
}

function LinhaQuePassou({ item, data, podeRegistrar, nomes, mostrarNomes, aoEscolherProfissional }) {
  const hora = formatarMinutos(item.inicio)
  const texto = item.fechado ? 'Fechado · passou' : 'Passou'
  const textoLido = item.fechado ? 'passou, fechado para clientes' : 'passou'
  const corDoFechado = 'rounded-2xl border-2 border-fechado-borda bg-fechado-fundo px-4 text-texto'
  const textoDaLinha = (
    <span className="flex min-w-0 flex-1 items-center gap-2 text-fechado">
      <Lock className="size-5 shrink-0" aria-hidden="true" />
      <span className="min-w-0">{texto}</span>
    </span>
  )
  if (!podeRegistrar) {
    return (
      <p className={'flex min-h-14 items-center gap-3 ' + corDoFechado}>
        <span className="text-2xl font-semibold">{hora}</span>
        <span className="sr-only">, {textoLido}</span>
        <span aria-hidden="true" className="flex min-w-0 flex-1">
          {textoDaLinha}
        </span>
      </p>
    )
  }

  const quem = item.profissionalIds.map((id) => nomes[id]).join(', ')
  const varios = item.profissionalIds.length > 1
  const classes = 'flex min-h-14 w-full items-center gap-3 text-left ' + corDoFechado
  const conteudo = (
    <>
      <span className="text-2xl font-semibold">{hora}</span>
      {textoDaLinha}
      <Plus className="size-7 shrink-0 text-principal" aria-hidden="true" />
    </>
  )
  const rotulo = 'Registrar atendimento às ' + hora + ', já passou' + (item.fechado ? ', fechado para clientes' : '')

  if (varios) {
    return (
      <button
        type="button"
        onClick={() => aoEscolherProfissional(item)}
        aria-haspopup="dialog"
        aria-label={rotulo + '. De: ' + quem}
        className={classes}
      >
        {conteudo}
      </button>
    )
  }

  return (
    <Link
      to={enderecoDoNovo(data, item.inicio, item.profissionalIds[0], item.fechado)}
      aria-label={rotulo + (mostrarNomes ? ', com ' + quem : '')}
      className={classes}
    >
      {conteudo}
    </Link>
  )
}

const classesDoFechado = 'flex min-h-12 items-center gap-2 rounded-2xl border-2 border-fechado-borda bg-fechado-fundo px-4 text-lg text-texto'

function ItemSimples({ item, nomeDoProfissional, aoAbrir, aoAbrirIntervalo = null }) {
  const horario = item.diaInteiro ? 'Dia inteiro' : formatarMinutos(item.inicio) + ' às ' + formatarMinutos(item.fim)
  const quem = nomeDoProfissional ? ' · ' + nomeDoProfissional : ''
  if (item.tipo === 'bloqueio') {
    return (
      <button
        type="button"
        onClick={() => aoAbrir(item)}
        aria-haspopup="dialog"
        className={classesDoFechado + ' w-full py-2 text-left'}
      >
        <Lock className="size-5 shrink-0 text-fechado" aria-hidden="true" />
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="font-semibold text-fechado">{nomeDoBloqueio(item)}</span>
          <span className="sr-only"> · </span>
          <span>
            {horario}
            {quem}
          </span>
        </span>
        <ChevronRight className="size-5 shrink-0" aria-hidden="true" />
      </button>
    )
  }
  if (aoAbrirIntervalo) {
    return (
      <button
        type="button"
        onClick={() => aoAbrirIntervalo(item)}
        aria-haspopup="dialog"
        className={classesDoFechado + ' w-full py-2 text-left'}
      >
        <Lock className="size-5 shrink-0 text-fechado" aria-hidden="true" />
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="font-semibold text-fechado">{item.motivo}</span>
          <span className="sr-only"> · </span>
          <span>
            {horario}
            {quem}
          </span>
        </span>
        <ChevronRight className="size-5 shrink-0" aria-hidden="true" />
      </button>
    )
  }
  return (
    <p className={classesDoFechado + ' py-2'}>
      <Lock className="size-5 shrink-0 text-fechado" aria-hidden="true" />
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="font-semibold text-fechado">{item.motivo}</span>
        <span className="sr-only"> · </span>
        <span>
          {horario}
          {quem}
        </span>
      </span>
    </p>
  )
}

const chaveDosLivres = 'marca-ai:agenda-esconder-livres'

function lerEsconderLivres() {
  try {
    return localStorage.getItem(chaveDosLivres) === '1'
  } catch {
    return false
  }
}

function guardarEsconderLivres(valor) {
  try {
    localStorage.setItem(chaveDosLivres, valor ? '1' : '0')
  } catch {
    return
  }
}

function MarcaDeAgora({ hora }) {
  return (
    <div id="marca-agora" className="flex items-center gap-2 text-principal">
      <span className="rounded-full bg-principal px-3 py-1 font-semibold text-sobre-principal">Agora · {hora}</span>
      <span className="h-0.5 flex-1 bg-principal" aria-hidden="true" />
    </div>
  )
}

function AgendaDoDia({ topo }) {
  const idLogado = profissionalLogado()
  const telaGrande = useTelaGrande()
  const [agora, setAgora] = useState(() => Date.now())
  const location = useLocation()
  const [params] = useSearchParams()
  const [data, setData] = useState(() => {
    const pedida = params.get('data')
    return /^\d{4}-\d{2}-\d{2}$/.test(pedida || '') ? pedida : partesEmSaoPaulo(Date.now()).data
  })
  const [soEu, setSoEu] = useState(() => !((location.state && location.state.todos) || params.get('todos') === '1'))
  const [versao, setVersao] = useState(0)
  const [recarga, setRecarga] = useState(0)
  const [versaoDaEquipe, setVersaoDaEquipe] = useState(0)
  const [dados, setDados] = useState(null)
  const [ativos, setAtivos] = useState(null)
  const [erro, setErro] = useState(null)
  const [abertoId, setAbertoId] = useState(null)
  const [removendo, setRemovendo] = useState(null)
  const [salvandoRemocao, setSalvandoRemocao] = useState(false)
  const [aviso, setAviso] = useState(() =>
    location.state && typeof location.state.aviso === 'string'
      ? {
          id: Date.now(),
          tipo: 'sucesso',
          mensagem: location.state.aviso,
          link:
            typeof location.state.whatsapp === 'string' && location.state.whatsapp.startsWith('https://wa.me/')
              ? { texto: 'Confirmar pelo WhatsApp', endereco: location.state.whatsapp }
              : null,
        }
      : null,
  )
  const rolouParaAgora = useRef(false)
  const recargaVista = useRef(0)
  const [esconderLivres, setEsconderLivres] = useState(lerEsconderLivres)
  const [escolhendo, setEscolhendo] = useState(null)
  const [acoes, setAcoes] = useState(null)
  const [bloqueioAberto, setBloqueioAberto] = useState(null)
  const [abrindo, setAbrindo] = useState(null)
  const [intervaloAberto, setIntervaloAberto] = useState(null)
  const [horarioAberto, setHorarioAberto] = useState(null)
  const [fechandoAberto, setFechandoAberto] = useState(null)
  const [salvandoFechamento, setSalvandoFechamento] = useState(false)
  const [salvandoAbertura, setSalvandoAbertura] = useState(false)
  const [calendarioAberto, setCalendarioAberto] = useState(false)
  const [lembrando, setLembrando] = useState(false)
  const [esperas, setEsperas] = useState({ data: null, lista: [] })
  const [vendoEspera, setVendoEspera] = useState(false)
  const abrirEsperaAoCarregar = useRef(params.get('espera') === '1')
  const [versaoDaEspera, setVersaoDaEspera] = useState(0)
  const [vendoRetornos, setVendoRetornos] = useState(false)
  const [vendoAniversariantes, setVendoAniversariantes] = useState(false)
  const [pendentes, setPendentes] = useState({ total: 0, lista: [] })
  const [vendoPendentes, setVendoPendentes] = useState(false)
  const [versaoDosPendentes, setVersaoDosPendentes] = useState(0)

  const agoraEmSaoPaulo = partesEmSaoPaulo(agora)
  const hoje = agoraEmSaoPaulo.data
  const ehHoje = data === hoje
  const podeRegistrar = data <= hoje && data >= primeiroDiaParaRegistrar(hoje)
  const podeVerTodos = papelLogado() === 'dono' && (ativos === null || mostrarEscolhaDeProfissional('dono', ativos.length))
  const filtro = soEu || !podeVerTodos ? idLogado : null
  const { retornos, recarregar: recarregarRetornos } = useRetornos(ehHoje, recarga + '-' + versao)
  const listaDeAniversariantes = aniversariantes(useAniversariantes(ehHoje, recarga + '-' + versao), hoje)

  useAvisosDoSalao((tipos) => {
    if (mudouAEquipe(tipos)) setVersaoDaEquipe((atual) => atual + 1)
    setRecarga((atual) => atual + 1)
  })

  useEffect(() => {
    async function carregarAtivos() {
      try {
        setAtivos(await listarProfissionaisAtivos())
      } catch {
        setAtivos((atual) => atual || [])
      }
    }
    carregarAtivos()
  }, [versaoDaEquipe])

  useEffect(() => {
    let atual = true
    const emSegundoPlano = recarga !== recargaVista.current
    recargaVista.current = recarga
    async function carregar() {
      try {
        const [dia, salao] = await Promise.all([listarAgendaDoDia(data, filtro), buscarSalao()])
        if (atual) {
          setDados({ ...dia, salao, data, filtro })
          setErro(null)
        }
      } catch (problema) {
        if (atual && !emSegundoPlano) setErro(codigoDoProblema(problema))
      }
    }
    carregar()
    return () => {
      atual = false
    }
  }, [data, filtro, versao, recarga])

  useEffect(() => {
    let atual = true
    async function carregarPendentes() {
      const resultado = await listarParaConcluir()
      if (atual && !resultado.erro) setPendentes(resultado)
    }
    carregarPendentes()
    return () => {
      atual = false
    }
  }, [versao, recarga, versaoDosPendentes])

  useEffect(() => {
    let atual = true
    async function carregarEsperas() {
      if (data < hoje) {
        abrirEsperaAoCarregar.current = false
        setEsperas({ data, lista: [] })
        return
      }
      try {
        const lista = await listarListaDeEsperaDoDia(data)
        if (atual) {
          setEsperas({ data, lista })
          if (abrirEsperaAoCarregar.current && lista.length > 0) setVendoEspera(true)
          abrirEsperaAoCarregar.current = false
        }
      } catch {
        abrirEsperaAoCarregar.current = false
        if (atual) setEsperas((anterior) => (anterior.data === data ? anterior : { data, lista: [] }))
      }
    }
    carregarEsperas()
    return () => {
      atual = false
    }
  }, [data, hoje, versao, recarga, versaoDaEspera])

  useEffect(() => {
    const relogio = setInterval(() => setAgora(Date.now()), 60000)
    return () => clearInterval(relogio)
  }, [])

  const carregado = dados && dados.data === data && dados.filtro === filtro

  useEffect(() => {
    if (!carregado || !ehHoje || rolouParaAgora.current) return
    const marca = document.getElementById('marca-agora')
    if (marca) {
      marca.scrollIntoView({ block: 'center' })
      rolouParaAgora.current = true
    }
  }, [carregado, ehHoje])

  function trocarEsconderLivres() {
    guardarEsconderLivres(!esconderLivres)
    setEsconderLivres(!esconderLivres)
  }

  function aoMudarStatus(resultado) {
    const quantosEsperam = esperas.data === data ? esperas.lista.length : 0
    if (!resultado.erro && resultado.status === 'cancelado' && quantosEsperam > 0) {
      setAviso({
        id: Date.now(),
        tipo: 'sucesso',
        mensagem: resultado.mensagem + ' ' + textoDaQuantidadeNaEspera(quantosEsperam) + '.',
        acao: { texto: 'Ver lista de espera', aoClicar: () => setVendoEspera(true) },
        link: resultado.link || null,
      })
      setAbertoId(null)
      setVersao((atual) => atual + 1)
      return
    }
    setAviso({
      id: Date.now(),
      tipo: resultado.erro ? 'erro' : 'sucesso',
      mensagem: resultado.mensagem,
      link: resultado.erro ? null : resultado.link || null,
    })
    if (!resultado.erro && resultado.status === 'cancelado') setAbertoId(null)
    setVersao((atual) => atual + 1)
  }

  function pedirRemocao(agendamentos) {
    setAbertoId(null)
    setRemovendo(agendamentos)
  }

  async function confirmarRemocao() {
    const ids = removendo.map((agendamento) => agendamento.id)
    setSalvandoRemocao(true)
    const resultado = await removerDaAgenda(ids)
    setSalvandoRemocao(false)
    setRemovendo(null)
    setAviso({
      id: Date.now(),
      tipo: resultado.erro ? 'erro' : 'sucesso',
      mensagem: resultado.erro
        ? 'Não conseguimos remover da agenda. Confira a agenda e tente de novo.'
        : ids.length === 1
          ? 'Removido da agenda.'
          : ids.length + ' cancelados removidos da agenda.',
    })
    setVersao((atual) => atual + 1)
  }

  async function confirmarAbrirDeNovo() {
    setSalvandoAbertura(true)
    const resultado = await removerBloqueio(abrindo.bloqueio.id)
    setSalvandoAbertura(false)
    setAbrindo(null)
    setAviso({
      id: Date.now(),
      tipo: resultado.erro ? 'erro' : 'sucesso',
      mensagem:
        resultado.erro === 'muito_antigo'
          ? 'Só dá para abrir de novo fechamentos de até 30 dias atrás.'
          : resultado.erro
            ? 'Não conseguimos abrir de novo. Confira a agenda e tente de novo.'
            : 'Horários abertos de novo.',
    })
    setVersao((atual) => atual + 1)
  }

  function pedirFecharDeNovo(item) {
    const doProfissional = abertosDoProfissional(dados.abertos, item.profissionalId, data).filter((aberto) => aberto.id !== item.aberto.id)
    const normais = dados.turnosNormais.filter((turno) => turno.profissional_id === item.profissionalId)
    const pedacos = pedacosQueFecham(item.aberto, juntarTurnosComAbertos(normais, doProfissional))
    setHorarioAberto(null)
    setFechandoAberto({ item, impedem: clientesQueImpedem(dados.agendamentos, item.aberto, pedacos, Date.now()) })
  }

  async function confirmarFecharDeNovo() {
    setSalvandoFechamento(true)
    const resultado = await fecharHorarioAberto(fechandoAberto.item.aberto.id)
    setSalvandoFechamento(false)
    setFechandoAberto(null)
    setAviso({
      id: Date.now(),
      tipo: resultado.erro ? 'erro' : 'sucesso',
      mensagem: resultado.erro
        ? resultado.erro === 'tem_agendamento_no_periodo'
          ? 'Já tem cliente marcado nesse período. Remarque ou cancele antes de fechar.'
          : mensagemDoErroAoFechar(resultado.erro)
        : 'Horário fechado de novo. Os clientes não veem mais esse período.',
    })
    setVersao((atual) => atual + 1)
  }

  const listaDoDia = carregado
    ? montarListaDoDia({
        data,
        agendamentos: dados.agendamentos,
        bloqueios: dados.bloqueios,
        turnos: dados.turnos,
        profissionais: dados.profissionais,
        intervalo: dados.salao.intervalo_minutos,
        hoje,
        agoraMinutos: agoraEmSaoPaulo.minutosDoDia,
        faixa: dados.faixa,
        abertos: dados.abertos,
      })
    : []

  const itensComAgora = listaDoDia.filter(
    (item) => !(esconderLivres && (item.tipo === 'livre' || item.tipo === 'passou' || item.tipo === 'fechado')),
  )
  if (carregado && ehHoje) {
    const posicao = itensComAgora.findIndex((item) => item.inicio > agoraEmSaoPaulo.minutosDoDia)
    const marca = { tipo: 'agora', chave: 'agora' }
    if (posicao === -1) itensComAgora.push(marca)
    else itensComAgora.splice(posicao, 0, marca)
  }

  const resumo = carregado ? resumirDia(dados.agendamentos) : null
  const esperasDoDia = esperas.data === data ? esperas.lista : []
  const nomes = carregado ? Object.fromEntries(dados.profissionais.map((item) => [item.id, primeiroNome(item.nome)])) : {}
  const aberto = carregado ? dados.agendamentos.find((agendamento) => agendamento.id === abertoId) || null : null
  const cancelados = carregado ? dados.agendamentos.filter((agendamento) => agendamento.status === 'cancelado') : []

  if (erro) {
    return (
      <ErroAoCarregar
        codigo={erro}
        aoTentarDeNovo={() => {
          setErro(null)
          setVersao((atual) => atual + 1)
        }}
      />
    )
  }

  return (
    <>
      <div className="sticky top-16 z-[5] -mx-4 -mt-4 border-b border-borda bg-fundo px-4 py-2">
        <div className="mx-auto flex max-w-lg items-center gap-2 md:max-w-none">
          <button
            type="button"
            onClick={() => setData((atual) => somarDias(atual, -1))}
            aria-label="Dia anterior"
            className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie"
          >
            <ChevronLeft className="size-6" aria-hidden="true" />
          </button>
          <h2 className="min-w-0 flex-1">
            <button
              type="button"
              onClick={() => setCalendarioAberto(true)}
              aria-haspopup="dialog"
              aria-label={'Escolher o dia no calendário. ' + (ehHoje ? 'Hoje, ' : '') + formatarDataLonga(data)}
              className="flex min-h-12 w-full items-center justify-center gap-1.5 rounded-xl px-1 text-lg leading-tight font-semibold underline decoration-2 underline-offset-4"
            >
              <CalendarDays className="size-5 shrink-0 text-principal" aria-hidden="true" />
              <span className="text-center">{ehHoje ? 'Hoje · ' + formatarDataCurta(data) : formatarDataCurta(data)}</span>
            </button>
            <span className="sr-only" aria-live="polite">
              {ehHoje ? 'Hoje, ' : ''}
              {formatarDataLonga(data)}
            </span>
          </h2>
          {!ehHoje && (
            <button
              type="button"
              onClick={() => setData(hoje)}
              className="flex min-h-12 min-w-12 shrink-0 items-center justify-center px-1 font-semibold text-principal underline underline-offset-4"
            >
              Hoje
            </button>
          )}
          <button
            type="button"
            onClick={() => setData((atual) => somarDias(atual, 1))}
            aria-label="Próximo dia"
            className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie"
          >
            <ChevronRight className="size-6" aria-hidden="true" />
          </button>
        </div>
      </div>

      {papelLogado() === 'dono' && <AvisoDaAssinatura />}
      {papelLogado() === 'dono' && <AvisoDoFusivel />}
      {papelLogado() === 'dono' && <PrimeirosPassos />}

      <div className="contents lg:grid lg:grid-cols-[minmax(0,1fr)_minmax(0,26rem)] lg:items-start lg:gap-6">
        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <section className="flex flex-col gap-3">
            {topo('/salao/resumo?data=' + data)}
            {podeVerTodos && (
              <div className="flex flex-wrap items-center gap-2" role="group" aria-label="De quem">
                <Chip aoClicar={() => setSoEu(true)} selecionado={soEu}>
                  Só eu
                </Chip>
                <Chip aoClicar={() => setSoEu(false)} selecionado={!soEu}>
                  Todos
                </Chip>
              </div>
            )}

            <button
              type="button"
              onClick={trocarEsconderLivres}
              aria-pressed={esconderLivres}
              className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 font-semibold text-principal"
            >
              {esconderLivres ? <Eye className="size-5" aria-hidden="true" /> : <EyeOff className="size-5" aria-hidden="true" />}
              {esconderLivres ? 'Mostrar horários livres' : 'Esconder horários livres'}
            </button>

            {data >= hoje && (
              <div className="flex flex-col gap-2">
                <Link
                  to={enderecoDoFechar(data, null, filtro)}
                  className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 text-center font-semibold text-principal"
                >
                  <Lock className="size-5 shrink-0" aria-hidden="true" />
                  Fechar horários
                </Link>
                <Link
                  to={enderecoDoAbrir(data, null, filtro)}
                  className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 text-center font-semibold text-principal"
                >
                  <LockOpen className="size-5 shrink-0" aria-hidden="true" />
                  Abrir horário
                </Link>
              </div>
            )}

            <BotaoParaConcluir quantidade={pendentes.total} aoAbrir={() => setVendoPendentes(true)} />

            {ehHoje && (
              <button
                type="button"
                onClick={() => setLembrando(true)}
                className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 font-semibold text-principal"
              >
                <BellRing className="size-5" aria-hidden="true" />
                Lembrar os clientes de amanhã
              </button>
            )}

            {ehHoje && (
              <BotaoAniversariantes quantidade={listaDeAniversariantes.length} aoAbrir={() => setVendoAniversariantes(true)} />
            )}

            {ehHoje && (
              <BotaoHoraDeVoltar quantidade={retornosParaAvisar(retornos).length} aoAbrir={() => setVendoRetornos(true)} />
            )}

            {esperasDoDia.length > 0 && (
              <button
                type="button"
                onClick={() => setVendoEspera(true)}
                aria-haspopup="dialog"
                className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 font-semibold text-principal"
              >
                <Hourglass className="size-5" aria-hidden="true" />
                Lista de espera ({esperasDoDia.length})
              </button>
            )}

            {resumo ? (
              <p className="text-texto-suave">
                {plural(resumo.atendimentos, 'atendimento', 'atendimentos')} · {plural(resumo.concluidos, 'concluído', 'concluídos')}{' '}
                · {plural(resumo.faltas, 'falta', 'faltas')}
                {resumo.temAgendamento && (
                  <>
                    {' '}
                    · <span className="font-semibold text-texto">{resumo.valor}</span>
                  </>
                )}
              </p>
            ) : (
              <Esqueleto classes="h-6 w-full" />
            )}
          </section>

          <section className="flex flex-col gap-2" aria-label="Horários do dia">
            <p className="sr-only" role="status">
              {carregado ? '' : 'Carregando a agenda'}
            </p>

            {!carregado && (
              <>
                <Esqueleto classes="h-24 w-full rounded-2xl" />
                <Esqueleto classes="h-12 w-full rounded-2xl" />
                <Esqueleto classes="h-24 w-full rounded-2xl" />
              </>
            )}

            {carregado && dados.agendamentos.length === 0 && (
              <Card>
                <p className="font-semibold">
                  {!dados.salaoAberto
                    ? 'Salão fechado neste dia.'
                    : dados.turnos.length === 0
                      ? 'Você não atende neste dia.'
                      : 'Nenhum atendimento neste dia.'}
                </p>
                {(!dados.salaoAberto || dados.turnos.length === 0) && data >= hoje && (
                  <div className="mt-3 flex flex-col gap-2">
                    <Botao
                      variante="secundario"
                      larguraTotal
                      para={'/salao/configuracoes/horarios-especiais?data=' + data + '&profissional=' + (filtro || idLogado)}
                    >
                      <CalendarClock className="size-5" aria-hidden="true" />
                      Abrir este dia
                    </Botao>
                    <Botao variante="secundario" larguraTotal para={enderecoDoAbrir(data, null, filtro || idLogado)}>
                      <LockOpen className="size-5" aria-hidden="true" />
                      Abrir um horário
                    </Botao>
                    <Botao
                      variante="secundario"
                      larguraTotal
                      para={'/salao/novo?data=' + data + '&profissional=' + (filtro || idLogado) + '&encaixe=1'}
                    >
                      <Clock className="size-5" aria-hidden="true" />
                      Marcar fora do horário
                    </Botao>
                  </div>
                )}
                {(!dados.salaoAberto || dados.turnos.length === 0) && data < hoje && podeRegistrar && (
                  <div className="mt-3">
                    <Botao
                      variante="secundario"
                      larguraTotal
                      para={'/salao/novo?data=' + data + '&profissional=' + (filtro || idLogado) + '&encaixe=1'}
                    >
                      <Plus className="size-5" aria-hidden="true" />
                      Registrar um atendimento
                    </Botao>
                  </div>
                )}
              </Card>
            )}

            {carregado &&
              itensComAgora.map((item) => {
                if (item.tipo === 'agora') return <MarcaDeAgora key="agora" hora={agoraEmSaoPaulo.hora} />
                if (item.tipo === 'atendimento') {
                  return (
                    <ItemDeAtendimento
                      key={item.chave}
                      item={item}
                      dia={data}
                      ehHoje={ehHoje}
                      mostrarProfissional={filtro === null}
                      aoAbrir={() => setAbertoId(item.agendamento.id)}
                      aoRemover={() => pedirRemocao([item.agendamento])}
                      selecionado={telaGrande && item.agendamento.id === abertoId}
                    />
                  )
                }
                if (item.tipo === 'passou') {
                  return (
                    <LinhaQuePassou
                      key={item.chave}
                      item={item}
                      data={data}
                      podeRegistrar={podeRegistrar}
                      nomes={nomes}
                      mostrarNomes={filtro === null}
                      aoEscolherProfissional={setEscolhendo}
                    />
                  )
                }
                if (item.tipo === 'fechado') {
                  return (
                    <LinhaFechada
                      key={item.chave}
                      item={item}
                      nomes={nomes}
                      mostrarNomes={filtro === null}
                      aoAbrir={setAcoes}
                    />
                  )
                }
                if (item.tipo === 'livre') {
                  return (
                    <LinhaLivre
                      key={item.chave}
                      item={item}
                      nomes={nomes}
                      mostrarNomes={filtro === null}
                      aoAbrir={setAcoes}
                    />
                  )
                }
                if (item.tipo === 'aberto') {
                  return (
                    <LinhaAberta
                      key={item.chave}
                      item={item}
                      nomeDoProfissional={filtro !== null ? '' : nomes[item.profissionalId]}
                      aoAbrir={setHorarioAberto}
                    />
                  )
                }
                const intervaloTocavel =
                  item.tipo === 'intervalo' && (data > hoje || (ehHoje && item.fim > agoraEmSaoPaulo.minutosDoDia + 5))
                return (
                  <ItemSimples
                    key={item.chave}
                    item={item}
                    nomeDoProfissional={filtro !== null ? '' : nomes[item.profissionalId]}
                    aoAbrir={setBloqueioAberto}
                    aoAbrirIntervalo={intervaloTocavel ? setIntervaloAberto : null}
                  />
                )
              })}

            {cancelados.length >= 2 && (
              <Botao variante="secundario" larguraTotal aoClicar={() => pedirRemocao(cancelados)}>
                Remover os {cancelados.length} cancelados do dia
              </Botao>
            )}

            <div className="h-24" aria-hidden="true" />
          </section>
        </div>

        {telaGrande && (
          <div className="sticky top-36 max-h-[calc(100dvh-15rem)] overflow-y-auto rounded-3xl">
            <PainelDoAtendimento
              aoLado
              agendamento={aberto}
              salao={carregado ? dados.salao : null}
              aoFechar={() => setAbertoId(null)}
              aoMudar={aoMudarStatus}
              aoRemoverDaAgenda={(agendamento) => pedirRemocao([agendamento])}
            />
          </div>
        )}
      </div>

      <BotaoNovoAgendamento />

      {!telaGrande && (
        <PainelDoAtendimento
          agendamento={aberto}
          salao={carregado ? dados.salao : null}
          aoFechar={() => setAbertoId(null)}
          aoMudar={aoMudarStatus}
          aoRemoverDaAgenda={(agendamento) => pedirRemocao([agendamento])}
        />
      )}

      <CalendarioDoMes
        aberto={calendarioAberto}
        aoFechar={() => setCalendarioAberto(false)}
        hoje={hoje}
        primeiroDia={limiteParaTras(hoje)}
        limite={limiteDoBalcao(hoje)}
        dataSelecionada={data}
        modo="agenda"
        chaveDosDias={String(filtro)}
        carregarDias={(datas) => listarSituacaoDosDiasDaAgenda(datas, filtro)}
        aoEscolher={(escolhida) => {
          setCalendarioAberto(false)
          setData(escolhida)
        }}
      />

      {carregado && (
        <ListaDeEsperaDoDia
          aberto={vendoEspera}
          data={data}
          esperas={esperasDoDia}
          nomeDoSalao={dados.salao.nome}
          aoFechar={() => setVendoEspera(false)}
          aoMarcar={() => setVersaoDaEspera((atual) => atual + 1)}
        />
      )}

      <ParaConcluir
        aberto={vendoPendentes}
        pendentes={pendentes}
        mostrarProfissional={podeVerTodos}
        aoFechar={() => setVendoPendentes(false)}
        aoMudar={() => {
          setVersaoDosPendentes((atual) => atual + 1)
          setVersao((atual) => atual + 1)
        }}
      />

      {carregado && (
        <HoraDeVoltar
          aberto={vendoRetornos}
          retornos={retornos}
          nomeDoSalao={dados.salao.nome}
          mostrarProfissional={podeVerTodos}
          aoFechar={() => setVendoRetornos(false)}
          aoMudar={recarregarRetornos}
        />
      )}

      {carregado && (
        <Aniversariantes
          aberto={vendoAniversariantes}
          lista={listaDeAniversariantes}
          nomeDoSalao={dados.salao.nome}
          aoFechar={() => setVendoAniversariantes(false)}
        />
      )}

      {carregado && (
        <LembretesDeAmanha
          aberto={lembrando}
          amanha={somarDias(hoje, 1)}
          filtro={filtro}
          nomeDoSalao={dados.salao.nome}
          mostrarProfissional={filtro === null}
          aoFechar={() => setLembrando(false)}
        />
      )}

      <PainelInferior
        aberto={Boolean(escolhendo)}
        titulo={
          escolhendo
            ? (escolhendo.tipo === 'passou' ? 'Registrar às ' : escolhendo.tipo === 'fechado' ? 'Encaixar às ' : 'Agendar às ') +
              formatarMinutos(escolhendo.inicio) +
              ' com…'
            : ''
        }
        aoFechar={() => setEscolhendo(null)}
      >
        {escolhendo && (
          <div className="flex flex-col gap-2">
            {escolhendo.profissionalIds.map((id) => (
              <Botao key={id} variante="secundario" larguraTotal grande para={enderecoDoNovo(data, escolhendo.inicio, id, escolhendo.tipo === 'fechado' || escolhendo.fechado === true)}>
                {nomes[id]}
                {id === idLogado ? ' (você)' : ''}
              </Botao>
            ))}
          </div>
        )}
      </PainelInferior>

      <PainelInferior
        aberto={Boolean(acoes)}
        titulo={
          acoes
            ? 'Às ' + formatarMinutos(acoes.inicio) + (filtro === null && acoes.profissionalIds.length === 1 ? ' · ' + nomes[acoes.profissionalIds[0]] : '')
            : ''
        }
        aoFechar={() => setAcoes(null)}
      >
        {acoes && (
          <div className="flex flex-col gap-2">
            {acoes.profissionalIds.length === 1 ? (
              <Botao larguraTotal grande para={enderecoDoNovo(data, acoes.inicio, acoes.profissionalIds[0], acoes.tipo === 'fechado')}>
                <Plus className="size-6" aria-hidden="true" />
                {acoes.tipo === 'fechado' ? 'Encaixar' : 'Novo agendamento'}
              </Botao>
            ) : (
              <Botao
                larguraTotal
                grande
                aoClicar={() => {
                  const item = acoes
                  setAcoes(null)
                  setEscolhendo(item)
                }}
              >
                <Plus className="size-6" aria-hidden="true" />
                {acoes.tipo === 'fechado' ? 'Encaixar' : 'Novo agendamento'}
              </Botao>
            )}
            <Botao
              variante="secundario"
              larguraTotal
              grande
              para={enderecoDoFechar(data, acoes.inicio, acoes.profissionalIds.length === 1 ? acoes.profissionalIds[0] : filtro)}
            >
              <Lock className="size-5" aria-hidden="true" />
              Fechar horários
            </Botao>
            <p className="text-texto-suave">Fechar deixa o período ocupado para os clientes, sem agendar ninguém.</p>
            {acoes.tipo === 'fechado' && (
              <>
                <Botao
                  variante="secundario"
                  larguraTotal
                  grande
                  para={enderecoDoAbrir(data, acoes.inicio, acoes.profissionalIds.length === 1 ? acoes.profissionalIds[0] : filtro)}
                >
                  <LockOpen className="size-5" aria-hidden="true" />
                  Abrir horário
                </Botao>
                <p className="text-texto-suave">Abrir deixa os clientes agendarem esse período pelo app, só neste dia.</p>
              </>
            )}
          </div>
        )}
      </PainelInferior>

      <PainelInferior
        aberto={Boolean(intervaloAberto)}
        titulo={intervaloAberto ? 'Intervalo · ' + formatarMinutos(intervaloAberto.inicio) + ' às ' + formatarMinutos(intervaloAberto.fim) : ''}
        aoFechar={() => setIntervaloAberto(null)}
      >
        {intervaloAberto && (
          <div className="flex flex-col gap-2">
            {filtro === null && <p className="text-texto-suave">De {nomes[intervaloAberto.profissionalId]}</p>}
            <p>Nesse período os clientes não conseguem agendar.</p>
            <Botao
              larguraTotal
              grande
              para={enderecoDoAbrir(data, inicioParaAbrir(intervaloAberto, ehHoje, agoraEmSaoPaulo.minutosDoDia), intervaloAberto.profissionalId)}
            >
              <LockOpen className="size-5" aria-hidden="true" />
              Abrir horário
            </Botao>
            <p className="text-texto-suave">Abrir deixa os clientes agendarem esse período pelo app, só neste dia.</p>
          </div>
        )}
      </PainelInferior>

      <PainelInferior
        aberto={Boolean(horarioAberto)}
        titulo="Aberto para clientes"
        aoFechar={() => setHorarioAberto(null)}
      >
        {horarioAberto && (
          <div className="flex flex-col gap-3">
            <p>
              <span className="block font-semibold">{formatarDataLonga(data)}</span>
              <span className="block">{horaDoAberto(horarioAberto.aberto)}</span>
              {filtro === null && <span className="block text-texto-suave">De {nomes[horarioAberto.profissionalId]}</span>}
            </p>
            <p className="text-texto-suave">Os clientes podem agendar esse período pelo app. Vale só para este dia.</p>
            {(papelLogado() === 'dono' || horarioAberto.profissionalId === idLogado) &&
              instanteEmSaoPaulo(data, horarioAberto.fim) > agora && (
                <Botao variante="secundario" larguraTotal aoClicar={() => pedirFecharDeNovo(horarioAberto)}>
                  <Lock className="size-5" aria-hidden="true" />
                  Fechar de novo
                </Botao>
              )}
          </div>
        )}
      </PainelInferior>

      <Dialogo
        aberto={Boolean(fechandoAberto)}
        titulo={fechandoAberto && fechandoAberto.impedem.length > 0 ? 'Não dá para fechar' : 'Fechar de novo?'}
        aoFechar={() => setFechandoAberto(null)}
      >
        {fechandoAberto && fechandoAberto.impedem.length > 0 && (
          <>
            <p>{textoDosClientesMarcados(fechandoAberto.impedem, data, 'fechar')}</p>
            <Botao variante="secundario" larguraTotal aoClicar={() => setFechandoAberto(null)}>
              Voltar
            </Botao>
          </>
        )}
        {fechandoAberto && fechandoAberto.impedem.length === 0 && (
          <>
            <p>
              O período das {horaDoAberto(fechandoAberto.item.aberto)} deixa de aceitar agendamentos pelo app. O resto do
              expediente não muda.
            </p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setFechandoAberto(null)}>
                Voltar
              </Botao>
              <Botao larguraTotal carregando={salvandoFechamento} aoClicar={confirmarFecharDeNovo}>
                {!salvandoFechamento && <Lock className="size-5" aria-hidden="true" />}
                Fechar de novo
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <PainelInferior
        aberto={Boolean(bloqueioAberto)}
        titulo={bloqueioAberto ? (bloqueioAberto.atalho ? 'Fechado pela agenda' : bloqueioAberto.motivo) : ''}
        aoFechar={() => setBloqueioAberto(null)}
      >
        {bloqueioAberto && (
          <div className="flex flex-col gap-3">
            <p>
              <span className="block font-semibold">{descreverBloqueio(bloqueioAberto.bloqueio).datas}</span>
              <span className="block">{descreverBloqueio(bloqueioAberto.bloqueio).horario}</span>
              {filtro === null && <span className="block text-texto-suave">De {nomes[bloqueioAberto.profissionalId]}</span>}
            </p>
            {bloqueioAberto.atalho && bloqueioAberto.motivo !== 'Fechado pela agenda' && (
              <p>
                <span className="text-texto-suave">Observação: </span>
                {bloqueioAberto.motivo}
              </p>
            )}
            <p className="text-texto-suave">
              {bloqueioAberto.atalho
                ? 'Para o cliente, esses horários aparecem como ocupados.'
                : 'Cliente vê: ' + nomeDoMotivoParaOCliente(bloqueioAberto.bloqueio.motivo_para_cliente)}
            </p>
            {(papelLogado() === 'dono' || bloqueioAberto.profissionalId === idLogado) &&
              podeRegistrarNoFechado(bloqueioAberto.bloqueio, agora, hoje, dados.salao.intervalo_minutos) && (
                <Botao
                  larguraTotal
                  para={enderecoDoRegistroNoFechado(bloqueioAberto.bloqueio, agora, hoje, dados.salao.intervalo_minutos)}
                >
                  <History className="size-5" aria-hidden="true" />
                  Registrar atendimento aqui
                </Botao>
              )}
            {(papelLogado() === 'dono' || bloqueioAberto.profissionalId === idLogado) &&
              podeAbrirDeNovo(bloqueioAberto.bloqueio, agora, hoje) && (
                <Botao
                  variante="secundario"
                  larguraTotal
                  aoClicar={() => {
                    const item = bloqueioAberto
                    setBloqueioAberto(null)
                    setAbrindo(item)
                  }}
                >
                  <LockOpen className="size-5" aria-hidden="true" />
                  Abrir de novo
                </Botao>
              )}
          </div>
        )}
      </PainelInferior>

      <Dialogo aberto={Boolean(abrindo)} titulo="Abrir de novo?" aoFechar={() => setAbrindo(null)}>
        {abrindo && (
          <>
            <p>
              {partesEmSaoPaulo(abrindo.bloqueio.inicio).data !== partesEmSaoPaulo(new Date(abrindo.bloqueio.fim).getTime() - 1).data
                ? abrindo.bloqueio.motivo + ' de ' + descreverBloqueio(abrindo.bloqueio).datas + ' sai inteiro, em todos os dias.'
                : (abrindo.atalho ? 'O fechamento' : abrindo.bloqueio.motivo) + ' de ' + descreverBloqueio(abrindo.bloqueio).datas + ' (' + descreverBloqueio(abrindo.bloqueio).horario + ') sai da agenda.'}{' '}
              {avisoDeAbrirDeNovo(abrindo.bloqueio, agora)}
            </p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setAbrindo(null)}>
                Voltar
              </Botao>
              <Botao larguraTotal carregando={salvandoAbertura} aoClicar={confirmarAbrirDeNovo}>
                {!salvandoAbertura && <LockOpen className="size-5" aria-hidden="true" />}
                Abrir de novo
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Dialogo
        aberto={Boolean(removendo)}
        titulo={removendo && removendo.length > 1 ? 'Remover os ' + removendo.length + ' cancelados do dia?' : 'Remover da agenda?'}
        aoFechar={() => setRemovendo(null)}
      >
        {removendo && (
          <>
            <p>
              {removendo.length === 1
                ? 'O atendimento cancelado de ' +
                  removendo[0].cliente.nome +
                  ' (' +
                  partesEmSaoPaulo(removendo[0].inicio).hora +
                  ') sai da Agenda. Ele continua no Resumo e na ficha do cliente.'
                : 'Eles saem da Agenda deste dia e continuam no Resumo e na ficha de cada cliente.'}
            </p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setRemovendo(null)}>
                Voltar
              </Botao>
              <Botao larguraTotal carregando={salvandoRemocao} aoClicar={confirmarRemocao}>
                {!salvandoRemocao && <EyeOff className="size-5" aria-hidden="true" />}
                {removendo.length === 1 ? 'Remover da agenda' : 'Remover os ' + removendo.length}
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Aviso aviso={aviso} definirAviso={setAviso} alto />
    </>
  )
}

function BotaoNovoAgendamento() {
  return (
    <div className="fixed inset-x-0 bottom-[calc(4rem+env(safe-area-inset-bottom))] z-10 border-t border-borda bg-superficie md:bottom-0 md:left-64">
      <div className="mx-auto max-w-lg px-4 py-3 md:max-w-(--largura)">
        <Botao para="/salao/novo" larguraTotal grande>
          <Plus className="size-6" aria-hidden="true" />
          Novo agendamento
        </Botao>
      </div>
    </div>
  )
}

function Agenda() {
  const [params, setParams] = useSearchParams()
  const visao = params.get('visao') === 'lista' ? 'lista' : 'dia'

  function topo(enderecoDoResumo) {
    return (
      <div className="flex flex-wrap items-center gap-2">
        <div className="flex flex-wrap gap-2" role="group" aria-label="Ver a agenda">
          <Chip aoClicar={() => setParams({}, { replace: true })} selecionado={visao === 'dia'}>
            Por dia
          </Chip>
          <Chip aoClicar={() => setParams({ visao: 'lista' }, { replace: true })} selecionado={visao === 'lista'}>
            Lista
          </Chip>
        </div>
        <Link
          to={enderecoDoResumo}
          className="ml-auto inline-flex min-h-12 items-center gap-2 rounded-full border-2 border-principal bg-superficie px-4 font-semibold text-principal"
        >
          <ChartColumn className="size-5" aria-hidden="true" />
          Resumo
        </Link>
      </div>
    )
  }

  if (visao === 'lista') {
    return (
      <>
        <AgendaEmLista topo={topo('/salao/resumo')} />
        <BotaoNovoAgendamento />
      </>
    )
  }
  return <AgendaDoDia topo={topo} />
}

export default Agenda
