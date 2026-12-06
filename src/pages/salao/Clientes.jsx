import { useEffect, useState } from 'react'
import { Link, useLocation, useMatch, useOutlet } from 'react-router-dom'
import { ChevronRight, Search, UserPlus, UserSearch } from 'lucide-react'
import Aniversariantes from '../../components/Aniversariantes.jsx'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import BotaoAniversariantes from '../../components/BotaoAniversariantes.jsx'
import BotaoHoraDeVoltar from '../../components/BotaoHoraDeVoltar.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import Chip from '../../components/Chip.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import HoraDeVoltar from '../../components/HoraDeVoltar.jsx'
import { buscarSalao, listarClientesDoSalao, listarProfissionaisAtivos } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { useAniversariantes } from '../../hooks/useAniversariantes.js'
import { useRetornos } from '../../hooks/useRetornos.js'
import { useTelaGrande } from '../../hooks/useTelaGrande.js'
import { aniversariantes } from '../../utils/aniversario.js'
import {
  filtrarClientes,
  formatarCelular,
  ordenarClientes,
  ordensDeClientes,
  textoDaQuantidadeDeAtendimentos,
  textoDoUltimoAtendimento,
} from '../../utils/cliente.js'
import { hojeEmSaoPaulo } from '../../utils/fuso.js'
import { retornosParaAvisar } from '../../utils/retorno.js'
import { mostrarEscolhaDeProfissional, papelLogado } from '../../utils/sessao.js'

function ListaDeClientes({ aoLado = false, selecionadoId = null }) {
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const location = useLocation()
  const [hoje] = useState(hojeEmSaoPaulo)
  const [clientes, setClientes] = useState(null)
  const [versao, setVersao] = useState(0)
  const [chaveVista, setChaveVista] = useState(location.key)
  const [busca, setBusca] = useState('')
  const [ordem, setOrdem] = useState('nome')
  const [salao, setSalao] = useState(null)
  const [quantosAtivos, setQuantosAtivos] = useState(0)
  const [vendoRetornos, setVendoRetornos] = useState(false)
  const { retornos, recarregar } = useRetornos(true, 0)
  const [vendoAniversariantes, setVendoAniversariantes] = useState(false)
  const listaDeAniversariantes = aniversariantes(useAniversariantes(true, versao), hoje)
  const [aviso, setAviso] = useState(() =>
    location.state && typeof location.state.aviso === 'string'
      ? { id: Date.now(), tipo: 'sucesso', mensagem: location.state.aviso }
      : null,
  )

  useEffect(() => {
    async function carregar() {
      setClientes(await listarClientesDoSalao())
    }
    carregar().catch((problema) => setErroAoCarregar(codigoDoProblema(problema)))
  }, [versao])

  if (location.key !== chaveVista) {
    setChaveVista(location.key)
    if (location.state && typeof location.state.aviso === 'string') {
      setAviso({ id: location.key, tipo: 'sucesso', mensagem: location.state.aviso })
      setVersao((atual) => atual + 1)
    }
  }

  useEffect(() => {
    const focarCliente = location.state && location.state.focarCliente
    if (!Number.isInteger(focarCliente)) return
    const link = document.getElementById('cliente-' + focarCliente)
    if (link) link.focus()
  }, [location.key, location.state])

  useEffect(() => {
    async function carregarSalao() {
      const [dadosDoSalao, ativos] = await Promise.all([buscarSalao(), listarProfissionaisAtivos()])
      setSalao(dadosDoSalao)
      setQuantosAtivos(ativos.length)
    }
    carregarSalao().catch(() => setSalao(null))
  }, [])

  if (erroAoCarregar) {
    return <ErroAoCarregar codigo={erroAoCarregar} aoTentarDeNovo={() => window.location.reload()} />
  }

  const buscando = busca.trim().length > 0
  const visiveis = clientes ? ordenarClientes(buscando ? filtrarClientes(clientes, busca) : clientes, ordem) : []

  return (
    <>
      {salao && (
        <BotaoAniversariantes quantidade={listaDeAniversariantes.length} aoAbrir={() => setVendoAniversariantes(true)} />
      )}

      {salao && (
        <BotaoHoraDeVoltar quantidade={retornosParaAvisar(retornos).length} aoAbrir={() => setVendoRetornos(true)} />
      )}

      <CampoTexto
        id="campo-busca-clientes"
        rotulo="Buscar por nome ou celular"
        tipo="search"
        valor={busca}
        aoMudar={setBusca}
        autoCompletar="off"
        limite={60}
        acao={<Search className="mr-4 size-5 text-texto-suave" aria-hidden="true" />}
      />

      <div className="flex flex-col gap-2">
        <p className="font-medium" id="rotulo-ordem">
          Ordenar por
        </p>
        <div className="flex flex-wrap gap-2" role="group" aria-labelledby="rotulo-ordem">
          {ordensDeClientes.map((opcao) => (
            <Chip key={opcao.valor} selecionado={ordem === opcao.valor} aoClicar={() => setOrdem(opcao.valor)}>
              {opcao.rotulo}
            </Chip>
          ))}
        </div>
      </div>

      <p className="text-texto-suave" role="status">
        {!clientes
          ? 'Carregando clientes'
          : buscando
            ? visiveis.length === 1
              ? '1 cliente encontrado'
              : visiveis.length + ' clientes encontrados'
            : visiveis.length === 1
              ? '1 cliente'
              : visiveis.length + ' clientes'}
      </p>

      {!clientes && (
        <div className="flex flex-col gap-3">
          <Esqueleto classes="h-24 w-full" />
          <Esqueleto classes="h-24 w-full" />
          <Esqueleto classes="h-24 w-full" />
        </div>
      )}

      {clientes && visiveis.length === 0 && (
        <Card>
          <p className="font-semibold">{buscando ? 'Nenhum cliente encontrado.' : 'Nenhum cliente cadastrado ainda.'}</p>
          <p className="text-texto-suave">
            {buscando ? 'Confira o nome ou tente um pedaço do celular.' : 'Toque em Novo cliente para cadastrar.'}
          </p>
        </Card>
      )}

      {clientes && visiveis.length > 0 && (
        <ul className="flex flex-col gap-3">
          {visiveis.map((cliente) => (
            <li key={cliente.id}>
              <Link
                to={'/salao/clientes/' + cliente.id}
                id={aoLado ? 'cliente-' + cliente.id : undefined}
                aria-current={selecionadoId === cliente.id ? 'page' : undefined}
                className={`flex min-h-12 items-center gap-3 rounded-2xl border-2 border-borda bg-superficie p-3${selecionadoId === cliente.id ? ' ring-4 ring-principal' : ''}`}
              >
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="font-semibold">{cliente.nome}</span>
                  <span>{cliente.telefone ? formatarCelular(cliente.telefone) : 'Sem celular'}</span>
                  <span className="text-texto-suave">
                    {textoDoUltimoAtendimento(cliente.ultimo_atendimento, hoje)} ·{' '}
                    {textoDaQuantidadeDeAtendimentos(cliente.atendimentos)}
                  </span>
                </span>
                <ChevronRight className="size-5 shrink-0 text-texto-suave" aria-hidden="true" />
              </Link>
            </li>
          ))}
        </ul>
      )}

      <div className="h-20" aria-hidden="true" />
      <div className="fixed inset-x-0 bottom-[calc(4rem+env(safe-area-inset-bottom))] z-10 border-t border-borda bg-superficie md:bottom-0 md:left-64">
        <div className="mx-auto max-w-lg px-4 py-3 md:max-w-(--largura)">
          <Botao para="/salao/clientes/novo" larguraTotal grande>
            <UserPlus className="size-6" aria-hidden="true" />
            Novo cliente
          </Botao>
        </div>
      </div>

      {salao && (
        <HoraDeVoltar
          aberto={vendoRetornos}
          retornos={retornos}
          nomeDoSalao={salao.nome}
          mostrarProfissional={papelLogado() === 'dono' && mostrarEscolhaDeProfissional('dono', quantosAtivos)}
          aoFechar={() => setVendoRetornos(false)}
          aoMudar={recarregar}
        />
      )}

      {salao && (
        <Aniversariantes
          aberto={vendoAniversariantes}
          lista={listaDeAniversariantes}
          nomeDoSalao={salao.nome}
          aoFechar={() => setVendoAniversariantes(false)}
        />
      )}

      <Aviso aviso={aviso} definirAviso={setAviso} alto />
    </>
  )
}

function Clientes() {
  const ficha = useOutlet()
  const telaGrande = useTelaGrande()
  const daFicha = useMatch('/salao/clientes/:id')
  const selecionadoId = daFicha ? Number(daFicha.params.id) : null

  if (!telaGrande) return ficha || <ListaDeClientes />

  return (
    <div className="grid grid-cols-[minmax(0,22rem)_minmax(0,1fr)] items-start gap-6">
      <div className="sticky top-20 -m-1 flex max-h-[calc(100dvh-11rem)] flex-col gap-6 overflow-y-auto p-1">
        <ListaDeClientes aoLado selecionadoId={selecionadoId} />
      </div>
      <div className="flex min-w-0 flex-col gap-6">
        {ficha || (
          <section className="flex flex-col items-center gap-3 rounded-3xl border-2 border-dashed border-borda p-6 text-center text-texto-suave">
            <UserSearch className="size-8" aria-hidden="true" />
            <p>Escolha um cliente para ver a ficha.</p>
          </section>
        )}
      </div>
    </div>
  )
}

export default Clientes
