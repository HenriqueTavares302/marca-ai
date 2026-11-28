import { useEffect, useRef, useState } from 'react'
import { Link, useLocation, useSearchParams } from 'react-router-dom'
import {
  CalendarOff,
  ChartColumn,
  ChevronLeft,
  ChevronRight,
  Coffee,
  EyeOff,
  MessageSquareText,
  Plus,
  RotateCcw,
} from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import Chip from '../../components/Chip.jsx'
import ChipDeStatus from '../../components/ChipDeStatus.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import PainelDoAtendimento from '../../components/PainelDoAtendimento.jsx'
import { buscarSalao, listarAgendaDoDia, listarProfissionaisAtivos, removerDaAgenda } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { mudouAEquipe, useAvisosDoSalao } from '../../hooks/useAvisosDoSalao.js'
import { montarLinhaDoTempo, resumirDia, textoDoValor, valorDoAgendamento } from '../../utils/agenda.js'
import { formatarDataCurta, formatarDataLonga } from '../../utils/formatos.js'
import { partesEmSaoPaulo, somarDias } from '../../utils/fuso.js'
import { formatarMinutos } from '../../utils/horariosLivres.js'
import { mostrarEscolhaDeProfissional, papelLogado, profissionalLogado } from '../../utils/sessao.js'

function plural(quantidade, singular, pluralDaPalavra) {
  return quantidade + ' ' + (quantidade === 1 ? singular : pluralDaPalavra)
}

function nomeDosServicos(agendamento) {
  return agendamento.servicos
    .map((item) => (item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome))
    .join(' + ')
}

function primeiroNome(nome) {
  return nome.split(' ')[0]
}

function ItemDeAtendimento({ item, mostrarProfissional, aoAbrir, aoRemover }) {
  const agendamento = item.agendamento
  const cancelado = agendamento.status === 'cancelado'

  if (cancelado && aoRemover) {
    return (
      <div className="flex flex-col rounded-2xl border-2 border-dashed border-texto-suave bg-fundo">
        <ConteudoDoAtendimento
          item={item}
          mostrarProfissional={mostrarProfissional}
          aoAbrir={aoAbrir}
          classes="rounded-t-2xl"
        />
        <button
          type="button"
          onClick={aoRemover}
          className="flex min-h-12 w-full items-center justify-center gap-2 rounded-b-2xl border-t-2 border-dashed border-texto-suave px-3 font-semibold text-principal"
        >
          <EyeOff className="size-5" aria-hidden="true" />
          Remover da agenda
          <span className="sr-only">
            : {agendamento.cliente.nome}, {formatarMinutos(item.inicio)}
          </span>
        </button>
      </div>
    )
  }

  return (
    <ConteudoDoAtendimento
      item={item}
      mostrarProfissional={mostrarProfissional}
      aoAbrir={aoAbrir}
      classes={`rounded-2xl border-2 ${cancelado ? 'border-dashed border-texto-suave bg-fundo' : 'border-borda bg-superficie'}`}
    />
  )
}

function ConteudoDoAtendimento({ item, mostrarProfissional, aoAbrir, classes }) {
  const agendamento = item.agendamento

  return (
    <button type="button" onClick={aoAbrir} className={`flex w-full gap-3 p-3 text-left ${classes}`}>
      <span className="flex w-16 shrink-0 flex-col">
        <span className="text-2xl font-semibold">{formatarMinutos(item.inicio)}</span>
        <span className="text-texto-suave">{formatarMinutos(item.fim)}</span>
      </span>
      <span className="flex min-w-0 flex-1 flex-col gap-1">
        <span className="flex items-start justify-between gap-2">
          <span className="text-lg leading-tight font-semibold">{agendamento.cliente.nome}</span>
          {agendamento.observacoes && (
            <MessageSquareText className="mt-0.5 size-5 shrink-0 text-principal" aria-label="Tem observação" />
          )}
        </span>
        <span className="text-texto-suave">{nomeDosServicos(agendamento)}</span>
        {mostrarProfissional && <span className="text-texto-suave">com {primeiroNome(agendamento.profissional.nome)}</span>}
        <span className="mt-1 flex flex-wrap items-center justify-between gap-2">
          <ChipDeStatus valor={agendamento.status} />
          <span className="font-semibold">{textoDoValor(valorDoAgendamento(agendamento))}</span>
        </span>
      </span>
    </button>
  )
}

function ItemSimples({ item, nomeDoProfissional, data }) {
  const horario = item.diaInteiro ? 'Dia inteiro' : formatarMinutos(item.inicio) + ' às ' + formatarMinutos(item.fim)
  const quem = nomeDoProfissional ? ' · ' + nomeDoProfissional : ''

  if (item.tipo === 'livre') {
    const endereco =
      '/salao/novo?data=' + data + '&hora=' + formatarMinutos(item.inicio) + '&profissional=' + item.profissionalId
    return (
      <Link
        to={endereco}
        aria-label={'Agendar no horário livre de ' + horario + quem}
        className="flex min-h-12 items-center justify-between gap-2 rounded-2xl border-2 border-dashed border-texto-suave px-4 text-texto-suave"
      >
        <span>
          <span className="font-semibold">Livre</span> · {horario}
          {quem}
        </span>
        <Plus className="size-5 shrink-0 text-principal" aria-hidden="true" />
      </Link>
    )
  }

  const Icone = item.tipo === 'intervalo' ? Coffee : CalendarOff
  return (
    <p className="flex min-h-12 items-center gap-2 rounded-2xl bg-borda px-4 text-texto">
      <Icone className="size-5 shrink-0" aria-hidden="true" />
      <span>
        <span className="font-semibold">{item.motivo}</span> · {horario}
        {quem}
      </span>
    </p>
  )
}

function MarcaDeAgora({ hora }) {
  return (
    <div id="marca-agora" className="flex items-center gap-2 text-principal">
      <span className="rounded-full bg-principal px-3 py-1 font-semibold text-sobre-principal">Agora · {hora}</span>
      <span className="h-0.5 flex-1 bg-principal" aria-hidden="true" />
    </div>
  )
}

function Agenda() {
  const idLogado = profissionalLogado()
  const [agora, setAgora] = useState(() => Date.now())
  const location = useLocation()
  const [params] = useSearchParams()
  const [data, setData] = useState(() => {
    const pedida = params.get('data')
    return /^\d{4}-\d{2}-\d{2}$/.test(pedida || '') ? pedida : partesEmSaoPaulo(Date.now()).data
  })
  const [soEu, setSoEu] = useState(() => !(location.state && location.state.todos))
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
      ? { id: Date.now(), tipo: 'sucesso', mensagem: location.state.aviso }
      : null,
  )
  const rolouParaAgora = useRef(false)
  const recargaVista = useRef(0)
  const inicioDoToque = useRef(null)

  const agoraEmSaoPaulo = partesEmSaoPaulo(agora)
  const hoje = agoraEmSaoPaulo.data
  const ehHoje = data === hoje
  const podeVerTodos = papelLogado() === 'dono' && (ativos === null || mostrarEscolhaDeProfissional('dono', ativos.length))
  const filtro = soEu || !podeVerTodos ? idLogado : null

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

  function aoComecarToque(evento) {
    const toque = evento.touches[0]
    inicioDoToque.current = { x: toque.clientX, y: toque.clientY }
  }

  function aoTerminarToque(evento) {
    if (!inicioDoToque.current) return
    const toque = evento.changedTouches[0]
    const dx = toque.clientX - inicioDoToque.current.x
    const dy = toque.clientY - inicioDoToque.current.y
    inicioDoToque.current = null
    if (Math.abs(dx) < 60 || Math.abs(dx) < Math.abs(dy) * 1.5) return
    setData((atual) => somarDias(atual, dx < 0 ? 1 : -1))
  }

  function aoMudarStatus(resultado) {
    setAviso({ id: Date.now(), tipo: resultado.erro ? 'erro' : 'sucesso', mensagem: resultado.mensagem })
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

  const linhaDoTempo = carregado
    ? montarLinhaDoTempo({
        data,
        agendamentos: dados.agendamentos,
        bloqueios: dados.bloqueios,
        turnos: dados.turnos,
        profissionais: dados.profissionais,
        intervaloMinimo: dados.salao.intervalo_minutos,
      })
    : []

  const itensComAgora = [...linhaDoTempo]
  if (carregado && ehHoje) {
    const posicao = itensComAgora.findIndex((item) => item.inicio > agoraEmSaoPaulo.minutosDoDia)
    const marca = { tipo: 'agora', chave: 'agora' }
    if (posicao === -1) itensComAgora.push(marca)
    else itensComAgora.splice(posicao, 0, marca)
  }

  const resumo = carregado ? resumirDia(dados.agendamentos) : null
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
        <div className="mx-auto flex max-w-lg items-center gap-2">
          <button
            type="button"
            onClick={() => setData((atual) => somarDias(atual, -1))}
            aria-label="Dia anterior"
            className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie"
          >
            <ChevronLeft className="size-6" aria-hidden="true" />
          </button>
          <h2 className="min-w-0 flex-1 text-center text-lg leading-tight font-semibold" aria-live="polite">
            <span className="sr-only">{ehHoje ? 'Hoje, ' : ''}{formatarDataLonga(data)}</span>
            <span aria-hidden="true">{ehHoje ? 'Hoje · ' + formatarDataCurta(data) : formatarDataCurta(data)}</span>
          </h2>
          {!ehHoje && (
            <button
              type="button"
              onClick={() => setData(hoje)}
              className="flex min-h-12 shrink-0 items-center gap-1 px-1 font-semibold text-principal underline underline-offset-4"
            >
              <RotateCcw className="size-5" aria-hidden="true" />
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

      <section className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-2">
          {podeVerTodos && (
            <>
              <Chip aoClicar={() => setSoEu(true)} selecionado={soEu}>
                Só eu
              </Chip>
              <Chip aoClicar={() => setSoEu(false)} selecionado={!soEu}>
                Todos
              </Chip>
            </>
          )}
          <Link
            to={'/salao/resumo?data=' + data}
            className="ml-auto inline-flex min-h-12 items-center gap-2 rounded-full border-2 border-principal bg-superficie px-4 font-semibold text-principal"
          >
            <ChartColumn className="size-5" aria-hidden="true" />
            Resumo
          </Link>
        </div>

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

      <section
        className="flex flex-col gap-2"
        onTouchStart={aoComecarToque}
        onTouchEnd={aoTerminarToque}
        aria-label="Linha do tempo do dia"
      >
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
                  mostrarProfissional={filtro === null}
                  aoAbrir={() => setAbertoId(item.agendamento.id)}
                  aoRemover={() => pedirRemocao([item.agendamento])}
                />
              )
            }
            return <ItemSimples
                key={item.chave}
                item={item}
                data={data}
                nomeDoProfissional={filtro !== null ? '' : nomes[item.profissionalId]}
              />
          })}

        {cancelados.length >= 2 && (
          <Botao variante="secundario" larguraTotal aoClicar={() => pedirRemocao(cancelados)}>
            Remover os {cancelados.length} cancelados do dia
          </Botao>
        )}

        <div className="h-24" aria-hidden="true" />
      </section>

      <div className="fixed inset-x-0 bottom-[calc(4rem+env(safe-area-inset-bottom))] z-10 border-t border-borda bg-superficie">
        <div className="mx-auto max-w-lg px-4 py-3">
          <Botao para="/salao/novo" larguraTotal grande>
            <Plus className="size-6" aria-hidden="true" />
            Novo agendamento
          </Botao>
        </div>
      </div>

      <PainelDoAtendimento
        agendamento={aberto}
        salao={carregado ? dados.salao : null}
        aoFechar={() => setAbertoId(null)}
        aoMudar={aoMudarStatus}
        aoRemoverDaAgenda={(agendamento) => pedirRemocao([agendamento])}
      />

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

export default Agenda
