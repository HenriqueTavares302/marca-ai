import { lerPreco, textoDoPreco } from './servico.js'

export const maiorValorCombinado = 100000

export function nomeDoItem(item) {
  return item.variacao ? item.servico.nome + ' · ' + item.variacao.nome : item.servico.nome
}

export function chaveDosItens(itens) {
  return itens.map((item) => item.servico_id + ':' + (item.variacao_id || '')).join(',')
}

export function precoDaTabelaGuardado(agendamento) {
  if (agendamento.servicos.length === 0) return null
  if (agendamento.servicos.some((item) => item.preco === null)) return null
  return agendamento.servicos.reduce((total, item) => total + item.preco, 0)
}

export function valorInicial(agendamento) {
  if (agendamento.status === 'concluido') {
    return { modo: 'digitado', texto: textoDoPreco(agendamento.valor_total) }
  }
  if (agendamento.valor_a_combinar) return { modo: 'a_combinar', texto: '' }
  if (typeof agendamento.valor_combinado === 'number') {
    return { modo: 'digitado', texto: textoDoPreco(agendamento.valor_combinado) }
  }
  return { modo: 'tabela', texto: textoDoPreco(precoDaTabelaGuardado(agendamento)) }
}

export function erroDoValor(agendamento, valor) {
  if (valor.modo !== 'digitado') return ''
  if (valor.texto.trim() === '') {
    return agendamento.status === 'concluido' ? 'Digite o valor cobrado, como 150,00.' : ''
  }
  const lido = lerPreco(valor.texto)
  if (lido === null) return 'Digite o valor, como 150,00. Para cortesia, 0,00.'
  if (lido > maiorValorCombinado) return 'Confira o valor: parece alto demais.'
  return ''
}

export function modoAoDigitar(agendamento, texto) {
  return texto.trim() === '' && agendamento.status !== 'concluido' ? 'a_combinar' : 'digitado'
}

export function valorParaOBanco(agendamento, valor) {
  if (agendamento.status === 'concluido') {
    const lido = lerPreco(valor.texto)
    return lido === agendamento.valor_total ? undefined : lido
  }
  if (valor.modo === 'tabela') {
    return agendamento.valor_a_combinar || typeof agendamento.valor_combinado === 'number' ? 'tabela' : undefined
  }
  if (valor.modo === 'a_combinar') return agendamento.valor_a_combinar ? undefined : null
  const lido = lerPreco(valor.texto)
  return lido === agendamento.valor_combinado && !agendamento.valor_a_combinar ? undefined : lido
}

export function perdeOPix(agendamento, valorNovo) {
  if (agendamento.status !== 'agendado' || agendamento.forma_pagamento !== 'pix' || agendamento.pago) return false
  return valorNovo === null || valorNovo === 0
}

export function mensagemDoErroDaEdicao(erro, nomeDoProfissional) {
  const mensagens = {
    horario_ocupado: 'Com esses serviços, o atendimento passa por cima de outro horário. Tire um serviço ou remarque.',
    horario_bloqueado: 'Com esses serviços, o atendimento passa por um horário bloqueado. Tire um serviço ou remarque.',
    comissao_paga: 'A comissão deste atendimento já foi paga. Para mudar, o dono desfaz o pagamento em Ajustes → Comissões.',
    ja_avaliado: 'O cliente já avaliou este atendimento. Não dá para trocar o cliente.',
    cliente_nao_encontrado: 'Não encontramos esse cliente. Escolha outro.',
    valor_invalido: 'Confira o valor.',
    servicos_invalidos: 'Algum serviço não está mais disponível para ' + nomeDoProfissional + '.',
    servico_invalido: 'Algum serviço não está mais disponível para ' + nomeDoProfissional + '.',
    profissional_nao_faz_o_servico: 'Algum serviço não é feito por ' + nomeDoProfissional + '.',
    observacoes_invalidas: 'A observação pode ter até 200 letras.',
    mudanca_invalida: 'Este atendimento não pode mais ser editado.',
    nao_encontrado: 'Não encontramos este atendimento. Ele pode ter sido apagado.',
    sem_internet: 'Sem conexão com a internet. Confira a conexão e tente de novo.',
  }
  return mensagens[erro] || 'Não conseguimos salvar. Tente de novo.'
}

export function textoDoResultadoDaEdicao(mudou) {
  if (mudou.length === 0) return 'Nada mudou.'
  return 'Atendimento atualizado.' + (mudou.includes('pix_removido') ? ' O pagamento passou para "no salão".' : '')
}
