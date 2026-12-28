import { useState } from 'react'
import { BellRing, CalendarCheck, Hourglass, MessageCircle, ShieldCheck } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import MensagemErro from './MensagemErro.jsx'
import OpcaoDeEscolha from './OpcaoDeEscolha.jsx'
import PainelInferior from './PainelInferior.jsx'
import VerificacaoHumana from './VerificacaoHumana.jsx'
import { useVerificacaoHumana } from '../hooks/useVerificacaoHumana.js'
import { entrarNaListaDeEspera } from '../data/consultas.js'
import { carregarDadosDoCliente, carregarDadosLembrados } from '../utils/agendamento.js'
import { apenasDigitosDoCelular, avisoDoNoveNoCelular, completarCelular, erroDoCelular, erroDoNome, formatarCelular } from '../utils/cliente.js'
import { formatarDiaComData, linkDoWhatsapp } from '../utils/formatos.js'
import { inscreverEsteAparelho, lembretesConfigurados, situacaoDoAparelho } from '../utils/lembretes.js'
import { comLetraMaiuscula, entradaPedeWhatsapp, mensagemDaEntrada, periodos } from '../utils/listaDeEspera.js'
import { caminho } from '../lib/salao.js'

function dadosIniciais() {
  const dados = carregarDadosDoCliente() || carregarDadosLembrados()
  return { nome: dados ? dados.nome : '', celular: dados ? formatarCelular(dados.celular) : '' }
}

function notificacaoDisponivel() {
  try {
    return lembretesConfigurados() && situacaoDoAparelho() === 'pronto'
  } catch {
    return false
  }
}

function Formulario({ data, servicos, nomeDoProfissional, profissionalId, itens, whatsapp, aoEntrar }) {
  const [inicial] = useState(dadosIniciais)
  const [nome, setNome] = useState(inicial.nome)
  const [celular, setCelular] = useState(inicial.celular)
  const [periodo, setPeriodo] = useState('qualquer')
  const [notificar, setNotificar] = useState(false)
  const [tentou, setTentou] = useState(false)
  const [noveColocado, setNoveColocado] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const [pedirWhatsapp, setPedirWhatsapp] = useState(false)
  const [podeNotificar] = useState(notificacaoDisponivel)
  const verificacao = useVerificacaoHumana('esperar')

  const erroNome = erroDoNome(nome)
  const erroCelular = erroDoCelular(celular)

  function completarOCelular() {
    const { celular: completo, corrigido } = completarCelular(celular)
    if (corrigido) {
      setCelular(completo)
      setNoveColocado(true)
    }
    return corrigido
  }

  async function entrar() {
    setTentou(true)
    setErro('')
    setPedirWhatsapp(false)
    if (completarOCelular()) {
      document.getElementById('espera-celular').focus()
      return
    }
    if (erroNome || erroCelular) return
    setEnviando(true)
    let inscricao = null
    if (notificar) {
      try {
        const resultado = await inscreverEsteAparelho()
        if (resultado.erro) {
          setEnviando(false)
          setErro('As notificações estão bloqueadas neste aparelho. Desmarque a opção para entrar só com o aviso pelo WhatsApp.')
          return
        }
        inscricao = resultado.inscricao
      } catch {
        setEnviando(false)
        setErro('Não conseguimos ligar as notificações. Desmarque a opção para entrar só com o aviso pelo WhatsApp.')
        return
      }
    }
    const token = await verificacao.obterToken()
    if (!token) {
      setEnviando(false)
      setErro(
        verificacao.precisaDeToque()
          ? 'Toque no quadrado "Confirme que você é humano", acima do botão, e depois tente de novo.'
          : mensagemDaEntrada('verificacao_indisponivel'),
      )
      setPedirWhatsapp(!verificacao.precisaDeToque())
      return
    }
    const resultado = await entrarNaListaDeEspera({
      token,
      data,
      profissionalId,
      itens,
      periodo,
      nome: nome.trim(),
      telefone: apenasDigitosDoCelular(celular),
      inscricao,
    })
    verificacao.renovar()
    setEnviando(false)
    if (resultado.erro) {
      setErro(mensagemDaEntrada(resultado.erro))
      setPedirWhatsapp(entradaPedeWhatsapp(resultado.erro))
      return
    }
    aoEntrar({ ...resultado.espera, notificacao: Boolean(inscricao) })
  }

  return (
    <>
      <p className="rounded-2xl border-2 border-borda p-3">
        <span className="block font-semibold">{servicos}</span>
        <span className="block text-texto-suave">{nomeDoProfissional}</span>
      </p>
      <p className="text-texto-suave">Se alguém desmarcar, o salão avisa você pelo WhatsApp. Quem agendar primeiro fica com o horário.</p>

      <fieldset className="flex flex-col">
        <legend className="font-medium">Que horas servem para você?</legend>
        {periodos.map((item) => (
          <OpcaoDeEscolha
            key={item.valor}
            nome="periodo-da-espera"
            valor={item.valor}
            marcado={periodo === item.valor}
            aoMarcar={() => setPeriodo(item.valor)}
            titulo={item.titulo}
            explicacao={item.explicacao}
          />
        ))}
      </fieldset>

      <CampoTexto
        id="espera-nome"
        rotulo="Seu nome"
        valor={nome}
        aoMudar={setNome}
        autoCompletar="name"
        limite={80}
        erro={tentou ? erroNome : ''}
      />
      <CampoTexto
        id="espera-celular"
        rotulo="Celular com DDD"
        tipo="tel"
        valor={celular}
        aoMudar={(valor) => {
          setCelular(formatarCelular(valor))
          setNoveColocado(false)
        }}
        aoSair={completarOCelular}
        aviso={noveColocado ? avisoDoNoveNoCelular : ''}
        modoDeEntrada="tel"
        autoCompletar="tel"
        placeholder="(00) 90000-0000"
        erro={tentou ? erroCelular : ''}
      />

      {podeNotificar && (
        <label className="flex min-h-12 cursor-pointer items-center gap-3">
          <input
            type="checkbox"
            checked={notificar}
            onChange={(evento) => setNotificar(evento.target.checked)}
            className="size-6 shrink-0 accent-principal"
          />
          <span className="flex items-center gap-2">
            <BellRing className="size-5 shrink-0 text-principal" aria-hidden="true" />
            Me avise também por notificação
          </span>
        </label>
      )}

      <p className="flex items-start gap-2 text-texto-suave">
        <ShieldCheck className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
        Usamos seu nome e celular só para avisar sobre este dia. Você sai da lista quando o dia passa.
      </p>

      <VerificacaoHumana verificacao={verificacao} />
      {erro && <MensagemErro texto={erro} />}
      {erro && pedirWhatsapp && whatsapp && (
        <Botao variante="secundario" larguraTotal linkExterno={linkDoWhatsapp(whatsapp)}>
          <MessageCircle className="size-5" aria-hidden="true" />
          Falar com o salão pelo WhatsApp
        </Botao>
      )}

      <Botao larguraTotal grande carregando={enviando} aoClicar={entrar}>
        {!enviando && <Hourglass className="size-5" aria-hidden="true" />}
        Entrar na lista de espera
      </Botao>
    </>
  )
}

function EntrarNaListaDeEspera({ aberto, data, servicos, nomeDoProfissional, profissionalId, itens, whatsapp, aoFechar }) {
  const [pronto, setPronto] = useState(null)
  const [aberturaVista, setAberturaVista] = useState(aberto)

  if (aberto !== aberturaVista) {
    setAberturaVista(aberto)
    if (aberto) setPronto(null)
  }

  const dia = data ? formatarDiaComData(data) : ''

  return (
    <PainelInferior aberto={aberto} titulo={pronto ? 'Você está na lista' : 'Lista de espera'} subtitulo={comLetraMaiuscula(dia)} aoFechar={aoFechar}>
      {aberto && !pronto && (
        <Formulario
          data={data}
          servicos={servicos}
          nomeDoProfissional={nomeDoProfissional}
          profissionalId={profissionalId}
          itens={itens}
          whatsapp={whatsapp}
          aoEntrar={setPronto}
        />
      )}
      {aberto && pronto && (
        <>
          <p role="status" className="text-lg">
            Pronto! Se abrir um horário em {dia}, avisamos você.
          </p>
          <p className="text-texto-suave">
            {pronto.notificacao
              ? 'O aviso chega por notificação neste aparelho, e o salão também pode chamar você pelo WhatsApp.'
              : 'O salão avisa você pelo WhatsApp.'}{' '}
            A lista não segura o horário: quem agendar primeiro fica com ele.
          </p>
          <div className="flex flex-col gap-2">
            <Botao para={caminho('/meus-agendamentos')} larguraTotal>
              <CalendarCheck className="size-5" aria-hidden="true" />
              Ver em Meus agendamentos
            </Botao>
            <Botao variante="secundario" larguraTotal aoClicar={aoFechar}>
              Fechar
            </Botao>
          </div>
        </>
      )}
    </PainelInferior>
  )
}

export default EntrarNaListaDeEspera
