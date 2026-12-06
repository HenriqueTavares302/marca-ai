import { formatarDiaComData } from './formatos.js'

const meses = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
]

export const diasDosAniversariantes = 7

function doisDigitos(numero) {
  return String(numero).padStart(2, '0')
}

function diasNoMes(mes) {
  if (mes === 2) return 29
  return [4, 6, 9, 11].includes(mes) ? 30 : 31
}

function ehBissexto(ano) {
  return (ano % 4 === 0 && ano % 100 !== 0) || ano % 400 === 0
}

export function aniversarioValido(dia, mes) {
  return Number.isInteger(dia) && Number.isInteger(mes) && mes >= 1 && mes <= 12 && dia >= 1 && dia <= diasNoMes(mes)
}

export function mascararAniversario(texto) {
  const digitos = String(texto || '').replace(/\D/g, '').slice(0, 4)
  return digitos.length > 2 ? digitos.slice(0, 2) + '/' + digitos.slice(2) : digitos
}

export function lerAniversario(texto) {
  const limpo = String(texto || '').trim()
  if (!limpo) return { dia: null, mes: null }
  const achado = /^(\d{1,2})\/(\d{1,2})$/.exec(limpo)
  if (!achado) return null
  const dia = Number(achado[1])
  const mes = Number(achado[2])
  return aniversarioValido(dia, mes) ? { dia, mes } : null
}

export function erroDoAniversario(texto) {
  const limpo = String(texto || '').trim()
  if (!limpo) return ''
  if (!/^\d{1,2}\/\d{1,2}$/.test(limpo)) return 'Digite o dia e o mês, como 15/03.'
  return lerAniversario(limpo) ? '' : 'Essa data não existe.'
}

export function textoDoAniversario(dia, mes) {
  return aniversarioValido(dia, mes) ? doisDigitos(dia) + '/' + doisDigitos(mes) : ''
}

export function aniversarioPorExtenso(dia, mes) {
  return aniversarioValido(dia, mes) ? dia + ' de ' + meses[mes - 1] : ''
}

function dataDoAniversario(dia, mes, ano) {
  const diaNoAno = mes === 2 && dia === 29 && !ehBissexto(ano) ? 28 : dia
  return ano + '-' + doisDigitos(mes) + '-' + doisDigitos(diaNoAno)
}

function diasEntre(de, ate) {
  const [anoDe, mesDe, diaDe] = de.split('-').map(Number)
  const [anoAte, mesAte, diaAte] = ate.split('-').map(Number)
  return Math.round((Date.UTC(anoAte, mesAte - 1, diaAte) - Date.UTC(anoDe, mesDe - 1, diaDe)) / 86400000)
}

export function proximoAniversario(dia, mes, hoje) {
  if (!aniversarioValido(dia, mes) || !/^\d{4}-\d{2}-\d{2}$/.test(hoje || '')) return null
  const ano = Number(hoje.slice(0, 4))
  let data = dataDoAniversario(dia, mes, ano)
  if (data < hoje) data = dataDoAniversario(dia, mes, ano + 1)
  return { data, faltam: diasEntre(hoje, data) }
}

export function fazAniversarioHoje(cliente, hoje) {
  if (!cliente) return false
  const proximo = proximoAniversario(cliente.aniversario_dia, cliente.aniversario_mes, hoje)
  return Boolean(proximo) && proximo.faltam === 0
}

export function aniversariantes(clientes, hoje, dias = diasDosAniversariantes) {
  return (clientes || [])
    .map((cliente) => ({ cliente, proximo: proximoAniversario(cliente.aniversario_dia, cliente.aniversario_mes, hoje) }))
    .filter(({ proximo }) => proximo && proximo.faltam <= dias)
    .sort((a, b) => a.proximo.faltam - b.proximo.faltam || a.cliente.nome.localeCompare(b.cliente.nome, 'pt-BR'))
    .map(({ cliente, proximo }) => ({ ...cliente, data: proximo.data, faltam: proximo.faltam }))
}

export function textoDeQuando(faltam, data) {
  if (faltam === 0) return 'Hoje'
  if (faltam === 1) return 'Amanhã'
  return formatarDiaComData(data) + ' · em ' + faltam + ' dias'
}

export function textoDoAniversarioNaFicha(cliente, hoje) {
  const extenso = aniversarioPorExtenso(cliente.aniversario_dia, cliente.aniversario_mes)
  if (!extenso) return ''
  const proximo = proximoAniversario(cliente.aniversario_dia, cliente.aniversario_mes, hoje)
  if (!proximo || proximo.faltam > diasDosAniversariantes) return extenso
  if (proximo.faltam === 0) return extenso + ' · hoje'
  if (proximo.faltam === 1) return extenso + ' · amanhã'
  return extenso + ' · em ' + proximo.faltam + ' dias'
}
