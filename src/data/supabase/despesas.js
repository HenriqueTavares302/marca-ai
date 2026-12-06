import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'

function numero(valor) {
  const convertido = Number(valor)
  return Number.isFinite(convertido) ? convertido : 0
}

function lista(valor) {
  return Array.isArray(valor) ? valor : []
}

function traduzirDespesa(linha) {
  return {
    id: linha.id,
    descricao: linha.descricao,
    valor: numero(linha.valor),
    formaPagamento: linha.forma_pagamento,
    categoria: linha.categoria,
    data: linha.data,
    despesaFixaId: linha.despesa_fixa_id ?? null,
  }
}

function traduzirDespesaFixa(linha) {
  return {
    id: linha.id,
    descricao: linha.descricao,
    valor: numero(linha.valor),
    formaPagamento: linha.forma_pagamento,
    categoria: linha.categoria,
    dia: linha.dia,
  }
}

export async function listarDespesas(de, ate) {
  const resultado = await executar((c) =>
    c
      .from('despesas')
      .select('id, descricao, valor, forma_pagamento, categoria, data, despesa_fixa_id')
      .gte('data', de)
      .lte('data', ate)
      .order('data', { ascending: false })
      .order('id', { ascending: false }),
  )
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return lista(resultado.dados).map(traduzirDespesa)
}

export async function listarDespesasFixas() {
  const resultado = await executar((c) =>
    c
      .from('despesas_fixas')
      .select('id, descricao, valor, forma_pagamento, categoria, dia')
      .is('parada_em', null)
      .order('dia')
      .order('id'),
  )
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return lista(resultado.dados).map(traduzirDespesaFixa)
}

export async function salvarDespesa(id, dados) {
  const resultado = await executar((c) => c.rpc('salvar_despesa', { p_id: id ?? null, p_dados: dados }))
  if (resultado.erro) return { erro: resultado.erro }
  return { despesa: traduzirDespesa(resultado.dados) }
}

export async function apagarDespesa(id) {
  const resultado = await executar((c) => c.rpc('apagar_despesa', { p_id: id }))
  if (resultado.erro) return { erro: resultado.erro }
  return { apagada: true }
}

export async function pararDespesaFixa(id) {
  const resultado = await executar((c) => c.rpc('parar_despesa_fixa', { p_id: id }))
  if (resultado.erro) return { erro: resultado.erro }
  return { parada: true }
}

export async function buscarCaixa(de, ate) {
  const resultado = await executar((c) => c.rpc('resumo_do_caixa', { p_de: de, p_ate: ate }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  const dados = resultado.dados || {}
  return {
    entradas: numero(dados.entradas),
    saidas: numero(dados.saidas),
    saldo: numero(dados.saldo),
    porCategoria: lista(dados.saidas_por_categoria).map((item) => ({
      categoria: item.categoria,
      total: numero(item.total),
      quantidade: numero(item.quantidade),
    })),
  }
}
