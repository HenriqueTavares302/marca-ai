import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'

function numero(valor) {
  const convertido = Number(valor)
  return Number.isFinite(convertido) ? convertido : 0
}

function numeroOuNulo(valor) {
  if (valor === null || valor === undefined) return null
  return numero(valor)
}

function lista(valor) {
  return Array.isArray(valor) ? valor : []
}

function traduzirRegra(linha) {
  return {
    profissionalId: linha.profissional_id,
    servicoId: linha.servico_id ?? null,
    percentual: numero(linha.percentual),
  }
}

export async function listarRegrasDeComissao(profissionalId) {
  const resultado = await executar((c) => {
    const consulta = c.from('regras_de_comissao').select('profissional_id, servico_id, percentual')
    return profissionalId ? consulta.eq('profissional_id', profissionalId) : consulta
  })
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return lista(resultado.dados).map(traduzirRegra)
}

export async function listarServicosParaComissao(profissionalId) {
  const [servicos, ligacoes] = await Promise.all([
    executar((c) => c.from('servicos').select('id, nome, ativo').order('ordem').order('id')),
    executar((c) => c.from('profissional_servicos').select('servico_id').eq('profissional_id', profissionalId)),
  ])
  if (servicos.erro) throw new ErroDosDados(servicos.erro)
  if (ligacoes.erro) throw new ErroDosDados(ligacoes.erro)
  const feitos = new Set(lista(ligacoes.dados).map((linha) => linha.servico_id))
  return lista(servicos.dados).map((servico) => ({
    id: servico.id,
    nome: servico.nome,
    ativo: servico.ativo,
    faz: feitos.has(servico.id),
  }))
}

export async function salvarComissaoDoProfissional(profissionalId, padrao, porServico) {
  const resultado = await executar((c) =>
    c.rpc('salvar_comissao_do_profissional', {
      p_profissional_id: profissionalId,
      p_padrao: padrao,
      p_por_servico: porServico,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { salvo: true }
}

function traduzirAtendimento(linha) {
  return {
    id: linha.id,
    profissionalId: linha.profissional_id,
    inicio: linha.inicio,
    cliente: linha.cliente || '',
    servicos: linha.servicos || '',
    valorCobrado: numero(linha.valor_cobrado),
    comissao: numero(linha.comissao),
    itens: lista(linha.itens).map((item) => ({
      servico: item.servico || '',
      percentual: numero(item.percentual),
      base: numero(item.base),
      comissao: numero(item.comissao),
    })),
    calculada: linha.calculada === true,
    paga: linha.paga === true,
  }
}

function traduzirPagamento(linha) {
  return {
    id: linha.id,
    profissionalId: linha.profissional_id,
    de: linha.de,
    ate: linha.ate,
    valor: numero(linha.valor),
    quantidade: numero(linha.quantidade),
    pagoEm: linha.pago_em,
    despesaId: linha.despesa_id ?? null,
  }
}

export async function buscarComissoes(de, ate) {
  const resultado = await executar((c) => c.rpc('comissoes_do_periodo', { p_de: de, p_ate: ate }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  const dados = resultado.dados || {}
  return {
    profissionais: lista(dados.profissionais).map((linha) => ({
      id: linha.id,
      nome: linha.nome,
      ativo: linha.ativo === true,
      padrao: numeroOuNulo(linha.padrao),
      temPorServico: linha.tem_por_servico === true,
      atendimentos: numero(linha.atendimentos),
      totalCobrado: numero(linha.total_cobrado),
      comissao: numero(linha.comissao),
      paga: numero(linha.paga),
      aPagar: numero(linha.a_pagar),
    })),
    atendimentos: lista(dados.atendimentos).map(traduzirAtendimento),
    pagamentos: lista(dados.pagamentos).map(traduzirPagamento),
  }
}

export async function pagarComissao(profissionalId, de, ate, lancarDespesa, forma) {
  const resultado = await executar((c) =>
    c.rpc('pagar_comissao', {
      p_profissional_id: profissionalId,
      p_de: de,
      p_ate: ate,
      p_lancar_despesa: lancarDespesa,
      p_forma: lancarDespesa ? forma : null,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const dados = resultado.dados || {}
  return { valor: numero(dados.valor), quantidade: numero(dados.quantidade), despesaId: dados.despesa_id ?? null }
}

export async function desfazerPagamentoDeComissao(id, apagarDespesa) {
  const resultado = await executar((c) =>
    c.rpc('desfazer_pagamento_de_comissao', { p_id: id, p_apagar_despesa: apagarDespesa }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { despesaApagada: Boolean(resultado.dados && resultado.dados.despesa_apagada) }
}
