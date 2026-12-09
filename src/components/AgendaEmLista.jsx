import { useEffect, useRef, useState } from 'react'
import { Search } from 'lucide-react'
import Aviso from './Aviso.jsx'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import Card from './Card.jsx'
import Chip from './Chip.jsx'
import ChipDeStatus from './ChipDeStatus.jsx'
import ErroAoCarregar from './ErroAoCarregar.jsx'
import Esqueleto from './Esqueleto.jsx'
import MensagemErro from './MensagemErro.jsx'
import PainelDoAtendimento from './PainelDoAtendimento.jsx'
import { buscarAgendamentoDoSalao, buscarSalao, listarAgendaEmLista, listarProfissionaisAtivos } from '../data/consultas.js'
import { useAvisosDoSalao } from '../hooks/useAvisosDoSalao.js'
import { useTelaGrande } from '../hooks/useTelaGrande.js'
import { textoDoValorDaLista } from '../utils/agenda.js'
import { formatarDataCurta } from '../utils/formatos.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'
import { mostrarEscolhaDeProfissional, papelLogado, profissionalLogado } from '../utils/sessao.js'

const tamanhoDaPagina = 30

const filtros = [
  { valor: 'proximos', rotulo: 'Próximos' },
  { valor: 'recentes', rotulo: 'Recentes' },
  { valor: 'todos', rotulo: 'Todos' },
]

function primeiroNome(nome) {
  return nome.split(' ')[0]
}

function quandoFoi(inicio, anoDeHoje) {
  const partes = partesEmSaoPaulo(inicio)
  const ano = partes.data.slice(0, 4)
  return formatarDataCurta(partes.data) + (ano === anoDeHoje ? '' : ' de ' + ano) + ' · ' + partes.hora
}

function textoDoVazio(filtro, busca) {
  if (busca) return 'Nenhum atendimento encontrado para "' + busca + '".'
  if (filtro === 'proximos') return 'Nenhum atendimento marcado de agora em diante.'
  if (filtro === 'recentes') return 'Nenhum atendimento nos últimos 30 dias.'
  return 'Nenhum atendimento ainda.'
}

async function lerAte(parametros, quantidade) {
  let itens = []
  let temMais = true
  while (temMais && itens.length < quantidade) {
    const resultado = await listarAgendaEmLista({
      ...parametros,
      depoisDe: itens.length > 0 ? itens[itens.length - 1] : null,
      limite: Math.min(50, quantidade - itens.length),
    })
    if (resultado.erro) return resultado
    itens = itens.concat(resultado.itens)
    temMais = resultado.temMais
    if (resultado.itens.length === 0) break
  }
  return { itens, temMais }
}

function ItemDaLista({ item, anoDeHoje, mostrarProfissional, abrindo, selecionado, aoAbrir }) {
  const cancelado = item.status === 'cancelado'
  return (
    <button
      id={'item-da-lista-' + item.id}
      type="button"
      onClick={aoAbrir}
      aria-haspopup="dialog"
      aria-busy={abrindo || undefined}
      aria-current={selecionado ? 'true' : undefined}
      className={`flex w-full flex-col gap-1 rounded-2xl border-2 p-3 text-left ${
        cancelado ? 'border-dashed border-texto-suave bg-fundo' : 'border-borda bg-superficie'
      }${selecionado ? ' ring-4 ring-principal' : ''}`}
    >
      <span className="text-lg font-semibold">{quandoFoi(item.inicio, anoDeHoje)}</span>
      <span className="text-[1.375rem] leading-tight font-semibold">{item.cliente}</span>
      <span className="text-texto-suave">{item.servicos || 'Sem serviço'}</span>
      {mostrarProfissional && item.profissional && <span className="text-texto-suave">com {primeiroNome(item.profissional)}</span>}
      <span className="mt-1 flex flex-wrap items-center justify-between gap-2">
        <ChipDeStatus valor={item.status} />
        <span className="font-semibold">{textoDoValorDaLista(item)}</span>
      </span>
    </button>
  )
}

function AgendaEmLista({ topo }) {
  const idLogado = profissionalLogado()
  const telaGrande = useTelaGrande()
  const [ativos, setAtivos] = useState(null)
  const [filtro, setFiltro] = useState('proximos')
  const [busca, setBusca] = useState('')
  const [buscaUsada, setBuscaUsada] = useState('')
  const [quem, setQuem] = useState('eu')
  const [lista, setLista] = useState(null)
  const [erro, setErro] = useState(null)
  const [versao, setVersao] = useState(0)
  const [carregandoMais, setCarregandoMais] = useState(false)
  const [erroAoVerMais, setErroAoVerMais] = useState('')
  const [salao, setSalao] = useState(null)
  const [aberto, setAberto] = useState(null)
  const [abrindo, setAbrindo] = useState(null)
  const [aviso, setAviso] = useState(null)
  const ultimaLista = useRef(null)
  const [anoDeHoje] = useState(() => partesEmSaoPaulo(Date.now()).data.slice(0, 4))
  const podeVerTodos = papelLogado() === 'dono' && (ativos === null || mostrarEscolhaDeProfissional('dono', ativos.length))

  const profissionalId = !podeVerTodos ? idLogado : quem === 'todos' ? null : quem === 'eu' ? idLogado : quem
  const chave = JSON.stringify([filtro, buscaUsada, profissionalId])
  const mostrarProfissional = profissionalId === null

  useAvisosDoSalao(() => setVersao((atual) => atual + 1))

  useEffect(() => {
    ultimaLista.current = lista
  })

  useEffect(() => {
    const espera = setTimeout(() => setBuscaUsada(busca.trim().replace(/\s+/g, ' ')), 350)
    return () => clearTimeout(espera)
  }, [busca])

  useEffect(() => {
    listarProfissionaisAtivos()
      .then(setAtivos)
      .catch(() => setAtivos([]))
    buscarSalao()
      .then(setSalao)
      .catch(() => setSalao(null))
  }, [])

  useEffect(() => {
    let atual = true
    const anterior = ultimaLista.current
    const mesmaLista = anterior && anterior.chave === chave
    const quantidade = mesmaLista ? Math.max(tamanhoDaPagina, anterior.itens.length) : tamanhoDaPagina
    const [filtroPedido, buscaPedida, profissionalPedido] = JSON.parse(chave)
    async function carregar() {
      const resultado = await lerAte({ filtro: filtroPedido, busca: buscaPedida, profissionalId: profissionalPedido }, quantidade)
      if (!atual) return
      if (resultado.erro) {
        if (!mesmaLista) setErro(resultado.erro)
        return
      }
      setErro(null)
      setLista({ chave, itens: resultado.itens, temMais: resultado.temMais })
    }
    carregar()
    return () => {
      atual = false
    }
  }, [chave, versao])

  const carregada = lista && lista.chave === chave

  async function verMais() {
    if (!carregada || carregandoMais) return
    setCarregandoMais(true)
    setErroAoVerMais('')
    const ultimo = lista.itens[lista.itens.length - 1]
    const resultado = await listarAgendaEmLista({ filtro, busca: buscaUsada, profissionalId, depoisDe: ultimo, limite: tamanhoDaPagina })
    setCarregandoMais(false)
    if (resultado.erro) {
      setErroAoVerMais('Não conseguimos carregar mais. Tente de novo.')
      return
    }
    setLista((atual) => (atual && atual.chave === chave ? { chave, itens: atual.itens.concat(resultado.itens), temMais: resultado.temMais } : atual))
    if (resultado.itens.length > 0) {
      requestAnimationFrame(() => {
        const primeiroNovo = document.getElementById('item-da-lista-' + resultado.itens[0].id)
        if (primeiroNovo) primeiroNovo.focus()
      })
    }
  }

  async function abrir(item) {
    setAbrindo(item.id)
    try {
      const agendamento = await buscarAgendamentoDoSalao(item.id)
      if (agendamento) setAberto(agendamento)
      else setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Este atendimento não está mais disponível.' })
    } catch {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Não conseguimos abrir este atendimento. Tente de novo.' })
    } finally {
      setAbrindo(null)
    }
  }

  async function aoMudar(resultado) {
    setAviso({
      id: Date.now(),
      tipo: resultado.erro ? 'erro' : 'sucesso',
      mensagem: resultado.mensagem,
      link: resultado.erro ? null : resultado.link || null,
    })
    setVersao((atual) => atual + 1)
    if (!aberto) return
    try {
      const novo = await buscarAgendamentoDoSalao(aberto.id)
      setAberto((atual) => (atual && novo && atual.id === novo.id ? novo : atual))
    } catch {
      return
    }
  }

  if (erro) {
    return (
      <>
        {topo}
        <ErroAoCarregar
          codigo={erro}
          aoTentarDeNovo={() => {
            setErro(null)
            setVersao((atual) => atual + 1)
          }}
        />
      </>
    )
  }

  const outros = podeVerTodos && ativos ? ativos.filter((profissional) => profissional.id !== idLogado) : []

  return (
    <>
      {topo}
      <div className="contents lg:grid lg:grid-cols-[minmax(0,1fr)_minmax(0,26rem)] lg:items-start lg:gap-6">
        <div className="flex flex-col gap-3">
          <div className="flex flex-wrap gap-2" role="group" aria-label="Quais atendimentos">
            {filtros.map((opcao) => (
              <Chip key={opcao.valor} aoClicar={() => setFiltro(opcao.valor)} selecionado={filtro === opcao.valor}>
                {opcao.rotulo}
              </Chip>
            ))}
          </div>

          {podeVerTodos && (
            <div className="flex flex-wrap gap-2" role="group" aria-label="De quem">
              <Chip aoClicar={() => setQuem('eu')} selecionado={quem === 'eu'}>
                Só eu
              </Chip>
              <Chip aoClicar={() => setQuem('todos')} selecionado={quem === 'todos'}>
                Todos
              </Chip>
              {outros.map((profissional) => (
                <Chip key={profissional.id} aoClicar={() => setQuem(profissional.id)} selecionado={quem === profissional.id}>
                  {primeiroNome(profissional.nome)}
                </Chip>
              ))}
            </div>
          )}

          <CampoTexto
            id="campo-busca-na-lista"
            rotulo="Buscar cliente (nome ou celular)"
            tipo="search"
            valor={busca}
            aoMudar={setBusca}
            autoCompletar="off"
            limite={80}
            acao={<Search className="mr-4 size-5 text-texto-suave" aria-hidden="true" />}
          />

          <p className="sr-only" role="status">
            {!carregada
              ? 'Carregando os atendimentos'
              : lista.itens.length === 0
                ? textoDoVazio(filtro, buscaUsada)
                : 'Mostrando ' + lista.itens.length + (lista.itens.length === 1 ? ' atendimento' : ' atendimentos')}
          </p>

          {!carregada && (
            <>
              <Esqueleto classes="h-32 w-full rounded-2xl" />
              <Esqueleto classes="h-32 w-full rounded-2xl" />
              <Esqueleto classes="h-32 w-full rounded-2xl" />
            </>
          )}

          {carregada && lista.itens.length === 0 && (
            <Card>
              <p className="font-semibold break-words">{textoDoVazio(filtro, buscaUsada)}</p>
            </Card>
          )}

          {carregada && lista.itens.length > 0 && (
            <ul className="flex flex-col gap-2" aria-label="Atendimentos">
              {lista.itens.map((item) => (
                <li key={item.id}>
                  <ItemDaLista
                    item={item}
                    anoDeHoje={anoDeHoje}
                    mostrarProfissional={mostrarProfissional}
                    abrindo={abrindo === item.id}
                    selecionado={telaGrande && aberto !== null && aberto.id === item.id}
                    aoAbrir={() => abrir(item)}
                  />
                </li>
              ))}
            </ul>
          )}

          {carregada && lista.temMais && (
            <Botao variante="secundario" larguraTotal carregando={carregandoMais} aoClicar={verMais}>
              Ver mais
            </Botao>
          )}
          {erroAoVerMais && <MensagemErro texto={erroAoVerMais} />}

          <div className="h-24" aria-hidden="true" />
        </div>

        {telaGrande && (
          <div className="sticky top-36 max-h-[calc(100dvh-15rem)] overflow-y-auto rounded-3xl">
            <PainelDoAtendimento aoLado agendamento={aberto} salao={salao} aoFechar={() => setAberto(null)} aoMudar={aoMudar} />
          </div>
        )}
      </div>

      {!telaGrande && <PainelDoAtendimento agendamento={aberto} salao={salao} aoFechar={() => setAberto(null)} aoMudar={aoMudar} />}

      <Aviso aviso={aviso} definirAviso={setAviso} alto />
    </>
  )
}

export default AgendaEmLista
