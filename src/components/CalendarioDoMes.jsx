import { useEffect, useRef, useState } from 'react'
import { ChevronLeft, ChevronRight } from 'lucide-react'
import ErroAoCarregar from './ErroAoCarregar.jsx'
import Esqueleto from './Esqueleto.jsx'
import PainelInferior from './PainelInferior.jsx'
import { codigoDoProblema } from '../data/supabase/erros.js'
import {
  datasParaBuscar,
  diaTocavel,
  mesDaData,
  palavraDaSituacao,
  palavraNaAgenda,
  podeAvancarMes,
  podeVoltarMes,
  rotuloDoDia,
  semanasDoMes,
  situacaoDoDia,
  situacaoNaAgenda,
  somarMeses,
  textoDoLimite,
  textoDoPeriodo,
  tituloDoMes,
} from '../utils/calendarioDoMes.js'
import { numeroDoDia } from '../utils/formatos.js'

const diasDaSemana = [
  ['D', 'domingo'],
  ['S', 'segunda'],
  ['T', 'terça'],
  ['Q', 'quarta'],
  ['Q', 'quinta'],
  ['S', 'sexta'],
  ['S', 'sábado'],
]

function CasaDoDia({ data, hoje, primeiroDia, situacao, selecionado, balcao, agenda, lotadoTocavel, fechadoTocavel, aoEscolher }) {
  const palavra = agenda ? palavraNaAgenda(situacao, data, hoje) : palavraDaSituacao(situacao)
  const passadoTocavel = balcao && Boolean(primeiroDia) && situacao === 'passou' && data >= primeiroDia
  const tocavel = agenda
    ? situacao !== 'fora_do_prazo'
    : diaTocavel(situacao, balcao, lotadoTocavel, fechadoTocavel) || passadoTocavel
  const conteudo = (
    <>
      <span aria-hidden="true" className={`text-lg leading-6 ${situacao === 'livre' ? 'font-semibold' : ''}`}>
        {numeroDoDia(data)}
      </span>
      <span aria-hidden="true" className="h-4 text-[11px] leading-4 font-semibold tracking-tight">
        {palavra}
      </span>
    </>
  )
  const marcaDeHoje = data === hoje ? 'underline decoration-2 underline-offset-4' : ''

  if (!tocavel) {
    return (
      <span
        id={'calendario-' + data}
        className={`flex min-h-14 w-full flex-col items-center justify-center rounded-xl text-texto-suave ${marcaDeHoje}`}
      >
        {conteudo}
        <span className="sr-only">{rotuloDoDia(data, hoje, situacao)}</span>
      </span>
    )
  }

  const cores = selecionado
    ? 'border-principal bg-principal text-sobre-principal'
    : agenda && data === hoje
      ? 'border-principal bg-superficie text-texto'
      : situacao === 'livre'
        ? 'border-texto-suave bg-superficie text-texto'
        : 'border-dashed border-texto-suave bg-superficie text-texto-suave'

  return (
    <button
      id={'calendario-' + data}
      type="button"
      onClick={aoEscolher}
      aria-pressed={selecionado}
      aria-label={rotuloDoDia(data, hoje, situacao)}
      className={`flex min-h-14 w-full flex-col items-center justify-center rounded-xl border-2 ${cores} ${marcaDeHoje}`}
    >
      {conteudo}
    </button>
  )
}

function CalendarioDoMes({
  aberto,
  aoFechar,
  hoje,
  limite,
  dataSelecionada,
  balcao = false,
  lotadoTocavel = false,
  fechadoTocavel = false,
  listaDeEspera = true,
  modo = 'agendar',
  primeiroDia,
  chaveDosDias,
  carregarDias,
  aoEscolher,
}) {
  const agenda = modo === 'agenda'
  const inicio = agenda ? primeiroDia : balcao && primeiroDia ? primeiroDia : hoje
  const situacao = (data, dias) => (agenda ? situacaoNaAgenda(data, inicio, limite, dias) : situacaoDoDia(data, hoje, limite, dias))
  const [mes, setMes] = useState(() => mesDaData(dataSelecionada || hoje))
  const [dias, setDias] = useState(null)
  const [erro, setErro] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [estavaAberto, setEstavaAberto] = useState(aberto)
  const carregarAtual = useRef(carregarDias)

  if (aberto !== estavaAberto) {
    setEstavaAberto(aberto)
    if (aberto) setMes(mesDaData(dataSelecionada || hoje))
  }

  useEffect(() => {
    carregarAtual.current = carregarDias
  })

  useEffect(() => {
    if (!aberto) return
    let atual = true
    async function carregar() {
      setDias(null)
      setErro(null)
      try {
        const resposta = await carregarAtual.current(datasParaBuscar(mes, inicio, limite))
        if (atual) setDias(resposta)
      } catch (problema) {
        if (atual) setErro(codigoDoProblema(problema))
      }
    }
    carregar()
    return () => {
      atual = false
    }
  }, [aberto, mes, inicio, limite, chaveDosDias, tentativa])

  return (
    <PainelInferior aberto={aberto} titulo="Escolha o dia" aoFechar={aoFechar}>
      <div className="-mx-1 flex flex-col gap-3">
        <div className="flex items-center justify-between gap-2">
          <button
            type="button"
            onClick={() => setMes(somarMeses(mes, -1))}
            disabled={!podeVoltarMes(mes, inicio)}
            aria-label="Mês anterior"
            className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave disabled:border-borda disabled:text-borda"
          >
            <ChevronLeft className="size-6" aria-hidden="true" />
          </button>
          <p className="text-xl font-semibold" aria-live="polite">
            {tituloDoMes(mes)}
          </p>
          <button
            type="button"
            onClick={() => setMes(somarMeses(mes, 1))}
            disabled={!podeAvancarMes(mes, limite)}
            aria-label="Próximo mês"
            className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave disabled:border-borda disabled:text-borda"
          >
            <ChevronRight className="size-6" aria-hidden="true" />
          </button>
        </div>

        {erro && <ErroAoCarregar codigo={erro} aoTentarDeNovo={() => setTentativa(tentativa + 1)} />}

        {!erro && dias === null && (
          <>
            <p className="sr-only" role="status">
              Carregando os dias
            </p>
            <Esqueleto classes="h-72 w-full" />
          </>
        )}

        {!erro && dias !== null && (
          <table className="w-full table-fixed border-separate border-spacing-0">
            <caption className="sr-only">{tituloDoMes(mes)}</caption>
            <thead>
              <tr>
                {diasDaSemana.map(([letra, nome]) => (
                  <th key={nome} scope="col" className="pb-1 font-semibold text-texto-suave">
                    <span aria-hidden="true">{letra}</span>
                    <span className="sr-only">{nome}</span>
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {semanasDoMes(mes).map((semana) => (
                <tr key={semana.find(Boolean)}>
                  {semana.map((data, indice) => (
                    <td key={data || 'vazio-' + indice} className="p-0">
                      {data && (
                        <CasaDoDia
                          data={data}
                          hoje={hoje}
                          primeiroDia={agenda ? null : primeiroDia}
                          situacao={situacao(data, dias)}
                          selecionado={data === dataSelecionada}
                          balcao={balcao}
                          agenda={agenda}
                          lotadoTocavel={lotadoTocavel}
                          fechadoTocavel={fechadoTocavel}
                          aoEscolher={() => aoEscolher(data, situacao(data, dias))}
                        />
                      )}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        )}

        {agenda ? (
          <p className="text-texto-suave">{textoDoPeriodo(inicio, limite)}</p>
        ) : (
          <p className="text-texto-suave">
            {balcao ? 'Dá para marcar até ' : 'Dá para agendar até '}
            {textoDoLimite(limite, hoje)}.
            {balcao && ' Dias fechados e lotados podem ser escolhidos para um encaixe.'}
            {balcao && primeiroDia && ' Dias que já passaram (até 30 dias) servem para registrar um atendimento.'}
            {lotadoTocavel &&
              (listaDeEspera
                ? ' Nos dias lotados, dá para entrar na lista de espera.'
                : ' Nos dias lotados, dá para pedir um encaixe pelo WhatsApp.')}
            {fechadoTocavel && !balcao && ' Toque num dia fechado para ver o motivo.'}
          </p>
        )}
      </div>
    </PainelInferior>
  )
}

export default CalendarioDoMes
