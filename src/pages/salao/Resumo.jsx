import { useEffect, useRef, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { ChevronLeft, ChevronRight, RotateCcw, Star, Wallet } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import Chip from '../../components/Chip.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import { EstrelasDaNota } from '../../components/Estrelas.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import SemFormaInformada from '../../components/SemFormaInformada.jsx'
import { buscarCaixa, buscarResumo, listarProfissionaisAtivos } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { mudouAEquipe, useAvisosDoSalao } from '../../hooks/useAvisosDoSalao.js'
import { textoDaMedia } from '../../utils/avaliacao.js'
import { errosDoPeriodo, rotuloDaCategoria, textoDoSaldo } from '../../utils/despesas.js'
import { formatarDataCurta, formatarPreco } from '../../utils/formatos.js'
import { textoDoBotaoSemForma } from '../../utils/formaRecebida.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo } from '../../utils/fuso.js'
import { andarNoPeriodo, periodoDoResumo, tiposDePeriodo } from '../../utils/resumo.js'
import { mostrarEscolhaDeProfissional, papelLogado, profissionalLogado } from '../../utils/sessao.js'

function plural(quantidade, singular, pluralDaPalavra) {
  return quantidade + ' ' + (quantidade === 1 ? singular : pluralDaPalavra)
}

function CardDeNumero({ titulo, valor, detalhe, largo = false, perigo = false }) {
  return (
    <div
      className={`flex flex-col gap-1 rounded-2xl border-2 bg-superficie p-3 ${largo ? 'col-span-full' : ''} ${perigo ? 'border-perigo' : 'border-borda'}`}
    >
      <span className="text-texto-suave">{titulo}</span>
      <span className={`font-semibold ${largo ? 'text-3xl' : 'text-2xl'} ${perigo ? 'text-perigo' : ''}`}>{valor}</span>
      {detalhe && <span className="text-texto-suave">{detalhe}</span>}
    </div>
  )
}

function Barra({ nome, valor, maximo, texto }) {
  const largura = maximo > 0 ? Math.max(4, Math.round((valor / maximo) * 100)) : 0
  return (
    <li className="flex flex-col gap-1">
      <span className="font-medium">{nome}</span>
      <span className="flex items-center gap-3">
        <span className="h-4 flex-1 overflow-hidden rounded-full bg-borda" aria-hidden="true">
          <span className="block h-full rounded-full bg-principal" style={{ width: largura + '%' }} />
        </span>
        <span className="shrink-0 text-right font-semibold">{texto}</span>
      </span>
    </li>
  )
}

function CaixaDoSalao({ caixa, erro, aoTentarDeNovo, mesDoPeriodo }) {
  if (erro) {
    return (
      <section className="flex flex-col gap-3" aria-labelledby="titulo-caixa">
        <h2 id="titulo-caixa" className="text-2xl font-semibold">
          Caixa do salão
        </h2>
        <ErroAoCarregar codigo={erro} aoTentarDeNovo={aoTentarDeNovo} />
      </section>
    )
  }
  if (!caixa) {
    return <Esqueleto classes="h-40 w-full" />
  }
  const maiorCategoria = Math.max(0, ...caixa.porCategoria.map((item) => item.total))
  const faltou = caixa.saldo < 0
  return (
    <section className="flex flex-col gap-3" aria-labelledby="titulo-caixa">
      <h2 id="titulo-caixa" className="text-2xl font-semibold">
        Caixa do salão
      </h2>
      <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,11rem),1fr))] gap-3">
        <CardDeNumero titulo="Entradas" valor={formatarPreco(caixa.entradas)} detalhe="atendimentos concluídos" />
        <CardDeNumero titulo="Saídas" valor={formatarPreco(caixa.saidas)} detalhe="despesas" />
        <CardDeNumero
          largo
          perigo={faltou}
          titulo="Saldo"
          valor={textoDoSaldo(caixa.saldo)}
          detalhe={faltou ? 'faltou ' + formatarPreco(-caixa.saldo) + ' no período' : 'sobrou no período'}
        />
      </div>
      <h3 className="text-xl font-semibold">Saídas por categoria</h3>
      {caixa.porCategoria.length === 0 ? (
        <p className="text-texto-suave">Nenhuma despesa neste período.</p>
      ) : (
        <ul className="flex flex-col gap-3">
          {caixa.porCategoria.map((item) => (
            <Barra
              key={item.categoria}
              nome={rotuloDaCategoria(item.categoria)}
              valor={item.total}
              maximo={maiorCategoria}
              texto={formatarPreco(item.total)}
            />
          ))}
        </ul>
      )}
      <Botao variante="secundario" larguraTotal para={'/salao/despesas?mes=' + mesDoPeriodo}>
        <Wallet className="size-5" aria-hidden="true" />
        Ver e lançar despesas
      </Botao>
    </section>
  )
}

function inicioDoMes(data) {
  return data.slice(0, 8) + '01'
}

function Resumo() {
  const idLogado = profissionalLogado()
  const [params] = useSearchParams()
  const [hoje] = useState(hojeEmSaoPaulo)
  const [tipo, setTipo] = useState('dia')
  const [data, setData] = useState(() => {
    const pedida = params.get('data')
    return /^\d{4}-\d{2}-\d{2}$/.test(pedida || '') ? pedida : hojeEmSaoPaulo()
  })
  const [de, setDe] = useState(() => inicioDoMes(hojeEmSaoPaulo()))
  const [ate, setAte] = useState(hojeEmSaoPaulo)
  const [soEu, setSoEu] = useState(true)
  const [resumo, setResumo] = useState(null)
  const [caixa, setCaixa] = useState(null)
  const [erroDoCaixa, setErroDoCaixa] = useState(null)
  const [tentativaDoCaixa, setTentativaDoCaixa] = useState(0)
  const [ativos, setAtivos] = useState(null)
  const [erro, setErro] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [recarga, setRecarga] = useState(0)
  const [vendoSemForma, setVendoSemForma] = useState(false)
  const [versaoDaEquipe, setVersaoDaEquipe] = useState(0)
  const recargaVista = useRef(0)
  const ehDono = papelLogado() === 'dono'
  const podeVerTodos = ehDono && (ativos === null || mostrarEscolhaDeProfissional('dono', ativos.length))
  const donoSozinho = ehDono && !podeVerTodos
  const filtro = donoSozinho || (podeVerTodos && !soEu) ? null : idLogado
  const porDatas = tipo === 'datas'
  const erroDasDatas = porDatas ? errosDoPeriodo(de, ate) : ''
  const datasProntas = porDatas && !erroDasDatas
  const pedido = porDatas ? de + '~' + ate : data
  const chave = tipo + '|' + pedido + '|' + filtro
  const periodoPedido = porDatas ? (datasProntas ? periodoDoResumo('datas', de, ate) : null) : periodoDoResumo(tipo, data)
  const mostraCaixa = ehDono && filtro === null
  const chaveDoCaixa = periodoPedido ? periodoPedido.inicio + '~' + periodoPedido.fim : ''

  useAvisosDoSalao((tipos) => {
    if (mudouAEquipe(tipos)) setVersaoDaEquipe((atual) => atual + 1)
    setRecarga((atual) => atual + 1)
  })

  useEffect(() => {
    async function carregarAtivos() {
      try {
        setAtivos(await listarProfissionaisAtivos())
      } catch {
        setAtivos((atual) => atual || [])
      }
    }
    carregarAtivos()
  }, [versaoDaEquipe])

  useEffect(() => {
    if (tipo === 'datas' && errosDoPeriodo(de, ate)) return
    let atual = true
    const emSegundoPlano = recarga !== recargaVista.current
    recargaVista.current = recarga
    async function carregar() {
      try {
        const dados = await buscarResumo(tipo, tipo === 'datas' ? de : data, filtro, ate)
        if (atual) {
          setResumo({ ...dados, chave: tipo + '|' + (tipo === 'datas' ? de + '~' + ate : data) + '|' + filtro })
          setErro(null)
        }
      } catch (problema) {
        if (atual && !emSegundoPlano) setErro(codigoDoProblema(problema))
      }
    }
    carregar()
    return () => {
      atual = false
    }
  }, [tipo, data, de, ate, filtro, tentativa, recarga])

  useEffect(() => {
    if (!mostraCaixa || !chaveDoCaixa) return
    let atual = true
    const [inicio, fim] = chaveDoCaixa.split('~')
    buscarCaixa(inicio, fim)
      .then((dados) => {
        if (!atual) return
        setCaixa({ ...dados, chave: chaveDoCaixa })
        setErroDoCaixa(null)
      })
      .catch((problema) => {
        if (atual) setErroDoCaixa({ chave: chaveDoCaixa, codigo: codigoDoProblema(problema) })
      })
    return () => {
      atual = false
    }
  }, [mostraCaixa, chaveDoCaixa, tentativaDoCaixa, recarga])

  const carregado = (!porDatas || datasProntas) && resumo && resumo.chave === chave
  const noPeriodoAtual = porDatas || (carregado && hoje >= resumo.periodo.inicio && hoje <= resumo.periodo.fim)
  const caixaDoPeriodo = caixa && caixa.chave === chaveDoCaixa ? caixa : null
  const erroDoCaixaAgora = erroDoCaixa && erroDoCaixa.chave === chaveDoCaixa ? erroDoCaixa.codigo : null
  const caixaNaTela = mostraCaixa && chaveDoCaixa && (
    <CaixaDoSalao
      caixa={caixaDoPeriodo}
      erro={erroDoCaixaAgora}
      mesDoPeriodo={periodoPedido ? periodoPedido.inicio.slice(0, 7) : ''}
      aoTentarDeNovo={() => {
        setErroDoCaixa(null)
        setTentativaDoCaixa((atual) => atual + 1)
      }}
    />
  )
  const avisoDoCaixa = ehDono && !mostraCaixa && (
    <Card>
      <p className="text-texto-suave">Entradas, saídas e saldo do salão aparecem em Todos.</p>
      <Botao variante="secundario" larguraTotal aoClicar={() => setSoEu(false)}>
        Ver em Todos
      </Botao>
    </Card>
  )

  function escolherTipo(novo) {
    setTipo(novo)
    setData(hoje)
  }

  const nomeDoPeriodo = { dia: 'dia', semana: 'semana', mes: 'mês', datas: 'datas' }[tipo]
  const maiorQuantidade = carregado && resumo.servicos.length > 0 ? resumo.servicos[0].quantidade : 0
  const maiorForma = carregado ? Math.max(0, ...resumo.formas.map((forma) => forma.total)) : 0

  return (
    <>
      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap gap-2" role="group" aria-label="Período">
          {tiposDePeriodo.map((opcao) => (
            <Chip key={opcao.valor} selecionado={tipo === opcao.valor} aoClicar={() => escolherTipo(opcao.valor)}>
              {opcao.rotulo}
            </Chip>
          ))}
        </div>

        {porDatas && (
          <div className="flex flex-col gap-2">
            <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,9rem),1fr))] gap-3">
              <CampoTexto
                id="resumo-de"
                rotulo="De"
                tipo="date"
                valor={de}
                aoMudar={setDe}
                idDoErroExterno={erroDasDatas ? 'resumo-erro-datas' : undefined}
              />
              <CampoTexto
                id="resumo-ate"
                rotulo="Até"
                tipo="date"
                valor={ate}
                aoMudar={setAte}
                idDoErroExterno={erroDasDatas ? 'resumo-erro-datas' : undefined}
              />
            </div>
            {erroDasDatas && <MensagemErro id="resumo-erro-datas" texto={erroDasDatas} />}
          </div>
        )}

        <div className={porDatas ? 'hidden' : 'flex items-center gap-2'}>
          <button
            type="button"
            onClick={() => setData((atual) => andarNoPeriodo(tipo, atual, -1))}
            aria-label={'Período anterior (' + nomeDoPeriodo + ')'}
            className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie"
          >
            <ChevronLeft className="size-6" aria-hidden="true" />
          </button>
          <h2 className="min-w-0 flex-1 text-center text-lg leading-tight font-semibold" aria-live="polite">
            {carregado && !porDatas ? resumo.periodo.titulo : ' '}
          </h2>
          <button
            type="button"
            onClick={() => setData((atual) => andarNoPeriodo(tipo, atual, 1))}
            aria-label={'Próximo período (' + nomeDoPeriodo + ')'}
            className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie"
          >
            <ChevronRight className="size-6" aria-hidden="true" />
          </button>
        </div>
        {porDatas && carregado && (
          <h2 className="text-center text-lg leading-tight font-semibold" aria-live="polite">
            {resumo.periodo.titulo}
          </h2>
        )}
        {carregado && !noPeriodoAtual && (
          <button
            type="button"
            onClick={() => setData(hoje)}
            className="flex min-h-12 items-center justify-center gap-1 self-center px-2 font-semibold text-principal underline underline-offset-4"
          >
            <RotateCcw className="size-5" aria-hidden="true" />
            Voltar para o período atual
          </button>
        )}

        {podeVerTodos && (
          <div className="flex flex-wrap gap-2" role="group" aria-label="Profissionais">
            <Chip aoClicar={() => setSoEu(true)} selecionado={soEu}>
              Só eu
            </Chip>
            <Chip aoClicar={() => setSoEu(false)} selecionado={!soEu}>
              Todos
            </Chip>
          </div>
        )}
        {erro && (
          <ErroAoCarregar
            codigo={erro}
            aoTentarDeNovo={() => {
              setErro(null)
              setTentativa(tentativa + 1)
            }}
          />
        )}
      </div>

      <p className="sr-only" role="status">
        {carregado ? '' : 'Carregando resumo'}
      </p>

      {!carregado && !erroDasDatas && (
        <div className="grid grid-cols-2 gap-3">
          <Esqueleto classes="col-span-2 h-24" />
          <Esqueleto classes="h-24" />
          <Esqueleto classes="h-24" />
        </div>
      )}

      {carregado && resumo.vazio && (
        <Card>
          <p className="font-semibold">Nenhum agendamento neste período.</p>
          <p className="text-texto-suave">
            {porDatas
              ? 'Não há atendimentos, faltas nem cancelamentos ' + (soEu ? 'seus ' : '') + 'entre as datas escolhidas.'
              : 'Não há atendimentos, faltas nem cancelamentos ' +
                (soEu ? 'seus ' : '') +
                'em ' +
                resumo.periodo.titulo.toLowerCase() +
                '. Use as setas para ver outro período.'}
          </p>
        </Card>
      )}

      {carregado && resumo.vazio && caixaNaTela}
      {carregado && resumo.vazio && avisoDoCaixa}

      {carregado && !resumo.vazio && (
        <>
          <section className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,8.5rem),1fr))] gap-3" aria-label="Números do período">
            <CardDeNumero
              largo
              titulo="Faturamento"
              valor={formatarPreco(resumo.faturamento)}
              detalhe={'soma de ' + plural(resumo.concluidos, 'atendimento concluído', 'atendimentos concluídos')}
            />
            <CardDeNumero titulo="Concluídos" valor={resumo.concluidos} />
            <CardDeNumero
              titulo="Ticket médio"
              valor={resumo.concluidos > 0 ? formatarPreco(resumo.ticketMedio) : '—'}
            />
            <CardDeNumero
              titulo="Faltas"
              valor={resumo.faltas}
              detalhe={
                resumo.concluidos + resumo.faltas > 0
                  ? resumo.percentualDeFaltas + '% dos que deviam acontecer'
                  : 'nenhum atendimento passou'
              }
            />
            <CardDeNumero titulo="Cancelamentos" valor={resumo.cancelamentos} />
          </section>

          {caixaNaTela}
          {avisoDoCaixa}

          <section className="flex flex-col gap-2">
            <h2 className="text-2xl font-semibold">Previsto</h2>
            <Card>
              {resumo.previstos > 0 ? (
                <>
                  <p className="text-xl font-semibold">{resumo.valorPrevisto}</p>
                  <p className="text-texto-suave">
                    {plural(resumo.previstos, 'agendamento ainda marcado', 'agendamentos ainda marcados')} neste período.
                  </p>
                </>
              ) : (
                <p className="text-texto-suave">Nenhum agendamento ainda marcado neste período.</p>
              )}
            </Card>
          </section>

          <section className="flex flex-col gap-3" aria-labelledby="titulo-avaliacoes">
            <h2 id="titulo-avaliacoes" className="text-2xl font-semibold">
              Avaliações
            </h2>
            {resumo.avaliacoes.total === 0 ? (
              <p className="text-texto-suave">Nenhuma avaliação dos atendimentos deste período.</p>
            ) : (
              <>
                <Card>
                  <p className="flex flex-wrap items-center gap-3">
                    <span className="text-4xl font-semibold">{textoDaMedia(resumo.avaliacoes.media)}</span>
                    <Star className="size-8 fill-destaque text-destaque" aria-hidden="true" />
                    <span className="sr-only">de 5</span>
                  </p>
                  <p className="text-texto-suave">média de {plural(resumo.avaliacoes.total, 'avaliação', 'avaliações')}</p>
                </Card>
                <ul className="flex flex-col gap-3">
                  {resumo.avaliacoes.porNota.map((nota) => (
                    <Barra
                      key={nota.valor}
                      nome={nota.valor + ' · ' + nota.nome}
                      valor={nota.quantidade}
                      maximo={Math.max(...resumo.avaliacoes.porNota.map((item) => item.quantidade))}
                      texto={String(nota.quantidade)}
                    />
                  ))}
                </ul>
                {resumo.avaliacoes.comentarios.length > 0 && (
                  <>
                    <h3 className="text-xl font-semibold">Últimos comentários</h3>
                    <ul className="flex flex-col gap-3">
                      {resumo.avaliacoes.comentarios.map((avaliacao) => (
                        <li
                          key={avaliacao.agendamento_id}
                          className="flex flex-col gap-1 rounded-2xl border-2 border-borda bg-superficie p-3"
                        >
                          <EstrelasDaNota nota={avaliacao.nota} pequenas />
                          <p className="whitespace-pre-line">"{avaliacao.comentario}"</p>
                          <p className="text-texto-suave">
                            {avaliacao.cliente} · {formatarDataCurta(partesEmSaoPaulo(avaliacao.atendimento_em).data)}
                            {podeVerTodos && !soEu && avaliacao.profissional ? ' · com ' + avaliacao.profissional.split(' ')[0] : ''}
                          </p>
                        </li>
                      ))}
                    </ul>
                  </>
                )}
              </>
            )}
          </section>

          <section className="flex flex-col gap-3">
            <h2 className="text-2xl font-semibold">Serviços mais pedidos</h2>
            {resumo.servicos.length === 0 ? (
              <p className="text-texto-suave">Nenhum atendimento concluído neste período.</p>
            ) : (
              <>
                <ul className="flex flex-col gap-3">
                  {resumo.servicos.map((servico) => (
                    <Barra
                      key={servico.nome}
                      nome={servico.nome}
                      valor={servico.quantidade}
                      maximo={maiorQuantidade}
                      texto={servico.quantidade + '× · ' + formatarPreco(servico.valor)}
                    />
                  ))}
                </ul>
                <p className="text-texto-suave">Entre os atendimentos concluídos, com o valor cobrado.</p>
              </>
            )}
          </section>

          {podeVerTodos && !soEu && (
            <section className="flex flex-col gap-3">
              <h2 className="text-2xl font-semibold">Por profissional</h2>
              <ul className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,8.5rem),1fr))] gap-3">
                {resumo.porProfissional.map((profissional) => (
                  <li key={profissional.id} className="flex flex-col gap-1 rounded-2xl border-2 border-borda bg-superficie p-3">
                    <span className="font-semibold">
                      {profissional.nome.split(' ')[0]}
                      {profissional.ativo ? '' : ' (desativado)'}
                    </span>
                    <span className="text-xl font-semibold">{formatarPreco(profissional.faturamento)}</span>
                    <span className="text-texto-suave">
                      {plural(profissional.concluidos, 'atendimento', 'atendimentos')}
                    </span>
                  </li>
                ))}
              </ul>
            </section>
          )}

          <section className="flex flex-col gap-3">
            <h2 className="text-2xl font-semibold">Formas recebidas</h2>
            <ul className="flex flex-col gap-3">
              {resumo.formas.map((forma) => (
                <Barra
                  key={forma.forma}
                  nome={forma.rotulo}
                  valor={forma.total}
                  maximo={maiorForma}
                  texto={formatarPreco(forma.total)}
                />
              ))}
            </ul>
            {resumo.semForma.length > 0 && (
              <>
                <p className="text-texto-suave">
                  "Não informado" são atendimentos concluídos sem a forma, como os concluídos automaticamente.
                </p>
                <Botao variante="secundario" larguraTotal aoClicar={() => setVendoSemForma(true)}>
                  <Wallet className="size-5" aria-hidden="true" />
                  {textoDoBotaoSemForma(resumo.semForma.length)}
                </Botao>
              </>
            )}
          </section>

          <SemFormaInformada
            aberto={vendoSemForma}
            lista={resumo.semForma}
            mostrarProfissional={filtro === null && podeVerTodos}
            aoFechar={() => setVendoSemForma(false)}
            aoMudar={() => setRecarga((atual) => atual + 1)}
          />
        </>
      )}
    </>
  )
}

export default Resumo
