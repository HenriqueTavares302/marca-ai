import { useCallback, useEffect, useState } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import {
  CalendarClock,
  CalendarPlus,
  CircleX,
  Clock,
  Info,
  ListX,
  MessageCircle,
  QrCode,
  RotateCcw,
  Star,
  Trash2,
} from 'lucide-react'
import AcoesDoAgendamento from '../../components/AcoesDoAgendamento.jsx'
import AlbumDoCorte from '../../components/AlbumDoCorte.jsx'
import Aviso from '../../components/Aviso.jsx'
import AvisoDaVolta from '../../components/AvisoDaVolta.jsx'
import BlocoDoPix from '../../components/BlocoDoPix.jsx'
import Botao from '../../components/Botao.jsx'
import BotaoDasFotos from '../../components/BotaoDasFotos.jsx'
import Card from '../../components/Card.jsx'
import CartaoDaConta from '../../components/CartaoDaConta.jsx'
import ChipDeStatus from '../../components/ChipDeStatus.jsx'
import ChipDoPix from '../../components/ChipDoPix.jsx'
import RetratoDoProfissional from '../../components/RetratoDoProfissional.jsx'
import ConviteParaInstalar from '../../components/ConviteParaInstalar.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import { EstrelasDaNota } from '../../components/Estrelas.jsx'
import FormularioDeAvaliacao from '../../components/FormularioDeAvaliacao.jsx'
import HorarioQueFalta from '../../components/HorarioQueFalta.jsx'
import LembreteDoHorario from '../../components/LembreteDoHorario.jsx'
import MinhasEsperas from '../../components/MinhasEsperas.jsx'
import PainelInferior from '../../components/PainelInferior.jsx'
import {
  avaliarAtendimento,
  buscarSalao,
  cancelarAgendamento,
  listarFotosDoMeuAtendimento,
  listarMeusAgendamentos,
  listarMeusAtendimentosComFoto,
  listarMinhasAvaliacoes,
  listarProfissionaisComServicos,
} from '../../data/consultas.js'
import { apagarConta, codigosProntos, contaAberta, esquecerNaConta, sairDaConta } from '../../data/supabase/contaDoCliente.js'
import { codigoDoProblema, mensagemDoErro } from '../../data/supabase/erros.js'
import { mensagemDaExclusao } from '../../utils/contaDoCliente.js'
import { detalheDoPix, textoDoPixAConfirmar, txidDoAgendamento } from '../../utils/pix.js'
import {
  dispensarAvisoDosHorariosDeTeste,
  esquecerMeusCodigos,
  temAvisoDosHorariosDeTeste,
} from '../../data/supabase/meusCodigos.js'
import {
  encerrarRemarcacao,
  iniciarRemarcacao,
  preencherEscolhaComAgendamento,
  profissionaisQueFazemTudo,
  textoDoLimiteParaAlterar,
  textoForaDoPrazo,
} from '../../utils/agendamento.js'
import { formatarDataLonga, formatarDuracao, formatarPreco, linkDoWhatsapp } from '../../utils/formatos.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo } from '../../utils/fuso.js'
import { textoDoMarcadoEm } from '../../utils/marcadoEm.js'
import { mensagemParaOSalao } from '../../utils/mensagens.js'
import { mensagemDoErroDaAvaliacao, nomeDaNota, podeSerAvaliado } from '../../utils/avaliacao.js'
import { caminho } from '../../lib/salao.js'
import { profissionalLogado } from '../../utils/sessao.js'


function nomesDosServicos(agendamento) {
  return agendamento.servicos
    .map((item) => (item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome))
    .join(' + ')
}

function diasEntre(dataA, dataB) {
  const [anoA, mesA, diaA] = dataA.split('-').map(Number)
  const [anoB, mesB, diaB] = dataB.split('-').map(Number)
  return Math.round((Date.UTC(anoB, mesB - 1, diaB) - Date.UTC(anoA, mesA - 1, diaA)) / 86400000)
}

function quantoFalta(agendamento) {
  const inicio = partesEmSaoPaulo(agendamento.inicio)
  const dias = diasEntre(hojeEmSaoPaulo(), inicio.data)
  if (dias === 0) return 'Hoje às ' + inicio.hora
  if (dias === 1) return 'Amanhã às ' + inicio.hora
  return 'Em ' + dias + ' dias'
}

function textoDoQuando(agendamento) {
  const inicio = partesEmSaoPaulo(agendamento.inicio)
  const fim = partesEmSaoPaulo(agendamento.fim)
  return { dia: formatarDataLonga(inicio.data), horas: inicio.hora + ' às ' + fim.hora }
}

function temPixParaPagar(agendamento) {
  return Boolean(agendamento.pix) && typeof agendamento.valor_pix === 'number'
}

function VerPix({ agendamento }) {
  const [aberto, setAberto] = useState(false)
  if (!temPixParaPagar(agendamento)) return null

  return (
    <>
      <Botao larguraTotal aoClicar={() => setAberto(true)}>
        <QrCode className="size-5" aria-hidden="true" />
        Ver Pix
      </Botao>
      <Dialogo aberto={aberto} titulo="Pix do agendamento" aoFechar={() => setAberto(false)}>
        {aberto && (
          <>
            <BlocoDoPix
              titulo={null}
              pix={agendamento.pix}
              valor={agendamento.valor_pix}
              detalhe={detalheDoPix(agendamento.valor_pix, agendamento.valor_total)}
              txid={txidDoAgendamento(agendamento.id)}
            />
            <Botao variante="secundario" larguraTotal aoClicar={() => setAberto(false)}>
              Fechar
            </Botao>
          </>
        )}
      </Dialogo>
    </>
  )
}


function PixAConfirmar({ agendamento }) {
  if (agendamento.forma_pagamento !== 'pix' || agendamento.pago || agendamento.status === 'cancelado') return null
  return <p className="text-texto-suave">{textoDoPixAConfirmar}</p>
}

function AgendamentoFuturo({ agendamento, salao, destaque, podeAlterar, aoCancelar, aoRemarcar }) {
  const quando = textoDoQuando(agendamento)
  const marcadoEm = textoDoMarcadoEm(agendamento.criado_em)
  const servicos = nomesDosServicos(agendamento)
  const evento = {
    id: agendamento.id,
    titulo: servicos + ' · ' + salao.nome,
    descricao: 'Com ' + agendamento.profissional.nome + '.',
    local: salao.endereco,
    inicio: agendamento.inicio,
    fim: agendamento.fim,
  }
  const mensagem = mensagemParaOSalao(salao, quando.dia, partesEmSaoPaulo(agendamento.inicio).hora, servicos)
  const limiteParaAlterar = textoDoLimiteParaAlterar(agendamento.inicio, salao.cancelamento_minimo_minutos)

  return (
    <Card>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className={`flex items-center gap-2 font-semibold text-principal ${destaque ? 'text-lg' : ''}`}>
          <CalendarClock className="size-5" aria-hidden="true" />
          {quantoFalta(agendamento)}
        </p>
        <ChipDeStatus valor={agendamento.status} />
      </div>
      {agendamento.forma_pagamento === 'pix' && (
        <div className="flex flex-wrap items-center gap-2">
          <ChipDoPix agendamento={agendamento} />
        </div>
      )}
      <PixAConfirmar agendamento={agendamento} />

      <p className={destaque ? 'text-xl font-semibold' : 'font-semibold'}>{servicos}</p>
      <p className="flex items-center gap-3">
        <RetratoDoProfissional nome={agendamento.profissional.nome} fotoUrl={agendamento.profissional.foto_url} />
        <span>Com {agendamento.profissional.nome}</span>
      </p>
      <p>
        <span className="block font-semibold">{quando.dia}</span>
        <span className="block">
          {quando.horas} · {formatarDuracao(agendamento.servicos.reduce((total, item) => total + item.duracao_min, 0))}
        </span>
        {marcadoEm && <span className="mt-1 block text-texto-suave">{marcadoEm}</span>}
      </p>
      {agendamento.valor_a_combinar ? (
        <p>
          Valor: <span className="font-semibold">a combinar</span>
        </p>
      ) : (
        typeof agendamento.valor_combinado === 'number' && (
          <p>
            Valor: <span className="font-semibold">{formatarPreco(agendamento.valor_combinado)}</span>
          </p>
        )
      )}

      <VerPix agendamento={agendamento} />

      {podeAlterar ? (
        <>
          {limiteParaAlterar && (
            <p className="mt-2 flex items-start gap-2">
              <Clock className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
              {limiteParaAlterar}
            </p>
          )}
          <div className="grid grid-cols-2 gap-2">
            <Botao variante="secundario" aoClicar={aoRemarcar}>
              <RotateCcw className="size-5" aria-hidden="true" />
              Remarcar
            </Botao>
            <Botao variante="secundario" aoClicar={aoCancelar}>
              <CircleX className="size-5" aria-hidden="true" />
              Cancelar
            </Botao>
          </div>
        </>
      ) : (
        <>
          <p className="mt-2 flex items-start gap-2 rounded-2xl border-2 border-borda p-3">
            <Clock className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
            {textoForaDoPrazo(salao.cancelamento_minimo_minutos)}
          </p>
          {salao.whatsapp && (
            <Botao variante="secundario" larguraTotal linkExterno={linkDoWhatsapp(salao.whatsapp)}>
              <MessageCircle className="size-5" aria-hidden="true" />
              Chamar no WhatsApp
            </Botao>
          )}
        </>
      )}

      <LembreteDoHorario agendamentoId={agendamento.id} />

      <AcoesDoAgendamento
        evento={evento}
        nomeDoArquivo={'agendamento-' + partesEmSaoPaulo(agendamento.inicio).data + '.ics'}
        salao={salao}
        mensagem={mensagem}
        mostrarWhatsapp={podeAlterar}
      />
    </Card>
  )
}

function AvisoDosHorariosDeTeste({ salao, aoFechar }) {
  return (
    <Card>
      <p className="flex items-start gap-2 font-semibold">
        <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
        Os horários marcados antes neste aparelho eram de teste e foram apagados.
      </p>
      <p className="text-texto-suave">Se você marcou algo, confirme com o salão pelo WhatsApp.</p>
      {salao.whatsapp && (
        <Botao
          variante="secundario"
          larguraTotal
          linkExterno={linkDoWhatsapp(salao.whatsapp, 'Olá! Marquei um horário pelo app antes e queria confirmar se está marcado.')}
        >
          <MessageCircle className="size-5" aria-hidden="true" />
          Falar com o salão
        </Botao>
      )}
      <Botao variante="secundario" larguraTotal aoClicar={aoFechar}>
        Entendi
      </Botao>
    </Card>
  )
}

const mensagensDoCancelamento = {
  nao_encontrado: 'Não encontramos esse agendamento. Ele pode ter sido cancelado pelo salão.',
}

function mensagemDoCancelamento(codigo, prazo) {
  if (codigo === 'fora_do_prazo') return textoForaDoPrazo(prazo)
  if (mensagensDoCancelamento[codigo]) return mensagensDoCancelamento[codigo]
  if (['sem_internet', 'servidor_indisponivel', 'muitas_tentativas'].includes(codigo)) return mensagemDoErro(codigo)
  return 'Não conseguimos cancelar. Tente de novo.'
}

function AvaliacaoDoPassado({ avaliacao, podeAvaliar, aoAvaliar }) {
  if (avaliacao) {
    return (
      <div className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
        <p className="font-semibold">Sua avaliação</p>
        <p className="flex flex-wrap items-center gap-2">
          <EstrelasDaNota nota={avaliacao.nota} />
          <span>{nomeDaNota(avaliacao.nota)}</span>
        </p>
        {avaliacao.comentario && <p className="text-texto-suave">"{avaliacao.comentario}"</p>}
        {podeAvaliar && (
          <Botao variante="secundario" larguraTotal aoClicar={aoAvaliar}>
            Mudar avaliação
          </Botao>
        )}
      </div>
    )
  }
  if (!podeAvaliar) return null
  return (
    <Botao larguraTotal aoClicar={aoAvaliar}>
      <Star className="size-5" aria-hidden="true" />
      Como foi? Avaliar
    </Botao>
  )
}

function AgendamentoPassado({ agendamento, avaliacao, fotos, podeAvaliar, aoAvaliar, aoVerFotos, aoAgendarDeNovo, aoRemover }) {
  const quando = textoDoQuando(agendamento)
  return (
    <Card>
      <div className="flex flex-wrap items-start justify-between gap-2">
        <p className="font-semibold">{nomesDosServicos(agendamento)}</p>
        <div className="flex flex-wrap items-center gap-2">
          <ChipDeStatus valor={agendamento.status} />
          <ChipDoPix agendamento={agendamento} />
        </div>
      </div>
      <PixAConfirmar agendamento={agendamento} />
      <p className="text-texto-suave">
        {quando.dia} · {quando.horas} · com {agendamento.profissional.nome}
      </p>
      <VerPix agendamento={agendamento} />
      {fotos && (
        <BotaoDasFotos texto="Ver fotos do corte" total={fotos.total} urlMiniatura={fotos.urlMiniatura} aoAbrir={aoVerFotos} />
      )}
      <AvaliacaoDoPassado avaliacao={avaliacao} podeAvaliar={podeAvaliar} aoAvaliar={aoAvaliar} />
      <Botao variante="secundario" larguraTotal aoClicar={aoAgendarDeNovo}>
        <RotateCcw className="size-5" aria-hidden="true" />
        Agendar de novo
      </Botao>
      <Botao variante="secundario" larguraTotal aoClicar={aoRemover}>
        <ListX className="size-5" aria-hidden="true" />
        Remover da lista
      </Botao>
    </Card>
  )
}

function textoDoPixNaRemocao(tudo, comPix) {
  if (!tudo) return 'Este horário ainda está com o Pix a confirmar. Depois de remover, você não vê mais o QR Code dele aqui.'
  if (comPix === 1) return 'Um dos horários ainda está com o Pix a confirmar. Depois de limpar, você não vê mais o QR Code dele aqui.'
  return comPix + ' horários ainda estão com o Pix a confirmar. Depois de limpar, você não vê mais o QR Code deles aqui.'
}

function ConfirmacaoDaRemocao({ removendo, comConta, removendoAgora, aoVoltar, aoConfirmar }) {
  const { itens, tudo } = removendo
  const comPix = itens.filter(temPixParaPagar).length
  const primeiro = itens[0]

  return (
    <>
      {tudo ? (
        <p>
          {itens.length === 1
            ? 'O horário cancelado ou que já passou sai desta lista.'
            : 'Os ' + itens.length + ' horários cancelados ou que já passaram saem desta lista.'}{' '}
          Os próximos horários continuam aqui.
        </p>
      ) : (
        <p>
          {nomesDosServicos(primeiro)}, {textoDoQuando(primeiro).dia.toLowerCase()}, {textoDoQuando(primeiro).horas}.
        </p>
      )}
      <p className="text-texto-suave">
        {comConta ? 'Sai deste aparelho e da sua conta' : 'Sai só deste aparelho'} e não dá para trazer de volta. O salão
        continua com o registro.
      </p>
      {comPix > 0 && (
        <p className="flex items-start gap-2 rounded-2xl border-2 border-perigo p-3">
          <QrCode className="mt-0.5 size-5 shrink-0 text-perigo" aria-hidden="true" />
          {textoDoPixNaRemocao(tudo, comPix)}
        </p>
      )}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao variante="perigo" larguraTotal carregando={removendoAgora} aoClicar={aoConfirmar}>
          {!removendoAgora && <ListX className="size-5" aria-hidden="true" />}
          {tudo ? 'Limpar histórico' : 'Remover da lista'}
        </Botao>
      </div>
    </>
  )
}

function MeusAgendamentos() {
  const navegar = useNavigate()
  const location = useLocation()
  const avisoDaVolta = location.state && location.state.aviso ? location.state.aviso : ''
  const [dados, setDados] = useState(null)
  const [erro, setErro] = useState(null)
  const [avisoDeTeste, setAvisoDeTeste] = useState(temAvisoDosHorariosDeTeste)
  const [paraCancelar, setParaCancelar] = useState(null)
  const [cancelando, setCancelando] = useState(false)
  const [removendo, setRemovendo] = useState(null)
  const [aviso, setAviso] = useState(null)
  const [versao, setVersao] = useState(0)
  const [avaliando, setAvaliando] = useState(null)
  const [comFoto, setComFoto] = useState([])
  const [vendoFotos, setVendoFotos] = useState(null)
  const [enviandoAvaliacao, setEnviandoAvaliacao] = useState(false)
  const [erroDaAvaliacao, setErroDaAvaliacao] = useState('')
  const [removendoAgora, setRemovendoAgora] = useState(false)
  const [saindo, setSaindo] = useState(false)
  const [apagandoConta, setApagandoConta] = useState(false)
  const [confirmarExclusao, setConfirmarExclusao] = useState(false)

  useEffect(() => {
    encerrarRemarcacao()
  }, [])

  useEffect(() => {
    async function carregar() {
      try {
        const sincronia = await codigosProntos()
        const [lista, salao, profissionais, avaliacoes, conta] = await Promise.all([
          listarMeusAgendamentos(),
          buscarSalao(),
          listarProfissionaisComServicos(),
          listarMinhasAvaliacoes().catch(() => []),
          contaAberta(),
        ])
        setDados({ lista, salao, profissionais, avaliacoes, conta, contaFalhou: Boolean(conta && sincronia.erro), agora: Date.now() })
        setErro(null)
      } catch (problema) {
        setErro(codigoDoProblema(problema))
      }
    }
    carregar()
  }, [versao])

  useEffect(() => {
    let ativo = true
    listarMeusAtendimentosComFoto()
      .then((lista) => {
        if (ativo) setComFoto(lista)
      })
      .catch(() => {
        if (ativo) setComFoto([])
      })
    return () => {
      ativo = false
    }
  }, [versao])

  const idDasFotos = vendoFotos ? vendoFotos.id : null
  const carregarFotos = useCallback(() => listarFotosDoMeuAtendimento(idDasFotos), [idDasFotos])

  function abrirAvaliacao(agendamento) {
    setErroDaAvaliacao('')
    setAvaliando(agendamento)
  }

  async function enviarAvaliacao(nota, comentario) {
    setEnviandoAvaliacao(true)
    const resultado = await avaliarAtendimento(avaliando.id, nota, comentario)
    setEnviandoAvaliacao(false)
    if (resultado.erro) {
      setErroDaAvaliacao(mensagemDoErroDaAvaliacao(resultado.erro))
      return
    }
    setDados((atual) => ({
      ...atual,
      avaliacoes: [...atual.avaliacoes.filter((item) => item.agendamento_id !== avaliando.id), resultado.avaliacao],
    }))
    setAvaliando(null)
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Obrigado! Sua avaliação foi enviada.' })
  }

  async function confirmarCancelamento() {
    setCancelando(true)
    const resultado = await cancelarAgendamento(paraCancelar.id)
    setCancelando(false)
    setParaCancelar(null)
    if (resultado.erro) {
      setAviso({
        id: Date.now(),
        tipo: 'erro',
        mensagem: mensagemDoCancelamento(resultado.erro, dados.salao.cancelamento_minimo_minutos),
        link:
          resultado.erro === 'fora_do_prazo' && dados.salao.whatsapp
            ? { texto: 'Chamar no WhatsApp', endereco: linkDoWhatsapp(dados.salao.whatsapp) }
            : undefined,
      })
    } else {
      setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Horário cancelado.' })
    }
    setVersao(versao + 1)
  }

  async function confirmarRemocao() {
    const ids = removendo.itens.map((agendamento) => agendamento.id)
    const tudo = removendo.tudo
    setRemovendoAgora(true)
    const tirouDaConta = await esquecerNaConta(ids)
    setRemovendoAgora(false)
    setRemovendo(null)
    if (!tirouDaConta) {
      setAviso({
        id: Date.now(),
        tipo: 'erro',
        mensagem: 'Não conseguimos tirar da sua conta. Confira a internet e tente de novo.',
      })
      return
    }
    if (!esquecerMeusCodigos(ids)) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Não conseguimos remover. Tente de novo.' })
      return
    }
    setDados({ ...dados, lista: dados.lista.filter((agendamento) => !ids.includes(agendamento.id)) })
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: tudo ? 'Histórico limpo.' : 'Removido da lista.' })
  }

  async function sairDaMinhaConta() {
    setSaindo(true)
    await sairDaConta()
    setSaindo(false)
    setDados(null)
    setVersao(versao + 1)
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Você saiu da sua conta. Ficam aqui só os horários deste aparelho.' })
  }

  async function apagarMinhaConta() {
    setApagandoConta(true)
    const resultado = await apagarConta()
    setApagandoConta(false)
    setConfirmarExclusao(false)
    if (resultado.erro) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: mensagemDaExclusao(resultado.erro) })
      return
    }
    setDados(null)
    setVersao(versao + 1)
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Sua conta foi apagada. Os horários deste aparelho continuam aqui.' })
  }

  function remarcar(agendamento) {
    preencherEscolhaComAgendamento(agendamento, agendamento.profissional_id)
    iniciarRemarcacao(agendamento)
    navegar(caminho('/agendar/horario'))
  }

  function agendarDeNovo(agendamento) {
    const itensValidos = agendamento.servicos.filter(
      (item) => item.servico && item.servico.ativo && (item.variacao_id === null || item.variacao),
    )
    const comServicosValidos = { ...agendamento, servicos: itensValidos }
    const possiveis = profissionaisQueFazemTudo(
      dados.profissionais,
      itensValidos.map((item) => ({ servico: item.servico })),
    )
    const mesmoProfissional = possiveis.some((profissional) => profissional.id === agendamento.profissional_id)
    preencherEscolhaComAgendamento(comServicosValidos, mesmoProfissional ? agendamento.profissional_id : null)
    navegar(caminho('/servicos'))
  }

  function fecharAvisoDeTeste() {
    dispensarAvisoDosHorariosDeTeste()
    setAvisoDeTeste(false)
  }

  if (erro) {
    return (
      <ErroAoCarregar
        codigo={erro}
        aoTentarDeNovo={() => {
          setErro(null)
          setDados(null)
          setVersao(versao + 1)
        }}
      />
    )
  }

  if (!dados) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando seus horários
        </p>
        <Esqueleto classes="h-64 w-full" />
        <Esqueleto classes="h-32 w-full" />
      </>
    )
  }

  const { lista, salao, agora, avaliacoes, conta, contaFalhou } = dados
  const futuros = lista.filter(
    (agendamento) => agendamento.status === 'agendado' && new Date(agendamento.fim).getTime() > agora,
  )
  const historico = lista.filter((agendamento) => !futuros.includes(agendamento)).reverse()
  const [proximo, ...outrosFuturos] = futuros
  const avisosDoTopo = (
    <>
      <AvisoDaVolta texto={avisoDaVolta} />
      {avisoDeTeste && <AvisoDosHorariosDeTeste salao={salao} aoFechar={fecharAvisoDeTeste} />}
      <ConviteParaInstalar semConta={!conta && profissionalLogado() === null} />
      {contaFalhou && (
        <Card>
          <p role="alert" className="flex items-start gap-2 font-semibold">
            <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
            Não conseguimos trazer os horários da sua conta agora. Mostramos só os deste aparelho.
          </p>
          <Botao
            variante="secundario"
            larguraTotal
            aoClicar={() => {
              setDados(null)
              setVersao(versao + 1)
            }}
          >
            <RotateCcw className="size-5" aria-hidden="true" />
            Tentar de novo
          </Botao>
        </Card>
      )}
    </>
  )
  const partesDaConta = (
    <>
      <CartaoDaConta conta={conta} saindo={saindo} aoSair={sairDaMinhaConta} />
      {conta && (
        <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmarExclusao(true)}>
          <Trash2 className="size-5" aria-hidden="true" />
          Apagar minha conta
        </Botao>
      )}
      <Dialogo aberto={confirmarExclusao} titulo="Apagar sua conta?" aoFechar={() => setConfirmarExclusao(false)}>
        {confirmarExclusao && conta && (
          <>
            <p>
              O login com o e-mail <span className="font-semibold break-all">{conta.email}</span> é apagado, e os horários
              deixam de aparecer em outros aparelhos.
            </p>
            <p className="text-texto-suave">
              Os horários marcados neste aparelho continuam aqui, e o salão continua com o registro dos agendamentos.
            </p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmarExclusao(false)}>
                Voltar
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={apagandoConta} aoClicar={apagarMinhaConta}>
                Apagar minha conta
              </Botao>
            </div>
          </>
        )}
      </Dialogo>
    </>
  )

  if (lista.length === 0) {
    return (
      <>
        {avisosDoTopo}
        <Card>
          <p className="font-semibold">
            {conta
              ? 'Você ainda não tem horários marcados neste aparelho nem na sua conta.'
              : 'Você ainda não tem horários marcados neste aparelho.'}
          </p>
          <p className="text-texto-suave">Quando você agendar por aqui, seus horários aparecem nesta tela.</p>
          <Botao para={caminho('/servicos')} larguraTotal grande>
            <CalendarPlus className="size-6" aria-hidden="true" />
            Agendar horário
          </Botao>
        </Card>
        <HorarioQueFalta comConta={Boolean(conta)} />
        <MinhasEsperas aoAvisar={setAviso} />
        {partesDaConta}
        <Aviso aviso={aviso} definirAviso={setAviso} />
      </>
    )
  }

  function cartaoFuturo(agendamento, destaque) {
    return (
      <AgendamentoFuturo
        agendamento={agendamento}
        salao={salao}
        destaque={destaque}
        podeAlterar={agendamento.pode_alterar === true}
        aoCancelar={() => setParaCancelar(agendamento)}
        aoRemarcar={() => remarcar(agendamento)}
      />
    )
  }

  return (
    <>
      {avisosDoTopo}
      <p className="text-texto-suave">
        {conta ? 'Mostramos os horários marcados neste aparelho e os da sua conta.' : 'Mostramos os horários marcados neste aparelho.'}
      </p>

      <section className="flex flex-col gap-3">
        <h2 className="text-2xl font-semibold">Próximo horário</h2>
        {proximo ? (
          cartaoFuturo(proximo, true)
        ) : (
          <Card>
            <p>Nenhum horário marcado daqui para frente.</p>
            <Botao para={caminho('/servicos')} larguraTotal>
              Agendar horário
            </Botao>
          </Card>
        )}
      </section>

      {outrosFuturos.length > 0 && (
        <section className="flex flex-col gap-3">
          <h2 className="text-2xl font-semibold">Depois</h2>
          <ul className="flex flex-col gap-3">
            {outrosFuturos.map((agendamento) => (
              <li key={agendamento.id}>{cartaoFuturo(agendamento, false)}</li>
            ))}
          </ul>
        </section>
      )}

      <MinhasEsperas aoAvisar={setAviso} />

      {historico.length > 0 && (
        <section className="flex flex-col gap-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-2xl font-semibold">Histórico</h2>
            <Botao variante="secundario" aoClicar={() => setRemovendo({ itens: historico, tudo: true })}>
              <ListX className="size-5" aria-hidden="true" />
              Limpar histórico
            </Botao>
          </div>
          <ul className="flex flex-col gap-3">
            {historico.map((agendamento) => (
              <li key={agendamento.id}>
                <AgendamentoPassado
                  agendamento={agendamento}
                  avaliacao={avaliacoes.find((item) => item.agendamento_id === agendamento.id) || null}
                  fotos={comFoto.find((item) => item.agendamento_id === agendamento.id) || null}
                  podeAvaliar={podeSerAvaliado(agendamento, agora)}
                  aoAvaliar={() => abrirAvaliacao(agendamento)}
                  aoVerFotos={() => setVendoFotos(agendamento)}
                  aoAgendarDeNovo={() => agendarDeNovo(agendamento)}
                  aoRemover={() => setRemovendo({ itens: [agendamento], tudo: false })}
                />
              </li>
            ))}
          </ul>
        </section>
      )}

      <HorarioQueFalta comConta={Boolean(conta)} recolhido />

      {partesDaConta}

      <AlbumDoCorte
        aberto={Boolean(vendoFotos)}
        subtitulo={vendoFotos ? nomesDosServicos(vendoFotos) + ' · ' + textoDoQuando(vendoFotos).dia : ''}
        carregar={carregarFotos}
        aoFechar={() => setVendoFotos(null)}
      />

      <PainelInferior
        aberto={Boolean(avaliando)}
        titulo="Como foi?"
        subtitulo={avaliando ? nomesDosServicos(avaliando) + ' · ' + textoDoQuando(avaliando).dia : ''}
        aoFechar={() => setAvaliando(null)}
      >
        {avaliando && (
          <FormularioDeAvaliacao
            key={avaliando.id}
            inicial={avaliacoes.find((item) => item.agendamento_id === avaliando.id) || null}
            enviando={enviandoAvaliacao}
            erro={erroDaAvaliacao}
            aoEnviar={enviarAvaliacao}
          />
        )}
      </PainelInferior>

      <Dialogo aberto={Boolean(paraCancelar)} titulo="Cancelar este horário?" aoFechar={() => setParaCancelar(null)}>
        {paraCancelar && (
          <>
            <p>
              {nomesDosServicos(paraCancelar)}, {textoDoQuando(paraCancelar).dia.toLowerCase()},{' '}
              {textoDoQuando(paraCancelar).horas}.
            </p>
            <p className="text-texto-suave">O horário fica livre para outra pessoa.</p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setParaCancelar(null)}>
                Manter horário
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={cancelando} aoClicar={confirmarCancelamento}>
                Sim, cancelar
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Dialogo
        aberto={Boolean(removendo)}
        titulo={removendo && removendo.tudo ? 'Limpar histórico?' : 'Remover da lista?'}
        aoFechar={() => setRemovendo(null)}
      >
        {removendo && (
          <ConfirmacaoDaRemocao
            removendo={removendo}
            comConta={Boolean(conta)}
            removendoAgora={removendoAgora}
            aoVoltar={() => setRemovendo(null)}
            aoConfirmar={confirmarRemocao}
          />
        )}
      </Dialogo>

      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default MeusAgendamentos
