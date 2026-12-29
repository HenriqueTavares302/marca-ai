import { useCallback, useEffect, useRef, useState } from 'react'
import { useLocation, useNavigate, useParams } from 'react-router-dom'
import { Cake, CalendarPlus, ClipboardList, LockKeyhole, MessageCircle, Pencil, Phone, UserX, X } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import ChipDeStatus from '../../components/ChipDeStatus.jsx'
import { ChipDaNota } from '../../components/Estrelas.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import AlbumDoCorte from '../../components/AlbumDoCorte.jsx'
import BotaoDasFotos from '../../components/BotaoDasFotos.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import { ConteudoDaFicha } from '../../components/FichaDoAtendimento.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import PainelDoAtendimento from '../../components/PainelDoAtendimento.jsx'
import RetornoDoCliente from '../../components/RetornoDoCliente.jsx'
import {
  buscarFichaDoCliente,
  buscarRetornoDoCliente,
  buscarSalao,
  listarAtendimentosComFoto,
  listarFotosDoCorte,
  removerDadosDoCliente,
} from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { useTelaGrande } from '../../hooks/useTelaGrande.js'
import { papelLogado } from '../../utils/sessao.js'
import { textoDoValor, valorDoAgendamento } from '../../utils/agenda.js'
import { textoDoAniversarioNaFicha } from '../../utils/aniversario.js'
import { formatarCelular } from '../../utils/cliente.js'
import { formatarDataCurta, formatarPreco, linkDoWhatsapp } from '../../utils/formatos.js'
import { diaEMes } from '../../utils/fichaDoAtendimento.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo } from '../../utils/fuso.js'

const estiloDoLink =
  'inline-flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 font-semibold text-principal [&>svg]:shrink-0'

function ItemDoAgendamento({ agendamento, fotos, aoAbrir, aoAbrirFotos }) {
  const inicio = partesEmSaoPaulo(agendamento.inicio)
  const servicos =
    agendamento.servicos.length === 0
      ? 'Sem serviço'
      : agendamento.servicos
          .map((item) => (item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome))
          .join(' + ')
  return (
    <div
      className={`flex flex-col rounded-2xl border-2 ${
        agendamento.status === 'cancelado' ? 'border-dashed border-texto-suave bg-fundo' : 'border-borda bg-superficie'
      }`}
    >
      <button type="button" onClick={aoAbrir} className="flex w-full flex-col gap-1 rounded-2xl p-3 text-left">
        <span className="flex flex-wrap items-center justify-between gap-2">
          <span className="font-semibold">
            {formatarDataCurta(inicio.data)} · {inicio.hora}
          </span>
          <span className="flex flex-wrap items-center gap-2">
            <ChipDeStatus valor={agendamento.status} />
            {agendamento.nota && <ChipDaNota nota={agendamento.nota} />}
          </span>
        </span>
        <span>{servicos}</span>
        <span className="text-texto-suave">
          com {agendamento.profissional.nome.split(' ')[0]} · {textoDoValor(valorDoAgendamento(agendamento))}
        </span>
        {agendamento.observacoes && (
          <span className="line-clamp-2 text-texto-suave">Obs.: {agendamento.observacoes}</span>
        )}
      </button>
      {fotos && (
        <div className="px-3 pb-3">
          <BotaoDasFotos
            texto="Ver fotos do corte"
            total={fotos.total}
            urlMiniatura={fotos.urlMiniatura}
            aoAbrir={aoAbrirFotos}
          />
        </div>
      )}
    </div>
  )
}

function Numero({ titulo, valor, detalhe }) {
  return (
    <div className="flex flex-col items-center justify-center gap-1 rounded-2xl border-2 border-borda bg-superficie p-2 text-center">
      <span className="text-xl font-semibold">{valor}</span>
      <span className="text-texto-suave">{titulo}</span>
      {detalhe && <span className="text-texto-suave">{detalhe}</span>}
    </div>
  )
}

function FichaDoCliente() {
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const params = useParams()
  const id = Number(params.id)
  const location = useLocation()
  const navegar = useNavigate()
  const [ficha, setFicha] = useState(undefined)
  const [salao, setSalao] = useState(null)
  const [retorno, setRetorno] = useState(null)
  const [versao, setVersao] = useState(0)
  const [abertoId, setAbertoId] = useState(null)
  const [comFoto, setComFoto] = useState([])
  const [fotosDoId, setFotosDoId] = useState(null)
  const [removendo, setRemovendo] = useState(false)
  const [ocupado, setOcupado] = useState(false)
  const telaGrande = useTelaGrande()
  const nomeRef = useRef(null)
  const focado = useRef(null)
  const [aviso, setAviso] = useState(() =>
    location.state && typeof location.state.aviso === 'string'
      ? { id: Date.now(), tipo: 'sucesso', mensagem: location.state.aviso }
      : null,
  )

  useEffect(() => {
    async function carregar() {
      const [dados, dadosDoSalao, dadosDoRetorno] = await Promise.all([
        Number.isInteger(id) ? buscarFichaDoCliente(id) : null,
        buscarSalao(),
        Number.isInteger(id) ? buscarRetornoDoCliente(id).catch(() => null) : null,
      ])
      setFicha(dados)
      setSalao(dadosDoSalao)
      setRetorno(dadosDoRetorno)
    }
    carregar().catch((problema) => setErroAoCarregar(codigoDoProblema(problema)))
  }, [id, versao])

  useEffect(() => {
    if (!ficha) return undefined
    let ativo = true
    listarAtendimentosComFoto([...ficha.proximos, ...ficha.historico].map((agendamento) => agendamento.id))
      .then((lista) => {
        if (ativo) setComFoto(lista)
      })
      .catch(() => {
        if (ativo) setComFoto([])
      })
    return () => {
      ativo = false
    }
  }, [ficha])

  const carregarFotos = useCallback(() => listarFotosDoCorte(fotosDoId), [fotosDoId])

  useEffect(() => {
    if (!telaGrande || !ficha || ficha.cliente.id !== id || focado.current === id) return
    focado.current = id
    if (nomeRef.current) nomeRef.current.focus()
  }, [telaGrande, ficha, id])

  if (erroAoCarregar) {
    return <ErroAoCarregar codigo={erroAoCarregar} aoTentarDeNovo={() => window.location.reload()} />
  }

  if (ficha === undefined) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando cliente
        </p>
        <Esqueleto classes="h-32 w-full" />
        <Esqueleto classes="h-20 w-full" />
        <Esqueleto classes="h-24 w-full" />
      </>
    )
  }

  if (ficha === null) {
    return (
      <Card>
        <p className="font-semibold">Cliente não encontrado.</p>
        <p className="text-texto-suave">Os dados podem ter sido removidos.</p>
        <Botao para="/salao/clientes" variante="secundario">
          Ver clientes
        </Botao>
      </Card>
    )
  }

  const { cliente, fichas, proximos, historico, numeros } = ficha
  const primeiroNome = cliente.nome.split(' ')[0]
  const todos = [...proximos, ...historico]
  const aberto = todos.find((agendamento) => agendamento.id === abertoId) || null
  const aniversario = textoDoAniversarioNaFicha(cliente, hojeEmSaoPaulo())

  function aoMudarStatus(resultado) {
    setAviso({
      id: Date.now(),
      tipo: resultado.erro ? 'erro' : 'sucesso',
      mensagem: resultado.mensagem,
      link: resultado.erro ? null : resultado.link || null,
    })
    if (!resultado.erro && resultado.status === 'cancelado') setAbertoId(null)
    setVersao((atual) => atual + 1)
  }

  function itemDoAgendamento(agendamento) {
    return (
      <ItemDoAgendamento
        agendamento={agendamento}
        fotos={comFoto.find((item) => item.agendamento_id === agendamento.id) || null}
        aoAbrir={() => setAbertoId(agendamento.id)}
        aoAbrirFotos={() => setFotosDoId(agendamento.id)}
      />
    )
  }

  async function remover() {
    setOcupado(true)
    const resultado = await removerDadosDoCliente(cliente.id)
    setOcupado(false)
    if (resultado.erro) {
      setRemovendo(false)
      setAviso({
        id: Date.now(),
        tipo: 'erro',
        mensagem:
          resultado.erro === 'tem_futuros'
            ? 'Cancele os agendamentos futuros antes de remover os dados.'
            : 'Não conseguimos remover os dados. Tente de novo.',
      })
      setVersao((atual) => atual + 1)
      return
    }
    navegar('/salao/clientes', {
      replace: true,
      state: {
        aviso: resultado.anonimizado
          ? 'Dados removidos. O histórico ficou como "Cliente removido".'
          : 'Cadastro apagado.',
      },
    })
  }

  return (
    <>
      <section className="flex flex-col gap-3">
        <div className="flex items-start justify-between gap-3">
          <div className="min-w-0">
            <h2 ref={nomeRef} tabIndex={-1} className="text-2xl font-semibold">
              {cliente.nome}
            </h2>
            <p className="text-texto-suave">{cliente.telefone ? formatarCelular(cliente.telefone) : 'Sem celular'}</p>
            {aniversario && (
              <p className="flex items-start gap-1.5 text-texto-suave">
                <Cake className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
                <span>Aniversário: {aniversario}</span>
              </p>
            )}
          </div>
          {telaGrande && (
            <button
              type="button"
              onClick={() => navegar('/salao/clientes', { state: { focarCliente: cliente.id } })}
              aria-label="Voltar para a lista"
              className="flex size-12 shrink-0 items-center justify-center rounded-full"
            >
              <X className="size-6" aria-hidden="true" />
            </button>
          )}
        </div>
        {cliente.telefone ? (
          <div className="grid grid-cols-2 gap-2">
            <a href={'tel:+55' + cliente.telefone} className={estiloDoLink}>
              <Phone className="size-5" aria-hidden="true" />
              Ligar
            </a>
            <Botao variante="secundario" linkExterno={linkDoWhatsapp('55' + cliente.telefone)}>
              <MessageCircle className="size-5" aria-hidden="true" />
              WhatsApp
            </Botao>
          </div>
        ) : (
          <Botao para={'/salao/clientes/' + cliente.id + '/editar'} variante="secundario" larguraTotal>
            <Phone className="size-5" aria-hidden="true" />
            Completar o celular
          </Botao>
        )}
        <Botao para={'/salao/novo?cliente=' + cliente.id} larguraTotal>
          <CalendarPlus className="size-5" aria-hidden="true" />
          Novo agendamento
        </Botao>
      </section>

      <section className="flex flex-col gap-2 rounded-2xl border-2 border-borda bg-superficie p-3">
        <div className="flex items-center justify-between gap-2">
          <h2 className="text-xl font-semibold">Observações</h2>
          <span className="flex items-center gap-1 text-texto-suave">
            <LockKeyhole className="size-4" aria-hidden="true" />
            Só o salão vê
          </span>
        </div>
        <p className={cliente.observacoes ? 'whitespace-pre-line' : 'text-texto-suave'}>
          {cliente.observacoes || 'Nenhuma observação.'}
        </p>
        <Botao para={'/salao/clientes/' + cliente.id + '/editar'} variante="secundario" larguraTotal>
          <Pencil className="size-5" aria-hidden="true" />
          Editar dados
        </Botao>
      </section>

      <section className="flex flex-col gap-3">
        <div className="flex items-center justify-between gap-2">
          <h2 className="text-2xl font-semibold">Fichas dos atendimentos</h2>
          <span className="flex items-center gap-1 text-texto-suave">
            <LockKeyhole className="size-4" aria-hidden="true" />
            Só o salão vê
          </span>
        </div>
        {fichas.length === 0 ? (
          <p className="text-texto-suave">Nenhuma ficha ainda. Registre pelo atendimento, na Agenda.</p>
        ) : (
          <ul className="flex flex-col gap-3">
            {fichas.map((item) => (
              <li key={item.id}>
                <button
                  type="button"
                  onClick={() => setAbertoId(item.agendamento_id)}
                  className="flex w-full flex-col gap-2 rounded-2xl border-2 border-borda bg-superficie p-3 text-left"
                >
                  <span className="flex items-center gap-2 font-semibold">
                    <ClipboardList className="size-5 shrink-0 text-principal" aria-hidden="true" />
                    {diaEMes(item.inicio)}
                    {item.nome_do_profissional ? ' · com ' + item.nome_do_profissional.split(' ')[0] : ''}
                  </span>
                  <ConteudoDaFicha ficha={item} />
                </button>
              </li>
            ))}
          </ul>
        )}
      </section>

      <section className="flex flex-col gap-2">
        <h2 className="text-2xl font-semibold">Números</h2>
        <div className="grid grid-cols-3 gap-2">
          <Numero titulo={numeros.concluidos === 1 ? 'concluído' : 'concluídos'} valor={numeros.concluidos} />
          <Numero titulo={numeros.faltas === 1 ? 'falta' : 'faltas'} valor={numeros.faltas} />
          <Numero
            titulo="gasto"
            valor={formatarPreco(numeros.totalGasto)}
            detalhe={numeros.temValorACombinar ? '+ a combinar' : ''}
          />
        </div>
      </section>

      <RetornoDoCliente
        cliente={cliente}
        dados={retorno}
        nomeDoSalao={salao ? salao.nome : 'salão'}
        aoMudar={() => setVersao((atual) => atual + 1)}
      />

      <section className="flex flex-col gap-3">
        <h2 className="text-2xl font-semibold">Próximos agendamentos</h2>
        {proximos.length === 0 ? (
          <p className="text-texto-suave">Nenhum agendamento marcado.</p>
        ) : (
          <ul className="flex flex-col gap-3">
            {proximos.map((agendamento) => (
              <li key={agendamento.id}>{itemDoAgendamento(agendamento)}</li>
            ))}
          </ul>
        )}
      </section>

      <section className="flex flex-col gap-3">
        <h2 className="text-2xl font-semibold">Histórico</h2>
        {historico.length === 0 ? (
          <p className="text-texto-suave">Ainda não há atendimentos.</p>
        ) : (
          <ul className="flex flex-col gap-3">
            {historico.map((agendamento) => (
              <li key={agendamento.id}>{itemDoAgendamento(agendamento)}</li>
            ))}
          </ul>
        )}
      </section>

      {papelLogado() === 'dono' && (
        <section className="flex flex-col gap-2">
          <h2 className="text-xl font-semibold">Privacidade</h2>
          <p className="text-texto-suave">
            Se o cliente pedir, você pode remover os dados pessoais do app.
          </p>
          <Botao variante="secundario" larguraTotal aoClicar={() => setRemovendo(true)}>
            <UserX className="size-5" aria-hidden="true" />
            Remover dados do cliente
          </Botao>
        </section>
      )}

      <PainelDoAtendimento
        agendamento={aberto}
        salao={salao}
        aoFechar={() => setAbertoId(null)}
        aoMudar={aoMudarStatus}
      />

      <AlbumDoCorte
        aberto={fotosDoId !== null}
        subtitulo={cliente.nome}
        carregar={carregarFotos}
        aoFechar={() => setFotosDoId(null)}
      />

      <Dialogo
        aberto={removendo}
        titulo={proximos.length > 0 ? 'Cancele os agendamentos antes' : 'Remover dados de ' + primeiroNome + '?'}
        aoFechar={() => setRemovendo(false)}
      >
        {proximos.length > 0 ? (
          <>
            <p>
              {primeiroNome} tem{' '}
              <strong>{proximos.length === 1 ? '1 agendamento futuro' : proximos.length + ' agendamentos futuros'}</strong>.
              Os dados só podem ser removidos depois que eles forem cancelados.
            </p>
            <p className="text-texto-suave">
              Toque em cada um em Próximos agendamentos e escolha Cancelar atendimento. Se quiser, avise pelo WhatsApp
              antes.
            </p>
            <Botao larguraTotal aoClicar={() => setRemovendo(false)}>
              Entendi
            </Botao>
          </>
        ) : (
          <>
            {historico.length > 0 ? (
              <p>
                O nome vira <strong>Cliente removido</strong> e o celular, as observações e as fotos do corte são apagados.{' '}
                {historico.length === 1 ? 'O agendamento fica' : 'Os ' + historico.length + ' agendamentos ficam'} no
                histórico do salão, sem os dados pessoais.
              </p>
            ) : (
              <p>O cadastro de {cliente.nome} é apagado por completo, porque não tem nenhum agendamento.</p>
            )}
            <p className="text-texto-suave">Não dá para desfazer.</p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setRemovendo(false)}>
                Manter dados
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={ocupado} aoClicar={remover}>
                <UserX className="size-5" aria-hidden="true" />
                Remover dados
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Aviso aviso={aviso} definirAviso={setAviso} alto />
    </>
  )
}

export default FichaDoCliente
