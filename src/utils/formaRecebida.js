import { formasRecebidas } from './resumo.js'

export function formaValida(forma) {
  return formasRecebidas.some((opcao) => opcao.valor === forma)
}

export function semFormaInformada(agendamento) {
  return agendamento.status === 'concluido' && !formaValida(agendamento.forma_recebida)
}

export function formaInicialAoConcluir(agendamento) {
  return agendamento.forma_pagamento === 'pix' && agendamento.pago ? 'pix' : ''
}

export function textoDaFormaSalva(forma) {
  const opcao = formasRecebidas.find((item) => item.valor === forma)
  return opcao ? 'Forma recebida salva: ' + opcao.rotulo + '.' : 'Forma recebida salva.'
}

export function mensagemDoErroDaForma(codigo) {
  if (codigo === 'mudanca_invalida') return 'Este atendimento não está mais concluído. A tela foi atualizada.'
  if (codigo === 'nao_encontrado' || codigo === 'sem_permissao') return 'Você não pode mudar a forma deste atendimento.'
  if (codigo === 'sem_internet') return 'Sem internet. Confira a conexão e tente de novo.'
  return 'Não conseguimos salvar a forma. Tente de novo.'
}

export function listarSemForma(agendamentos) {
  return agendamentos
    .filter(semFormaInformada)
    .sort((a, b) => new Date(b.inicio) - new Date(a.inicio) || b.id - a.id)
}

export function textoDoBotaoSemForma(quantidade) {
  return quantidade === 1 ? 'Ver o atendimento sem forma' : 'Ver os ' + quantidade + ' atendimentos sem forma'
}
