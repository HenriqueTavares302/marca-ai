export const periodos = [
  { valor: 'qualquer', titulo: 'Qualquer horário', curto: 'Qualquer horário' },
  { valor: 'manha', titulo: 'Manhã', explicacao: 'Antes do meio-dia', curto: 'Manhã' },
  { valor: 'tarde', titulo: 'Tarde', explicacao: 'Do meio-dia em diante', curto: 'Tarde' },
]

export function textoDoPeriodo(valor) {
  const periodo = periodos.find((item) => item.valor === valor)
  return periodo ? periodo.curto : ''
}

export function comLetraMaiuscula(texto) {
  return texto ? texto.charAt(0).toUpperCase() + texto.slice(1) : ''
}

export function textoDaQuantidadeNaEspera(quantidade) {
  return quantidade === 1 ? '1 pessoa espera vaga neste dia' : quantidade + ' pessoas esperam vaga neste dia'
}

export function escolhaDaEspera(espera) {
  return (Array.isArray(espera.itens) ? espera.itens : [])
    .filter((item) => item && Number.isInteger(item.servico_id))
    .map((item) => ({ servico_id: item.servico_id, variacao_id: Number.isInteger(item.variacao_id) ? item.variacao_id : null }))
}

const errosDaEntrada = {
  limite_da_lista: 'Você já está na lista de espera de 3 dias. Saia de uma em Meus agendamentos para entrar em outra.',
  lista_cheia: 'A lista de espera deste dia está cheia. Fale com o salão pelo WhatsApp.',
  data_invalida: 'Este dia não aceita mais lista de espera. Escolha outro dia.',
  servicos_invalidos: 'Os serviços do salão mudaram. Volte e escolha de novo.',
  profissional_nao_faz_o_servico: 'O profissional não faz mais um dos serviços. Volte e escolha de novo.',
  profissional_invalido: 'O profissional não atende mais. Volte e escolha de novo.',
  tamanho_invalido: 'Os tamanhos do serviço mudaram. Volte e escolha de novo.',
  sem_internet: 'Sem conexão com a internet. Confira a conexão e tente de novo.',
}

export function mensagemDaEntrada(codigo) {
  return errosDaEntrada[codigo] || 'Não conseguimos colocar você na lista. Tente de novo.'
}
