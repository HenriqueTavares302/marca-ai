import { useEffect, useRef, useState } from 'react'
import { BadgeCheck, ChevronDown, ChevronLeft, ChevronRight, CircleDollarSign, RotateCcw } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import Chip from '../../components/Chip.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import OpcaoDeEscolha from '../../components/OpcaoDeEscolha.jsx'
import PainelInferior from '../../components/PainelInferior.jsx'
import { buscarComissoes, desfazerPagamentoDeComissao, pagarComissao } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { useAvisosDoSalao } from '../../hooks/useAvisosDoSalao.js'
import {
  dataCurta,
  mensagemDoErroDaComissao,
  plural,
  textoDoAtendimento,
  textoDoIntervalo,
  textoDoPercentual,
  tiposDoPeriodoDaComissao,
} from '../../utils/comissao.js'
import { errosDoPeriodo, formasDaDespesa } from '../../utils/despesas.js'
import { formatarDataCurta, formatarPreco } from '../../utils/formatos.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo } from '../../utils/fuso.js'
import { andarNoPeriodo, periodoDoResumo } from '../../utils/resumo.js'
import { papelLogado } from '../../utils/sessao.js'

function textoDaRegraNoCartao(profissional) {
  if (profissional.padrao === null && !profissional.temPorServico) return 'Sem comissão configurada'
  const base = profissional.padrao === null ? 'Sem comissão padrão' : 'Padrão de ' + textoDoPercentual(profissional.padrao)
  return base + (profissional.temPorServico ? ' · outro percentual em alguns serviços' : '')
}

function Linha({ rotulo, valor, forte = false }) {
  return (
    <span className="flex flex-wrap items-baseline justify-between gap-x-3">
      <span className="text-texto-suave">{rotulo}</span>
      <span className={forte ? 'text-2xl font-semibold' : 'font-semibold'}>{valor}</span>
    </span>
  )
}

function Atendimento({ atendimento }) {
  const partes = partesEmSaoPaulo(atendimento.inicio)
  return (
    <li className="flex flex-col gap-1 rounded-2xl border-2 border-borda bg-fundo p-3">
      <span className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <span className="font-semibold">
          {formatarDataCurta(partes.data)} · {partes.hora}
        </span>
        {atendimento.calculada && atendimento.comissao > 0 && (
          <Chip icone={atendimento.paga ? BadgeCheck : CircleDollarSign}>{atendimento.paga ? 'Paga' : 'A pagar'}</Chip>
        )}
      </span>
      <span className="break-words">{atendimento.cliente}</span>
      <span className="text-texto-suave break-words">{atendimento.servicos || 'Sem serviço'}</span>
      <span className="text-texto-suave">Cobrado {formatarPreco(atendimento.valorCobrado)}</span>
      <span className="font-semibold">{textoDoAtendimento(atendimento)}</span>
    </li>
  )
}

function CartaoDoProfissional({ profissional, atendimentos, ehDono, aoPagar }) {
  const [aberto, setAberto] = useState(false)
  const idDaLista = 'atendimentos-da-comissao-' + profissional.id
  return (
    <li className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-3">
      <span className="flex flex-col">
        <span className="text-xl font-semibold break-words">
          {profissional.nome}
          {!profissional.ativo && <span className="font-normal text-texto-suave"> (desativado)</span>}
        </span>
        <span className="text-texto-suave">{textoDaRegraNoCartao(profissional)}</span>
      </span>
      <span className="flex flex-col gap-1">
        <Linha rotulo="Atendimentos concluídos" valor={profissional.atendimentos} />
        <Linha rotulo="Total cobrado" valor={formatarPreco(profissional.totalCobrado)} />
        <Linha rotulo="Comissão" valor={formatarPreco(profissional.comissao)} forte />
        {profissional.comissao > 0 && (
          <>
            <Linha rotulo="Já paga" valor={formatarPreco(profissional.paga)} />
            <Linha rotulo="Falta pagar" valor={formatarPreco(profissional.aPagar)} />
          </>
        )}
      </span>
      {ehDono && profissional.aPagar > 0 && (
        <Botao larguraTotal aoClicar={() => aoPagar(profissional)}>
          <BadgeCheck className="size-5" aria-hidden="true" />
          Marcar como paga
        </Botao>
      )}
      {atendimentos.length > 0 && (
        <button
          type="button"
          onClick={() => setAberto(!aberto)}
          aria-expanded={aberto}
          aria-controls={idDaLista}
          className="flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-texto-suave px-4 font-semibold"
        >
          {aberto ? 'Esconder atendimentos' : 'Ver atendimentos (' + atendimentos.length + ')'}
          <ChevronDown className={`size-5 transition-transform ${aberto ? 'rotate-180' : ''}`} aria-hidden="true" />
        </button>
      )}
      {aberto && (
        <ul id={idDaLista} className="flex flex-col gap-2" aria-label={'Atendimentos de ' + profissional.nome}>
          {atendimentos.map((atendimento) => (
            <Atendimento key={atendimento.id} atendimento={atendimento} />
          ))}
        </ul>
      )}
    </li>
  )
}

function PagarComissao({ pedido, aoVoltar, aoPagar }) {
  const [lancar, setLancar] = useState(true)
  const [forma, setForma] = useState('pix')
  const [carregando, setCarregando] = useState(false)
  const [erro, setErro] = useState('')

  async function confirmar() {
    setCarregando(true)
    setErro('')
    const resultado = await pagarComissao(pedido.profissional.id, pedido.de, pedido.ate, lancar, forma)
    setCarregando(false)
    if (resultado.erro) {
      setErro(mensagemDoErroDaComissao(resultado.erro) || 'Não conseguimos marcar como paga. Tente de novo.')
      return
    }
    aoPagar(resultado, lancar)
  }

  return (
    <div className="flex flex-col gap-4">
      <p>
        Comissão de <span className="font-semibold">{pedido.profissional.nome}</span> de {textoDoIntervalo(pedido.de, pedido.ate)}:{' '}
        <span className="font-semibold">{formatarPreco(pedido.profissional.aPagar)}</span>.
      </p>
      <OpcaoDeEscolha
        tipo="checkbox"
        nome="lancar-despesa-da-comissao"
        valor="sim"
        marcado={lancar}
        aoMarcar={() => setLancar(!lancar)}
        titulo="Lançar nas despesas (Salários)"
        explicacao="Assim o Caixa do salão já conta esse pagamento."
      />
      {lancar && (
        <fieldset className="flex flex-col gap-2">
          <legend className="mb-1 font-semibold">Como foi pago</legend>
          <div className="flex flex-wrap gap-2">
            {formasDaDespesa.map((opcao) => (
              <Chip key={opcao.valor} selecionado={forma === opcao.valor} aoClicar={() => setForma(opcao.valor)}>
                {opcao.rotulo}
              </Chip>
            ))}
          </div>
        </fieldset>
      )}
      {erro && <MensagemErro texto={erro} />}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={carregando} aoClicar={confirmar}>
          Marcar como paga
        </Botao>
      </div>
    </div>
  )
}

function Comissoes() {
  const ehDono = papelLogado() === 'dono'
  const [hoje] = useState(hojeEmSaoPaulo)
  const [tipo, setTipo] = useState('mes')
  const [data, setData] = useState(hojeEmSaoPaulo)
  const [de, setDe] = useState(() => hojeEmSaoPaulo().slice(0, 8) + '01')
  const [ate, setAte] = useState(hojeEmSaoPaulo)
  const [relatorio, setRelatorio] = useState(null)
  const [erro, setErro] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [recarga, setRecarga] = useState(0)
  const recargaVista = useRef(0)
  const [pagando, setPagando] = useState(null)
  const [desfazendo, setDesfazendo] = useState(null)
  const [apagarDespesa, setApagarDespesa] = useState(true)
  const [desfazendoCarregando, setDesfazendoCarregando] = useState(false)
  const [erroAoDesfazer, setErroAoDesfazer] = useState('')
  const [aviso, setAviso] = useState(null)

  const porDatas = tipo === 'datas'
  const erroDasDatas = porDatas ? errosDoPeriodo(de, ate) : ''
  const periodo = porDatas ? (erroDasDatas ? null : periodoDoResumo('datas', de, ate)) : periodoDoResumo(tipo, data)
  const chave = periodo ? periodo.inicio + '~' + periodo.fim : ''

  useAvisosDoSalao(() => setRecarga((atual) => atual + 1))

  useEffect(() => {
    if (!chave) return
    let atual = true
    const emSegundoPlano = recarga !== recargaVista.current
    recargaVista.current = recarga
    const [inicio, fim] = chave.split('~')
    buscarComissoes(inicio, fim)
      .then((dados) => {
        if (!atual) return
        setRelatorio({ ...dados, chave })
        setErro(null)
      })
      .catch((problema) => {
        if (atual && !emSegundoPlano) setErro(codigoDoProblema(problema))
      })
    return () => {
      atual = false
    }
  }, [chave, tentativa, recarga])

  const carregado = relatorio && relatorio.chave === chave
  const noPeriodoAtual = porDatas || (periodo && hoje >= periodo.inicio && hoje <= periodo.fim)
  const nomeDoPeriodo = { semana: 'semana', mes: 'mês', datas: 'datas' }[tipo]
  const nomes = new Map(carregado ? relatorio.profissionais.map((profissional) => [profissional.id, profissional.nome]) : [])

  function escolherTipo(novo) {
    setTipo(novo)
    setData(hoje)
  }

  function aoPagar(resultado, lancou) {
    const nome = pagando.profissional.nome
    setPagando(null)
    setAviso({
      id: Date.now(),
      tipo: 'sucesso',
      mensagem:
        'Comissão de ' +
        nome +
        ' marcada como paga (' +
        formatarPreco(resultado.valor) +
        ').' +
        (lancou ? ' A despesa entrou em Salários.' : ''),
    })
    setRecarga((atual) => atual + 1)
  }

  async function confirmarDesfazer() {
    setDesfazendoCarregando(true)
    setErroAoDesfazer('')
    const resultado = await desfazerPagamentoDeComissao(desfazendo.id, Boolean(desfazendo.despesaId) && apagarDespesa)
    setDesfazendoCarregando(false)
    if (resultado.erro) {
      setErroAoDesfazer(mensagemDoErroDaComissao(resultado.erro) || 'Não conseguimos desfazer. Tente de novo.')
      if (resultado.erro === 'nao_encontrado') setRecarga((atual) => atual + 1)
      return
    }
    setDesfazendo(null)
    setAviso({
      id: Date.now(),
      tipo: 'sucesso',
      mensagem: 'Pagamento desfeito.' + (resultado.despesaApagada ? ' A despesa foi apagada.' : ''),
    })
    setRecarga((atual) => atual + 1)
  }

  return (
    <>
      <p className="text-texto-suave">
        {ehDono
          ? 'Comissão sobre o valor cobrado dos atendimentos concluídos, pelo dia do atendimento.'
          : 'Sua comissão sobre o valor cobrado dos atendimentos concluídos, pelo dia do atendimento.'}
      </p>

      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap gap-2" role="group" aria-label="Período">
          {tiposDoPeriodoDaComissao.map((opcao) => (
            <Chip key={opcao.valor} selecionado={tipo === opcao.valor} aoClicar={() => escolherTipo(opcao.valor)}>
              {opcao.rotulo}
            </Chip>
          ))}
        </div>

        {porDatas && (
          <div className="flex flex-col gap-2">
            <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,9rem),1fr))] gap-3">
              <CampoTexto
                id="comissoes-de"
                rotulo="De"
                tipo="date"
                valor={de}
                aoMudar={setDe}
                idDoErroExterno={erroDasDatas ? 'comissoes-erro-datas' : undefined}
              />
              <CampoTexto
                id="comissoes-ate"
                rotulo="Até"
                tipo="date"
                valor={ate}
                aoMudar={setAte}
                idDoErroExterno={erroDasDatas ? 'comissoes-erro-datas' : undefined}
              />
            </div>
            {erroDasDatas && <MensagemErro id="comissoes-erro-datas" texto={erroDasDatas} />}
          </div>
        )}

        {!porDatas && (
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => setData((atual) => andarNoPeriodo(tipo, atual, -1))}
              aria-label={'Período anterior (' + nomeDoPeriodo + ')'}
              className="flex size-12 shrink-0 items-center justify-center rounded-full border-2 border-texto-suave bg-superficie"
            >
              <ChevronLeft className="size-6" aria-hidden="true" />
            </button>
            <h2 className="min-w-0 flex-1 text-center text-lg leading-tight font-semibold" aria-live="polite">
              {periodo.titulo}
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
        )}
        {porDatas && periodo && (
          <h2 className="text-center text-lg leading-tight font-semibold" aria-live="polite">
            {periodo.titulo}
          </h2>
        )}
        {!noPeriodoAtual && (
          <button
            type="button"
            onClick={() => setData(hoje)}
            className="flex min-h-12 items-center justify-center gap-1 self-center px-2 font-semibold text-principal underline underline-offset-4"
          >
            <RotateCcw className="size-5" aria-hidden="true" />
            Voltar para o período atual
          </button>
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
        {carregado || erroDasDatas ? '' : 'Carregando comissões'}
      </p>

      {!carregado && !erroDasDatas && !erro && (
        <>
          <Esqueleto classes="h-48 w-full" />
          <Esqueleto classes="h-48 w-full" />
        </>
      )}

      {carregado && (
        <>
          <section className="flex flex-col gap-3" aria-labelledby="titulo-comissoes">
            <h2 id="titulo-comissoes" className="text-2xl font-semibold">
              {ehDono ? 'Por profissional' : 'Sua comissão'}
            </h2>
            {relatorio.profissionais.length === 0 ? (
              <Card>
                <p className="text-texto-suave">Nenhum profissional neste período.</p>
              </Card>
            ) : (
              <ul className="flex flex-col gap-3 lg:grid lg:grid-cols-2 lg:items-start">
                {relatorio.profissionais.map((profissional) => (
                  <CartaoDoProfissional
                    key={profissional.id + '|' + chave}
                    profissional={profissional}
                    atendimentos={relatorio.atendimentos.filter((item) => item.profissionalId === profissional.id)}
                    ehDono={ehDono}
                    aoPagar={(escolhido) => setPagando({ profissional: escolhido, de: periodo.inicio, ate: periodo.fim })}
                  />
                ))}
              </ul>
            )}
          </section>

          <section className="flex flex-col gap-3" aria-labelledby="titulo-pagamentos">
            <h2 id="titulo-pagamentos" className="text-2xl font-semibold">
              Pagamentos
            </h2>
            {relatorio.pagamentos.length === 0 ? (
              <Card>
                <p className="text-texto-suave">Nenhum pagamento de comissão neste período.</p>
              </Card>
            ) : (
              <ul className="flex flex-col gap-3">
                {relatorio.pagamentos.map((pagamento) => (
                  <li key={pagamento.id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda bg-superficie p-3">
                    <span className="flex flex-wrap items-baseline justify-between gap-x-3">
                      <span className="font-semibold break-words">{nomes.get(pagamento.profissionalId) || 'Profissional'}</span>
                      <span className="text-lg font-semibold">{formatarPreco(pagamento.valor)}</span>
                    </span>
                    <span className="text-texto-suave">
                      {textoDoIntervalo(pagamento.de, pagamento.ate)} · {plural(pagamento.quantidade, 'atendimento', 'atendimentos')}
                    </span>
                    <span className="text-texto-suave">
                      Pago em {dataCurta(partesEmSaoPaulo(pagamento.pagoEm).data)}
                      {ehDono && pagamento.despesaId ? ' · lançado nas despesas' : ''}
                    </span>
                    {ehDono && (
                      <Botao
                        variante="secundario"
                        larguraTotal
                        aoClicar={() => {
                          setApagarDespesa(true)
                          setErroAoDesfazer('')
                          setDesfazendo(pagamento)
                        }}
                      >
                        Desfazer pagamento
                      </Botao>
                    )}
                  </li>
                ))}
              </ul>
            )}
          </section>
        </>
      )}

      <PainelInferior aberto={pagando !== null} titulo="Marcar como paga" aoFechar={() => setPagando(null)}>
        {pagando && <PagarComissao pedido={pagando} aoVoltar={() => setPagando(null)} aoPagar={aoPagar} />}
      </PainelInferior>

      <Dialogo aberto={desfazendo !== null} titulo="Desfazer este pagamento?" aoFechar={() => setDesfazendo(null)}>
        {desfazendo && (
          <>
            <p className="text-texto-suave">
              {desfazendo.quantidade === 1
                ? 'O atendimento volta a ficar como "a pagar".'
                : 'Os ' + desfazendo.quantidade + ' atendimentos voltam a ficar como "a pagar".'}
            </p>
            {desfazendo.despesaId && (
              <OpcaoDeEscolha
                tipo="checkbox"
                nome="apagar-despesa-da-comissao"
                valor="sim"
                marcado={apagarDespesa}
                aoMarcar={() => setApagarDespesa(!apagarDespesa)}
                titulo="Apagar também a despesa lançada"
                explicacao={'A despesa de ' + formatarPreco(desfazendo.valor) + ' em Salários.'}
              />
            )}
            {erroAoDesfazer && <MensagemErro texto={erroAoDesfazer} />}
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setDesfazendo(null)}>
                Voltar
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={desfazendoCarregando} aoClicar={confirmarDesfazer}>
                Desfazer pagamento
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default Comissoes
