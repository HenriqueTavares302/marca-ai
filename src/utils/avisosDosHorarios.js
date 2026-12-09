const nomesDosMotivos = {
  folga: 'folga',
  ferias: 'férias',
  feriado: 'feriado',
  compromisso: 'compromisso',
  curso: 'curso',
}

export const textoDoEncaixe = 'Chame no WhatsApp para um possível encaixe.'

export function duracaoEmPalavras(minutos) {
  if (minutos < 60) return minutos + ' min'
  if (minutos % 1440 === 0) return minutos === 1440 ? '1 dia' : minutos / 1440 + ' dias'
  const horas = Math.floor(minutos / 60)
  const resto = minutos % 60
  return resto === 0 ? horas + ' h' : horas + ' h ' + resto + ' min'
}

export function textoDaPausa(pausa, candidatos, comProfissionalEscolhido) {
  const quem = !comProfissionalEscolhido && candidatos >= 2 ? 'nenhum profissional atende' : 'o profissional não atende'
  const nome = nomesDosMotivos[pausa.motivo]
  const final = nome ? ' (' + nome + ').' : '.'
  if (pausa.ateOFim && !pausa.desdeOInicio) return 'A partir das ' + pausa.inicio + ' ' + quem + final
  if (pausa.desdeOInicio && !pausa.ateOFim) return 'Até as ' + pausa.fim + ' ' + quem + final
  return 'Das ' + pausa.inicio + ' às ' + pausa.fim + ' ' + quem + final
}

export function textoDoDiaOcupado(pausas, candidatos, comProfissionalEscolhido) {
  if (pausas.length !== 1) return null
  const pausa = textoDaPausa(pausas[0], candidatos, comProfissionalEscolhido)
  return 'Os horários deste dia estão ocupados, e ' + pausa.charAt(0).toLowerCase() + pausa.slice(1) + ' ' + textoDoEncaixe
}

export function textoDaAntecedencia(antecedencia) {
  const pedido = '(o salão pede ' + duracaoEmPalavras(antecedencia.minutos) + ' de antecedência).'
  if (!antecedencia.aPartir) return 'Para hoje não há mais horários ' + pedido
  return 'Para hoje, horários a partir das ' + antecedencia.aPartir + ' ' + pedido
}

export function textoDaDuracao(minutos) {
  if (!Number.isInteger(minutos) || minutos < 90) return null
  return 'Mostrando só os horários em que cabe o atendimento (' + duracaoEmPalavras(minutos) + ').'
}
