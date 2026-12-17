import { esquecerChaveDeEnvio } from './chaveDeEnvio.js'
import { formatarDiaComData, formatarPreco } from './formatos.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo, somarDias } from './fuso.js'
import { faixaDoPreco, precoComProfissional } from './precos.js'

const chave = 'marca-ai:escolha'
const chaveDoProfissional = 'marca-ai:profissional'
const chaveDoPassoPulado = 'marca-ai:sem-passo-do-profissional'

export function passoDoProfissionalPulado() {
  try {
    return sessionStorage.getItem(chaveDoPassoPulado) === '1'
  } catch {
    return false
  }
}

export function pularPassoDoProfissional(pular) {
  try {
    if (pular) sessionStorage.setItem(chaveDoPassoPulado, '1')
    else sessionStorage.removeItem(chaveDoPassoPulado)
  } catch {
    return
  }
}

export function carregarProfissional() {
  try {
    const salvo = sessionStorage.getItem(chaveDoProfissional)
    const id = salvo ? Number(salvo) : null
    return Number.isInteger(id) ? id : null
  } catch {
    return null
  }
}

export function salvarProfissional(id) {
  try {
    if (id === null) {
      sessionStorage.removeItem(chaveDoProfissional)
    } else {
      sessionStorage.setItem(chaveDoProfissional, String(id))
    }
  } catch {
    return
  }
}

const chaveDoHorario = 'marca-ai:horario'
const chaveDosDados = 'marca-ai:dados'
const chaveDosDadosLembrados = 'marca-ai:cliente-lembrado'
const chaveDoUltimoAgendamento = 'marca-ai:ultimo-agendamento'
const chaveDaRemarcacao = 'marca-ai:remarcacao'

export function carregarRemarcacao() {
  const salvo = lerJson(sessionStorage, chaveDaRemarcacao)
  const valido = salvo && Number.isInteger(salvo.agendamentoId) && typeof salvo.inicioAnterior === 'string'
  return valido ? salvo : null
}

export function iniciarRemarcacao(agendamento) {
  try {
    sessionStorage.setItem(
      chaveDaRemarcacao,
      JSON.stringify({ agendamentoId: agendamento.id, inicioAnterior: agendamento.inicio }),
    )
  } catch {
    return
  }
}

export function encerrarRemarcacao() {
  try {
    sessionStorage.removeItem(chaveDaRemarcacao)
  } catch {
    return
  }
}

export function preencherEscolhaComAgendamento(agendamento, profissionalId) {
  salvarEscolha(
    agendamento.servicos.map((item) => ({ servico_id: item.servico_id, variacao_id: item.variacao_id })),
  )
  salvarProfissional(profissionalId)
  salvarHorario(null)
}

export function salvarUltimoAgendamento(resumo) {
  try {
    sessionStorage.setItem(chaveDoUltimoAgendamento, JSON.stringify(resumo))
  } catch {
    return
  }
}

export function carregarUltimoAgendamento() {
  const salvo = lerJson(sessionStorage, chaveDoUltimoAgendamento)
  const valido =
    salvo &&
    Number.isInteger(salvo.id) &&
    typeof salvo.inicio === 'string' &&
    typeof salvo.fim === 'string' &&
    Array.isArray(salvo.servicos) &&
    typeof salvo.profissional === 'string'
  return valido ? salvo : null
}

function lerJson(armazenamento, chaveDoItem) {
  try {
    const salvo = JSON.parse(armazenamento.getItem(chaveDoItem))
    return salvo && typeof salvo === 'object' ? salvo : null
  } catch {
    return null
  }
}

function textoOuVazio(valor, limite) {
  return typeof valor === 'string' ? valor.slice(0, limite) : ''
}

export function carregarDadosDoCliente() {
  const salvo = lerJson(sessionStorage, chaveDosDados)
  if (!salvo) return null
  return {
    nome: textoOuVazio(salvo.nome, 80),
    celular: textoOuVazio(salvo.celular, 20),
    observacao: textoOuVazio(salvo.observacao, 200),
    lembrar: salvo.lembrar !== false,
  }
}

export function salvarDadosDoCliente(dados) {
  try {
    sessionStorage.setItem(chaveDosDados, JSON.stringify(dados))
  } catch {
    return
  }
}

export function carregarDadosLembrados() {
  try {
    const salvo = lerJson(localStorage, chaveDosDadosLembrados)
    if (!salvo) return null
    return { nome: textoOuVazio(salvo.nome, 80), celular: textoOuVazio(salvo.celular, 20) }
  } catch {
    return null
  }
}

export function lembrarDados(nome, celular) {
  try {
    localStorage.setItem(chaveDosDadosLembrados, JSON.stringify({ nome, celular }))
  } catch {
    return
  }
}

export function esquecerDados() {
  try {
    localStorage.removeItem(chaveDosDadosLembrados)
  } catch {
    return
  }
}

export function carregarHorario() {
  try {
    const salvo = JSON.parse(sessionStorage.getItem(chaveDoHorario))
    const valido =
      salvo &&
      /^\d{4}-\d{2}-\d{2}$/.test(salvo.data) &&
      Number.isInteger(salvo.minutos) &&
      Number.isInteger(salvo.profissionalId)
    return valido ? salvo : null
  } catch {
    return null
  }
}

export function salvarHorario(horario) {
  try {
    if (horario === null) {
      sessionStorage.removeItem(chaveDoHorario)
    } else {
      sessionStorage.setItem(chaveDoHorario, JSON.stringify(horario))
    }
  } catch {
    return
  }
}

export function servicosQueFaltam(profissional, itens) {
  return itens.filter((item) => !profissional.servico_ids.includes(item.servico.id)).map((item) => item.servico)
}

export function profissionaisQueFazemTudo(profissionais, itens) {
  return profissionais.filter((profissional) => servicosQueFaltam(profissional, itens).length === 0)
}

export function juntarComE(lista) {
  if (lista.length <= 1) return lista.join('')
  return lista.slice(0, -1).join(', ') + ' e ' + lista[lista.length - 1]
}

export function carregarEscolha() {
  try {
    const salvo = sessionStorage.getItem(chave)
    const lista = salvo ? JSON.parse(salvo) : []
    return Array.isArray(lista) ? lista : []
  } catch {
    return []
  }
}

export function salvarEscolha(escolha) {
  try {
    sessionStorage.setItem(chave, JSON.stringify(escolha))
  } catch {
    return
  }
}

export function limparEscolha() {
  try {
    sessionStorage.removeItem(chave)
    sessionStorage.removeItem(chaveDoProfissional)
    sessionStorage.removeItem(chaveDoHorario)
    sessionStorage.removeItem(chaveDosDados)
  } catch {
    return
  }
}

const chaveDoSalaoDaEscolha = 'marca-ai:salao-da-escolha'

export function trocarDeSalao(slug) {
  try {
    if (sessionStorage.getItem(chaveDoSalaoDaEscolha) === slug) return
    limparEscolha()
    sessionStorage.removeItem(chaveDoPassoPulado)
    sessionStorage.removeItem(chaveDaRemarcacao)
    sessionStorage.removeItem(chaveDoUltimoAgendamento)
    esquecerChaveDeEnvio()
    sessionStorage.setItem(chaveDoSalaoDaEscolha, slug)
  } catch {
    return
  }
}

export function resumirEscolha(escolha, servicos, profissionalId = null) {
  const itens = []

  for (const escolhido of escolha) {
    const servico = servicos.find((item) => item.id === escolhido.servico_id)
    if (!servico) continue
    const variacao = servico.variacoes.find((item) => item.id === escolhido.variacao_id) || null
    if (servico.variacoes.length > 0 && !variacao) continue

    const faixa = faixaDoPreco(servico, variacao)
    itens.push({
      servico,
      variacao,
      nome: variacao ? servico.nome + ' · ' + variacao.nome : servico.nome,
      preco: profissionalId ? precoComProfissional(servico, variacao, profissionalId) : faixa.menor,
      variaPorProfissional: !profissionalId && servico.tipo_preco !== 'consulta' && faixa.menor !== faixa.maior,
      duracao_min: variacao ? variacao.duracao_min : servico.duracao_min,
    })
  }

  const aCombinar = itens.some((item) => item.servico.tipo_preco === 'consulta' || item.preco === null)
  const aPartir = itens.some((item) => item.servico.tipo_preco === 'a_partir' || item.variaPorProfissional)
  const itensComPreco = itens.filter((item) => item.servico.tipo_preco !== 'consulta' && item.preco !== null)

  return {
    itens,
    quantidade: itens.length,
    duracaoTotal: itens.reduce((total, item) => total + item.duracao_min, 0),
    valorTotal: itensComPreco.reduce((total, item) => total + item.preco, 0),
    temValor: itensComPreco.length > 0,
    aPartir,
    aCombinar,
  }
}

export function textoDaQuantidade(quantidade) {
  return quantidade === 1 ? '1 serviço' : quantidade + ' serviços'
}

export function textoDoPrazo(minutos) {
  if (minutos < 60) return minutos + ' min'
  if (minutos % 1440 === 0) return minutos === 1440 ? '1 dia' : minutos / 1440 + ' dias'
  const horas = Math.floor(minutos / 60)
  return minutos % 60 === 0 ? horas + ' h' : horas + ' h ' + (minutos % 60) + ' min'
}

export function textoDoLimiteParaAlterar(inicio, minutos) {
  const instante = Date.parse(inicio)
  if (!Number.isFinite(instante) || !Number.isInteger(minutos) || minutos < 0) return null
  const limite = partesEmSaoPaulo(instante - minutos * 60000)
  const hoje = hojeEmSaoPaulo()
  const dia = limite.data === hoje ? 'hoje' : limite.data === somarDias(hoje, 1) ? 'amanhã' : formatarDiaComData(limite.data)
  return 'Você pode cancelar ou remarcar até ' + dia + ', às ' + limite.hora
}

export function textoForaDoPrazo(minutos) {
  if (!Number.isInteger(minutos) || minutos <= 0) {
    return 'O prazo para cancelar ou remarcar pelo app terminou. Chame no WhatsApp.'
  }
  return 'O prazo para cancelar ou remarcar pelo app terminou (até ' + textoDoPrazo(minutos) + ' antes do horário). Chame no WhatsApp.'
}

export function textoDoValorTotal(resumo) {
  if (!resumo.temValor) return 'valor a combinar'
  const valor = (resumo.aPartir ? 'a partir de ' : '') + formatarPreco(resumo.valorTotal)
  return resumo.aCombinar ? valor + ' + valor a combinar' : valor
}

export function faixaDosProfissionais(escolha, servicos, profissionais) {
  const resumos = profissionais.map((profissional) => resumirEscolha(escolha, servicos, profissional.id))
  const comValor = resumos.filter((resumo) => resumo.temValor)
  if (comValor.length === 0) return { temValor: false, aCombinar: resumos.some((resumo) => resumo.aCombinar) }
  const totais = comValor.map((resumo) => resumo.valorTotal)
  return {
    temValor: true,
    menor: Math.min(...totais),
    maior: Math.max(...totais),
    aPartir: comValor.some((resumo) => resumo.aPartir),
    aCombinar: resumos.some((resumo) => resumo.aCombinar),
  }
}

export function textoDaFaixa(faixa) {
  if (!faixa.temValor) return 'valor a combinar'
  let texto
  if (faixa.menor === faixa.maior) {
    texto = (faixa.aPartir ? 'a partir de ' : '') + formatarPreco(faixa.menor)
  } else {
    texto = 'a partir de ' + formatarPreco(faixa.menor)
  }
  return faixa.aCombinar ? texto + ' + valor a combinar' : texto
}

export function precosDoCartao(escolha, servicos, profissionalIds) {
  const resumos = profissionalIds.map((id) => resumirEscolha(escolha, servicos, id))
  if (resumos.length === 0) return []
  return resumos[0].itens.map((item, indice) => {
    const precos = resumos.map((resumo) => resumo.itens[indice].preco)
    const chave = item.servico.id + '-' + (item.variacao ? item.variacao.id : '')
    if (item.servico.tipo_preco === 'consulta' || precos.some((preco) => preco === null)) {
      return { chave, nome: item.nome, tipoPreco: 'consulta', preco: null }
    }
    const menor = Math.min(...precos)
    const varia = menor !== Math.max(...precos)
    return { chave, nome: item.nome, tipoPreco: item.servico.tipo_preco === 'a_partir' || varia ? 'a_partir' : 'fixo', preco: menor }
  })
}

export function itensParaOBanco(resumo) {
  return resumo.itens.map((item) => ({
    servico_id: item.servico.id,
    variacao_id: item.variacao ? item.variacao.id : null,
  }))
}
