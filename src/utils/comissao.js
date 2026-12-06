import { formatarPreco } from './formatos.js'

export const tiposDoPeriodoDaComissao = [
  { valor: 'semana', rotulo: 'Semana' },
  { valor: 'mes', rotulo: 'Mês' },
  { valor: 'datas', rotulo: 'Escolher datas' },
]

export function lerPercentual(texto) {
  const limpo = String(texto ?? '').replace(/\s/g, '').replace('%', '')
  if (limpo === '') return null
  if (!/^\d{1,3}([.,]\d+)?$/.test(limpo)) return NaN
  const numero = Number(limpo.replace(',', '.'))
  return Number.isFinite(numero) ? numero : NaN
}

export function erroDoPercentual(texto) {
  const limpo = String(texto ?? '').replace(/\s/g, '').replace('%', '')
  if (limpo === '') return ''
  if (!/^\d{1,3}([.,]\d+)?$/.test(limpo)) return 'Digite só o número, como 40 ou 12,5.'
  if (/[.,]\d{3,}$/.test(limpo)) return 'Use até 2 números depois da vírgula, como 12,5.'
  if (lerPercentual(limpo) > 100) return 'Use de 0 a 100.'
  return ''
}

export function textoDoPercentual(numero) {
  if (numero === null || numero === undefined) return ''
  const arredondado = Math.round(Number(numero) * 100) / 100
  return String(arredondado).replace('.', ',') + '%'
}

export function percentualNoCampo(numero) {
  if (numero === null || numero === undefined) return ''
  return String(Math.round(Number(numero) * 100) / 100).replace('.', ',')
}

export function textoDaRegra(padrao, quantosPorServico) {
  const base = padrao === null || padrao === undefined ? 'Sem comissão padrão' : 'Comissão ' + textoDoPercentual(padrao)
  if (!quantosPorServico) return padrao === null || padrao === undefined ? 'Sem comissão' : base
  return base + ' · outro percentual em ' + (quantosPorServico === 1 ? '1 serviço' : quantosPorServico + ' serviços')
}

export function formularioDasRegras(regras) {
  const padrao = regras.find((regra) => regra.servicoId === null)
  const porServico = {}
  regras
    .filter((regra) => regra.servicoId !== null)
    .forEach((regra) => {
      porServico[regra.servicoId] = percentualNoCampo(regra.percentual)
    })
  return { padrao: padrao ? percentualNoCampo(padrao.percentual) : '', porServico }
}

export function errosDasRegras(formulario) {
  const erros = {}
  const doPadrao = erroDoPercentual(formulario.padrao)
  if (doPadrao) erros.padrao = doPadrao
  Object.entries(formulario.porServico).forEach(([servicoId, texto]) => {
    const erro = erroDoPercentual(texto)
    if (erro) erros['servico-' + servicoId] = erro
  })
  return erros
}

export function dadosDasRegras(formulario) {
  const porServico = Object.entries(formulario.porServico)
    .filter(([, texto]) => String(texto ?? '').trim() !== '')
    .map(([servicoId, texto]) => ({ servico_id: Number(servicoId), percentual: lerPercentual(texto) }))
    .sort((a, b) => a.servico_id - b.servico_id)
  return { padrao: lerPercentual(formulario.padrao), porServico }
}

export function textoDosPercentuais(itens) {
  const lista = []
  ;(itens || []).forEach((item) => {
    const texto = textoDoPercentual(item.percentual)
    if (texto && !lista.includes(texto)) lista.push(texto)
  })
  if (lista.length <= 1) return lista[0] || ''
  return lista.slice(0, -1).join(', ') + ' e ' + lista[lista.length - 1]
}

export function textoDoAtendimento(atendimento) {
  if (!atendimento.calculada) return 'Concluído antes das comissões'
  const percentuais = textoDosPercentuais(atendimento.itens)
  return 'Comissão ' + formatarPreco(atendimento.comissao) + (percentuais ? ' (' + percentuais + ')' : '')
}

export function dataCurta(data) {
  return data.slice(8, 10) + '/' + data.slice(5, 7)
}

export function textoDoIntervalo(de, ate) {
  return dataCurta(de) + (de.slice(0, 4) === ate.slice(0, 4) ? '' : '/' + de.slice(0, 4)) + ' a ' + dataCurta(ate) + '/' + ate.slice(0, 4)
}

export function plural(quantidade, singular, pluralDaPalavra) {
  return quantidade + ' ' + (quantidade === 1 ? singular : pluralDaPalavra)
}

const mensagensDoBanco = {
  percentual_invalido: 'Confira os percentuais: de 0 a 100, com até 2 números depois da vírgula.',
  comissao_invalida: 'Confira os percentuais e tente de novo.',
  servico_invalido: 'Um dos serviços não existe mais. Abra a tela de novo.',
  profissional_invalido: 'Este profissional não é do salão.',
  periodo_invalido: 'Escolha no máximo 1 ano entre as datas.',
  nada_a_pagar: 'Não há comissão a pagar neste período. A tela foi atualizada.',
  forma_invalida: 'Escolha a forma de pagamento.',
  valor_invalido: 'O valor passa do limite de uma despesa. Desmarque "Lançar nas despesas" ou divida o período.',
  pedido_invalido: 'Confira os dados e tente de novo.',
  nao_encontrado: 'Este pagamento não existe mais. A tela foi atualizada.',
  sem_permissao: 'Só o dono configura e paga as comissões.',
}

export function mensagemDoErroDaComissao(codigo) {
  return mensagensDoBanco[codigo] || null
}
