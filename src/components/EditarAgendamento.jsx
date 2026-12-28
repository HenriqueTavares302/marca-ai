import { useEffect, useRef, useState } from 'react'
import { CalendarClock, Plus, Save, UserPen, UserRoundSearch, X } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import Chip from './Chip.jsx'
import EscolhaDaFormaRecebida from './EscolhaDaFormaRecebida.jsx'
import MensagemErro from './MensagemErro.jsx'
import PrecoDoServico from './PrecoDoServico.jsx'
import {
  editarAgendamento,
  informarFormaRecebida,
  listarClientes,
  listarServicosComVariacoes,
  previaDaEdicao,
  salvarCliente,
} from '../data/consultas.js'
import { textoDoAniversario } from '../utils/aniversario.js'
import { apenasDigitosDoCelular, avisoDoNoveNoCelular, completarCelular, filtrarClientes, formatarCelular } from '../utils/cliente.js'
import {
  chaveDosItens,
  erroDoValor,
  mensagemDoErroDaEdicao,
  modoAoDigitar,
  nomeDoItem,
  perdeOPix,
  precoDaTabelaGuardado,
  valorInicial,
  valorParaOBanco,
} from '../utils/edicao.js'
import { formatarDuracao, formatarPreco } from '../utils/formatos.js'
import { formaValida, mensagemDoErroDaForma } from '../utils/formaRecebida.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'
import { precoParaMostrar } from '../utils/precos.js'
import { podeRemarcar } from '../utils/repeticao.js'
import { lerPreco, textoDoPreco } from '../utils/servico.js'

function Bloco({ titulo, children }) {
  return (
    <section className="flex flex-col gap-2 border-t-2 border-borda pt-3">
      <h3 className="text-lg font-semibold">{titulo}</h3>
      {children}
    </section>
  )
}

function opcoesDeServico(servicos, profissionalId, escolhidos) {
  const opcoes = []
  for (const servico of servicos) {
    if (!servico.profissional_ids || !servico.profissional_ids.includes(profissionalId)) continue
    if (escolhidos.includes(servico.id)) continue
    const variacoes = servico.variacoes || []
    if (variacoes.length === 0) {
      opcoes.push({ chave: servico.id + ':', servico, variacao: null, duracao: servico.duracao_min })
    } else {
      for (const variacao of variacoes) {
        opcoes.push({ chave: servico.id + ':' + variacao.id, servico, variacao, duracao: variacao.duracao_min })
      }
    }
  }
  return opcoes
}

function textoDaSituacao(situacao, nome) {
  if (situacao === 'ocupado') return { erro: true, texto: 'Não cabe: passa por cima de outro horário de ' + nome + '.' }
  if (situacao === 'bloqueado') return { erro: true, texto: 'Não cabe: passa por um horário bloqueado de ' + nome + '.' }
  if (situacao === 'folga' || situacao === 'fora_do_expediente') {
    return { erro: false, texto: 'Passa do horário de trabalho de ' + nome + '. Ao salvar, o app pergunta se pode.' }
  }
  return null
}

function EditarAgendamento({ agendamento, focarValor = false, aoVoltar, aoRemarcar, aoPronto }) {
  const nomeDoProfissional = agendamento.profissional ? agendamento.profissional.nome.split(' ')[0] : 'o profissional'
  const concluido = agendamento.status === 'concluido'
  const itensOriginais = agendamento.servicos.map((item) => ({
    servico_id: item.servico_id,
    variacao_id: item.variacao_id,
    nome: nomeDoItem(item),
  }))
  const campoDoValor = useRef(null)

  const [valor, setValor] = useState(() => valorInicial(agendamento))
  const [itens, setItens] = useState(itensOriginais)
  const [catalogo, setCatalogo] = useState(null)
  const [acrescentando, setAcrescentando] = useState(false)
  const [conferencia, setConferencia] = useState({ chave: '', previa: null, erro: '' })
  const [modoCliente, setModoCliente] = useState('')
  const [clientes, setClientes] = useState(null)
  const [busca, setBusca] = useState('')
  const [novoCliente, setNovoCliente] = useState(null)
  const [correcao, setCorrecao] = useState({ nome: agendamento.cliente.nome, celular: agendamento.cliente.telefone ? formatarCelular(agendamento.cliente.telefone) : '' })
  const [errosDaCorrecao, setErrosDaCorrecao] = useState({})
  const [noveColocado, setNoveColocado] = useState(false)
  const [observacao, setObservacao] = useState(agendamento.observacoes || '')
  const [forma, setForma] = useState(formaValida(agendamento.forma_recebida) ? agendamento.forma_recebida : '')
  const [tentou, setTentou] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [erro, setErro] = useState('')
  const [pergunta, setPergunta] = useState(null)

  const chaveAtual = chaveDosItens(itens)
  const itensMudaram = chaveAtual !== chaveDosItens(itensOriginais)
  const conferida = itensMudaram && conferencia.chave === chaveAtual
  const previa = conferida ? conferencia.previa : null
  const erroDaPrevia = conferida ? conferencia.erro : ''

  useEffect(() => {
    if (!focarValor || !campoDoValor.current) return
    const campo = campoDoValor.current.querySelector('input')
    if (campo) {
      campo.focus()
      campo.select()
    }
  }, [focarValor])

  useEffect(() => {
    if (!itensMudaram) return
    let valido = true
    const chave = chaveDosItens(itens)
    previaDaEdicao(agendamento.id, itens).then((resultado) => {
      if (!valido) return
      setConferencia(
        resultado.erro
          ? { chave, previa: null, erro: mensagemDoErroDaEdicao(resultado.erro, nomeDoProfissional) }
          : { chave, previa: resultado, erro: '' },
      )
    })
    return () => {
      valido = false
    }
  }, [itens, itensMudaram, agendamento.id, nomeDoProfissional])

  useEffect(() => {
    if (!acrescentando || catalogo) return
    let valido = true
    listarServicosComVariacoes()
      .then((lista) => {
        if (valido) setCatalogo(lista)
      })
      .catch(() => {
        if (valido) setCatalogo([])
      })
    return () => {
      valido = false
    }
  }, [acrescentando, catalogo])

  useEffect(() => {
    if (!modoCliente || clientes) return
    let valido = true
    listarClientes()
      .then((lista) => {
        if (valido) setClientes(lista)
      })
      .catch(() => {
        if (valido) setClientes([])
      })
    return () => {
      valido = false
    }
  }, [modoCliente, clientes])

  const tabela = itensMudaram ? (previa ? previa.precoDaTabela : null) : precoDaTabelaGuardado(agendamento)
  const textoDoCampo = valor.modo === 'tabela' ? textoDoPreco(tabela) : valor.texto
  const erroDoCampo = erroDoValor(agendamento, valor)
  const valorNovo = erroDoCampo ? undefined : valorParaOBanco(agendamento, valor)
  const situacao = itensMudaram && previa ? textoDaSituacao(previa.situacao, nomeDoProfissional) : null
  const cortesia = valor.modo === 'digitado' && lerPreco(valor.texto) === 0
  const pixPago = agendamento.forma_pagamento === 'pix' && agendamento.pago && typeof agendamento.valor_pix === 'number'
  const formaMudou = concluido && forma !== '' && forma !== (agendamento.forma_recebida || '')

  function mudarTexto(texto) {
    setValor({ modo: modoAoDigitar(agendamento, texto), texto })
  }

  function tirar(indice) {
    setItens((atuais) => atuais.filter((_, posicao) => posicao !== indice))
  }

  function acrescentar(opcao) {
    setItens((atuais) =>
      atuais.concat({
        servico_id: opcao.servico.id,
        variacao_id: opcao.variacao ? opcao.variacao.id : null,
        nome: opcao.variacao ? opcao.servico.nome + ' · ' + opcao.variacao.nome : opcao.servico.nome,
      }),
    )
    setAcrescentando(false)
  }

  function escolherCliente(cliente) {
    setNovoCliente(cliente)
    setBusca('')
    setModoCliente('')
  }

  function montarPedido() {
    const dados = {}
    if (itensMudaram) dados.itens = itens
    if (valorNovo !== undefined) dados.valor = valorNovo
    if (novoCliente && novoCliente.id !== agendamento.cliente_id) dados.clienteId = novoCliente.id
    const observacaoNova = observacao.trim()
    if (observacaoNova !== (agendamento.observacoes || '')) dados.observacoes = observacaoNova || null
    return dados
  }

  async function corrigirCliente() {
    const atual = clientes ? clientes.find((cliente) => cliente.id === agendamento.cliente_id) : null
    if (!atual) return { erro: 'Não conseguimos abrir a ficha deste cliente. Tente de novo.' }
    const mesmoNome = correcao.nome.trim().replace(/\s+/g, ' ') === atual.nome
    const mesmoCelular = apenasDigitosDoCelular(correcao.celular) === (atual.telefone || '')
    if (mesmoNome && mesmoCelular) return { mudou: false }
    const resultado = await salvarCliente({
      id: atual.id,
      nome: correcao.nome,
      celular: correcao.celular,
      observacoes: atual.observacoes || '',
      aniversario: textoDoAniversario(atual.aniversario_dia, atual.aniversario_mes),
    })
    if (resultado.erro === 'invalido') {
      setErrosDaCorrecao(resultado.erros)
      return { erro: 'Confira o nome e o celular do cliente.' }
    }
    if (resultado.erro) return { erro: 'Não conseguimos corrigir o cliente. Tente de novo.' }
    return { mudou: true }
  }

  function completarOCelular() {
    const { celular: completo, corrigido } = completarCelular(correcao.celular)
    if (corrigido) {
      setCorrecao((atual) => ({ ...atual, celular: completo }))
      setNoveColocado(true)
    }
    return corrigido
  }

  async function salvar({ marcarFora = false, pixConfirmado = false } = {}) {
    setTentou(true)
    setErro('')
    if (modoCliente === 'corrigir' && completarOCelular()) {
      document.getElementById('campo-celular-da-edicao').focus()
      return
    }
    if (erroDoCampo) {
      campoDoValor.current.querySelector('input').focus()
      return
    }
    if (itensMudaram && (!previa || erroDaPrevia)) {
      setErro(erroDaPrevia || 'Espere conferir os serviços.')
      return
    }
    if (situacao && situacao.erro) {
      setErro(situacao.texto)
      return
    }
    const dados = montarPedido()
    if (pixPago && 'valor' in dados && !pixConfirmado) {
      setPergunta({ tipo: 'pix_pago', marcarFora })
      return
    }
    if (itensMudaram && !marcarFora && situacao && !situacao.erro) {
      setPergunta({ tipo: 'fora', pixConfirmado })
      return
    }

    setSalvando(true)
    setPergunta(null)
    let corrigiu = false
    if (modoCliente === 'corrigir') {
      const correcaoFeita = await corrigirCliente()
      if (correcaoFeita.erro) {
        setSalvando(false)
        setErro(correcaoFeita.erro)
        return
      }
      corrigiu = correcaoFeita.mudou
    }
    if (formaMudou) {
      const daForma = await informarFormaRecebida(agendamento.id, forma)
      if (daForma.erro) {
        setSalvando(false)
        setErro(mensagemDoErroDaForma(daForma.erro))
        return
      }
    }
    const extras = (corrigiu ? ['cliente_corrigido'] : []).concat(formaMudou ? ['forma'] : [])
    if (Object.keys(dados).length === 0) {
      setSalvando(false)
      aoPronto({ mudou: extras, agendamento: null })
      return
    }
    const resultado = await editarAgendamento(agendamento.id, dados, marcarFora)
    setSalvando(false)
    if (resultado.erro === 'fora_do_expediente') {
      setPergunta({ tipo: 'fora', pixConfirmado: true })
      return
    }
    if (resultado.erro) {
      setErro(mensagemDoErroDaEdicao(resultado.erro, nomeDoProfissional))
      return
    }
    aoPronto({ mudou: resultado.mudou.concat(extras), agendamento: resultado.agendamento })
  }

  if (pergunta) {
    return (
      <>
        {pergunta.tipo === 'pix_pago' ? (
          <p className="rounded-2xl border-2 border-perigo p-3 font-semibold">
            Este cliente já pagou {formatarPreco(agendamento.valor_pix)} pelo Pix. Se o valor mudar, a diferença é acertada
            no salão, por fora do app. Mudar mesmo assim?
          </p>
        ) : (
          <p className="rounded-2xl border-2 border-principal p-3 font-semibold">
            Com esses serviços, o atendimento passa do horário de trabalho de {nomeDoProfissional}. Salvar mesmo assim?
          </p>
        )}
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setPergunta(null)}>
            Voltar
          </Botao>
          <Botao
            larguraTotal
            carregando={salvando}
            aoClicar={() =>
              pergunta.tipo === 'pix_pago'
                ? salvar({ marcarFora: pergunta.marcarFora, pixConfirmado: true })
                : salvar({ marcarFora: true, pixConfirmado: pergunta.pixConfirmado })
            }
          >
            Salvar mesmo assim
          </Botao>
        </div>
      </>
    )
  }

  const opcoes = catalogo ? opcoesDeServico(catalogo, agendamento.profissional_id, itens.map((item) => item.servico_id)) : []
  const buscou = busca.trim().length >= 2
  const encontrados =
    clientes && buscou
      ? filtrarClientes(clientes, busca)
          .filter((cliente) => cliente.id !== agendamento.cliente_id)
          .slice(0, 6)
      : []
  const fimNovo = itensMudaram && previa ? previa.fim : agendamento.fim
  const duracaoNova = itensMudaram && previa ? previa.duracaoMin : Math.round((new Date(agendamento.fim) - new Date(agendamento.inicio)) / 60000)

  return (
    <>
      <section className="flex flex-col gap-2">
        <div ref={campoDoValor}>
          <CampoTexto
            id="campo-valor-da-edicao"
            rotulo={concluido ? 'Valor cobrado (R$)' : 'Valor (R$)'}
            valor={textoDoCampo}
            aoMudar={mudarTexto}
            erro={tentou ? erroDoCampo : ''}
            ajuda={
              (tabela === null ? 'Tabela: sob consulta' : 'Tabela: ' + formatarPreco(tabela)) +
              (concluido ? '' : valor.modo === 'a_combinar' ? ' · Em branco: a combinar' : '')
            }
            placeholder={concluido ? 'Ex.: 150,00' : 'A combinar'}
            modoDeEntrada="decimal"
            autoCompletar="off"
            limite={12}
          />
        </div>
        <div className="flex flex-wrap gap-2">
          {!concluido && (
            <Chip selecionado={valor.modo === 'tabela'} aoClicar={() => setValor({ modo: 'tabela', texto: '' })}>
              Preço da tabela
            </Chip>
          )}
          <Chip
            selecionado={cortesia}
            aoClicar={() => setValor({ modo: 'digitado', texto: '0,00' })}
          >
            Cortesia (R$ 0,00)
          </Chip>
          {!concluido && (
            <Chip selecionado={valor.modo === 'a_combinar'} aoClicar={() => setValor({ modo: 'a_combinar', texto: '' })}>
              A combinar
            </Chip>
          )}
        </div>
        {valorNovo !== undefined && pixPago && (
          <p className="rounded-2xl border-2 border-perigo p-3 font-semibold">
            Já foram pagos {formatarPreco(agendamento.valor_pix)} pelo Pix.
          </p>
        )}
        {valorNovo !== undefined && perdeOPix(agendamento, valorNovo) && (
          <p className="rounded-2xl border-2 border-principal p-3 font-semibold">
            Sem valor, o Pix deixa de ser cobrado e o pagamento passa para "no salão".
          </p>
        )}
        {cortesia && <p className="text-texto-suave">Cortesia: conta como atendimento, sem entrada no caixa e sem comissão.</p>}
      </section>

      {concluido && <EscolhaDaFormaRecebida nome="forma-da-edicao" valor={forma} aoEscolher={setForma} />}

      <Bloco titulo="Serviços">
        {itens.length === 0 ? (
          <p className="text-texto-suave">Sem serviço</p>
        ) : (
          <ul className="flex flex-col gap-2">
            {itens.map((item, indice) => (
              <li key={item.servico_id + ':' + (item.variacao_id || '')} className="flex min-h-12 items-center justify-between gap-2 rounded-2xl border-2 border-borda pl-3">
                <span className="min-w-0 break-words">{item.nome}</span>
                {itens.length > 1 && (
                  <button
                    type="button"
                    onClick={() => tirar(indice)}
                    aria-label={'Tirar ' + item.nome}
                    className="flex size-12 shrink-0 items-center justify-center rounded-full text-perigo"
                  >
                    <X className="size-5" aria-hidden="true" />
                  </button>
                )}
              </li>
            ))}
          </ul>
        )}
        {!acrescentando && (
          <Botao variante="secundario" larguraTotal aoClicar={() => setAcrescentando(true)}>
            <Plus className="size-5" aria-hidden="true" />
            Acrescentar serviço
          </Botao>
        )}
        {acrescentando && (
          <div className="flex flex-col gap-2 rounded-2xl border-2 border-principal p-2">
            {!catalogo && <p className="p-2 text-texto-suave">Carregando serviços...</p>}
            {catalogo && opcoes.length === 0 && <p className="p-2 text-texto-suave">Não tem outro serviço de {nomeDoProfissional}.</p>}
            {opcoes.map((opcao) => (
              <button
                key={opcao.chave}
                type="button"
                onClick={() => acrescentar(opcao)}
                className="flex min-h-12 w-full items-center justify-between gap-3 rounded-xl border-2 border-borda bg-superficie px-3 py-2 text-left"
              >
                <span className="flex min-w-0 flex-col">
                  <span className="font-semibold break-words">
                    {opcao.variacao ? opcao.servico.nome + ' · ' + opcao.variacao.nome : opcao.servico.nome}
                  </span>
                  <span className="text-texto-suave">{formatarDuracao(opcao.duracao)}</span>
                </span>
                <PrecoDoServico {...precoParaMostrar(opcao.servico, opcao.variacao, agendamento.profissional_id)} />
              </button>
            ))}
            <Botao variante="secundario" larguraTotal aoClicar={() => setAcrescentando(false)}>
              Fechar a lista
            </Botao>
          </div>
        )}
        {itensMudaram && !previa && !erroDaPrevia && <p className="text-texto-suave">Conferindo os serviços...</p>}
        {erroDaPrevia && <MensagemErro texto={erroDaPrevia} />}
        {(!itensMudaram || previa) && (
          <p className="text-texto-suave">
            {formatarDuracao(duracaoNova)} · {concluido ? 'atendimento já feito' : 'termina às ' + partesEmSaoPaulo(fimNovo).hora}
          </p>
        )}
        {situacao &&
          (situacao.erro ? (
            <MensagemErro texto={situacao.texto} />
          ) : (
            <p className="rounded-2xl border-2 border-principal p-3">{situacao.texto}</p>
          ))}
        {podeRemarcar(agendamento) && aoRemarcar && (
          <Botao variante="secundario" larguraTotal aoClicar={aoRemarcar}>
            <CalendarClock className="size-5" aria-hidden="true" />
            Mudar dia, hora ou profissional
          </Botao>
        )}
      </Bloco>

      <Bloco titulo="Cliente">
        <p>
          <span className="font-semibold">{novoCliente ? novoCliente.nome : agendamento.cliente.nome}</span>
          {novoCliente && <span className="text-texto-suave"> (no lugar de {agendamento.cliente.nome})</span>}
        </p>
        {novoCliente && (
          <Botao variante="secundario" larguraTotal aoClicar={() => setNovoCliente(null)}>
            Desfazer a troca
          </Botao>
        )}
        {!novoCliente && modoCliente === '' && (
          <div className="flex flex-col gap-2">
            <Botao variante="secundario" larguraTotal aoClicar={() => setModoCliente('trocar')}>
              <UserRoundSearch className="size-5" aria-hidden="true" />
              Trocar o cliente
            </Botao>
            {!agendamento.cliente.removido_em && (
              <Botao variante="secundario" larguraTotal aoClicar={() => setModoCliente('corrigir')}>
                <UserPen className="size-5" aria-hidden="true" />
                Corrigir nome ou celular
              </Botao>
            )}
          </div>
        )}
        {modoCliente === 'trocar' && (
          <div className="flex flex-col gap-2">
            <CampoTexto
              id="campo-busca-cliente-da-edicao"
              rotulo="Buscar cliente"
              valor={busca}
              aoMudar={setBusca}
              ajuda="Nome ou celular. Só clientes já cadastrados."
              autoCompletar="off"
              limite={60}
            />
            {!clientes && <p className="text-texto-suave">Carregando clientes...</p>}
            {clientes && buscou && encontrados.length === 0 && (
              <p className="text-texto-suave">Nenhum cliente com esse nome ou celular.</p>
            )}
            {encontrados.map((cliente) => (
              <button
                key={cliente.id}
                type="button"
                onClick={() => escolherCliente(cliente)}
                className="flex min-h-12 w-full flex-col justify-center rounded-xl border-2 border-borda bg-superficie px-3 py-2 text-left"
              >
                <span className="font-semibold break-words">{cliente.nome}</span>
                {cliente.telefone && <span className="text-texto-suave">{formatarCelular(cliente.telefone)}</span>}
              </button>
            ))}
            <Botao variante="secundario" larguraTotal aoClicar={() => setModoCliente('')}>
              Não trocar
            </Botao>
          </div>
        )}
        {modoCliente === 'corrigir' && (
          <div className="flex flex-col gap-2">
            <CampoTexto
              id="campo-nome-da-edicao"
              rotulo="Nome do cliente"
              valor={correcao.nome}
              aoMudar={(nome) => setCorrecao((atual) => ({ ...atual, nome }))}
              erro={errosDaCorrecao.nome}
              autoCompletar="off"
              limite={80}
            />
            <CampoTexto
              id="campo-celular-da-edicao"
              rotulo="Celular"
              tipo="tel"
              valor={correcao.celular}
              aoMudar={(celular) => {
                setCorrecao((atual) => ({ ...atual, celular }))
                setNoveColocado(false)
              }}
              aoSair={completarOCelular}
              aviso={noveColocado ? avisoDoNoveNoCelular : ''}
              erro={errosDaCorrecao.celular}
              placeholder="(00) 90000-0000"
              modoDeEntrada="tel"
              autoCompletar="off"
              opcional
              limite={20}
            />
            <p className="text-texto-suave">Muda na ficha do cliente e em todos os agendamentos dele.</p>
            <Botao
              variante="secundario"
              larguraTotal
              aoClicar={() => {
                setModoCliente('')
                setErrosDaCorrecao({})
                setNoveColocado(false)
                setCorrecao({ nome: agendamento.cliente.nome, celular: agendamento.cliente.telefone ? formatarCelular(agendamento.cliente.telefone) : '' })
              }}
            >
              Não corrigir
            </Botao>
          </div>
        )}
      </Bloco>

      <Bloco titulo="Observação">
        <CampoTexto
          id="campo-observacao-da-edicao"
          rotulo="Observação"
          valor={observacao}
          aoMudar={setObservacao}
          ajuda={observacao.length + ' de 200 caracteres'}
          multilinha
          opcional
          limite={200}
        />
      </Bloco>

      {erro && <MensagemErro texto={erro} />}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={salvando} aoClicar={() => salvar()}>
          {!salvando && <Save className="size-5" aria-hidden="true" />}
          Salvar
        </Botao>
      </div>
    </>
  )
}

export default EditarAgendamento
