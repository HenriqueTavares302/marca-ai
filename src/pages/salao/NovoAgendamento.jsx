import { useEffect, useRef, useState } from 'react'
import { useBlocker, useNavigate, useSearchParams } from 'react-router-dom'
import { CalendarDays, Check, CircleCheck, Clock, History, Lock, Plus, Search, Store, UserRound } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CalendarioDoMes from '../../components/CalendarioDoMes.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Chip from '../../components/Chip.jsx'
import DiaDaFaixa from '../../components/DiaDaFaixa.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import EscolhaDaRepeticao from '../../components/EscolhaDaRepeticao.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import FileiraRolavel from '../../components/FileiraRolavel.jsx'
import GradeDeHorarios from '../../components/GradeDeHorarios.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import PainelDeTamanho from '../../components/PainelDeTamanho.jsx'
import { ValorCobrado } from '../../components/PainelDoAtendimento.jsx'
import PrecoDoServico from '../../components/PrecoDoServico.jsx'
import PreviaDasDatas from '../../components/PreviaDasDatas.jsx'
import RodapeFixo from '../../components/RodapeFixo.jsx'
import {
  buscarFechamento,
  buscarSalao,
  criarAgendamento,
  criarAgendamentoRepetido,
  gerarLinkDoHorario,
  listarClientes,
  listarDatasAbertas,
  listarHorariosLivres,
  listarHorariosPassados,
  listarHorariosSemServico,
  listarProfissionaisComServicos,
  listarServicosComVariacoes,
  listarSituacaoDosDiasDaAgenda,
  listarSituacaoDosDiasDoSalao,
  previaDaRepeticao,
  registrarAtendimento,
  registrarNoFechado,
  verificarEncaixe,
} from '../../data/consultas.js'
import { codigoDoProblema, mensagemDoErro } from '../../data/supabase/erros.js'
import {
  itensParaOBanco,
  juntarComE,
  profissionaisQueFazemTudo,
  resumirEscolha,
  servicosQueFaltam,
  textoDaQuantidade,
  textoDoValorTotal,
} from '../../utils/agendamento.js'
import {
  apenasDigitosDoCelular,
  avisoDoNoveNoCelular,
  completarCelular,
  erroDoCelular,
  erroDoNome,
  filtrarClientes,
  formatarCelular,
  semAcento,
} from '../../utils/cliente.js'
import {
  diasDaFaixa,
  diasQuePassaram,
  limiteDoBalcao,
  primeiroDiaParaRegistrar,
  quantidadeDeDiasDaFaixa,
} from '../../utils/calendarioDoMes.js'
import { avisoDePassarDoFechamento, ehFechamentoDaAgenda, horariosDoFechamento, textoDoFechamento } from '../../utils/fechamentoQuePassou.js'
import { formatarDataCurta, formatarDuracao, formatarPreco, linkDoWhatsapp } from '../../utils/formatos.js'
import { hojeEmSaoPaulo, instanteEmSaoPaulo, partesEmSaoPaulo, somarDias } from '../../utils/fuso.js'
import { formatarMinutos, minutosDaHora } from '../../utils/horariosLivres.js'
import { mostrarAcimaDoRodape, rolarFaixaParaODia } from '../../utils/rolagem.js'
import { valorDoPix } from '../../utils/pix.js'
import { mensagemDeConfirmacaoDoBalcao } from '../../utils/mensagens.js'
import { linkDaVitrine, linkDoHorario } from '../../lib/salao.js'
import { precoParaMostrar } from '../../utils/precos.js'
import {
  dataEHora,
  errosDaRepeticao,
  mensagemDoErroDaSerie,
  repeticaoInicial,
  repeticaoParaOBanco,
  resumirPrevia,
  textoDaFrequencia,
  textoDoResultadoDaSerie,
} from '../../utils/repeticao.js'
import { mostrarEscolhaDeProfissional, papelLogado, profissionalLogado } from '../../utils/sessao.js'


async function situacaoSemServico(profissionalId, datas) {
  const dias = await listarSituacaoDosDiasDaAgenda(datas, profissionalId)
  return dias.map((dia) => ({
    data: dia.data,
    aberto: dia.situacao !== 'fechado',
    lotado: dia.situacao === 'lotado',
    encerrado: false,
  }))
}

function situacaoDoInicio(instante, duracao) {
  const agora = Date.now()
  return { passou: instante <= agora, emAndamento: instante <= agora && instante + duracao * 60000 > agora }
}

function diasDoBalcao(inicio, hoje) {
  const limite = limiteDoBalcao(hoje)
  return inicio === hoje ? diasQuePassaram(hoje).concat(diasDaFaixa(hoje, limite)) : diasDaFaixa(inicio, limite)
}

function mensagemDoErroAoSalvar(erro) {
  if (erro === 'horario_ocupado') return 'Esse horário acabou de ser ocupado. Escolha outro.'
  if (erro === 'ja_passou') return 'Esse horário já passou. Escolha outro.'
  if (erro === 'nao_passou') return 'Esse horário ainda não passou. Escolha de novo.'
  if (erro === 'muito_antigo') return 'Só dá para registrar atendimentos de até 30 dias atrás.'
  if (erro === 'fora_do_fechamento' || erro === 'nao_encontrado') {
    return 'Esse horário fechado mudou. Volte à Agenda e confira.'
  }
  if (erro === 'recebimento_invalido' || erro === 'status_invalido') return 'Confira o valor cobrado e a forma recebida.'
  if (erro === 'nome_invalido') return 'Confira o nome do cliente.'
  if (erro === 'telefone_invalido') return 'Confira o celular do cliente.'
  if (erro === 'forma_de_pagamento_invalida') {
    return 'O Pix não está disponível para este agendamento. Ficou "No salão": confira e agende de novo.'
  }
  return mensagemDoErroDaSerie(erro) || 'Não conseguimos salvar. Tente de novo.'
}

function encaixeDoResultado(resultado, minutos, duracao, chave) {
  const faixa = formatarMinutos(minutos) + ' às ' + formatarMinutos(minutos + duracao)
  if (resultado.livre) return { chave, livre: true, faixa, foraDoExpediente: resultado.foraDoExpediente, passou: resultado.passou }
  let mensagem = 'Não conseguimos conferir o encaixe. Tente de novo.'
  if (resultado.erro === 'muito_antigo') mensagem = 'Só dá para registrar atendimentos de até 30 dias atrás.'
  if (resultado.erro === 'conflito') {
    const inicio = partesEmSaoPaulo(resultado.conflito.inicio).hora
    const fim = partesEmSaoPaulo(resultado.conflito.fim).hora
    mensagem =
      resultado.conflito.tipo === 'atendimento'
        ? faixa + ' bate com o atendimento de ' + resultado.conflito.nome + ' (' + inicio + ' às ' + fim + ').'
        : faixa + ' bate com: ' + resultado.conflito.nome + ' (' + inicio + ' às ' + fim + ').'
  }
  return { chave, livre: false, mensagem }
}

function lerParametros(params, hoje, idLogado) {
  const data = params.get('data')
  const hora = params.get('hora')
  const profissional = Number(params.get('profissional'))
  const clienteId = Number(params.get('cliente'))
  const fechamento = Number(params.get('fechamento'))
  const dataValida =
    /^\d{4}-\d{2}-\d{2}$/.test(data || '') && data >= primeiroDiaParaRegistrar(hoje) && data <= limiteDoBalcao(hoje)
  const horaValida = /^\d{2}:\d{2}$/.test(hora || '') && minutosDaHora(hora) < 24 * 60
  return {
    data: dataValida ? data : hoje,
    minutos: dataValida && horaValida ? minutosDaHora(hora) : null,
    passou: dataValida && horaValida && instanteEmSaoPaulo(data, minutosDaHora(hora)) <= Date.now(),
    profissionalId: papelLogado() === 'dono' && Number.isInteger(profissional) && profissional > 0 ? profissional : idLogado,
    clienteId: Number.isInteger(clienteId) && clienteId > 0 ? clienteId : null,
    encaixe: dataValida && params.get('encaixe') === '1',
    fechamento: dataValida && horaValida && Number.isInteger(fechamento) && fechamento > 0 ? fechamento : null,
  }
}

function Secao({ id, numero, titulo, erro, children }) {
  return (
    <section id={id} className="flex scroll-mt-24 flex-col gap-3">
      <h2 tabIndex={-1} className="text-2xl font-semibold">
        <span className="text-principal">{numero} ·</span> {titulo}
      </h2>
      {erro && <MensagemErro texto={erro} />}
      {children}
    </section>
  )
}

function LinhaDeServico({ servico, item, profissionalId, aoTocar }) {
  const escolhido = Boolean(item)
  const duracoes = servico.variacoes.map((variacao) => variacao.duracao_min)
  const tempo = item
    ? formatarDuracao(item.duracao_min)
    : duracoes.length > 0
      ? formatarDuracao(Math.min(...duracoes)) + ' a ' + formatarDuracao(Math.max(...duracoes))
      : formatarDuracao(servico.duracao_min)

  return (
    <button
      type="button"
      onClick={aoTocar}
      aria-pressed={servico.variacoes.length > 0 ? undefined : escolhido}
      aria-haspopup={servico.variacoes.length > 0 ? 'dialog' : undefined}
      className={`flex min-h-14 w-full items-center gap-3 rounded-2xl border-2 bg-superficie px-3 py-2 text-left ${
        escolhido ? 'border-principal' : 'border-borda'
      }`}
    >
      <span
        className={`flex size-8 shrink-0 items-center justify-center rounded-full border-2 ${
          escolhido ? 'border-principal bg-principal text-sobre-principal' : 'border-texto-suave text-texto-suave'
        }`}
        aria-hidden="true"
      >
        {escolhido ? <Check className="size-5" /> : <Plus className="size-5" />}
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="font-semibold">{item ? item.nome : servico.nome}</span>
        <span className="text-texto-suave">
          {tempo}
          {escolhido && <span className="sr-only">, adicionado</span>}
        </span>
      </span>
      <PrecoDoServico {...precoParaMostrar(servico, item ? item.variacao : null, profissionalId)} />
    </button>
  )
}

function ConferirSerie({ primeiro, datas, marcarFora, aoMudarMarcarFora, salvando, erro, aoVoltar, aoConfirmar }) {
  const resumo = resumirPrevia(datas, marcarFora)
  const total = resumo.marcaveis + 1
  return (
    <>
      <p>
        {total === 1 ? 'Só este dá para marcar' : 'Vão ser ' + total + ' agendamentos'}
        {resumo.pulados > 0 && '; ' + resumo.pulados + (resumo.pulados === 1 ? ' data fica' : ' datas ficam') + ' de fora'}.
      </p>
      <PreviaDasDatas
        nome="novo"
        linhas={[{ chave: 'primeiro', texto: dataEHora(primeiro), situacao: 'livre', fixa: 'Este agendamento' }].concat(
          datas.map((item) => ({ chave: item.inicio, texto: dataEHora(item.inicio), situacao: item.situacao })),
        )}
        marcarFora={marcarFora}
        aoMudarMarcarFora={aoMudarMarcarFora}
      />
      {resumo.marcaveis === 0 && <MensagemErro texto="Nenhuma das próximas datas dá para marcar. Mude o horário ou a repetição." />}
      {erro && <MensagemErro texto={erro} />}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={salvando} desabilitado={resumo.marcaveis === 0} aoClicar={aoConfirmar}>
          {salvando ? 'Agendando...' : total === 1 ? 'Agendar' : 'Agendar ' + total + ' vezes'}
        </Botao>
      </div>
    </>
  )
}

function NovoAgendamento() {
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const navegar = useNavigate()
  const [params] = useSearchParams()
  const idLogado = profissionalLogado()
  const [hoje] = useState(hojeEmSaoPaulo)
  const [inicial] = useState(() => lerParametros(params, hoje, idLogado))

  const [base, setBase] = useState(null)
  const [fechamento, setFechamento] = useState(inicial.fechamento ? undefined : null)
  const [fechamentoSumiu, setFechamentoSumiu] = useState(false)
  const [busca, setBusca] = useState('')
  const [cliente, setCliente] = useState(null)
  const [novoCelular, setNovoCelular] = useState('')
  const [celularTocado, setCelularTocado] = useState(false)
  const [noveColocado, setNoveColocado] = useState(false)
  const [parecido, setParecido] = useState(null)
  const clienteDecidido = useRef(null)

  const [buscaServico, setBuscaServico] = useState('')
  const [escolha, setEscolha] = useState([])
  const [servicoDoPainel, setServicoDoPainel] = useState(null)
  const [duracaoSemServico, setDuracaoSemServico] = useState(null)

  const [profissionalId, setProfissionalId] = useState(inicial.profissionalId)
  const [diasAbertos, setDiasAbertos] = useState([])
  const [inicioDaFaixa, setInicioDaFaixa] = useState(() =>
    inicial.data > somarDias(hoje, quantidadeDeDiasDaFaixa - 1) ? inicial.data : hoje,
  )
  const [calendarioAberto, setCalendarioAberto] = useState(false)
  const limite = limiteDoBalcao(hoje)
  const dias = diasDoBalcao(inicioDaFaixa, hoje)
  const [data, setData] = useState(inicial.data)
  const [horarios, setHorarios] = useState(null)
  const encaixeDoEndereco = inicial.encaixe && inicial.minutos !== null
  const [horario, setHorario] = useState(
    inicial.minutos === null || encaixeDoEndereco
      ? null
      : { data: inicial.data, minutos: inicial.minutos, origem: inicial.fechamento ? 'fechamento' : inicial.passou ? 'passado' : 'lista' },
  )
  const [horariosPassados, setHorariosPassados] = useState(null)
  const [verPassados, setVerPassados] = useState(inicial.passou && !encaixeDoEndereco && !inicial.fechamento)
  const [registrando, setRegistrando] = useState(null)
  const [agora, setAgora] = useState(Date.now)
  const [mostrarEncaixe, setMostrarEncaixe] = useState(inicial.encaixe)
  const horaInicialDoEncaixe = encaixeDoEndereco ? formatarMinutos(inicial.minutos) : ''
  const [horaDoEncaixe, setHoraDoEncaixe] = useState(horaInicialDoEncaixe)
  const [encaixe, setEncaixe] = useState(null)
  const [conferindo, setConferindo] = useState(false)
  const conferirSozinho = useRef(encaixeDoEndereco)

  const [observacao, setObservacao] = useState('')
  const [formaPagamento, setFormaPagamento] = useState('salao')
  const [repeticao, setRepeticao] = useState(repeticaoInicial)
  const [previaDaSerie, setPreviaDaSerie] = useState(null)
  const [marcarForaDaSerie, setMarcarForaDaSerie] = useState(false)

  const [tentouAgendar, setTentouAgendar] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [perguntarFora, setPerguntarFora] = useState(false)
  const [erroGeral, setErroGeral] = useState('')
  const enviando = useRef(false)
  const saindoDeProposito = useRef(false)

  useEffect(() => {
    async function carregar() {
      const [clientes, servicos, profissionais, salao, doEndereco] = await Promise.all([
        listarClientes(),
        listarServicosComVariacoes(),
        listarProfissionaisComServicos(),
        buscarSalao(),
        inicial.fechamento ? buscarFechamento(inicial.fechamento) : null,
      ])
      if (inicial.fechamento) {
        const valido = ehFechamentoDaAgenda(doEndereco) && (papelLogado() === 'dono' || doEndereco.profissional_id === idLogado)
        setFechamento(valido ? doEndereco : null)
        if (valido) setProfissionalId(doEndereco.profissional_id)
        else {
          setFechamentoSumiu(true)
          setHorario(null)
        }
      }
      setBase({ clientes, servicos, profissionais, salao })
      const daRota = clientes.find((item) => item.id === inicial.clienteId)
      if (daRota) setCliente({ id: daRota.id, nome: daRota.nome, telefone: daRota.telefone })
    }
    carregar().catch((problema) => setErroAoCarregar(codigoDoProblema(problema)))
  }, [inicial.clienteId, inicial.fechamento, idLogado])

  useEffect(() => {
    async function carregarDias() {
      setDiasAbertos(await listarDatasAbertas(profissionalId, [], diasDoBalcao(inicioDaFaixa, hoje)))
    }
    carregarDias().catch((problema) => setErroAoCarregar(codigoDoProblema(problema)))
  }, [profissionalId, hoje, inicioDaFaixa])

  const resumo = base ? resumirEscolha(escolha, base.servicos, profissionalId) : resumirEscolha([], [])
  const servicoIds = resumo.itens.map((item) => item.servico.id)
  const pixDoBalcao =
    base && base.salao.pix_ativo
      ? valorDoPix(
          base.salao.pix_cobranca,
          base.salao.pix_sinal,
          resumo.itens.map((item) => (item.servico.tipo_preco === 'consulta' ? null : item.preco)),
        )
      : null
  const chaveDosServicos = servicoIds.join(',')
  const chaveDosItens = JSON.stringify(itensParaOBanco(resumo))
  const possiveis = base ? profissionaisQueFazemTudo(base.profissionais, resumo.itens) : []
  const profissional = possiveis.find((item) => item.id === profissionalId) || null
  const profissionalAtual = base ? base.profissionais.find((item) => item.id === profissionalId) : null
  const intervaloDoSalao = base ? base.salao.intervalo_minutos : 30
  const semServico = resumo.quantidade === 0
  const duracao = semServico ? duracaoSemServico || intervaloDoSalao : resumo.duracaoTotal
  const opcoesDeDuracao = [...new Set([intervaloDoSalao, 60, 90, 120])].sort((a, b) => a - b)
  const podeVerHorarios = Boolean(profissional)
  const modoFechamento = Boolean(fechamento)
  const horariosNoFechamento = modoFechamento ? horariosDoFechamento(fechamento, agora, hoje, intervaloDoSalao) : []
  const diasNoFechamento = [...new Set(horariosNoFechamento.map((item) => item.data))]

  useEffect(() => {
    if (!podeVerHorarios) return
    let atual = true
    async function carregarHorarios() {
      setHorarios(null)
      const livres = data < hoje
        ? []
        : chaveDosServicos
        ? await listarHorariosLivres(
            data,
            profissionalId,
            duracao,
            chaveDosServicos.split(',').map(Number),
            null,
            true,
            JSON.parse(chaveDosItens),
          )
        : await listarHorariosSemServico(data, profissionalId, duracao)
      if (atual) setHorarios(livres)
    }
    carregarHorarios().catch((problema) => setErroAoCarregar(codigoDoProblema(problema)))
    return () => {
      atual = false
    }
  }, [podeVerHorarios, data, hoje, profissionalId, duracao, chaveDosServicos, chaveDosItens])

  const precisaDosPassados = podeVerHorarios && !modoFechamento && (data < hoje || (data === hoje && verPassados))

  useEffect(() => {
    if (!precisaDosPassados) return
    let atual = true
    async function carregarPassados() {
      setHorariosPassados(null)
      const lista = chaveDosServicos
        ? await listarHorariosPassados(data, profissionalId, JSON.parse(chaveDosItens))
        : await listarHorariosSemServico(data, profissionalId, duracao, true)
      if (atual) setHorariosPassados(lista)
    }
    carregarPassados().catch((problema) => setErroAoCarregar(codigoDoProblema(problema)))
    return () => {
      atual = false
    }
  }, [precisaDosPassados, data, profissionalId, duracao, chaveDosServicos, chaveDosItens])

  useEffect(() => {
    const relogio = setInterval(() => setAgora(Date.now()), 30000)
    return () => clearInterval(relogio)
  }, [])

  useEffect(() => {
    rolarFaixaParaODia(data)
  }, [data, diasAbertos])

  useEffect(() => {
    if (!base || inicial.minutos === null || inicial.clienteId) return
    const campo = document.getElementById('campo-nome-cliente')
    if (campo) campo.focus()
  }, [base, inicial.minutos, inicial.clienteId])

  useEffect(() => {
    if (encaixe && !conferirSozinho.current) mostrarAcimaDoRodape(document.getElementById('resultado-encaixe'))
  }, [encaixe])

  const chaveDoEncaixe = data + '|' + profissionalId + '|' + duracao

  useEffect(() => {
    if (!conferirSozinho.current || !podeVerHorarios || !/^\d{2}:\d{2}$/.test(horaDoEncaixe)) return
    let atual = true
    const minutos = minutosDaHora(horaDoEncaixe)
    const chave = data + '|' + profissionalId + '|' + duracao
    verificarEncaixe(profissionalId, data, minutos, duracao).then((resultado) => {
      if (!atual || !conferirSozinho.current) return
      const novo = encaixeDoResultado(resultado, minutos, duracao, chave)
      setEncaixe(novo)
      setHorario(novo.livre ? { data, minutos, origem: 'manual' } : null)
    })
    return () => {
      atual = false
    }
  }, [podeVerHorarios, data, profissionalId, duracao, horaDoEncaixe])
  const horarioNaLista = Boolean(
    horario &&
      horario.origem === 'lista' &&
      horario.data === data &&
      (horarios === null || horarios.some((livre) => livre.minutos === horario.minutos)),
  )
  const encaixeValido = Boolean(
    horario && horario.origem === 'manual' && encaixe && encaixe.livre && encaixe.chave === chaveDoEncaixe,
  )
  const horarioNoPassado = Boolean(
    horario &&
      horario.origem === 'passado' &&
      horario.data === data &&
      (horariosPassados === null || horariosPassados.some((livre) => livre.minutos === horario.minutos)),
  )
  const horarioNoFechamento = Boolean(
    horario &&
      horario.origem === 'fechamento' &&
      horariosNoFechamento.some((item) => item.data === horario.data && item.minutos === horario.minutos),
  )
  const horarioValido = podeVerHorarios && (horarioNaLista || horarioNoPassado || encaixeValido || horarioNoFechamento)
  const passaDoFechamento = horarioNoFechamento
    ? avisoDePassarDoFechamento(fechamento, instanteEmSaoPaulo(horario.data, horario.minutos), duracao)
    : ''
  const noPassado = horarioValido && instanteEmSaoPaulo(data, horario.minutos) <= agora
  const modoPassado = noPassado || data < hoje
  const itensDoRegistro = resumo.itens.map((item) => ({
    servico: item.servico,
    variacao: item.variacao,
    preco: item.servico.tipo_preco === 'consulta' ? null : item.preco,
  }))
  const atendimentoDoRegistro = {
    servicos: itensDoRegistro,
    valor_total:
      itensDoRegistro.length === 0 || itensDoRegistro.some((item) => item.preco === null)
        ? null
        : itensDoRegistro.reduce((soma, item) => soma + item.preco, 0),
    valor_combinado: null,
    valor_a_combinar: false,
    forma_pagamento: 'salao',
    pago: false,
    status: 'agendado',
  }

  const sujo = Boolean(
    (cliente && cliente.id !== inicial.clienteId) ||
      busca.trim() ||
      novoCelular ||
      escolha.length > 0 ||
      observacao.trim() ||
      horaDoEncaixe !== horaInicialDoEncaixe ||
      repeticao.frequencia,
  )

  const bloqueio = useBlocker(
    ({ currentLocation, nextLocation }) =>
      sujo && !saindoDeProposito.current && currentLocation.pathname !== nextLocation.pathname,
  )

  useEffect(() => {
    if (!sujo) return
    function avisarAntesDeSair(evento) {
      evento.preventDefault()
      evento.returnValue = ''
    }
    window.addEventListener('beforeunload', avisarAntesDeSair)
    return () => window.removeEventListener('beforeunload', avisarAntesDeSair)
  }, [sujo])

  function escolherCliente(escolhido) {
    setCliente({ id: escolhido.id, nome: escolhido.nome, telefone: escolhido.telefone })
    setNovoCelular('')
    setNoveColocado(false)
    setCelularTocado(false)
    clienteDecidido.current = null
  }

  function trocarCliente() {
    setCliente(null)
    setBusca('')
    clienteDecidido.current = null
    requestAnimationFrame(() => {
      const campo = document.getElementById('campo-nome-cliente')
      if (campo) campo.focus()
    })
  }

  function tocarNoServico(servico) {
    if (servico.variacoes.length > 0) {
      setServicoDoPainel(servico)
      return
    }
    if (escolha.some((item) => item.servico_id === servico.id)) {
      setEscolha(escolha.filter((item) => item.servico_id !== servico.id))
    } else {
      setEscolha([...escolha, { servico_id: servico.id, variacao_id: null }])
    }
  }

  function escolherTamanho(variacao) {
    const novoItem = { servico_id: servicoDoPainel.id, variacao_id: variacao.id }
    const posicao = escolha.findIndex((item) => item.servico_id === servicoDoPainel.id)
    if (posicao >= 0) {
      const novaEscolha = [...escolha]
      novaEscolha[posicao] = novoItem
      setEscolha(novaEscolha)
    } else {
      setEscolha([...escolha, novoItem])
    }
    setServicoDoPainel(null)
  }

  function escolherDia(novaData) {
    setData(novaData)
    if (horario && horario.data !== novaData) setHorario(null)
    if (!diasAbertos.includes(novaData)) setMostrarEncaixe(true)
  }

  function escolherNoCalendario(novaData, situacao) {
    setCalendarioAberto(false)
    if (!dias.includes(novaData)) setInicioDaFaixa(novaData)
    setData(novaData)
    if (horario && horario.data !== novaData) setHorario(null)
    if (situacao !== 'livre' && situacao !== 'passou') setMostrarEncaixe(true)
  }

  async function conferirEncaixe() {
    if (!/^\d{2}:\d{2}$/.test(horaDoEncaixe)) {
      setEncaixe({ chave: chaveDoEncaixe, mensagem: 'Digite a hora do encaixe, como 15:10.' })
      return
    }
    setConferindo(true)
    const minutos = minutosDaHora(horaDoEncaixe)
    const resultado = await verificarEncaixe(profissionalId, data, minutos, duracao)
    setConferindo(false)
    const novo = encaixeDoResultado(resultado, minutos, duracao, chaveDoEncaixe)
    setEncaixe(novo)
    if (novo.livre) setHorario({ data, minutos, origem: 'manual' })
    else if (horario && horario.origem === 'manual') setHorario(null)
  }

  function irPara(id) {
    const secao = document.getElementById(id)
    secao.scrollIntoView({ block: 'start' })
    secao.querySelector('h2').focus({ preventScroll: true })
  }

  const nomeNovo = busca.trim().replace(/\s+/g, ' ')
  const celularNovo = apenasDigitosDoCelular(novoCelular)
  const donoDoCelular = !cliente && celularNovo.length >= 10 && base ? base.clientes.find((item) => item.telefone === celularNovo) : null
  const erros = {
    cliente: cliente
      ? ''
      : erroDoNome(nomeNovo)
        ? 'Digite o nome do cliente.'
        : celularNovo && erroDoCelular(novoCelular)
          ? 'Confira o celular ou deixe em branco.'
          : '',
    profissional: profissional ? '' : 'Escolha um profissional que faça todos os serviços.',
    horario: horarioValido ? '' : modoFechamento ? 'Escolha o início do atendimento.' : 'Escolha um horário livre ou confira um encaixe.',
    repeticao: modoPassado ? '' : errosDaRepeticao(repeticao, hoje, data),
  }

  const erroDoCelularNovo = !cliente && celularNovo && (celularTocado || tentouAgendar) ? erroDoCelular(novoCelular) : ''

  function completarOCelular() {
    const { celular: completo, corrigido } = completarCelular(novoCelular)
    if (corrigido) {
      setNovoCelular(completo)
      setNoveColocado(true)
    }
    return corrigido
  }

  async function agendar(confirmouFora = false, serieConferida = false, registro = null) {
    if (enviando.current) return
    setTentouAgendar(true)
    setErroGeral('')
    if (!cliente && completarOCelular()) {
      irPara('secao-cliente')
      document.getElementById('campo-celular-cliente').focus({ preventScroll: true })
      return
    }
    const primeiroErro = ['cliente', 'profissional', 'horario', 'repeticao'].find((chave) => erros[chave])
    if (primeiroErro) {
      irPara('secao-' + primeiroErro)
      return
    }
    let quem = cliente || clienteDecidido.current
    if (!quem) {
      const igual = celularNovo ? null : base.clientes.find((item) => semAcento(item.nome).trim() === semAcento(nomeNovo))
      if (igual) {
        setParecido(igual)
        return
      }
      quem = { novo: true }
    }
    if (!confirmouFora && horario.origem === 'manual' && encaixe && encaixe.foraDoExpediente) {
      setPerguntarFora(true)
      return
    }
    setPerguntarFora(false)

    const situacao = situacaoDoInicio(instanteEmSaoPaulo(data, horario.minutos), duracao)
    const passouAgora = situacao.passou
    if (passouAgora && !registro) {
      setErroGeral('')
      setRegistrando({ emAndamento: situacao.emAndamento })
      return
    }
    if (registro && registro.status) {
      await registrar(quem, registro)
      return
    }
    const repetir = !passouAgora && Boolean(repeticao.frequencia)

    if (repetir && !serieConferida) {
      enviando.current = true
      setSalvando(true)
      const previa = await previaDaRepeticao(
        profissionalId,
        new Date(instanteEmSaoPaulo(data, horario.minutos)).toISOString(),
        duracao,
        repeticaoParaOBanco(repeticao),
      )
      setSalvando(false)
      enviando.current = false
      if (previa.erro) {
        setErroGeral(mensagemDoErroDaSerie(previa.erro) || mensagemDoErro(previa.erro))
        return
      }
      setMarcarForaDaSerie(false)
      setPreviaDaSerie(previa.datas)
      return
    }
    setPreviaDaSerie(null)

    enviando.current = true
    setSalvando(true)
    let continuaLivre = false
    if (horario.origem === 'lista' && !passouAgora) {
      const livres = semServico
        ? await listarHorariosSemServico(data, profissionalId, duracao)
        : await listarHorariosLivres(data, profissionalId, duracao, servicoIds, null, true, itensParaOBanco(resumo))
      continuaLivre = livres.some((livre) => livre.minutos === horario.minutos)
    } else {
      continuaLivre = Boolean((await verificarEncaixe(profissionalId, data, horario.minutos, duracao)).livre)
    }

    const criar = repetir ? criarAgendamentoRepetido : criarAgendamento
    const resultado = continuaLivre
      ? await criar({
          clienteId: quem.id || null,
          nome: quem.id ? quem.nome : nomeNovo,
          telefone: quem.id ? null : novoCelular,
          profissionalId,
          inicio: new Date(instanteEmSaoPaulo(data, horario.minutos)).toISOString(),
          itens: resumo.itens.map((item) => ({
            servico_id: item.servico.id,
            variacao_id: item.variacao ? item.variacao.id : null,
            preco: item.servico.tipo_preco === 'consulta' ? null : item.preco,
            duracao_min: item.duracao_min,
          })),
          duracaoMin: duracao,
          observacoes: observacao.trim(),
          formaPagamento: pixDoBalcao === null || passouAgora ? 'salao' : formaPagamento,
          repeticao: repeticaoParaOBanco(repeticao),
          marcarFora: marcarForaDaSerie,
        })
      : { erro: 'horario_ocupado' }

    if (resultado.erro) {
      setErroGeral(mensagemDoErroAoSalvar(resultado.erro))
      if (resultado.erro === 'forma_de_pagamento_invalida') setFormaPagamento('salao')
      if (resultado.erro === 'horario_ocupado') {
        setHorario(null)
        setRegistrando(null)
      }
      setSalvando(false)
      enviando.current = false
      return
    }

    const nomeDoCliente = quem.id ? quem.nome : nomeNovo
    const celularDoCliente = quem.id ? apenasDigitosDoCelular(quem.telefone || '') : celularNovo
    const idCriado = resultado.agendamento ? resultado.agendamento.id : resultado.agendamentoId
    let linkDoHorarioCriado = null
    if (celularDoCliente && !passouAgora && idCriado) {
      const gerado = await gerarLinkDoHorario(idCriado).catch(() => ({ erro: 'erro_inesperado' }))
      if (gerado.token) linkDoHorarioCriado = linkDoHorario(gerado.token)
    }
    const whatsapp = celularDoCliente && !passouAgora
      ? linkDoWhatsapp(
          '55' + celularDoCliente,
          mensagemDeConfirmacaoDoBalcao({
            nomeDoCliente,
            salao: base.salao,
            inicio: new Date(instanteEmSaoPaulo(data, horario.minutos)).toISOString(),
            servicos: resumo.itens.map((item) => item.nome),
            linkDaVitrine: linkDaVitrine(),
            proximos: resultado.criados ? resultado.criados.map((item) => item.inicio) : [],
            linkDoHorario: linkDoHorarioCriado,
          }),
        )
      : null
    saindoDeProposito.current = true
    navegar('/salao?data=' + data, {
      state: {
        aviso:
          'Agendado para ' +
          nomeDoCliente.split(' ')[0] +
          ' às ' +
          formatarMinutos(horario.minutos) +
          (resultado.criados ? '. ' + textoDoResultadoDaSerie(resultado, repeticao.frequencia) : ''),
        whatsapp,
        todos: profissionalId !== idLogado,
      },
    })
  }

  async function registrar(quem, registro) {
    enviando.current = true
    setSalvando(true)
    const registrarComo = horario.origem === 'fechamento' && fechamento ? registrarNoFechado : registrarAtendimento
    const resultado = await registrarComo({
      bloqueioId: fechamento ? fechamento.id : null,
      clienteId: quem.id || null,
      nome: quem.id ? quem.nome : nomeNovo,
      telefone: quem.id ? null : novoCelular,
      profissionalId,
      inicio: new Date(instanteEmSaoPaulo(data, horario.minutos)).toISOString(),
      itens: resumo.itens.map((item) => ({ servico_id: item.servico.id, variacao_id: item.variacao ? item.variacao.id : null })),
      duracaoMin: duracao,
      observacoes: observacao.trim(),
      status: registro.status,
      valor: registro.valor,
      forma: registro.forma,
    })
    if (resultado.erro) {
      setErroGeral(mensagemDoErroAoSalvar(resultado.erro))
      if (resultado.erro === 'horario_ocupado') {
        setHorario(null)
        setRegistrando(null)
      }
      setSalvando(false)
      enviando.current = false
      return
    }
    const primeiro = (quem.id ? quem.nome : nomeNovo).split(' ')[0]
    const hora = formatarMinutos(horario.minutos)
    saindoDeProposito.current = true
    navegar('/salao?data=' + data, {
      state: {
        aviso:
          registro.status === 'concluido'
            ? 'Atendimento de ' + primeiro + ' às ' + hora + ' registrado: ' + formatarPreco(registro.valor) + ' recebido.'
            : 'Falta de ' + primeiro + ' às ' + hora + ' registrada.',
        todos: profissionalId !== idLogado,
      },
    })
  }

  if (erroAoCarregar) {
    return <ErroAoCarregar codigo={erroAoCarregar} aoTentarDeNovo={() => window.location.reload()} />
  }

  if (!base) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando
        </p>
        <Esqueleto classes="h-12 w-full" />
        <Esqueleto classes="h-40 w-full" />
        <Esqueleto classes="h-40 w-full" />
      </>
    )
  }

  const encontrados = !cliente && busca.trim().length >= 2 ? filtrarClientes(base.clientes, busca).slice(0, 6) : []
  const servicosVisiveis = base.servicos.filter((servico) => semAcento(servico.nome).includes(semAcento(buscaServico).trim()))
  const itemDoPainel = servicoDoPainel ? resumo.itens.find((item) => item.servico.id === servicoDoPainel.id) : null
  const mostrarErro = (chave) => (tentouAgendar ? erros[chave] : '')

  return (
    <>
      <Secao id="secao-cliente" numero="1" titulo="Cliente" erro={mostrarErro('cliente')}>
        {cliente ? (
          <div className="flex items-center gap-3 rounded-2xl border-2 border-principal bg-superficie p-3">
            <UserRound className="size-6 shrink-0 text-principal" aria-hidden="true" />
            <span className="min-w-0 flex-1">
              <span className="block font-semibold">{cliente.nome}</span>
              <span className="block text-texto-suave">{cliente.telefone ? formatarCelular(cliente.telefone) : 'Sem celular'}</span>
            </span>
            <button
              type="button"
              onClick={trocarCliente}
              className="flex min-h-12 items-center px-2 font-semibold text-principal underline underline-offset-4"
            >
              Trocar
            </button>
          </div>
        ) : (
          <>
            <CampoTexto
              id="campo-nome-cliente"
              rotulo="Nome do cliente"
              valor={busca}
              aoMudar={(valor) => {
                setBusca(valor)
                clienteDecidido.current = null
              }}
              autoCompletar="off"
              limite={80}
              obrigatorio
            />
            {encontrados.length > 0 && (
              <ul className="flex flex-col gap-2" aria-label="Clientes parecidos">
                {encontrados.map((item) => (
                  <li key={item.id}>
                    <button
                      type="button"
                      onClick={() => escolherCliente(item)}
                      className="flex min-h-14 w-full items-center justify-between gap-3 rounded-2xl border-2 border-borda bg-superficie px-3 text-left"
                    >
                      <span className="font-semibold">{item.nome}</span>
                      <span className="shrink-0 text-texto-suave">{item.telefone ? formatarCelular(item.telefone) : 'Sem celular'}</span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
            <CampoTexto
              id="campo-celular-cliente"
              rotulo="Celular"
              tipo="tel"
              valor={novoCelular}
              aoMudar={(texto) => {
                setNovoCelular(formatarCelular(texto))
                setNoveColocado(false)
              }}
              aoSair={() => {
                completarOCelular()
                setCelularTocado(true)
              }}
              aviso={noveColocado ? avisoDoNoveNoCelular : ''}
              erro={erroDoCelularNovo}
              placeholder="(DDD) 9XXXX-XXXX"
              modoDeEntrada="tel"
              autoCompletar="off"
              limite={20}
              opcional
              ajuda={donoDoCelular ? 'Esse celular já é de ' + donoDoCelular.nome + '. O agendamento vai para o cadastro dele.' : undefined}
            />
          </>
        )}
      </Secao>

      <Secao id="secao-servicos" numero="2" titulo="Serviços" erro={mostrarErro('servicos')}>
        <CampoTexto
          id="campo-busca-servico"
          rotulo="Buscar serviço"
          tipo="search"
          valor={buscaServico}
          aoMudar={setBuscaServico}
          autoCompletar="off"
          limite={40}
          acao={<Search className="mr-4 size-5 text-texto-suave" aria-hidden="true" />}
        />
        <ul className="flex flex-col gap-2">
          {servicosVisiveis.map((servico) => (
            <li key={servico.id}>
              <LinhaDeServico
                servico={servico}
                item={resumo.itens.find((item) => item.servico.id === servico.id) || null}
                profissionalId={profissionalId}
                aoTocar={() => tocarNoServico(servico)}
              />
            </li>
          ))}
          {servicosVisiveis.length === 0 && <li className="text-texto-suave">Nenhum serviço com esse nome.</li>}
        </ul>
        {semServico && (
          <fieldset className="flex flex-col gap-2">
            <legend className="mb-2 font-medium">Sem serviço: quanto tempo reservar?</legend>
            <div className="flex flex-wrap gap-2">
              {opcoesDeDuracao.map((minutos) => (
                <Chip key={minutos} aoClicar={() => setDuracaoSemServico(minutos)} selecionado={duracao === minutos}>
                  {formatarDuracao(minutos)}
                </Chip>
              ))}
            </div>
            <p className="font-semibold" aria-live="polite">
              Sem serviço · {formatarDuracao(duracao)} · a combinar
            </p>
          </fieldset>
        )}
        {resumo.quantidade > 0 && (
          <p className="font-semibold" aria-live="polite">
            {textoDaQuantidade(resumo.quantidade)} · {formatarDuracao(duracao)} · {textoDoValorTotal(resumo)}
          </p>
        )}
      </Secao>

      <Secao id="secao-profissional" numero="3" titulo="Profissional" erro={mostrarErro('profissional')}>
        {modoFechamento ? (
          <p>
            {profissionalAtual ? profissionalAtual.nome.split(' ')[0] + (profissionalAtual.id === idLogado ? ' (você)' : '') : 'Profissional'}
            <span className="block text-texto-suave">Do horário fechado.</span>
          </p>
        ) : !mostrarEscolhaDeProfissional(papelLogado(), base.profissionais.length) ? (
          <p>{profissionalAtual ? profissionalAtual.nome.split(' ')[0] + ' (você)' : 'Você'}</p>
        ) : possiveis.length === 0 ? (
          <p>Nenhum profissional faz todos esses serviços juntos. Tire um dos serviços.</p>
        ) : (
          <div className="flex flex-wrap gap-2">
            {possiveis.map((item) => (
              <Chip key={item.id} aoClicar={() => setProfissionalId(item.id)} selecionado={item.id === profissionalId}>
                {item.nome.split(' ')[0]}
                {item.id === idLogado ? ' (você)' : ''}
              </Chip>
            ))}
          </div>
        )}
        {!profissional && profissionalAtual && (possiveis.length > 0 || modoFechamento) && (
          <p className="text-texto-suave">
            {profissionalAtual.nome.split(' ')[0]} não faz{' '}
            {juntarComE(servicosQueFaltam(profissionalAtual, resumo.itens).map((servico) => servico.nome))}. Escolha
            {modoFechamento ? 'um serviço.' : 'outro profissional.'}
          </p>
        )}
      </Secao>

      <Secao id="secao-horario" numero="4" titulo="Dia e horário" erro={mostrarErro('horario')}>
        {fechamentoSumiu && <MensagemErro texto="Esse horário fechado não está mais na agenda. Escolha outro horário." />}
        {fechamento === undefined && <Esqueleto classes="h-32 w-full" />}
        {modoFechamento && (
          <div className="flex flex-col gap-3">
            <p className="flex items-start gap-2 font-semibold">
              <Lock className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
              {textoDoFechamento(fechamento)}
            </p>
            <p className="text-texto-suave">
              Escolha o início do atendimento. O fechamento sai só do pedaço do atendimento; o resto continua fechado.
            </p>
            {horariosNoFechamento.length === 0 && (
              <p className="font-semibold">Esse horário fechado não tem mais horários para registrar.</p>
            )}
            {diasNoFechamento.map((dia) => (
              <div key={dia} className="flex flex-col gap-2">
                {diasNoFechamento.length > 1 && <p className="font-semibold">{formatarDataCurta(dia)}</p>}
                <GradeDeHorarios
                  horarios={horariosNoFechamento
                    .filter((item) => item.data === dia)
                    .map((item) => ({ minutos: item.minutos, hora: formatarMinutos(item.minutos) }))}
                  minutosEscolhidos={horarioNoFechamento && horario.data === dia ? horario.minutos : null}
                  aoEscolher={(escolhido) => {
                    setData(dia)
                    setHorario({ data: dia, minutos: escolhido.minutos, origem: 'fechamento' })
                  }}
                />
              </div>
            ))}
            {passaDoFechamento && (
              <p role="status" className="flex items-start gap-2 font-semibold">
                <Clock className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
                {passaDoFechamento}
              </p>
            )}
          </div>
        )}
        {fechamento === null && (
          <>
            {podeVerHorarios && (
              <button
                type="button"
                onClick={() => setCalendarioAberto(true)}
                aria-haspopup="dialog"
                className="flex min-h-12 items-center gap-2 self-start px-1 font-semibold text-principal underline underline-offset-4"
              >
                <CalendarDays className="size-5" aria-hidden="true" />
                Ver calendário
              </button>
            )}
            <div className="-mx-4">
              <FileiraRolavel rotulo="Dias" quantidade={dias.length}>
                {dias.map((dia) => (
                  <DiaDaFaixa
                    key={dia}
                    data={dia}
                    hoje={hoje}
                    aberto={diasAbertos.includes(dia)}
                    fechadoTocavel
                    selecionado={dia === data}
                    aoEscolher={() => escolherDia(dia)}
                  />
                ))}
              </FileiraRolavel>
            </div>

            {!podeVerHorarios && (
              <p className="text-texto-suave">Escolha o profissional para ver os horários livres.</p>
            )}
            {podeVerHorarios && horarios === null && <Esqueleto classes="h-32 w-full" />}
            {podeVerHorarios && data >= hoje && horarios !== null && horarios.length === 0 && (
              <p className="font-semibold">
                {diasAbertos.includes(data)
                  ? 'Sem horários livres neste dia. Use um encaixe ou escolha outro dia.'
                  : 'Dia fechado. Para marcar mesmo assim, use Outro horário (encaixe).'}
              </p>
            )}
            {podeVerHorarios && data >= hoje && horarios !== null && horarios.length > 0 && (
              <GradeDeHorarios
                horarios={horarios}
                minutosEscolhidos={horarioNaLista ? horario.minutos : null}
                aoEscolher={(livre) => {
                  conferirSozinho.current = false
                  setHorario({ data, minutos: livre.minutos, origem: 'lista' })
                  setEncaixe(null)
                  setHoraDoEncaixe('')
                }}
              />
            )}
            {podeVerHorarios &&
              horarios !== null &&
              horario &&
              horario.origem === 'lista' &&
              horario.data === data &&
              !horarioNaLista && (
                <MensagemErro
                  texto={'O horário ' + formatarMinutos(horario.minutos) + ' não está livre para esses serviços. Escolha outro.'}
                />
              )}

            {podeVerHorarios && data === hoje && (
              <button
                type="button"
                onClick={() => setVerPassados(!verPassados)}
                aria-expanded={verPassados}
                className="flex min-h-12 items-center gap-2 self-start px-1 font-semibold text-principal underline underline-offset-4"
              >
                <History className="size-5" aria-hidden="true" />
                {verPassados ? 'Esconder os horários que já passaram' : 'Registrar um horário que já passou'}
              </button>
            )}
            {podeVerHorarios && (data < hoje || verPassados) && (
              <div className="flex flex-col gap-3">
                <p className="text-texto-suave">
                  {data < hoje
                    ? 'Este dia já passou. Escolha o horário para registrar o atendimento.'
                    : 'Horários de hoje que já passaram, para registrar um atendimento.'}
                </p>
                {horariosPassados === null && <Esqueleto classes="h-32 w-full" />}
                {horariosPassados !== null && horariosPassados.length === 0 && (
                  <p className="font-semibold">Nenhum horário livre que já passou. Para registrar mesmo assim, use Outro horário (encaixe).</p>
                )}
                {horariosPassados !== null && horariosPassados.length > 0 && (
                  <GradeDeHorarios
                    horarios={horariosPassados}
                    minutosEscolhidos={horarioNoPassado ? horario.minutos : null}
                    aoEscolher={(livre) => {
                      conferirSozinho.current = false
                      setHorario({ data, minutos: livre.minutos, origem: 'passado' })
                      setEncaixe(null)
                      setHoraDoEncaixe('')
                    }}
                  />
                )}
                {horariosPassados !== null && horario && horario.origem === 'passado' && horario.data === data && !horarioNoPassado && (
                  <MensagemErro
                    texto={'O horário ' + formatarMinutos(horario.minutos) + ' não está livre para esses serviços. Escolha outro.'}
                  />
                )}
              </div>
            )}

            {podeVerHorarios && (
              <div className="flex flex-col gap-3 rounded-2xl border-2 border-dashed border-texto-suave p-3">
                {!mostrarEncaixe ? (
                  <button
                    type="button"
                    onClick={() => setMostrarEncaixe(true)}
                    className="flex min-h-12 items-center gap-2 font-semibold text-principal underline underline-offset-4"
                  >
                    <Clock className="size-5" aria-hidden="true" />
                    Outro horário (encaixe)
                  </button>
                ) : (
                  <>
                    <CampoTexto
                      id="campo-encaixe"
                      rotulo="Hora do encaixe"
                      tipo="time"
                      valor={horaDoEncaixe}
                      aoMudar={(valor) => {
                        conferirSozinho.current = false
                        setHoraDoEncaixe(valor)
                        setEncaixe(null)
                      }}
                      ajuda={'Duração: ' + formatarDuracao(duracao) + '. Não pode bater com outro atendimento ou bloqueio.'}
                    />
                    <Botao variante="secundario" larguraTotal carregando={conferindo} aoClicar={conferirEncaixe}>
                      Conferir encaixe
                    </Botao>
                    {encaixe && encaixe.chave === chaveDoEncaixe && encaixe.livre && (
                      <p id="resultado-encaixe" role="status" className="flex items-start gap-2 font-semibold text-principal">
                        <CircleCheck className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
                        <span>
                          Encaixe livre: {encaixe.faixa}.
                          {encaixe.foraDoExpediente && (
                            <span className="block font-normal text-texto">Fica fora do expediente do profissional.</span>
                          )}
                          {encaixe.passou && (
                            <span className="block font-normal text-texto">Esse horário já passou: ao salvar, você registra o atendimento.</span>
                          )}
                        </span>
                      </p>
                    )}
                    {encaixe && encaixe.chave === chaveDoEncaixe && !encaixe.livre && (
                      <MensagemErro id="resultado-encaixe" texto={encaixe.mensagem} />
                    )}
                  </>
                )}
              </div>
            )}
          </>
        )}
      </Secao>

      <Secao id="secao-extras" numero="5" titulo={modoPassado ? 'Observação' : 'Observação e pagamento'}>
        <CampoTexto
          id="campo-observacao-salao"
          rotulo="Observação"
          valor={observacao}
          aoMudar={setObservacao}
          ajuda={observacao.length + ' de 200 caracteres'}
          opcional
          multilinha
          limite={200}
        />
        {modoPassado ? null : pixDoBalcao !== null ? (
          <fieldset className="flex flex-col gap-2">
            <legend className="mb-1 font-medium">Pagamento</legend>
            {[
              { valor: 'salao', titulo: 'No salão' },
              { valor: 'pix', titulo: 'Pix · ' + formatarPreco(pixDoBalcao) + ' (mostre o QR Code na Agenda)' },
            ].map((opcao) => (
              <label key={opcao.valor} className="flex min-h-12 cursor-pointer items-center gap-3">
                <input
                  type="radio"
                  name="pagamento-salao"
                  value={opcao.valor}
                  checked={formaPagamento === opcao.valor}
                  onChange={() => setFormaPagamento(opcao.valor)}
                  className="size-6 accent-principal"
                />
                {opcao.titulo}
              </label>
            ))}
          </fieldset>
        ) : (
          <p className="flex items-center gap-2">
            <Store className="size-5 text-principal" aria-hidden="true" />
            Pagamento no salão
          </p>
        )}
      </Secao>

      {!modoPassado && (
        <Secao id="secao-repeticao" numero="6" titulo="Repetir" erro={mostrarErro('repeticao')}>
          <EscolhaDaRepeticao
            nome="novo"
            repeticao={repeticao}
            aoMudar={setRepeticao}
            hoje={hoje}
            primeiraData={data}
          />
        </Secao>
      )}

      <RodapeFixo>
        <p className="text-center">
          <span className="block font-semibold break-words">
            {(cliente ? cliente.nome : nomeNovo || 'Sem cliente') +
              ' · ' +
              (horarioValido ? formatarDataCurta(data) + ' · ' + formatarMinutos(horario.minutos) : 'sem horário')}
          </span>
          <span className="block break-words text-texto-suave">
            {(resumo.quantidade > 0 ? resumo.itens.map((item) => item.nome).join(' + ') : 'Sem serviço') +
              ' · ' +
              formatarDuracao(duracao) +
              (repeticao.frequencia && !modoPassado ? ' · repete ' + textoDaFrequencia(repeticao.frequencia) : '')}
          </span>
        </p>
        {erroGeral && <MensagemErro texto={erroGeral} />}
        <Botao larguraTotal grande carregando={salvando} aoClicar={() => agendar()}>
          {salvando ? 'Salvando...' : noPassado ? 'Registrar' : 'Agendar'}
        </Botao>
      </RodapeFixo>

      <PainelDeTamanho
        servico={servicoDoPainel}
        variacaoAtualId={itemDoPainel && itemDoPainel.variacao ? itemDoPainel.variacao.id : null}
        profissionalId={profissionalId}
        aoEscolher={escolherTamanho}
        aoRemover={() => {
          setEscolha(escolha.filter((item) => item.servico_id !== servicoDoPainel.id))
          setServicoDoPainel(null)
        }}
        aoFechar={() => setServicoDoPainel(null)}
      />

      <CalendarioDoMes
        aberto={calendarioAberto}
        aoFechar={() => setCalendarioAberto(false)}
        hoje={hoje}
        limite={limite}
        primeiroDia={primeiroDiaParaRegistrar(hoje)}
        dataSelecionada={data}
        balcao
        chaveDosDias={JSON.stringify([profissionalId, chaveDosItens])}
        carregarDias={(todas) => {
          const datas = todas.filter((dia) => dia >= hoje)
          return semServico ? situacaoSemServico(profissionalId, datas) : listarSituacaoDosDiasDoSalao(profissionalId, JSON.parse(chaveDosItens), datas)
        }}
        aoEscolher={escolherNoCalendario}
      />

      <Dialogo
        aberto={Boolean(parecido)}
        titulo={parecido ? 'Já existe ' + parecido.nome + '. É ela?' : ''}
        aoFechar={() => setParecido(null)}
      >
        {parecido && (
          <>
            <p className="text-texto-suave">
              {parecido.telefone ? 'Celular ' + formatarCelular(parecido.telefone) + '.' : 'Cadastro sem celular.'}
            </p>
            <div className="flex flex-col gap-2">
              <Botao
                larguraTotal
                aoClicar={() => {
                  clienteDecidido.current = { id: parecido.id, nome: parecido.nome, telefone: parecido.telefone }
                  setParecido(null)
                  agendar()
                }}
              >
                Usar o cadastro
              </Botao>
              <Botao
                variante="secundario"
                larguraTotal
                aoClicar={() => {
                  clienteDecidido.current = { novo: true }
                  setParecido(null)
                  agendar()
                }}
              >
                Criar outro
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Dialogo
        aberto={perguntarFora}
        titulo={
          !profissional || profissional.id === idLogado
            ? 'Fora do seu horário, marcar mesmo assim?'
            : 'Fora do horário de ' + profissional.nome.split(' ')[0] + ', marcar mesmo assim?'
        }
        aoFechar={() => setPerguntarFora(false)}
      >
        <p className="text-texto-suave">
          {horario && encaixe && encaixe.faixa ? 'O encaixe de ' + encaixe.faixa + ' fica fora do horário de trabalho. ' : ''}
          O cliente não vê esse horário para marcar sozinho.
        </p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setPerguntarFora(false)}>
            Voltar
          </Botao>
          <Botao larguraTotal aoClicar={() => agendar(true)}>
            Marcar mesmo assim
          </Botao>
        </div>
      </Dialogo>

      <Dialogo
        aberto={Boolean(registrando)}
        titulo={
          registrando && registrando.emAndamento
            ? 'Esse horário já começou. Registrar como atendimento feito?'
            : 'Esse horário já passou. Registrar como atendimento feito?'
        }
        aoFechar={() => setRegistrando(null)}
      >
        {registrando && horario && (
          <>
            <p className="text-texto-suave">
              {(cliente ? cliente.nome : nomeNovo) + ' · ' + formatarDataCurta(data) + ' · ' + formatarMinutos(horario.minutos)}.
              Concluído, ele entra no caixa, no faturamento, nas comissões e na ficha do cliente.
            </p>
            {passaDoFechamento && <p className="font-semibold">{passaDoFechamento}</p>}
            <ValorCobrado
              agendamento={atendimentoDoRegistro}
              salvando={salvando}
              rotuloDoBotao="Registrar como concluído"
              aoVoltar={() => setRegistrando(null)}
              aoConfirmar={(recebimento) => agendar(true, false, { status: 'concluido', valor: recebimento.valor, forma: recebimento.forma })}
            >
              <Botao variante="secundario" larguraTotal desabilitado={salvando} aoClicar={() => agendar(true, false, { status: 'faltou' })}>
                Registrar como faltou
              </Botao>
              {registrando.emAndamento && horario.origem !== 'fechamento' && (
                <Botao variante="secundario" larguraTotal desabilitado={salvando} aoClicar={() => agendar(true, false, { soAgendar: true })}>
                  Só agendar, sem concluir
                </Botao>
              )}
            </ValorCobrado>
            {erroGeral && <MensagemErro texto={erroGeral} />}
          </>
        )}
      </Dialogo>

      <Dialogo aberto={Boolean(previaDaSerie)} titulo="Confira as datas" aoFechar={() => setPreviaDaSerie(null)}>
        {previaDaSerie && horario && (
          <ConferirSerie
            primeiro={new Date(instanteEmSaoPaulo(data, horario.minutos)).toISOString()}
            datas={previaDaSerie}
            marcarFora={marcarForaDaSerie}
            aoMudarMarcarFora={setMarcarForaDaSerie}
            salvando={salvando}
            erro={erroGeral}
            aoVoltar={() => setPreviaDaSerie(null)}
            aoConfirmar={() => agendar(true, true)}
          />
        )}
      </Dialogo>

      <Dialogo
        aberto={bloqueio.state === 'blocked'}
        titulo="Descartar agendamento?"
        aoFechar={() => {
          if (bloqueio.state === 'blocked') bloqueio.reset()
        }}
      >
        <p className="text-texto-suave">Os dados preenchidos vão ser perdidos.</p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => bloqueio.reset()}>
            Continuar preenchendo
          </Botao>
          <Botao variante="perigo" larguraTotal aoClicar={() => bloqueio.proceed()}>
            Descartar
          </Botao>
        </div>
      </Dialogo>
    </>
  )
}

export default NovoAgendamento
