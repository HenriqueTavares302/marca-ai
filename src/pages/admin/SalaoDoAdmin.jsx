import { useEffect, useRef, useState } from 'react'
import { ArrowLeft, BadgeCheck, CalendarPlus, History, Repeat, Tag, Wallet } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Chip from '../../components/Chip.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import PagamentosDoSalao from './PagamentosDoSalao.jsx'
import SituacaoDoSalao from './SituacaoDoSalao.jsx'
import { estenderTeste, mudarIsencao, mudarPeriodo, mudarPreco, registrarPagamento } from '../../data/supabase/admin.js'
import { diasParaEstender, errosDoAcesso, formasDoPagamento, lerValorEmReais, mensagemDoAdmin, valorParaOCampo } from '../../utils/admin.js'
import { hojeEmSaoPaulo, somarDias } from '../../utils/fuso.js'

const titulos = {
  pagamento: 'Registrar pagamento',
  preco: 'Mudar preço',
  periodo: 'Mudar período',
  isentar: 'Isentar o salão?',
  tirar_isencao: 'Tirar a isenção',
  teste: 'Estender o teste',
}

function SalaoDoAdmin({ salao, aoMudar, aoVoltar }) {
  const titulo = useRef(null)
  const [acao, setAcao] = useState(null)
  const [campos, setCampos] = useState({})
  const [erro, setErro] = useState('')
  const [enviando, setEnviando] = useState(false)
  const [mensagem, setMensagem] = useState('')
  const [historicoAberto, setHistoricoAberto] = useState(false)
  const [versaoDoHistorico, setVersaoDoHistorico] = useState(0)

  useEffect(() => {
    titulo.current.focus()
  }, [])

  const hoje = hojeEmSaoPaulo()
  const isenta = salao.status === 'isenta'
  const semAssinatura = salao.status === 'sem_assinatura'
  const temPrecoCombinado = salao.preco_personalizado !== null && salao.preco_personalizado !== undefined
  const podeEstender = salao.status === 'teste' || (salao.status === 'atrasada' && !salao.ultimo_pagamento)

  function abrir(nova) {
    setErro('')
    setMensagem('')
    if (nova === 'pagamento') setCampos({ valor: valorParaOCampo(salao.valor_da_proxima_cobranca), data: hoje, forma: '' })
    if (nova === 'preco') setCampos({ preco: valorParaOCampo(salao.preco_personalizado) })
    if (nova === 'periodo') setCampos({ periodo: salao.periodo === 'anual' ? 'mensal' : 'anual', preco: '' })
    if (nova === 'tirar_isencao') setCampos({ vencimento: somarDias(hoje, 30) })
    if (nova === 'teste') setCampos({ dias: '7' })
    if (nova === 'isentar') setCampos({})
    setAcao(nova)
  }

  function mudarCampo(nome, valor) {
    setCampos({ ...campos, [nome]: valor })
  }

  async function enviar(pedido, sucesso) {
    if (enviando) return
    setErro('')
    setEnviando(true)
    const resultado = await pedido()
    setEnviando(false)
    if (resultado.erro) {
      if (!errosDoAcesso.includes(resultado.erro)) setErro(mensagemDoAdmin(resultado.erro))
      return
    }
    setAcao(null)
    setMensagem(sucesso)
    setVersaoDoHistorico(versaoDoHistorico + 1)
    aoMudar()
  }

  function confirmar(evento) {
    evento.preventDefault()
    if (acao === 'pagamento') {
      const valor = lerValorEmReais(campos.valor)
      if (valor === null) return setErro(mensagemDoAdmin('valor_invalido'))
      if (!campos.data || campos.data > hoje || campos.data < somarDias(hoje, -366)) return setErro(mensagemDoAdmin('data_invalida'))
      if (!campos.forma) return setErro(mensagemDoAdmin('forma_invalida'))
      return enviar(() => registrarPagamento(salao.salao_id, valor, campos.data, campos.forma), 'Pagamento registrado.')
    }
    if (acao === 'preco') {
      const preco = lerValorEmReais(campos.preco)
      if (preco === null) return setErro(mensagemDoAdmin('preco_invalido'))
      return enviar(() => mudarPreco(salao.salao_id, preco), 'Preço combinado salvo.')
    }
    if (acao === 'periodo') {
      let preco = null
      if (temPrecoCombinado) {
        preco = lerValorEmReais(campos.preco)
        if (preco === null) return setErro(mensagemDoAdmin('preco_obrigatorio'))
      }
      return enviar(() => mudarPeriodo(salao.salao_id, campos.periodo, preco), 'Período mudado.')
    }
    if (acao === 'isentar') {
      return enviar(() => mudarIsencao(salao.salao_id, true, null), 'Salão isento.')
    }
    if (acao === 'tirar_isencao') {
      if (!campos.vencimento || campos.vencimento < hoje || campos.vencimento > somarDias(hoje, 366)) {
        return setErro(mensagemDoAdmin('vencimento_invalido'))
      }
      return enviar(() => mudarIsencao(salao.salao_id, false, campos.vencimento), 'Isenção retirada.')
    }
    if (acao === 'teste') {
      const dias = Number(campos.dias)
      if (!Number.isInteger(dias) || dias < 1 || dias > 90) return setErro(mensagemDoAdmin('dias_invalidos'))
      return enviar(() => estenderTeste(salao.salao_id, dias), 'Teste estendido.')
    }
  }

  function voltarAoPrecoDaTabela() {
    enviar(() => mudarPreco(salao.salao_id, null), 'O salão voltou ao preço da tabela.')
  }

  return (
    <section className="flex flex-col gap-4">
      <button
        type="button"
        onClick={aoVoltar}
        className="flex min-h-12 items-center gap-2 self-start font-semibold text-principal underline underline-offset-4"
      >
        <ArrowLeft className="size-5" aria-hidden="true" />
        Voltar para os salões
      </button>

      <div className="flex flex-col gap-1">
        <h1 ref={titulo} tabIndex={-1} className="text-3xl font-semibold">
          {salao.nome}
        </h1>
        <p className="text-texto-suave break-all">/{salao.slug}</p>
      </div>

      <div className="rounded-2xl border-2 border-borda bg-superficie p-4">
        <SituacaoDoSalao salao={salao} />
      </div>

      {mensagem && (
        <p role="status" className="font-semibold text-principal">
          {mensagem}
        </p>
      )}

      {!semAssinatura && (
        <div className="flex flex-col gap-2">
          {!isenta && (
            <Botao larguraTotal aoClicar={() => abrir('pagamento')}>
              <Wallet className="size-5" aria-hidden="true" />
              Registrar pagamento
            </Botao>
          )}
          {!isenta && (
            <Botao variante="secundario" larguraTotal aoClicar={() => abrir('preco')}>
              <Tag className="size-5" aria-hidden="true" />
              Mudar preço
            </Botao>
          )}
          {!isenta && (
            <Botao variante="secundario" larguraTotal aoClicar={() => abrir('periodo')}>
              <Repeat className="size-5" aria-hidden="true" />
              Mudar período
            </Botao>
          )}
          {podeEstender && (
            <Botao variante="secundario" larguraTotal aoClicar={() => abrir('teste')}>
              <CalendarPlus className="size-5" aria-hidden="true" />
              Estender teste
            </Botao>
          )}
          <Botao variante="secundario" larguraTotal aoClicar={() => abrir(isenta ? 'tirar_isencao' : 'isentar')}>
            <BadgeCheck className="size-5" aria-hidden="true" />
            {isenta ? 'Tirar isenção' : 'Isentar'}
          </Botao>
          <Botao
            variante="secundario"
            larguraTotal
            aoClicar={() => {
              setMensagem('')
              setHistoricoAberto(!historicoAberto)
            }}
          >
            <History className="size-5" aria-hidden="true" />
            {historicoAberto ? 'Esconder histórico de pagamentos' : 'Histórico de pagamentos'}
          </Botao>
        </div>
      )}

      {historicoAberto && (
        <PagamentosDoSalao
          key={versaoDoHistorico}
          salaoId={salao.salao_id}
          aoMudar={aoMudar}
        />
      )}

      <Dialogo aberto={acao !== null} titulo={titulos[acao] || ''} aoFechar={() => setAcao(null)}>
        <form noValidate onSubmit={confirmar} className="flex flex-col gap-4">
          {acao === 'pagamento' && (
            <>
              {salao.cobranca_aberta && (
                <p className="rounded-xl bg-fundo p-3 font-semibold">
                  Este salão tem uma cobrança aberta no Asaas. Registrar à mão cancela essa cobrança.
                </p>
              )}
              <CampoTexto
                rotulo="Valor (R$)"
                valor={campos.valor}
                aoMudar={(texto) => mudarCampo('valor', texto)}
                modoDeEntrada="decimal"
                limite={12}
                ajuda="Já vem com o valor da próxima cobrança."
              />
              <CampoTexto
                rotulo="Pago em"
                tipo="date"
                valor={campos.data}
                aoMudar={(texto) => mudarCampo('data', texto)}
                minimo={somarDias(hoje, -366)}
                maximo={hoje}
              />
              <fieldset className="flex flex-col gap-2">
                <legend className="font-medium">Forma</legend>
                <div className="flex flex-wrap gap-2">
                  {formasDoPagamento.map((forma) => (
                    <Chip key={forma.valor} selecionado={campos.forma === forma.valor} aoClicar={() => mudarCampo('forma', forma.valor)}>
                      {forma.rotulo}
                    </Chip>
                  ))}
                </div>
              </fieldset>
              <p className="text-texto-suave">O vencimento passa para o próximo período e a assinatura fica ativa.</p>
            </>
          )}

          {acao === 'preco' && (
            <>
              <CampoTexto
                rotulo={'Preço combinado (R$ por ' + (salao.periodo === 'anual' ? 'ano' : 'mês') + ')'}
                valor={campos.preco}
                aoMudar={(texto) => mudarCampo('preco', texto)}
                modoDeEntrada="decimal"
                limite={12}
                ajuda="Vale para as próximas cobranças, no lugar do preço da tabela."
              />
              {temPrecoCombinado && (
                <Botao variante="secundario" larguraTotal carregando={enviando} aoClicar={voltarAoPrecoDaTabela}>
                  Voltar ao preço da tabela
                </Botao>
              )}
            </>
          )}

          {acao === 'periodo' && (
            <>
              <fieldset className="flex flex-col gap-2">
                <legend className="font-medium">Novo período</legend>
                <div className="flex flex-wrap gap-2">
                  {['mensal', 'anual'].map((periodo) => (
                    <Chip key={periodo} selecionado={campos.periodo === periodo} aoClicar={() => mudarCampo('periodo', periodo)}>
                      {periodo === 'mensal' ? 'Mensal' : 'Anual'}
                    </Chip>
                  ))}
                </div>
              </fieldset>
              {temPrecoCombinado && (
                <CampoTexto
                  rotulo={'Preço combinado do novo período (R$ por ' + (campos.periodo === 'anual' ? 'ano' : 'mês') + ')'}
                  valor={campos.preco}
                  aoMudar={(texto) => mudarCampo('preco', texto)}
                  modoDeEntrada="decimal"
                  limite={12}
                />
              )}
              <p className="text-texto-suave">Vale a partir do próximo vencimento.</p>
            </>
          )}

          {acao === 'isentar' && (
            <p className="text-texto-suave">O salão deixa de ser cobrado e nunca é bloqueado. Dá para tirar a isenção depois.</p>
          )}

          {acao === 'tirar_isencao' && (
            <CampoTexto
              rotulo="Próximo vencimento"
              tipo="date"
              valor={campos.vencimento}
              aoMudar={(texto) => mudarCampo('vencimento', texto)}
              minimo={hoje}
              maximo={somarDias(hoje, 366)}
              ajuda="A assinatura volta a ser cobrada a partir desta data."
            />
          )}

          {acao === 'teste' && (
            <>
              <div className="flex flex-wrap gap-2">
                {diasParaEstender.map((dias) => (
                  <Chip key={dias} selecionado={campos.dias === String(dias)} aoClicar={() => mudarCampo('dias', String(dias))}>
                    {dias} dias
                  </Chip>
                ))}
              </div>
              <CampoTexto
                rotulo="Dias a mais"
                valor={campos.dias}
                aoMudar={(texto) => mudarCampo('dias', texto.replace(/\D/g, '').slice(0, 2))}
                modoDeEntrada="numeric"
                limite={2}
                ajuda="De 1 a 90 dias, somados ao vencimento atual."
              />
            </>
          )}

          {erro && (
            <div role="alert">
              <MensagemErro texto={erro} />
            </div>
          )}

          <div className="flex flex-col gap-2">
            <Botao variante="secundario" larguraTotal aoClicar={() => setAcao(null)}>
              Voltar
            </Botao>
            <Botao tipo="submit" larguraTotal carregando={enviando}>
              {acao === 'isentar' ? 'Isentar' : 'Confirmar'}
            </Botao>
          </div>
        </form>
      </Dialogo>
    </section>
  )
}

export default SalaoDoAdmin
