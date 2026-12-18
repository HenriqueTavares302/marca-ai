const comecoPerigoso = /^[=+\-@\t\r]/

const situacoes = {
  agendado: 'Agendado',
  concluido: 'Concluído',
  cancelado: 'Cancelado',
  faltou: 'Faltou',
}

const formas = {
  salao: 'No salão',
  pix: 'Pix',
  dinheiro: 'Dinheiro',
  debito: 'Débito',
  credito: 'Crédito',
}

export function celula(valor) {
  if (valor === null || valor === undefined) return '""'
  let texto = String(valor)
  if (comecoPerigoso.test(texto)) texto = "'" + texto
  return '"' + texto.replace(/"/g, '""') + '"'
}

function linha(valores) {
  return valores.map(celula).join(';')
}

function planilha(cabecalho, linhas) {
  return '\uFEFF' + [linha(cabecalho), ...linhas.map(linha)].join('\r\n') + '\r\n'
}

export function dataEHora(texto) {
  const partes = /^(\d{4})-(\d{2})-(\d{2})(?: (\d{2}):(\d{2}))?$/.exec(String(texto ?? ''))
  if (!partes) return ''
  const data = partes[3] + '/' + partes[2] + '/' + partes[1]
  return partes[4] ? data + ' ' + partes[4] + ':' + partes[5] : data
}

export function valorEmReais(valor) {
  if (valor === null || valor === undefined || valor === '') return ''
  const numero = Number(valor)
  if (!Number.isFinite(numero)) return ''
  return numero.toFixed(2).replace('.', ',')
}

function lista(valor) {
  return Array.isArray(valor) ? valor : []
}

export function planilhaDeClientes(clientes) {
  return planilha(
    ['Nome', 'Celular', 'Aniversário', 'Observações', 'Cadastrado em', 'Removido'],
    lista(clientes).map((cliente) => [
      cliente.nome,
      cliente.celular,
      cliente.aniversario,
      cliente.observacoes,
      dataEHora(cliente.cadastrado_em),
      cliente.removido ? 'Sim' : 'Não',
    ]),
  )
}

export function planilhaDeAgendamentos(agendamentos) {
  return planilha(
    ['Início', 'Fim', 'Situação', 'Cliente', 'Profissional', 'Serviços', 'Valor (R$)', 'Pagamento', 'Forma recebida', 'Observações', 'Marcado em'],
    lista(agendamentos).map((agendamento) => [
      dataEHora(agendamento.inicio),
      dataEHora(agendamento.fim),
      situacoes[agendamento.status] || agendamento.status,
      agendamento.cliente,
      agendamento.profissional,
      agendamento.servicos,
      valorEmReais(agendamento.valor_total),
      formas[agendamento.forma_de_pagamento] || agendamento.forma_de_pagamento,
      formas[agendamento.forma_recebida] || agendamento.forma_recebida,
      agendamento.observacoes,
      dataEHora(agendamento.marcado_em),
    ]),
  )
}

export function nomeDoArquivo(tipo, slug, hoje) {
  const link = String(slug ?? '').replace(/[^a-z0-9-]/g, '') || 'salao'
  return tipo + '-' + link + '-' + hoje + '.csv'
}

export function textoDaQuantidade(quantidade, singular, plural) {
  return quantidade === 1 ? '1 ' + singular : quantidade + ' ' + plural
}
