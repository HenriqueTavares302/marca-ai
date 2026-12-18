import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { ArrowRight, CalendarCheck, CalendarPlus, Clock, Download, Lock, MapPin, MessageCircle } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CapaDoSalao from '../../components/CapaDoSalao.jsx'
import Card from '../../components/Card.jsx'
import Creditos from '../../components/Creditos.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import GaleriaDaVitrine from '../../components/GaleriaDaVitrine.jsx'
import LinksLegais from '../../components/LinksLegais.jsx'
import PainelParaInstalar from '../../components/PainelParaInstalar.jsx'
import PrecoDoServico from '../../components/PrecoDoServico.jsx'
import AgendamentosPausados from '../../components/AgendamentosPausados.jsx'
import { buscarSalao, listarHorarioDoSalao, listarHorariosEspeciaisDoSalao, listarServicosPopulares } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { formatarDataCurta, formatarDuracao, linkDoMapa, linkDoWhatsapp } from '../../utils/formatos.js'
import { partesEmSaoPaulo, somarDias } from '../../utils/fuso.js'
import { precoParaMostrar } from '../../utils/precos.js'
import { agruparHorariosDaSemana, horarioEmBaixo, situacaoDoSalao, textoDoHorario } from '../../utils/horarios.js'
import { profissionalLogado } from '../../utils/sessao.js'
import { useInstalacao } from '../../hooks/useInstalacao.js'
import { caminho, caminhoDoLoginDoSalao, slugDoEndereco } from '../../lib/salao.js'

function StatusDoSalao({ semana, agora, especiais }) {
  const situacao = situacaoDoSalao(semana, agora, especiais)
  const corDoPonto = situacao.aberto ? 'bg-principal' : 'bg-texto-suave'

  return (
    <p className="flex flex-wrap items-center gap-x-2">
      <span className={`size-2.5 rounded-full ${corDoPonto}`} aria-hidden="true" />
      <span className="font-semibold">{situacao.texto}</span>
      <span className="text-texto-suave">· {situacao.detalhe}</span>
    </p>
  )
}

function Inicio() {
  const [carregando, setCarregando] = useState(true)
  const [erro, setErro] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [salao, setSalao] = useState(null)
  const [semana, setSemana] = useState([])
  const [especiais, setEspeciais] = useState([])
  const [populares, setPopulares] = useState([])
  const [agora, setAgora] = useState(() => new Date())
  const [instalarAberto, setInstalarAberto] = useState(false)
  const instalacao = useInstalacao()

  useEffect(() => {
    async function carregar() {
      try {
        const [dadosDoSalao, horarios, diasEspeciais, servicos] = await Promise.all([
          buscarSalao(),
          listarHorarioDoSalao(),
          listarHorariosEspeciaisDoSalao(),
          listarServicosPopulares(4),
        ])
        setSalao(dadosDoSalao)
        setSemana(horarios)
        setEspeciais(diasEspeciais)
        setPopulares(servicos)
        setErro(null)
      } catch (problema) {
        setErro(codigoDoProblema(problema))
      }
      setCarregando(false)
    }
    carregar()
  }, [tentativa])

  function tentarDeNovo() {
    setCarregando(true)
    setTentativa(tentativa + 1)
  }

  useEffect(() => {
    const relogio = setInterval(() => setAgora(new Date()), 60000)
    return () => clearInterval(relogio)
  }, [])

  const diaDeHoje = partesEmSaoPaulo(agora).diaSemana
  const dataDeHoje = partesEmSaoPaulo(agora).data
  const proximosEspeciais = especiais.filter((dia) => dia.data >= dataDeHoje && dia.data <= somarDias(dataDeHoje, 13))

  const rodape = (
    <footer className="flex flex-wrap justify-center gap-x-2">
      {instalacao !== 'instalado' && (
        <button
          type="button"
          onClick={() => setInstalarAberto(true)}
          className="flex min-h-12 items-center gap-2 px-4 text-texto-suave underline underline-offset-4"
        >
          <Download className="size-4" aria-hidden="true" />
          Instalar o app
        </button>
      )}
      <Link
        to={profissionalLogado() === null ? caminhoDoLoginDoSalao(slugDoEndereco()) : '/salao'}
        className="flex min-h-12 items-center gap-2 px-4 text-texto-suave underline underline-offset-4"
      >
        <Lock className="size-4" aria-hidden="true" />
        Entrar como profissional
      </Link>
      <PainelParaInstalar aberto={instalarAberto} aoFechar={() => setInstalarAberto(false)} />
      <LinksLegais classes="basis-full" />
      <Creditos classes="basis-full pt-2" />
    </footer>
  )

  if (erro) {
    return (
      <>
        <ErroAoCarregar codigo={erro} aoTentarDeNovo={tentarDeNovo} tentando={carregando} />
        {rodape}
      </>
    )
  }

  return (
    <>
      <p className="sr-only" role="status">
        {carregando ? 'Carregando informações do salão' : ''}
      </p>
      <CapaDoSalao
        nome={salao && salao.nome}
        descricao={salao && salao.descricao}
        fotoUrl={salao && salao.foto_capa_url}
        carregando={carregando}
        avaliacoes={salao && salao.avaliacoes}
      />

      <div className="contents lg:grid lg:grid-cols-[minmax(0,1fr)_minmax(0,24rem)] lg:items-start lg:gap-6">
        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <section className="flex flex-col gap-3" aria-label="Agendamento">
            {carregando ? <Esqueleto classes="h-6 w-64" /> : <StatusDoSalao semana={semana} agora={agora} especiais={especiais} />}
            {salao && salao.aceita_agendamentos === false ? (
              <AgendamentosPausados whatsapp={salao.whatsapp} />
            ) : (
              <Botao para={caminho('/servicos')} larguraTotal grande>
                <CalendarPlus className="size-6" aria-hidden="true" />
                Agendar horário
              </Botao>
            )}
            <Botao para={caminho('/meus-agendamentos')} variante="secundario" larguraTotal>
              <CalendarCheck className="size-5" aria-hidden="true" />
              Meus agendamentos
            </Botao>
          </section>

          <section className="flex flex-col gap-3">
            <h2 className="text-2xl font-semibold">Mais pedidos</h2>
            <Card>
              <ul className="divide-y divide-borda">
                {carregando
                  ? [1, 2, 3, 4].map((numero) => (
                      <li key={numero} className="flex items-center justify-between gap-3 py-3">
                        <span className="flex flex-col gap-2">
                          <Esqueleto classes="h-5 w-36" />
                          <Esqueleto classes="h-4 w-16" />
                        </span>
                        <Esqueleto classes="h-5 w-20" />
                      </li>
                    ))
                  : populares.map((servico) => (
                      <li key={servico.id} className="flex items-center justify-between gap-3 py-3">
                        <div>
                          <p className="font-semibold">{servico.nome}</p>
                          <p className="flex items-center gap-1 text-texto-suave">
                            <Clock className="size-4" aria-hidden="true" />
                            {formatarDuracao(servico.duracao_min)}
                          </p>
                        </div>
                        <PrecoDoServico {...precoParaMostrar(servico)} />
                      </li>
                    ))}
                {!carregando && populares.length === 0 && (
                  <li className="py-3 text-texto-suave">O salão ainda não cadastrou serviços.</li>
                )}
              </ul>
              <Link
                to={caminho('/servicos')}
                className="flex min-h-12 items-center justify-center gap-2 font-semibold text-principal"
              >
                Ver todos os serviços
                <ArrowRight className="size-5" aria-hidden="true" />
              </Link>
            </Card>
          </section>

          {!carregando && <GaleriaDaVitrine />}
        </div>

        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <section className="flex flex-col gap-3">
            <h2 className="text-2xl font-semibold">Onde estamos</h2>
            <Card>
              {carregando ? (
                <Esqueleto classes="h-12 w-full" />
              ) : (
                <>
                  {salao.endereco && (
                    <p className="flex items-start gap-2">
                      <MapPin className="mt-1 size-5 shrink-0 text-destaque" aria-hidden="true" />
                      {salao.endereco}
                    </p>
                  )}
                  <div className="mt-2 flex flex-col gap-3">
                    {salao.endereco && (
                      <Botao linkExterno={linkDoMapa(salao.endereco)} variante="secundario" larguraTotal>
                        <MapPin className="size-5" aria-hidden="true" />
                        Abrir no mapa
                      </Botao>
                    )}
                    {salao.whatsapp && (
                      <Botao linkExterno={linkDoWhatsapp(salao.whatsapp)} variante="secundario" larguraTotal>
                        <MessageCircle className="size-5" aria-hidden="true" />
                        Chamar no WhatsApp
                      </Botao>
                    )}
                  </div>
                </>
              )}
            </Card>
          </section>

          <section className="flex flex-col gap-3">
            <h2 className="text-2xl font-semibold">Horários</h2>
            <Card>
              {carregando ? (
                <Esqueleto classes="h-24 w-full" />
              ) : (
                <dl className="divide-y divide-borda">
                  {agruparHorariosDaSemana(semana).map((grupo) => {
                    const ehHoje = grupo.dias.includes(diaDeHoje)
                    const emBaixo = horarioEmBaixo(grupo, ehHoje)
                    const linha = emBaixo ? 'flex flex-col gap-0.5' : 'flex justify-between gap-3'
                    return (
                      <div key={grupo.nome} className={`${linha} py-2 ${ehHoje ? 'font-semibold' : ''}`}>
                        <dt>
                          {grupo.nome}
                          {ehHoje && <span className="ml-2 text-principal">(hoje)</span>}
                        </dt>
                        <dd className={`${emBaixo ? '' : 'text-right'} ${grupo.horario === 'Fechado' ? 'text-texto-suave' : ''}`}>
                          {grupo.horario}
                        </dd>
                      </div>
                    )
                  })}
                </dl>
              )}
              {!carregando && proximosEspeciais.length > 0 && (
                <div className="mt-2 flex flex-col border-t-2 border-borda pt-3">
                  <h3 className="font-semibold">Horários especiais</h3>
                  <dl className="divide-y divide-borda">
                    {proximosEspeciais.map((dia) => (
                      <div key={dia.data} className={`flex justify-between gap-3 py-2 ${dia.data === dataDeHoje ? 'font-semibold' : ''}`}>
                        <dt>
                          {formatarDataCurta(dia.data)}
                          {dia.data === dataDeHoje && <span className="ml-2 text-principal">(hoje)</span>}
                        </dt>
                        <dd className="text-right">{textoDoHorario(dia.intervalos)}</dd>
                      </div>
                    ))}
                  </dl>
                </div>
              )}
            </Card>
          </section>
        </div>
      </div>

      {rodape}
    </>
  )
}

export default Inicio
