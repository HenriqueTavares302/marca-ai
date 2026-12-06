import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { ChevronLeft, ChevronRight, Plus, Repeat, RotateCcw } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import FormularioDeDespesa from '../../components/FormularioDeDespesa.jsx'
import PainelInferior from '../../components/PainelInferior.jsx'
import { apagarDespesa, listarDespesas, listarDespesasFixas, pararDespesaFixa, salvarDespesa } from '../../data/consultas.js'
import { codigoDoProblema, mensagemDoErro } from '../../data/supabase/erros.js'
import {
  andarNoMes,
  dadosDaDespesa,
  limitesDaData,
  mensagemDoErroDaDespesa,
  mesDaData,
  mesPedido,
  periodoDoMes,
  rotuloDaCategoria,
  rotuloDaForma,
  textoDaRepeticao,
  totalDasDespesas,
} from '../../utils/despesas.js'
import { formatarDataCurta, formatarPreco } from '../../utils/formatos.js'
import { hojeEmSaoPaulo } from '../../utils/fuso.js'
import { papelLogado } from '../../utils/sessao.js'

function plural(quantidade, singular, pluralDaPalavra) {
  return quantidade + ' ' + (quantidade === 1 ? singular : pluralDaPalavra)
}

function mensagemParaATela(codigo) {
  return mensagemDoErroDaDespesa(codigo) || mensagemDoErro(codigo)
}

function Despesas() {
  const ehDono = papelLogado() === 'dono'
  const [params] = useSearchParams()
  const [hoje] = useState(hojeEmSaoPaulo)
  const [mes, setMes] = useState(() => mesPedido(params.get('mes'), hoje))
  const [despesas, setDespesas] = useState(null)
  const [fixas, setFixas] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [versao, setVersao] = useState(0)
  const [painel, setPainel] = useState(null)
  const [parando, setParando] = useState(null)
  const [pararCarregando, setPararCarregando] = useState(false)
  const [aviso, setAviso] = useState(null)

  const periodo = periodoDoMes(mes)
  const limites = limitesDaData(hoje)
  const podeVoltar = andarNoMes(mes, -1) >= mesDaData(limites.menor)
  const podeAvancar = andarNoMes(mes, 1) <= mesDaData(limites.maior)

  useEffect(() => {
    if (!ehDono) return
    let atual = true
    const { inicio, fim } = periodoDoMes(mes)
    Promise.all([listarDespesas(inicio, fim), listarDespesasFixas()])
      .then(([lista, repetidas]) => {
        if (!atual) return
        setDespesas({ mes, lista })
        setFixas(repetidas)
        setErroAoCarregar(null)
      })
      .catch((problema) => {
        if (atual) setErroAoCarregar(codigoDoProblema(problema))
      })
    return () => {
      atual = false
    }
  }, [ehDono, mes, tentativa, versao])

  if (!ehDono) {
    return (
      <Card>
        <p className="font-semibold">Só o dono vê as despesas.</p>
        <p className="text-texto-suave">As despesas e o caixa do salão ficam só na conta do dono.</p>
      </Card>
    )
  }

  if (erroAoCarregar) {
    return (
      <ErroAoCarregar
        codigo={erroAoCarregar}
        aoTentarDeNovo={() => {
          setErroAoCarregar(null)
          setTentativa((atual) => atual + 1)
        }}
      />
    )
  }

  const carregado = despesas && despesas.mes === mes
  const total = carregado ? totalDasDespesas(despesas.lista) : 0

  async function salvar(formulario) {
    const editando = painel && painel.despesa
    const resultado = await salvarDespesa(editando ? painel.despesa.id : null, dadosDaDespesa(formulario))
    if (resultado.erro) {
      if (resultado.erro === 'nao_encontrado') setVersao((atual) => atual + 1)
      return mensagemParaATela(resultado.erro)
    }
    setPainel(null)
    const dataSalva = resultado.despesa.data
    const repetida = !editando && formulario.repetir
    setAviso({
      id: Date.now(),
      tipo: 'sucesso',
      mensagem: editando
        ? 'Despesa salva.'
        : repetida
          ? 'Despesa salva. Ela vai se repetir todo mês.'
          : 'Despesa de ' + formatarPreco(resultado.despesa.valor) + ' salva.',
    })
    if (mesDaData(dataSalva) !== mes) setMes(mesDaData(dataSalva))
    else setVersao((atual) => atual + 1)
    return ''
  }

  async function apagar() {
    const resultado = await apagarDespesa(painel.despesa.id)
    if (resultado.erro && resultado.erro !== 'nao_encontrado') return mensagemParaATela(resultado.erro)
    setPainel(null)
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Despesa apagada.' })
    setVersao((atual) => atual + 1)
    return ''
  }

  async function confirmarParar() {
    setPararCarregando(true)
    const resultado = await pararDespesaFixa(parando.id)
    setPararCarregando(false)
    const nome = parando.descricao
    setParando(null)
    if (resultado.erro && resultado.erro !== 'nao_encontrado') {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: mensagemParaATela(resultado.erro) })
      return
    }
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: '"' + nome + '" não vai mais se repetir.' })
    setVersao((atual) => atual + 1)
  }

  return (
    <>
      <div className="flex items-center gap-2">
        <button
          type="button"
          onClick={() => setMes((atual) => andarNoMes(atual, -1))}
          disabled={!podeVoltar}
          aria-label="Mês anterior"
          className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie disabled:opacity-50"
        >
          <ChevronLeft className="size-6" aria-hidden="true" />
        </button>
        <h2 className="min-w-0 flex-1 text-center text-lg leading-tight font-semibold" aria-live="polite">
          {periodo.titulo}
        </h2>
        <button
          type="button"
          onClick={() => setMes((atual) => andarNoMes(atual, 1))}
          disabled={!podeAvancar}
          aria-label="Próximo mês"
          className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie disabled:opacity-50"
        >
          <ChevronRight className="size-6" aria-hidden="true" />
        </button>
      </div>
      {mes !== mesDaData(hoje) && (
        <button
          type="button"
          onClick={() => setMes(mesDaData(hoje))}
          className="flex min-h-12 items-center justify-center gap-1 self-center px-2 font-semibold text-principal underline underline-offset-4"
        >
          <RotateCcw className="size-5" aria-hidden="true" />
          Voltar para este mês
        </button>
      )}

      <Botao larguraTotal aoClicar={() => setPainel({ despesa: null })}>
        <Plus className="size-5" aria-hidden="true" />
        Nova despesa
      </Botao>

      <p className="sr-only" role="status">
        {carregado ? '' : 'Carregando despesas'}
      </p>

      {!carregado ? (
        <>
          <Esqueleto classes="h-24 w-full" />
          <Esqueleto classes="h-20 w-full" />
        </>
      ) : (
        <>
          <div className="flex flex-col gap-1 rounded-2xl border-2 border-borda bg-superficie p-3">
            <span className="text-texto-suave">Total do mês</span>
            <span className="text-3xl font-semibold">{formatarPreco(total)}</span>
            <span className="text-texto-suave">{plural(despesas.lista.length, 'despesa', 'despesas')}</span>
          </div>

          <section className="flex flex-col gap-3" aria-labelledby="titulo-despesas-do-mes">
            <h2 id="titulo-despesas-do-mes" className="text-2xl font-semibold">
              Despesas do mês
            </h2>
            {despesas.lista.length === 0 ? (
              <Card>
                <p className="text-texto-suave">Nenhuma despesa em {periodo.titulo.toLowerCase()}.</p>
              </Card>
            ) : (
              <ul className="flex flex-col gap-3">
                {despesas.lista.map((despesa) => (
                  <li key={despesa.id}>
                    <button
                      type="button"
                      onClick={() => setPainel({ despesa })}
                      className="flex min-h-16 w-full flex-wrap items-center gap-x-3 gap-y-1 rounded-2xl border-2 border-borda bg-superficie p-3 text-left"
                    >
                      <span className="flex min-w-[10rem] flex-1 flex-col">
                        <span className="font-semibold">{despesa.descricao}</span>
                        <span className="text-texto-suave">
                          {formatarDataCurta(despesa.data)} · {rotuloDaCategoria(despesa.categoria)} · {rotuloDaForma(despesa.formaPagamento)}
                        </span>
                        {despesa.despesaFixaId && (
                          <span className="flex items-center gap-1 text-texto-suave">
                            <Repeat className="size-4 shrink-0" aria-hidden="true" />
                            Se repete todo mês
                          </span>
                        )}
                      </span>
                      <span className="shrink-0 text-lg font-semibold">{formatarPreco(despesa.valor)}</span>
                      <span className="sr-only">, tocar para editar</span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </section>

          <section className="flex flex-col gap-3" aria-labelledby="titulo-despesas-fixas">
            <h2 id="titulo-despesas-fixas" className="text-2xl font-semibold">
              Despesas que se repetem
            </h2>
            {fixas.length === 0 ? (
              <Card>
                <p className="text-texto-suave">
                  Nenhuma despesa se repete. Para o aluguel ou a internet, marque "Repetir todo mês" ao lançar.
                </p>
              </Card>
            ) : (
              <>
                <ul className="flex flex-col gap-3">
                  {fixas.map((fixa) => (
                    <li key={fixa.id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda bg-superficie p-3">
                      <span className="flex flex-wrap items-center justify-between gap-x-3">
                        <span className="font-semibold">{fixa.descricao}</span>
                        <span className="font-semibold">{formatarPreco(fixa.valor)}</span>
                      </span>
                      <span className="text-texto-suave">
                        {textoDaRepeticao(fixa.dia)} · {rotuloDaCategoria(fixa.categoria)} · {rotuloDaForma(fixa.formaPagamento)}
                      </span>
                      <Botao variante="secundario" larguraTotal aoClicar={() => setParando(fixa)}>
                        Parar de repetir
                      </Botao>
                    </li>
                  ))}
                </ul>
                <p className="text-texto-suave">Para mudar o valor, pare a antiga e lance uma nova com "Repetir todo mês".</p>
              </>
            )}
          </section>
        </>
      )}

      <PainelInferior
        aberto={painel !== null}
        titulo={painel && painel.despesa ? 'Editar despesa' : 'Nova despesa'}
        aoFechar={() => setPainel(null)}
      >
        {painel && (
          <FormularioDeDespesa
            key={painel.despesa ? painel.despesa.id : 'nova'}
            despesa={painel.despesa}
            hoje={hoje}
            aoSalvar={salvar}
            aoApagar={apagar}
          />
        )}
      </PainelInferior>

      <Dialogo
        aberto={parando !== null}
        titulo={parando ? 'Parar de repetir "' + parando.descricao + '"?' : ''}
        aoFechar={() => setParando(null)}
      >
        {parando && (
          <>
            <p className="text-texto-suave">
              Ela não vai mais ser lançada nos próximos meses. As que já foram lançadas continuam na lista.
            </p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setParando(null)}>
                Voltar
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={pararCarregando} aoClicar={confirmarParar}>
                Parar de repetir
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default Despesas
