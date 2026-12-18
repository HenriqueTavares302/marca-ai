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
  lista_de_espera_desligada: 'Este salão não está usando a lista de espera agora. Fale com o salão pelo WhatsApp.',
  data_invalida: 'Este dia não aceita mais lista de espera. Escolha outro dia.',
  servicos_invalidos: 'Os serviços do salão mudaram. Volte e escolha de novo.',
  profissional_nao_faz_o_servico: 'O profissional não faz mais um dos serviços. Volte e escolha de novo.',
  profissional_invalido: 'O profissional não atende mais. Volte e escolha de novo.',
  tamanho_invalido: 'Os tamanhos do serviço mudaram. Volte e escolha de novo.',
  sem_internet: 'Sem conexão com a internet. Confira a conexão e tente de novo.',
  verificacao_falhou: 'Não conseguimos confirmar que você não é um robô. Toque no botão para tentar de novo.',
  verificacao_indisponivel: 'A verificação de segurança não respondeu. Confira a internet e tente de novo, ou fale com o salão pelo WhatsApp.',
  muitos_pedidos: 'Foram feitos muitos pedidos desta conexão na última hora. Tente mais tarde ou fale com o salão pelo WhatsApp.',
  ja_na_lista: 'Este celular já está na lista desse dia. Se precisar mudar, fale com o salão pelo WhatsApp.',
  lista_movimentada: 'A lista de espera recebeu muitos pedidos agora. Tente de novo mais tarde ou fale com o salão pelo WhatsApp.',
  agendamentos_pausados: 'No momento, este salão não está recebendo pedidos pelo app. Fale com o salão pelo WhatsApp.',
}

const errosComWhatsapp = ['ja_na_lista', 'lista_movimentada', 'muitos_pedidos', 'lista_cheia', 'lista_de_espera_desligada', 'verificacao_indisponivel', 'agendamentos_pausados']

export function mensagemDaEntrada(codigo) {
  return errosDaEntrada[codigo] || 'Não conseguimos colocar você na lista. Tente de novo.'
}

export function entradaPedeWhatsapp(codigo) {
  return errosComWhatsapp.includes(codigo)
}
