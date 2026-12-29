import { useEffect, useId, useRef, useState } from 'react'
import {
  CalendarClock,
  CalendarSearch,
  CircleCheck,
  CircleX,
  EyeOff,
  ImagePlus,
  MessageCircle,
  MessageSquareText,
  Pencil,
  Phone,
  QrCode,
  Repeat,
  RotateCcw,
  UserX,
  Wallet,
  X,
} from 'lucide-react'
import AvaliacaoDoAtendimento from './AvaliacaoDoAtendimento.jsx'
import BlocoDoPix from './BlocoDoPix.jsx'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import ChipDeStatus from './ChipDeStatus.jsx'
import ChipDoPix from './ChipDoPix.jsx'
import ConfirmarPeloWhatsapp from './ConfirmarPeloWhatsapp.jsx'
import Dialogo from './Dialogo.jsx'
import EditarAgendamento from './EditarAgendamento.jsx'
import EscolhaDaFormaRecebida from './EscolhaDaFormaRecebida.jsx'
import FichaDoAtendimento from './FichaDoAtendimento.jsx'
import FotosDoCorte from './FotosDoCorte.jsx'
import InformarForma from './InformarForma.jsx'
import OpcaoDeEscolha from './OpcaoDeEscolha.jsx'
import PainelInferior from './PainelInferior.jsx'
import PrecoDoServico from './PrecoDoServico.jsx'
import RemarcarAtendimento from './RemarcarAtendimento.jsx'
import RepetirAtendimento from './RepetirAtendimento.jsx'
import {
  atualizarStatusAgendamento,
  buscarPixDoSalao,
  cancelarEsteEOsProximos,
  gerarLinkDoHorario,
  listarProximosDaSerie,
  marcarPixPago,
} from '../data/consultas.js'
import { linkDaVitrine, linkDoHorario } from '../lib/salao.js'
import { textoDoValor, tipoDoPrecoGuardado, valorDoAgendamento } from '../utils/agenda.js'
import { apenasDigitosDoCelular, formatarCelular } from '../utils/cliente.js'
import { formatarDataCurta, formatarDuracao, formatarPreco, linkDoWhatsapp } from '../utils/formatos.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'
import { textoDoMarcadoEm, textoDoRemarcadoEm } from '../utils/marcadoEm.js'
import { nomeDoItem, textoDoResultadoDaEdicao } from '../utils/edicao.js'
import {
  mensagemDaEdicaoPelaEquipe,
  mensagemDeCancelamentoPelaEquipe,
  mensagemDeConfirmacaoDoBalcao,
  mensagemDeRemarcacaoPelaEquipe,
  mensagemDosProximosHorarios,
} from '../utils/mensagens.js'
import { formasRecebidas } from '../utils/resumo.js'
import { formaInicialAoConcluir, semFormaInformada, textoDaFormaSalva } from '../utils/formaRecebida.js'
import { detalheDoPix, txidDoAgendamento } from '../utils/pix.js'
import {
  podeRemarcar,
  podeRepetir,
  textoDaFrequencia,
  textoDoResultadoDaRemarcacao,
  textoDoResultadoDaSerie,
} from '../utils/repeticao.js'
import { lerPreco, textoDoPreco } from '../utils/servico.js'
import { papelLogado, profissionalLogado } from '../utils/sessao.js'

function recebeFoto(agendamento) {
  if (agendamento.cliente.removido_em) return false
  if (agendamento.status !== 'agendado' && agendamento.status !== 'concluido') return false
  return papelLogado() === 'dono' || agendamento.profissional_id === profissionalLogado()
}

function podeEditar(agendamento) {
  if (agendamento.status !== 'agendado' && agendamento.status !== 'concluido') return false
  return papelLogado() === 'dono' || agendamento.profissional_id === profissionalLogado()
}

function mensagemDeConfirmacao(agendamento, salao, proximos, link = null) {
  return mensagemDeConfirmacaoDoBalcao({
    nomeDoCliente: agendamento.cliente.nome,
    salao,
    inicio: agendamento.inicio,
    servicos: agendamento.servicos.map(nomeDoItem),
    linkDaVitrine: linkDaVitrine(),
    proximos,
    linkDoHorario: link,
  })
}

function useProximosDaSerie(agendamento, ativo) {
  const [lidos, setLidos] = useState({ id: null, lista: [] })
  const serieId = agendamento.serie_id
  const inicio = agendamento.inicio
  const chave = ativo && serieId ? agendamento.id + ':' + inicio : null

  useEffect(() => {
    if (!chave) return
    let valido = true
    listarProximosDaSerie({ serie_id: serieId, inicio })
      .then((lista) => {
        if (valido) setLidos({ id: chave, lista })
      })
      .catch(() => {
        if (valido) setLidos({ id: chave, lista: [] })
      })
    return () => {
      valido = false
    }
  }, [chave, serieId, inicio])

  return chave && lidos.id === chave ? lidos.lista : []
}

function formatarDuracaoDoAtendimento(agendamento) {
  return formatarDuracao(Math.round((new Date(agendamento.fim) - new Date(agendamento.inicio)) / 60000))
}

const estiloDeBotaoComoLink =
  'inline-flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 font-semibold text-principal [&>svg]:shrink-0'

function DetalheDoAtendimento({
  agendamento,
  salao,
  salvando,
  aoMudarStatus,
  aoPedirConclusao,
  aoPedirForma,
  aoPedirCancelamento,
  aoPedirRemarcacao,
  aoPedirRepeticao,
  aoPedirEdicao,
  aoRemoverDaAgenda,
  aoMarcarPix,
  aoMostrarPix,
  aoMudarFicha,
}) {
  const telefone = agendamento.cliente.telefone ? apenasDigitosDoCelular(agendamento.cliente.telefone) : ''
  const valor = valorDoAgendamento(agendamento)
  const editavel = podeEditar(agendamento)
  const confirmavel = Boolean(telefone) && podeRemarcar(agendamento)
  const proximos = useProximosDaSerie(agendamento, confirmavel)
  const marcadoEm = textoDoMarcadoEm(agendamento.criado_em, agendamento.origem)
  const remarcadoEm = textoDoRemarcadoEm(agendamento.remarcado_em)

  return (
    <div className="flex flex-col gap-4">
      {(marcadoEm || remarcadoEm) && (
        <div className="-mt-2 text-texto-suave">
          {marcadoEm && <p>{marcadoEm}</p>}
          {remarcadoEm && <p>{remarcadoEm}</p>}
        </div>
      )}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <ChipDeStatus valor={agendamento.status} />
        <span className="text-texto-suave">com {agendamento.profissional.nome}</span>
      </div>

      {agendamento.serie_id && (
        <p className="flex items-center gap-2 font-semibold text-principal">
          <Repeat className="size-5 shrink-0" aria-hidden="true" />
          {agendamento.frequencia ? 'Repete ' + textoDaFrequencia(agendamento.frequencia) : 'Faz parte de uma série'}
        </p>
      )}

      <FichaDoAtendimento key={agendamento.id} agendamento={agendamento} aoMudar={aoMudarFicha} />

      <FotosDoCorte key={'fotos-' + agendamento.id} agendamento={agendamento} aoMudar={aoMudarFicha} />

      <AvaliacaoDoAtendimento key={'avaliacao-' + agendamento.id} agendamento={agendamento} nomeDoSalao={salao.nome} />

      {recebeFoto(agendamento) && (
        <Botao variante="secundario" larguraTotal para={'/salao/galeria/enviar?agendamento=' + agendamento.id}>
          <ImagePlus className="size-5" aria-hidden="true" />
          Adicionar foto à galeria
        </Botao>
      )}

      {telefone ? (
        <>
          <div className="grid grid-cols-2 gap-2">
            <a href={'tel:+55' + telefone} className={estiloDeBotaoComoLink}>
              <Phone className="size-5" aria-hidden="true" />
              Ligar
            </a>
            <Botao variante="secundario" linkExterno={linkDoWhatsapp('55' + telefone)}>
              <MessageCircle className="size-5" aria-hidden="true" />
              WhatsApp
            </Botao>
          </div>
          <p className="text-center text-texto-suave">{formatarCelular(telefone)}</p>
          {confirmavel && (
            <ConfirmarPeloWhatsapp
              key={agendamento.id + ':' + agendamento.inicio}
              agendamento={agendamento}
              telefone={telefone}
              montarMensagem={(link) => mensagemDeConfirmacao(agendamento, salao, proximos, link)}
            />
          )}
        </>
      ) : (
        <p className="text-texto-suave">
          {agendamento.cliente.removido_em
            ? 'Os dados deste cliente foram removidos.'
            : 'Cliente sem celular. Dá para completar na ficha do cliente.'}
        </p>
      )}

      <ul className="divide-y divide-borda rounded-2xl border-2 border-borda px-4">
        {agendamento.servicos.length === 0 && (
          <li className="flex items-start justify-between gap-3 py-2">
            <span>Sem serviço</span>
            <span className="text-texto-suave">{formatarDuracaoDoAtendimento(agendamento)}</span>
          </li>
        )}
        {agendamento.servicos.map((item) => (
          <li key={item.id} className="flex items-start justify-between gap-3 py-2">
            <span>{item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome}</span>
            <PrecoDoServico tipoPreco={tipoDoPrecoGuardado(item)} preco={item.preco} />
          </li>
        ))}
        <li>
          {editavel ? (
            <button
              type="button"
              onClick={() => aoPedirEdicao(true)}
              aria-label={'Total: ' + textoDoValor(valor) + '. Mudar o valor'}
              className="flex min-h-12 w-full items-center justify-between gap-3 py-2 text-left"
            >
              <span className="font-semibold">Total</span>
              <span className="flex items-center gap-2 text-right font-semibold text-principal">
                {textoDoValor(valor)}
                <Pencil className="size-5 shrink-0" aria-hidden="true" />
              </span>
            </button>
          ) : (
            <div className="flex items-start justify-between gap-3 py-2">
              <span className="font-semibold">Total</span>
              <span className="text-right font-semibold">{textoDoValor(valor)}</span>
            </div>
          )}
        </li>
      </ul>

      {agendamento.status === 'concluido' ? (
        <p>
          Recebido: <span className="font-semibold">{formatarPreco(agendamento.valor_total || 0)}</span>
          {formasRecebidas.some((forma) => forma.valor === agendamento.forma_recebida)
            ? ' em ' + formasRecebidas.find((forma) => forma.valor === agendamento.forma_recebida).curto
            : ' · forma não informada'}
        </p>
      ) : agendamento.forma_pagamento === 'pix' ? null : (
        <p>Pagamento: no salão · {agendamento.pago ? 'pago' : 'a pagar'}</p>
      )}

      {editavel && semFormaInformada(agendamento) && (
        <Botao variante="secundario" larguraTotal aoClicar={aoPedirForma}>
          <Wallet className="size-5" aria-hidden="true" />
          Informar forma
        </Botao>
      )}

      {agendamento.status === 'concluido' && agendamento.concluido_sozinho_em && (
        <p className="text-texto-suave">Concluído automaticamente.</p>
      )}

      {agendamento.forma_pagamento === 'pix' && (
        <div className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p>
              Pix pelo app
              {typeof agendamento.valor_pix === 'number' && (
                <span className="font-semibold"> · {formatarPreco(agendamento.valor_pix)}</span>
              )}
            </p>
            <ChipDoPix agendamento={agendamento} />
          </div>
          {!agendamento.pago && agendamento.status === 'agendado' && typeof agendamento.valor_pix === 'number' && (
            <Botao variante="secundario" larguraTotal aoClicar={aoMostrarPix}>
              <QrCode className="size-5" aria-hidden="true" />
              Mostrar Pix
            </Botao>
          )}
          {papelLogado() === 'dono' && agendamento.status !== 'cancelado' && (
            <Botao
              variante={agendamento.pago ? 'secundario' : 'principal'}
              larguraTotal
              carregando={salvando}
              aoClicar={() => aoMarcarPix(!agendamento.pago)}
            >
              {!salvando && (agendamento.pago ? <RotateCcw className="size-5" aria-hidden="true" /> : <CircleCheck className="size-5" aria-hidden="true" />)}
              {agendamento.pago ? 'Desfazer: Pix não pago' : 'Marcar Pix como pago'}
            </Botao>
          )}
          {papelLogado() !== 'dono' && !agendamento.pago && agendamento.status !== 'cancelado' && (
            <p className="text-texto-suave">O dono confere no app do banco e marca como pago.</p>
          )}
        </div>
      )}

      {agendamento.observacoes && (
        <p className="flex items-start gap-2 rounded-2xl border-2 border-principal p-3">
          <MessageSquareText className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          <span>
            <span className="font-semibold">Observação:</span> {agendamento.observacoes}
          </span>
        </p>
      )}

      {editavel && (
        <Botao variante="secundario" larguraTotal aoClicar={() => aoPedirEdicao(false)}>
          <Pencil className="size-5" aria-hidden="true" />
          Editar
        </Botao>
      )}

      {agendamento.status === 'agendado' && (
        <div className="flex flex-col gap-2">
          <div className="grid grid-cols-2 gap-2">
            <Botao carregando={salvando} aoClicar={aoPedirConclusao}>
              {!salvando && <CircleCheck className="size-5" aria-hidden="true" />}
              Concluído
            </Botao>
            <Botao
              variante="secundario"
              carregando={salvando}
              aoClicar={() => aoMudarStatus(agendamento.id, 'faltou', 'Marcado como falta.')}
            >
              {!salvando && <UserX className="size-5" aria-hidden="true" />}
              Faltou
            </Botao>
          </div>
          <div className={`grid gap-2 ${podeRemarcar(agendamento) ? 'grid-cols-2' : 'grid-cols-1'}`}>
            {podeRemarcar(agendamento) && (
              <Botao variante="secundario" aoClicar={aoPedirRemarcacao}>
                <CalendarClock className="size-5" aria-hidden="true" />
                Remarcar
              </Botao>
            )}
            <Botao variante="secundario" aoClicar={aoPedirRepeticao}>
              <Repeat className="size-5" aria-hidden="true" />
              Repetir
            </Botao>
          </div>
          <Botao variante="secundario" larguraTotal aoClicar={aoPedirCancelamento}>
            <CircleX className="size-5" aria-hidden="true" />
            Cancelar atendimento
          </Botao>
        </div>
      )}

      {agendamento.status === 'concluido' && podeRepetir(agendamento) && (
        <Botao variante="secundario" larguraTotal aoClicar={aoPedirRepeticao}>
          <Repeat className="size-5" aria-hidden="true" />
          Repetir (marcar os próximos)
        </Botao>
      )}

      {agendamento.status === 'concluido' && (
        <Botao
          variante="secundario"
          larguraTotal
          carregando={salvando}
          aoClicar={() => aoMudarStatus(agendamento.id, 'faltou', 'Marcado como falta.')}
        >
          {!salvando && <UserX className="size-5" aria-hidden="true" />}
          Faltou
        </Botao>
      )}

      {(agendamento.status === 'concluido' || agendamento.status === 'faltou') && (
        <Botao
          variante="secundario"
          larguraTotal
          carregando={salvando}
          aoClicar={() => aoMudarStatus(agendamento.id, 'agendado', 'Voltou para agendado.')}
        >
          {!salvando && <RotateCcw className="size-5" aria-hidden="true" />}
          Voltar para agendado
        </Botao>
      )}

      {agendamento.status === 'cancelado' && <p className="text-texto-suave">Este atendimento foi cancelado.</p>}

      {agendamento.status === 'cancelado' && aoRemoverDaAgenda && (
        <Botao variante="secundario" larguraTotal aoClicar={() => aoRemoverDaAgenda(agendamento)}>
          <EyeOff className="size-5" aria-hidden="true" />
          Remover da agenda
        </Botao>
      )}
    </div>
  )
}

function avisoDoValor(agendamento) {
  if (agendamento.valor_a_combinar) return 'Valor a combinar: digite o valor cobrado.'
  if (typeof agendamento.valor_combinado === 'number') return ''
  if (agendamento.servicos.length === 0) return 'Agendamento sem serviço: digite o valor cobrado.'
  if (agendamento.servicos.some((item) => item.preco === null)) {
    return 'Tem serviço sob consulta: digite o valor combinado.'
  }
  if (agendamento.servicos.some((item) => tipoDoPrecoGuardado(item) === 'a_partir')) {
    return 'Tem serviço "a partir de": confirme o valor final.'
  }
  return ''
}

export function ValorCobrado({ agendamento, salvando, aoConfirmar, aoVoltar, rotuloDoBotao = 'Concluir', children }) {
  const [valor, setValor] = useState(textoDoPreco(agendamento.valor_total))
  const [forma, setForma] = useState(() => formaInicialAoConcluir(agendamento))
  const [tentou, setTentou] = useState(false)
  const aviso = avisoDoValor(agendamento)
  const lido = lerPreco(valor)
  const erroDoValor = lido === null ? 'Digite o valor cobrado, como 150,00.' : lido > 100000 ? 'Confira o valor.' : ''
  const erroDaForma = forma ? '' : 'Escolha como o cliente pagou.'

  function confirmar() {
    setTentou(true)
    if (erroDoValor) {
      document.getElementById('campo-valor-cobrado').focus()
      return
    }
    if (erroDaForma) {
      document.querySelector('input[name="forma-recebida"]').focus()
      return
    }
    aoConfirmar({ valor: lido, forma })
  }

  return (
    <>
      <p className="text-texto-suave">
        {agendamento.servicos
          .map((item) => (item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome))
          .join(' + ')}
      </p>
      {agendamento.forma_pagamento === 'pix' && agendamento.pago && typeof agendamento.valor_pix === 'number' && (
        <p className="rounded-2xl border-2 border-principal p-3 font-semibold text-principal">
          {formatarPreco(agendamento.valor_pix)} já pagos pelo Pix. Cobre só o resto.
        </p>
      )}
      <div className={aviso ? 'flex flex-col gap-2 rounded-2xl border-2 border-principal p-3' : ''}>
        {aviso && <p className="font-semibold text-principal">{aviso}</p>}
        <CampoTexto
          id="campo-valor-cobrado"
          rotulo="Valor cobrado (R$)"
          valor={valor}
          aoMudar={setValor}
          erro={tentou ? erroDoValor : ''}
          ajuda={'Valor do agendamento: ' + textoDoValor(valorDoAgendamento({ ...agendamento, status: 'agendado' }))}
          placeholder="Ex.: 150,00"
          modoDeEntrada="decimal"
          autoCompletar="off"
          limite={12}
        />
      </div>
      <EscolhaDaFormaRecebida valor={forma} aoEscolher={setForma} erro={tentou ? erroDaForma : ''} />
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={salvando} aoClicar={confirmar}>
          {!salvando && <CircleCheck className="size-5" aria-hidden="true" />}
          {rotuloDoBotao}
        </Botao>
        {children}
      </div>
    </>
  )
}

function PainelAoLado({ chave, titulo, subtitulo, vazio, aoFechar, children }) {
  const tituloRef = useRef(null)
  const quemAbriu = useRef(null)
  const idDoTitulo = useId()

  useEffect(() => {
    if (chave === null) return
    quemAbriu.current = document.activeElement
    if (tituloRef.current) tituloRef.current.focus()
  }, [chave])

  function fechar() {
    const anterior = quemAbriu.current
    quemAbriu.current = null
    aoFechar()
    if (anterior && document.contains(anterior)) anterior.focus()
  }

  if (chave === null) {
    return (
      <section className="flex flex-col items-center gap-3 rounded-3xl border-2 border-dashed border-borda p-6 text-center text-texto-suave">
        <CalendarSearch className="size-8" aria-hidden="true" />
        <p>{vazio}</p>
      </section>
    )
  }

  return (
    <section aria-labelledby={idDoTitulo} className="flex flex-col gap-4 rounded-3xl border-2 border-borda bg-superficie p-5">
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0">
          <h2 id={idDoTitulo} ref={tituloRef} tabIndex={-1} className="text-2xl font-semibold break-words">
            {titulo}
          </h2>
          {subtitulo && <p className="text-texto-suave">{subtitulo}</p>}
        </div>
        <button
          type="button"
          onClick={fechar}
          aria-label="Voltar para a lista"
          className="flex size-12 shrink-0 items-center justify-center rounded-full"
        >
          <X className="size-6" aria-hidden="true" />
        </button>
      </div>
      {children}
    </section>
  )
}

function PainelDoAtendimento({ agendamento, salao, aoFechar, aoMudar, aoRemoverDaAgenda, aoLado = false }) {
  const [salvando, setSalvando] = useState(false)
  const [confirmandoCancelamento, setConfirmandoCancelamento] = useState(false)
  const [concluindo, setConcluindo] = useState(false)
  const [informando, setInformando] = useState(false)
  const [pixParaMostrar, setPixParaMostrar] = useState(null)
  const [remarcando, setRemarcando] = useState(false)
  const [repetindo, setRepetindo] = useState(false)
  const [cancelarProximos, setCancelarProximos] = useState(false)
  const [editando, setEditando] = useState(null)
  const aberto = agendamento && salao ? agendamento : null

  function avisoPeloWhatsapp(mensagem, cliente = aberto.cliente) {
    const telefone = cliente.telefone ? apenasDigitosDoCelular(cliente.telefone) : ''
    if (!telefone) return null
    return { texto: 'Avisar pelo WhatsApp', endereco: linkDoWhatsapp('55' + telefone, mensagem) }
  }

  function avisoDaEdicao(mudou, novo, link) {
    if (!novo || !podeRemarcar(novo)) return null
    if (mudou.includes('cliente')) return avisoPeloWhatsapp(mensagemDeConfirmacao(novo, salao, [], link), novo.cliente)
    if (!['servicos', 'duracao', 'valor', 'pix_removido'].some((item) => mudou.includes(item))) return null
    return avisoPeloWhatsapp(
      mensagemDaEdicaoPelaEquipe({
        nomeDoCliente: novo.cliente.nome,
        salao,
        inicio: novo.inicio,
        fim: novo.fim,
        servicos: novo.servicos.map(nomeDoItem),
        valor: textoDoValor(valorDoAgendamento(novo)),
        mudou,
        linkDaVitrine: linkDaVitrine(),
      }),
      novo.cliente,
    )
  }

  async function aoEditar({ mudou, agendamento: novo }) {
    setEditando(null)
    let link = null
    if (novo && mudou.includes('cliente') && podeRemarcar(novo)) {
      const gerado = await gerarLinkDoHorario(novo.id).catch(() => ({ erro: 'erro_inesperado' }))
      if (gerado.token) link = linkDoHorario(gerado.token)
    }
    const soCorrigiu = mudou.length === 1 && mudou[0] === 'cliente_corrigido'
    aoMudar({
      erro: false,
      mensagem: soCorrigiu ? 'Cliente corrigido.' : textoDoResultadoDaEdicao(mudou.filter((item) => item !== 'cliente_corrigido')),
      status: 'editado',
      link: avisoDaEdicao(mudou, novo, link),
    })
  }

  function aoRemarcar(resultado) {
    setRemarcando(false)
    aoMudar({
      erro: false,
      mensagem: textoDoResultadoDaRemarcacao(resultado),
      status: 'remarcado',
      link: avisoPeloWhatsapp(
        mensagemDeRemarcacaoPelaEquipe({
          nomeDoCliente: aberto.cliente.nome,
          salao,
          horarios: resultado.movidos.map((item) => item.para),
          linkDaVitrine: linkDaVitrine(),
        }),
      ),
    })
  }

  function aoRepetir(resultado, frequencia) {
    setRepetindo(false)
    aoMudar({
      erro: false,
      mensagem: textoDoResultadoDaSerie(resultado, frequencia),
      status: 'repetido',
      link: avisoPeloWhatsapp(
        mensagemDosProximosHorarios({
          nomeDoCliente: aberto.cliente.nome,
          salao,
          horarios: resultado.criados.map((item) => item.inicio),
          linkDaVitrine: linkDaVitrine(),
        }),
      ),
    })
  }

  async function cancelar() {
    if (!(cancelarProximos && aberto.serie_id)) {
      await mudarStatus(aberto.id, 'cancelado', 'Atendimento cancelado.')
      return
    }
    setSalvando(true)
    const resultado = await cancelarEsteEOsProximos(aberto.id)
    setSalvando(false)
    setConfirmandoCancelamento(false)
    if (resultado.erro) {
      aoMudar({ erro: true, mensagem: 'Não conseguimos cancelar. Tente de novo.' })
      return
    }
    aoMudar({
      erro: false,
      mensagem: resultado.quantidade === 1 ? 'Atendimento cancelado.' : resultado.quantidade + ' agendamentos cancelados.',
      status: 'cancelado',
      link: avisoPeloWhatsapp(
        mensagemDeCancelamentoPelaEquipe({
          nomeDoCliente: aberto.cliente.nome,
          salao,
          inicio: aberto.inicio,
          quantidade: resultado.quantidade,
          linkDaVitrine: linkDaVitrine(),
        }),
      ),
    })
  }

  async function marcarPix(pago) {
    setSalvando(true)
    const resultado = await marcarPixPago(aberto.id, pago)
    setSalvando(false)
    if (resultado.erro) {
      aoMudar({ erro: true, mensagem: 'Não conseguimos marcar o Pix. Tente de novo.' })
    } else {
      aoMudar({ erro: false, mensagem: pago ? 'Pix marcado como pago.' : 'Pix voltou para "a confirmar".' })
    }
  }

  async function mostrarPix() {
    try {
      const pix = await buscarPixDoSalao()
      if (!pix.completo) {
        aoMudar({ erro: true, mensagem: 'O Pix do salão não está completo. Confira em Ajustes, Pagamento pelo Pix.' })
        return
      }
      setPixParaMostrar(pix)
    } catch {
      aoMudar({ erro: true, mensagem: 'Não conseguimos abrir o Pix. Tente de novo.' })
    }
  }

  async function mudarStatus(id, novoStatus, mensagem, recebimento = null) {
    setSalvando(true)
    const resultado = await atualizarStatusAgendamento(id, novoStatus, recebimento)
    setSalvando(false)
    setConfirmandoCancelamento(false)
    setConcluindo(false)
    if (resultado.erro) {
      aoMudar({
        erro: true,
        mensagem:
          resultado.erro === 'comissao_paga'
            ? 'A comissão deste atendimento já foi paga. Para mudar, o dono desfaz o pagamento em Ajustes → Comissões.'
            : 'Não conseguimos mudar o status. Tente de novo.',
      })
    } else {
      const doAgendamento = aberto && aberto.id === id ? aberto : null
      aoMudar({
        erro: false,
        mensagem,
        status: novoStatus,
        link:
          novoStatus === 'cancelado' && doAgendamento
            ? avisoPeloWhatsapp(
                mensagemDeCancelamentoPelaEquipe({
                  nomeDoCliente: doAgendamento.cliente.nome,
                  salao,
                  inicio: doAgendamento.inicio,
                  quantidade: 1,
                  linkDaVitrine: linkDaVitrine(),
                }),
              )
            : null,
      })
    }
  }

  const titulo = aberto ? aberto.cliente.nome : ''
  const subtitulo = aberto
    ? formatarDataCurta(partesEmSaoPaulo(aberto.inicio).data) +
      ' · ' +
      partesEmSaoPaulo(aberto.inicio).hora +
      ' às ' +
      partesEmSaoPaulo(aberto.fim).hora
    : ''
  const detalhe = aberto && (
    <DetalheDoAtendimento
      agendamento={aberto}
      salao={salao}
      salvando={salvando}
      aoMudarStatus={mudarStatus}
      aoPedirConclusao={() => setConcluindo(true)}
      aoPedirForma={() => setInformando(true)}
      aoPedirCancelamento={() => {
        setCancelarProximos(false)
        setConfirmandoCancelamento(true)
      }}
      aoPedirRemarcacao={() => setRemarcando(true)}
      aoPedirRepeticao={() => setRepetindo(true)}
      aoPedirEdicao={(focarValor) => setEditando({ focarValor })}
      aoRemoverDaAgenda={aoRemoverDaAgenda}
      aoMarcarPix={marcarPix}
      aoMostrarPix={mostrarPix}
      aoMudarFicha={aoMudar}
    />
  )

  return (
    <>
      {aoLado ? (
        <PainelAoLado
          chave={aberto ? aberto.id : null}
          titulo={titulo}
          subtitulo={subtitulo}
          vazio="Escolha um horário para ver os detalhes."
          aoFechar={aoFechar}
        >
          {detalhe}
        </PainelAoLado>
      ) : (
        <PainelInferior aberto={Boolean(aberto)} titulo={titulo} subtitulo={subtitulo} aoFechar={aoFechar}>
          {detalhe}
        </PainelInferior>
      )}

      <Dialogo aberto={Boolean(pixParaMostrar && aberto)} titulo="Pix do atendimento" aoFechar={() => setPixParaMostrar(null)}>
        {pixParaMostrar && aberto && (
          <>
            <BlocoDoPix
              titulo={null}
              pix={pixParaMostrar}
              valor={aberto.valor_pix}
              detalhe={detalheDoPix(aberto.valor_pix, aberto.valor_total)}
              txid={txidDoAgendamento(aberto.id)}
              rodape="Mostre para o cliente pagar. Depois de conferir no app do banco, marque como pago."
            />
            <Botao variante="secundario" larguraTotal aoClicar={() => setPixParaMostrar(null)}>
              Fechar
            </Botao>
          </>
        )}
      </Dialogo>

      <Dialogo aberto={concluindo && Boolean(aberto)} titulo="Valor cobrado" aoFechar={() => setConcluindo(false)}>
        {concluindo && aberto && (
          <ValorCobrado
            agendamento={aberto}
            salvando={salvando}
            aoVoltar={() => setConcluindo(false)}
            aoConfirmar={(recebimento) =>
              mudarStatus(
                aberto.id,
                'concluido',
                'Concluído: ' + formatarPreco(recebimento.valor) + ' recebido.',
                recebimento,
              )
            }
          />
        )}
      </Dialogo>

      <Dialogo aberto={informando && Boolean(aberto)} titulo="Como o cliente pagou?" aoFechar={() => setInformando(false)}>
        {informando && aberto && (
          <InformarForma
            agendamento={aberto}
            aoVoltar={() => setInformando(false)}
            aoPronto={({ forma }) => {
              setInformando(false)
              aoMudar({ erro: false, mensagem: textoDaFormaSalva(forma), status: 'forma' })
            }}
          />
        )}
      </Dialogo>

      <Dialogo aberto={Boolean(editando) && Boolean(aberto)} titulo="Editar atendimento" aoFechar={() => setEditando(null)}>
        {editando && aberto && (
          <EditarAgendamento
            agendamento={aberto}
            focarValor={editando.focarValor}
            aoVoltar={() => setEditando(null)}
            aoRemarcar={() => {
              setEditando(null)
              setRemarcando(true)
            }}
            aoPronto={aoEditar}
          />
        )}
      </Dialogo>

      <Dialogo aberto={remarcando && Boolean(aberto)} titulo="Remarcar" aoFechar={() => setRemarcando(false)}>
        {remarcando && aberto && (
          <RemarcarAtendimento agendamento={aberto} aoVoltar={() => setRemarcando(false)} aoPronto={aoRemarcar} />
        )}
      </Dialogo>

      <Dialogo aberto={repetindo && Boolean(aberto)} titulo="Repetir" aoFechar={() => setRepetindo(false)}>
        {repetindo && aberto && (
          <RepetirAtendimento agendamento={aberto} aoVoltar={() => setRepetindo(false)} aoPronto={aoRepetir} />
        )}
      </Dialogo>

      <Dialogo
        aberto={confirmandoCancelamento && Boolean(aberto)}
        titulo="Cancelar este atendimento?"
        aoFechar={() => setConfirmandoCancelamento(false)}
      >
        {aberto && (
          <>
            <p>
              {aberto.cliente.nome}, {formatarDataCurta(partesEmSaoPaulo(aberto.inicio).data)}, {partesEmSaoPaulo(aberto.inicio).hora}. O
              horário volta a ficar livre.
            </p>
            {aberto.serie_id && (
              <fieldset className="flex flex-col">
                <legend className="mb-1 font-medium">Este agendamento repete. Cancelar quais?</legend>
                <OpcaoDeEscolha
                  nome="cancelar-quais"
                  valor="este"
                  marcado={!cancelarProximos}
                  aoMarcar={() => setCancelarProximos(false)}
                  titulo="Só este"
                />
                <OpcaoDeEscolha
                  nome="cancelar-quais"
                  valor="proximos"
                  marcado={cancelarProximos}
                  aoMarcar={() => setCancelarProximos(true)}
                  titulo="Este e os próximos"
                  explicacao="Os que já passaram não mudam."
                />
              </fieldset>
            )}
            {aberto.forma_pagamento === 'pix' && aberto.pago && typeof aberto.valor_pix === 'number' && (
              <p className="rounded-2xl border-2 border-perigo p-3 font-semibold">
                Este cliente pagou {formatarPreco(aberto.valor_pix)} pelo Pix. A devolução é feita por fora do app.
              </p>
            )}
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoCancelamento(false)}>
                Manter atendimento
              </Botao>
              <Botao
                variante="perigo"
                larguraTotal
                carregando={salvando}
                aoClicar={cancelar}
              >
                {cancelarProximos && aberto.serie_id ? 'Sim, cancelar este e os próximos' : 'Sim, cancelar'}
              </Botao>
            </div>
          </>
        )}
      </Dialogo>
    </>
  )
}

export default PainelDoAtendimento
