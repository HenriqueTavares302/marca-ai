import { useEffect, useRef, useState } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import { ArrowRight, CalendarDays, Clock, Hourglass, Info, MessageCircle, RotateCcw, Timer, UserRound, Users } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CalendarioDoMes from '../../components/CalendarioDoMes.jsx'
import Card from '../../components/Card.jsx'
import DiaDaFaixa from '../../components/DiaDaFaixa.jsx'
import EntrarNaListaDeEspera from '../../components/EntrarNaListaDeEspera.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import FileiraRolavel from '../../components/FileiraRolavel.jsx'
import GradeDeHorarios from '../../components/GradeDeHorarios.jsx'
import IndicadorDePassos from '../../components/IndicadorDePassos.jsx'
import ResumoDosServicos from '../../components/ResumoDosServicos.jsx'
import RodapeFixo from '../../components/RodapeFixo.jsx'
import SemServicosEscolhidos from '../../components/SemServicosEscolhidos.jsx'
import {
  buscarSalao,
  listarDatasAbertas,
  listarDiasEncerrados,
  listarDiasFechados,
  listarDiasLotados,
  listarHorariosEAvisos,
  listarHorariosLivres,
  listarProfissionaisComServicos,
  listarServicosComVariacoes,
  listarSituacaoDosDias,
} from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { limparCacheDaVitrine } from '../../data/supabase/vitrine.js'
import {
  carregarEscolha,
  carregarHorario,
  carregarRemarcacao,
  carregarProfissional,
  faixaDosProfissionais,
  itensParaOBanco,
  profissionaisQueFazemTudo,
  resumirEscolha,
  salvarHorario,
  salvarProfissional,
  textoDaFaixa,
  textoDoValorTotal,
} from '../../utils/agendamento.js'
import { textoDaAntecedencia, textoDaDuracao, textoDaPausa, textoDoDiaOcupado, textoDoEncaixe } from '../../utils/avisosDosHorarios.js'
import { diasDaFaixa, limiteDoCliente, quantidadeDeDiasDaFaixa } from '../../utils/calendarioDoMes.js'
import {
  mensagemDoDiaFechado,
  mensagemDoProfissionalAusente,
  textoDoDiaCheio,
  textoEmbaixoDaGrade,
} from '../../utils/diaFechado.js'
import { formatarDataCurta, formatarDataLonga, linkDoWhatsapp } from '../../utils/formatos.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo, somarDias } from '../../utils/fuso.js'
import { destinoDoErro } from '../../utils/errosDoAgendamento.js'
import { formatarMinutos } from '../../utils/horariosLivres.js'
import { mostrarHorarioEscolhido, rolarFaixaParaODia } from '../../utils/rolagem.js'
import { caminho } from '../../lib/salao.js'

async function carregarFaixa(inicio, limite, profissionalId, servicoIds, itens, ignorarAgendamentoId) {
  const dias = diasDaFaixa(inicio, limite)
  const [diasAbertos, lotados, encerrados, fechados] = await Promise.all([
    listarDatasAbertas(profissionalId, servicoIds, dias, itens, ignorarAgendamentoId),
    listarDiasLotados(profissionalId, itens, dias, ignorarAgendamentoId),
    listarDiasEncerrados(profissionalId, itens, dias, ignorarAgendamentoId),
    listarDiasFechados(profissionalId, itens, dias, ignorarAgendamentoId),
  ])
  return { dias, diasAbertos, lotados, encerrados, fechados }
}

async function buscarDiaComVaga(dias, aPartirDe, dados) {
  for (let indice = aPartirDe; indice < dias.length; indice++) {
    const data = dias[indice]
    if (!dados.diasAbertos.includes(data) || dados.lotados.includes(data) || dados.encerrados.includes(data)) continue
    const livres = await listarHorariosLivres(
      data,
      dados.profissionalId,
      dados.duracao,
      dados.servicoIds,
      dados.ignorarAgendamentoId,
      false,
      dados.itens,
    )
    if (livres.length > 0) return data
  }
  return null
}

function mandarDeVolta(codigo, navegar) {
  const destino = destinoDoErro(codigo)
  if (!destino.para || destino.para === '/agendar/horario') return false
  if (destino.limparCardapio) limparCacheDaVitrine()
  navegar(caminho(destino.para), { state: { aviso: destino.aviso } })
  return true
}

function AvisoDeRemarcacao({ inicioAnterior }) {
  const anterior = partesEmSaoPaulo(inicioAnterior)
  return (
    <p className="flex items-start gap-2 rounded-2xl border-2 border-principal bg-superficie p-3">
      <RotateCcw className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
      <span>
        Remarcando o horário de <span className="font-semibold">{formatarDataCurta(anterior.data)} · {anterior.hora}</span>.
        Escolha o novo dia e horário.
      </span>
    </p>
  )
}

function AgendarHorario() {
  const [dados, setDados] = useState(null)
  const [dataSelecionada, setDataSelecionada] = useState(null)
  const [horarios, setHorarios] = useState(null)
  const [avisos, setAvisos] = useState(null)
  const [escolhido, setEscolhido] = useState(null)
  const [aviso, setAviso] = useState('')
  const [semVagaNaFaixa, setSemVagaNaFaixa] = useState(false)
  const [calendarioAberto, setCalendarioAberto] = useState(false)
  const [esperando, setEsperando] = useState(false)
  const [erro, setErro] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [erroDosHorarios, setErroDosHorarios] = useState(null)
  const [tentativaDosHorarios, setTentativaDosHorarios] = useState(0)
  const location = useLocation()
  const navegar = useNavigate()
  const avisoRecebido = useRef(location.state && location.state.aviso ? location.state.aviso : '')
  const dataDaEspera = useRef(location.state && typeof location.state.dataDaEspera === 'string' ? location.state.dataDaEspera : null)

  useEffect(() => {
    async function carregar() {
      try {
        await montar()
        setErro(null)
      } catch (problema) {
        const codigo = codigoDoProblema(problema)
        if (!mandarDeVolta(codigo, navegar)) setErro(codigo)
      }
    }

    async function montar() {
      const [servicos, profissionais, salao] = await Promise.all([listarServicosComVariacoes(), listarProfissionaisComServicos(), buscarSalao()])
      const resumo = resumirEscolha(carregarEscolha(), servicos)
      if (resumo.quantidade === 0) {
        setDados({ resumo })
        return
      }

      const possiveis = profissionaisQueFazemTudo(profissionais, resumo.itens)
      const idSalvo = carregarProfissional()
      const profissional = possiveis.find((item) => item.id === idSalvo) || null
      if (idSalvo !== null && !profissional) salvarProfissional(null)

      const hoje = hojeEmSaoPaulo()
      const limite = limiteDoCliente(hoje, salao.prazo_para_agendar_dias)
      const profissionalId = profissional ? profissional.id : null
      const servicoIds = resumo.itens.map((item) => item.servico.id)
      const itens = itensParaOBanco(resumo)
      const remarcacao = carregarRemarcacao()
      const ignorarAgendamentoId = remarcacao ? remarcacao.agendamentoId : null
      const salvo = carregarHorario()
      const salvoDepoisDaFaixa =
        salvo && salvo.data > somarDias(hoje, quantidadeDeDiasDaFaixa - 1) && salvo.data <= limite
      const pedida = dataDaEspera.current && dataDaEspera.current >= hoje && dataDaEspera.current <= limite ? dataDaEspera.current : null
      const pedidaDepoisDaFaixa = pedida && pedida > somarDias(hoje, quantidadeDeDiasDaFaixa - 1)
      const faixa = await carregarFaixa(
        pedidaDepoisDaFaixa ? pedida : salvoDepoisDaFaixa ? salvo.data : hoje,
        limite,
        profissionalId,
        servicoIds,
        itens,
        ignorarAgendamentoId,
      )
      const dias = faixa.dias
      const diasAbertos = faixa.diasAbertos
      const novosDados = {
        resumo,
        escolha: carregarEscolha(),
        servicos,
        hoje,
        limite,
        ...faixa,
        possiveis,
        profissionalId,
        servicoIds,
        itens,
        duracao: resumo.duracaoTotal,
        nomeDoProfissional: profissional ? profissional.nome : 'Sem preferência',
        nomes: Object.fromEntries(profissionais.map((item) => [item.id, item.nome])),
        remarcacao,
        ignorarAgendamentoId,
        listaDeEspera: salao.lista_de_espera !== false,
        whatsappDoSalao: salao.whatsapp || null,
      }

      let dataInicial = null
      if (salvo && possiveis.length > 0) {
        const livres = await listarHorariosLivres(
          salvo.data,
          profissionalId,
          resumo.duracaoTotal,
          servicoIds,
          ignorarAgendamentoId,
          false,
          itens,
        )
        const aindaLivre = dias.includes(salvo.data) && livres.find((horario) => horario.minutos === salvo.minutos)
        if (aindaLivre) {
          const atualizado = { data: salvo.data, minutos: salvo.minutos, profissionalId: aindaLivre.profissionalId }
          salvarHorario(atualizado)
          setEscolhido(atualizado)
          dataInicial = salvo.data
        } else {
          salvarHorario(null)
          setAviso(
            avisoRecebido.current ||
            'O horário escolhido antes (' +
              formatarDataCurta(salvo.data) +
              ' · ' +
              formatarMinutos(salvo.minutos) +
              ') não serve mais para os serviços ou o profissional escolhidos. Escolha outro.',
          )
        }
      }

      if (!dataInicial && pedida && dias.includes(pedida)) dataInicial = pedida
      if (!dataInicial && possiveis.length > 0) {
        dataInicial = await buscarDiaComVaga(dias, 0, novosDados)
      }
      if (!dataInicial) {
        dataInicial = dias.find((data) => diasAbertos.includes(data)) || dias[0]
      }

      setDados(novosDados)
      setDataSelecionada(dataInicial)
    }
    carregar()
  }, [tentativa, navegar])

  useEffect(() => {
    if (!dados || !dataSelecionada || !dados.possiveis || dados.possiveis.length === 0) return
    let atual = true
    async function carregarHorarios() {
      setHorarios(null)
      setAvisos(null)
      setErroDosHorarios(null)
      if (!dados.diasAbertos.includes(dataSelecionada)) {
        setHorarios([])
        return
      }
      try {
        const resposta = await listarHorariosEAvisos(dataSelecionada, dados.profissionalId, dados.itens, dados.ignorarAgendamentoId)
        if (atual) {
          setAvisos(resposta.avisos)
          setHorarios(resposta.horarios)
        }
      } catch (problema) {
        const codigo = codigoDoProblema(problema)
        if (atual && !mandarDeVolta(codigo, navegar)) setErroDosHorarios(codigo)
      }
    }
    carregarHorarios()
    rolarFaixaParaODia(dataSelecionada)
    return () => {
      atual = false
    }
  }, [dados, dataSelecionada, tentativaDosHorarios, navegar])

  useEffect(() => {
    if (!escolhido) return
    const espera = setTimeout(() => {
      mostrarHorarioEscolhido()
    }, 150)
    return () => clearTimeout(espera)
  }, [escolhido])

  function escolherHorario(horario) {
    const novo = { data: dataSelecionada, minutos: horario.minutos, profissionalId: horario.profissionalId }
    setEscolhido(novo)
    salvarHorario(novo)
  }

  async function escolherNoCalendario(data) {
    setCalendarioAberto(false)
    setSemVagaNaFaixa(false)
    if (dados.dias.includes(data)) {
      setDataSelecionada(data)
      return
    }
    try {
      const faixa = await carregarFaixa(
        data,
        dados.limite,
        dados.profissionalId,
        dados.servicoIds,
        dados.itens,
        dados.ignorarAgendamentoId,
      )
      setDados({ ...dados, ...faixa })
      setDataSelecionada(data)
    } catch (problema) {
      const codigo = codigoDoProblema(problema)
      if (!mandarDeVolta(codigo, navegar)) setErroDosHorarios(codigo)
    }
  }

  function verComQualquerProfissional() {
    salvarProfissional(null)
    salvarHorario(null)
    dataDaEspera.current = dataSelecionada
    setEscolhido(null)
    setDados(null)
    setTentativa(tentativa + 1)
  }

  async function verProximoDiaComVaga() {
    const indice = dados.dias.indexOf(dataSelecionada)
    let proximo = null
    try {
      proximo = await buscarDiaComVaga(dados.dias, indice + 1, dados)
    } catch (problema) {
      const codigo = codigoDoProblema(problema)
      if (!mandarDeVolta(codigo, navegar)) setErroDosHorarios(codigo)
      return
    }
    if (proximo) {
      setSemVagaNaFaixa(false)
      setDataSelecionada(proximo)
    } else {
      setSemVagaNaFaixa(true)
    }
  }

  if (erro) {
    return (
      <ErroAoCarregar
        codigo={erro}
        aoTentarDeNovo={() => {
          setErro(null)
          setTentativa(tentativa + 1)
        }}
      />
    )
  }

  if (!dados) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando horários
        </p>
        <Esqueleto classes="h-12 w-full" />
        <Esqueleto classes="h-20 w-full" />
        <Esqueleto classes="h-40 w-full" />
      </>
    )
  }

  if (dados.resumo.quantidade === 0) {
    return <SemServicosEscolhidos />
  }

  if (dados.possiveis.length === 0) {
    return (
      <>
        <IndicadorDePassos passo={2} />
        <Card>
          <p className="font-semibold">Nenhum profissional faz todos esses serviços juntos.</p>
          <p className="text-texto-suave">Volte e tire um dos serviços para ver os horários.</p>
        </Card>
        <RodapeFixo>
          <Botao para={caminho('/servicos')} larguraTotal grande>
            Alterar serviços
          </Botao>
        </RodapeFixo>
      </>
    )
  }

  const escolhidoNesteDia = escolhido && escolhido.data === dataSelecionada ? escolhido : null
  const faixa = faixaDosProfissionais(dados.escolha, dados.servicos, dados.possiveis)
  const idDoTotal = escolhido ? escolhido.profissionalId : dados.profissionalId
  const textoDoTotal = idDoTotal
    ? textoDoValorTotal(resumirEscolha(dados.escolha, dados.servicos, idDoTotal))
    : textoDaFaixa(faixa)
  const totalMudaComOProfissional = !dados.profissionalId && faixa.temValor && faixa.menor !== faixa.maior
  const comListaDeEspera = !dados.remarcacao && dados.listaDeEspera
  const diaFechado = !dados.diasAbertos.includes(dataSelecionada)
  const diaCheio = !diaFechado && !dados.encerrados.includes(dataSelecionada)
  const fechamento = (dados.fechados && dados.fechados[dataSelecionada]) || { motivo: 'outro', outrosAtendem: false }
  const outrosAtendem = diaFechado && fechamento.outrosAtendem && Boolean(dados.profissionalId) && !dados.remarcacao
  const comProfissionalEscolhido = Boolean(dados.profissionalId)
  const pausas = avisos && !diaFechado ? avisos.pausas : []
  const linhasDasPausas = pausas.map((pausa) => textoDaPausa(pausa, avisos.candidatos, comProfissionalEscolhido))
  const diaOcupadoComPausa = horarios !== null && horarios.length === 0 && diaCheio && pausas.length > 0
  const avisosDoDia = []
  if (avisos && !diaFechado && avisos.antecedencia) {
    avisosDoDia.push({ chave: 'antecedencia', icone: Clock, texto: textoDaAntecedencia(avisos.antecedencia) })
  }
  if (!diaOcupadoComPausa) {
    linhasDasPausas.forEach((texto, indice) => avisosDoDia.push({ chave: 'pausa-' + indice, icone: Info, texto }))
  }
  const duracaoNaTela = avisos && horarios !== null && horarios.length > 0 ? textoDaDuracao(avisos.duracao) : null
  if (duracaoNaTela) avisosDoDia.push({ chave: 'duracao', icone: Timer, texto: duracaoNaTela })
  const botaoDoWhatsapp = dados.whatsappDoSalao && (
    <Botao variante="secundario" larguraTotal linkExterno={linkDoWhatsapp(dados.whatsappDoSalao)}>
      <MessageCircle className="size-5" aria-hidden="true" />
      Chamar no WhatsApp
    </Botao>
  )

  return (
    <>
      {dados.remarcacao ? <AvisoDeRemarcacao inicioAnterior={dados.remarcacao.inicioAnterior} /> : <IndicadorDePassos passo={2} />}
      <ResumoDosServicos
        resumo={dados.resumo}
        nomeDoProfissional={dados.nomeDoProfissional}
        textoDoValor={dados.remarcacao ? undefined : textoDoTotal}
      />

      {aviso && (
        <p role="status" className="flex items-start gap-2 rounded-2xl border-2 border-principal bg-superficie p-3">
          <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          {aviso}
        </p>
      )}

      <section className="flex flex-col gap-3">
        <div className="flex items-center justify-between gap-2">
          <h2 className="text-2xl font-semibold">Escolha o dia</h2>
          <button
            type="button"
            onClick={() => setCalendarioAberto(true)}
            aria-haspopup="dialog"
            className="flex min-h-12 items-center gap-2 px-1 font-semibold text-principal underline underline-offset-4"
          >
            <CalendarDays className="size-5" aria-hidden="true" />
            Ver calendário
          </button>
        </div>
        <div className="-mx-4">
          <FileiraRolavel rotulo="Dias" quantidade={dados.dias.length}>
            {dados.dias.map((data) => (
              <DiaDaFaixa
                key={data}
                data={data}
                hoje={dados.hoje}
                aberto={dados.diasAbertos.includes(data)}
                lotado={dados.lotados.includes(data)}
                encerrado={dados.encerrados.includes(data)}
                fechadoTocavel
                lotadoTocavel
                listaDeEspera={comListaDeEspera}
                selecionado={data === dataSelecionada}
                aoEscolher={() => {
                  setSemVagaNaFaixa(false)
                  setDataSelecionada(data)
                }}
              />
            ))}
          </FileiraRolavel>
        </div>
      </section>

      <section className="flex flex-col gap-4" aria-live="polite">
        <h2 className="text-2xl font-semibold">{formatarDataLonga(dataSelecionada)}</h2>

        {erroDosHorarios && (
          <ErroAoCarregar
            codigo={erroDosHorarios}
            aoTentarDeNovo={() => setTentativaDosHorarios(tentativaDosHorarios + 1)}
          />
        )}

        {!erroDosHorarios && horarios === null && <Esqueleto classes="h-32 w-full" />}

        {horarios !== null && avisosDoDia.length > 0 && (
          <ul className="flex flex-col gap-2">
            {avisosDoDia.map((item) => (
              <li key={item.chave} className="flex items-start gap-2 rounded-2xl border-2 border-borda bg-superficie p-3">
                <item.icone className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
                {item.texto}
              </li>
            ))}
          </ul>
        )}

        {horarios !== null && horarios.length === 0 && (
          <Card>
            {diaFechado && outrosAtendem && (
              <>
                <p className="font-semibold">
                  {mensagemDoProfissionalAusente(fechamento.motivo, dataSelecionada, dados.nomeDoProfissional)}
                </p>
                <p className="text-texto-suave">Escolha outro profissional ou veja os horários com qualquer profissional.</p>
                <Botao larguraTotal aoClicar={verComQualquerProfissional}>
                  <Users className="size-5" aria-hidden="true" />
                  Ver com qualquer profissional
                </Botao>
                <Botao variante="secundario" larguraTotal para={caminho('/agendar')}>
                  <UserRound className="size-5" aria-hidden="true" />
                  Escolher outro profissional
                </Botao>
              </>
            )}
            {diaFechado && !outrosAtendem && (
              <p className="font-semibold">
                {mensagemDoDiaFechado(fechamento.motivo, dataSelecionada, dados.profissionalId ? dados.nomeDoProfissional : null)}
              </p>
            )}
            {diaCheio && pausas.length === 0 && <p className="font-semibold">{textoDoDiaCheio}</p>}
            {diaCheio && pausas.length === 1 && (
              <p className="font-semibold">{textoDoDiaOcupado(pausas, avisos.candidatos, comProfissionalEscolhido)}</p>
            )}
            {diaCheio && pausas.length > 1 && (
              <>
                <p className="font-semibold">Os horários deste dia estão ocupados.</p>
                <ul className="flex flex-col gap-2">
                  {linhasDasPausas.map((texto) => (
                    <li key={texto} className="flex items-start gap-2">
                      <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
                      {texto}
                    </li>
                  ))}
                </ul>
                <p className="font-semibold">{textoDoEncaixe}</p>
              </>
            )}
            {!diaFechado && !diaCheio && <p className="font-semibold">Sem horários livres neste dia.</p>}
            {(diaFechado || diaCheio) && botaoDoWhatsapp}
            {diaCheio && comListaDeEspera && (
              <>
                <p className="text-texto-suave">Ou entre na lista de espera e avisamos se abrir um horário.</p>
                <Botao larguraTotal aoClicar={() => setEsperando(true)}>
                  <Hourglass className="size-5" aria-hidden="true" />
                  Entrar na lista de espera
                </Botao>
              </>
            )}
            {semVagaNaFaixa ? (
              <>
                <p className="text-texto-suave">
                  Não encontramos vagas até {formatarDataCurta(dados.dias[dados.dias.length - 1])}. Veja outros dias no
                  calendário ou fale com o salão pelo WhatsApp.
                </p>
                <Botao variante="secundario" larguraTotal aoClicar={() => setCalendarioAberto(true)}>
                  <CalendarDays className="size-5" aria-hidden="true" />
                  Ver calendário
                </Botao>
              </>
            ) : (
              <Botao variante="secundario" larguraTotal aoClicar={verProximoDiaComVaga}>
                Ver o próximo dia com vaga
                <ArrowRight className="size-5" aria-hidden="true" />
              </Botao>
            )}
          </Card>
        )}

        {horarios !== null && horarios.length > 0 && (
          <GradeDeHorarios
            horarios={horarios}
            minutosEscolhidos={escolhidoNesteDia ? escolhidoNesteDia.minutos : null}
            aoEscolher={escolherHorario}
          />
        )}

        {horarios !== null && horarios.length > 0 && (
          <div className="flex flex-col gap-3">
            <p className="text-texto-suave">{textoEmbaixoDaGrade}</p>
            {botaoDoWhatsapp}
          </div>
        )}

        {horarios !== null && horarios.length > 0 && comListaDeEspera && (
          <button
            type="button"
            onClick={() => setEsperando(true)}
            className="flex min-h-12 items-center justify-center gap-2 px-1 font-semibold text-principal underline underline-offset-4"
          >
            <Hourglass className="size-5" aria-hidden="true" />
            Entrar na lista de espera
          </button>
        )}
      </section>

      <CalendarioDoMes
        aberto={calendarioAberto}
        aoFechar={() => setCalendarioAberto(false)}
        hoje={dados.hoje}
        limite={dados.limite}
        dataSelecionada={dataSelecionada}
        chaveDosDias={JSON.stringify([dados.profissionalId, dados.itens, dados.ignorarAgendamentoId])}
        carregarDias={(datas) => listarSituacaoDosDias(dados.profissionalId, dados.itens, datas, dados.ignorarAgendamentoId)}
        fechadoTocavel
        lotadoTocavel
        listaDeEspera={comListaDeEspera}
        aoEscolher={(data) => escolherNoCalendario(data)}
      />

      {comListaDeEspera && (
        <EntrarNaListaDeEspera
          aberto={esperando}
          data={dataSelecionada}
          servicos={dados.resumo.itens.map((item) => item.nome).join(' + ')}
          nomeDoProfissional={dados.profissionalId ? 'Com ' + dados.nomeDoProfissional : 'Sem preferência de profissional'}
          profissionalId={dados.profissionalId}
          itens={dados.itens}
          aoFechar={() => setEsperando(false)}
        />
      )}

      <RodapeFixo>
        {escolhido ? (
          <>
            <p className="text-center">
              <span className="font-semibold">
                {formatarDataCurta(escolhido.data)} · {formatarMinutos(escolhido.minutos)} às{' '}
                {formatarMinutos(escolhido.minutos + dados.duracao)}
              </span>
              <span className="block text-texto-suave" aria-live="polite">
                com {dados.nomes[escolhido.profissionalId]}
                {!dados.remarcacao && <> · {textoDoTotal}</>}
              </span>
              {totalMudaComOProfissional && !dados.remarcacao && (
                <span className="block text-texto-suave">O total muda conforme o profissional do horário.</span>
              )}
            </p>
            <Botao para={dados.remarcacao ? caminho('/agendar/confirmacao') : caminho('/agendar/dados')} larguraTotal grande>
              Continuar
              <ArrowRight className="size-5" aria-hidden="true" />
            </Botao>
          </>
        ) : (
          <p className="flex min-h-14 items-center justify-center text-center text-texto-suave">
            Escolha um horário para continuar.
          </p>
        )}
      </RodapeFixo>
    </>
  )
}

export default AgendarHorario
