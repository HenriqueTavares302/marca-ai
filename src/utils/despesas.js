import { formatarPreco, nomeDoMes } from './formatos.js'
import { somarDias } from './fuso.js'
import { lerPreco } from './servico.js'

export const formasDaDespesa = [
  { valor: 'dinheiro', rotulo: 'Dinheiro' },
  { valor: 'pix', rotulo: 'Pix' },
  { valor: 'debito', rotulo: 'Débito' },
  { valor: 'credito', rotulo: 'Crédito' },
  { valor: 'boleto', rotulo: 'Boleto' },
]

export const categoriasDaDespesa = [
  { valor: 'produtos', rotulo: 'Produtos' },
  { valor: 'aluguel', rotulo: 'Aluguel' },
  { valor: 'contas', rotulo: 'Contas' },
  { valor: 'impostos', rotulo: 'Impostos' },
  { valor: 'salarios', rotulo: 'Salários' },
  { valor: 'outros', rotulo: 'Outros' },
]

export const maiorValorDaDespesa = 100000
export const limiteDaDescricao = 80
export const diasParaRepetir = 31
export const maiorPeriodoEmDias = 366

function rotuloDaLista(lista, valor) {
  const item = lista.find((opcao) => opcao.valor === valor)
  return item ? item.rotulo : ''
}

export function rotuloDaForma(valor) {
  return rotuloDaLista(formasDaDespesa, valor)
}

export function rotuloDaCategoria(valor) {
  return rotuloDaLista(categoriasDaDespesa, valor)
}

function doisDigitos(numero) {
  return String(numero).padStart(2, '0')
}

function ultimoDiaDoMes(ano, mes) {
  return new Date(Date.UTC(ano, mes, 0)).getUTCDate()
}

function dataValida(texto) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(texto || '')) return false
  const [ano, mes, dia] = texto.split('-').map(Number)
  return mes >= 1 && mes <= 12 && dia >= 1 && dia <= ultimoDiaDoMes(ano, mes)
}

export function diasEntre(de, ate) {
  const [a1, m1, d1] = de.split('-').map(Number)
  const [a2, m2, d2] = ate.split('-').map(Number)
  return Math.round((Date.UTC(a2, m2 - 1, d2) - Date.UTC(a1, m1 - 1, d1)) / 86400000)
}

export function limitesDaData(hoje) {
  const [ano, mes, dia] = hoje.split('-').map(Number)
  const menor = ano - 5 + '-' + doisDigitos(mes) + '-' + doisDigitos(Math.min(dia, ultimoDiaDoMes(ano - 5, mes)))
  return { menor, maior: somarDias(hoje, 366) }
}

export function limparDescricao(texto) {
  return String(texto || '').replace(/\s+/g, ' ').trim()
}

export function formularioVazio(hoje) {
  return { descricao: '', valor: '', data: hoje, forma: '', categoria: '', repetir: false }
}

export function formularioDaDespesa(despesa) {
  return {
    descricao: despesa.descricao,
    valor: despesa.valor.toFixed(2).replace('.', ','),
    data: despesa.data,
    forma: despesa.formaPagamento,
    categoria: despesa.categoria,
    repetir: false,
  }
}

export function podeRepetirNaData(data, hoje) {
  return dataValida(data) && Math.abs(diasEntre(hoje, data)) <= diasParaRepetir
}

export function errosDaDespesa(formulario, hoje) {
  const erros = {}
  const descricao = limparDescricao(formulario.descricao)
  if (descricao === '') erros.descricao = 'Escreva o que foi pago.'
  else if (descricao.length < 2) erros.descricao = 'Escreva pelo menos 2 letras.'
  else if (descricao.length > limiteDaDescricao) erros.descricao = 'Use até ' + limiteDaDescricao + ' letras.'
  else if ([...descricao].some((letra) => letra.charCodeAt(0) < 32 || letra.charCodeAt(0) === 127)) erros.descricao = 'Use só letras, números e pontuação.'

  const textoDoValor = String(formulario.valor || '').trim()
  const valor = textoDoValor === '' ? null : lerPreco(textoDoValor)
  if (textoDoValor === '') erros.valor = 'Digite o valor.'
  else if (/,\d{3,}$/.test(textoDoValor.replace(/\s/g, ''))) erros.valor = 'Use até 2 números depois da vírgula, como 120,50.'
  else if (valor === null)erros.valor = 'Digite só o número, como 120,50.'
  else if (valor <= 0) erros.valor = 'O valor precisa ser maior que zero.'
  else if (valor > maiorValorDaDespesa) erros.valor = 'O valor máximo é ' + formatarPreco(maiorValorDaDespesa) + '.'

  const limites = limitesDaData(hoje)
  if (!dataValida(formulario.data)) erros.data = 'Escolha a data.'
  else if (formulario.data < limites.menor) erros.data = 'A data pode ser de até 5 anos atrás.'
  else if (formulario.data > limites.maior) erros.data = 'A data pode ser de até 1 ano à frente.'
  else if (formulario.repetir && !podeRepetirNaData(formulario.data, hoje)) {
    erros.data = 'Para repetir todo mês, use uma data de até ' + diasParaRepetir + ' dias antes ou depois de hoje.'
  }

  if (!formasDaDespesa.some((forma) => forma.valor === formulario.forma)) erros.forma = 'Escolha a forma de pagamento.'
  if (!categoriasDaDespesa.some((categoria) => categoria.valor === formulario.categoria)) erros.categoria = 'Escolha a categoria.'

  return { erros, temErro: Object.keys(erros).length > 0 }
}

export function dadosDaDespesa(formulario) {
  return {
    descricao: limparDescricao(formulario.descricao),
    valor: lerPreco(String(formulario.valor).trim()),
    data: formulario.data,
    forma_pagamento: formulario.forma,
    categoria: formulario.categoria,
    repetir: formulario.repetir === true,
  }
}

export function diaDaData(data) {
  return Number(data.slice(8, 10))
}

export function textoDaRepeticao(dia) {
  return dia > 28 ? 'Todo mês, no dia ' + dia + ' (ou no último dia do mês)' : 'Todo mês, no dia ' + dia
}

const mensagensDoBanco = {
  descricao_invalida: 'Confira a descrição: use de 2 a 80 letras.',
  valor_invalido: 'Confira o valor: maior que zero e até ' + formatarPreco(maiorValorDaDespesa) + '.',
  data_invalida: 'Confira a data: de até 5 anos atrás a até 1 ano à frente.',
  data_da_repeticao_invalida: 'Para repetir todo mês, use uma data de até ' + diasParaRepetir + ' dias antes ou depois de hoje.',
  forma_invalida: 'Escolha a forma de pagamento.',
  categoria_invalida: 'Escolha a categoria.',
  despesa_invalida: 'Confira os dados da despesa e tente de novo.',
  sem_permissao: 'Só o dono lança e muda despesas.',
  nao_encontrado: 'Esta despesa não existe mais. A lista foi atualizada.',
}

export function mensagemDoErroDaDespesa(codigo) {
  return mensagensDoBanco[codigo] || null
}

export function mesDaData(data) {
  return data.slice(0, 7)
}

export function periodoDoMes(mes) {
  const [ano, numero] = mes.split('-').map(Number)
  return {
    inicio: mes + '-01',
    fim: mes + '-' + doisDigitos(ultimoDiaDoMes(ano, numero)),
    titulo: nomeDoMes(numero) + ' de ' + ano,
  }
}

export function andarNoMes(mes, passo) {
  const [ano, numero] = mes.split('-').map(Number)
  const total = ano * 12 + (numero - 1) + passo
  return Math.floor(total / 12) + '-' + doisDigitos((total % 12) + 1)
}

export function mesPedido(texto, hoje) {
  if (!/^\d{4}-\d{2}$/.test(texto || '')) return mesDaData(hoje)
  const numero = Number(texto.slice(5, 7))
  const limites = limitesDaData(hoje)
  if (numero < 1 || numero > 12 || texto < mesDaData(limites.menor) || texto > mesDaData(limites.maior)) return mesDaData(hoje)
  return texto
}

export function totalDasDespesas(despesas) {
  return Math.round(despesas.reduce((soma, despesa) => soma + despesa.valor, 0) * 100) / 100
}

export function errosDoPeriodo(de, ate) {
  if (!dataValida(de) || !dataValida(ate)) return 'Escolha as duas datas.'
  if (ate < de) return 'A data final precisa vir depois da inicial.'
  if (diasEntre(de, ate) > maiorPeriodoEmDias) return 'Escolha no máximo 1 ano entre as datas.'
  return ''
}

export function textoDoSaldo(saldo) {
  if (saldo < 0) return '−' + formatarPreco(-saldo)
  return formatarPreco(saldo)
}
