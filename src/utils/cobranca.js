import { formatarDataDoBanco } from './assinatura.js'
import { formatarPreco } from './formatos.js'
import { partesEmSaoPaulo } from './fuso.js'

export const tamanhoMaximoDoNome = 100

const formatoDoLinkDoAsaas = /^https:\/\/(sandbox\.asaas\.com|www\.asaas\.com|asaas\.com)\/[A-Za-z0-9/_.?=&-]*$/

export function linkDoBoleto(texto) {
  return typeof texto === 'string' && texto.length <= 300 && formatoDoLinkDoAsaas.test(texto) ? texto : ''
}

export function limparDocumento(texto) {
  return String(texto ?? '').replace(/[\s./-]/g, '').toUpperCase()
}

function digitosConferem(documento, tamanho, peso) {
  for (let digito = 1; digito <= 2; digito++) {
    const ate = tamanho + digito - 1
    let soma = 0
    for (let i = 0; i < ate; i++) soma += (documento.charCodeAt(i) - 48) * peso(i, ate)
    const resto = soma % 11
    const esperado = tamanho === 9 ? (soma * 10) % 11 % 10 : resto < 2 ? 0 : 11 - resto
    if (esperado !== Number(documento[ate])) return false
  }
  return true
}

const pesosDoCnpj = [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]

export function tipoDoDocumento(texto) {
  const documento = limparDocumento(texto)
  if (/^[0-9]{11}$/.test(documento)) {
    if (/^(.)\1{10}$/.test(documento)) return null
    return digitosConferem(documento, 9, (i, ate) => ate + 1 - i) ? 'cpf' : null
  }
  if (/^[0-9A-Z]{12}[0-9]{2}$/.test(documento)) {
    if (/^(.)\1{13}$/.test(documento)) return null
    return digitosConferem(documento, 12, (i, ate) => pesosDoCnpj[i + 13 - ate]) ? 'cnpj' : null
  }
  return null
}

function temCaractereDeControle(texto) {
  return [...texto].some((letra) => letra.charCodeAt(0) < 32 || letra.charCodeAt(0) === 127)
}

export function limparNome(texto) {
  return String(texto ?? '').replace(/\s+/g, ' ').trim()
}

export function errosDosDadosDeCobranca({ documento, nome }) {
  const erros = {}
  if (!limparDocumento(documento)) erros.documento = 'Digite o CPF ou o CNPJ.'
  else if (!tipoDoDocumento(documento)) erros.documento = 'Confira o CPF ou o CNPJ: algum número está errado.'
  const limpo = limparNome(nome)
  if (limpo.length < 2) erros.nome = 'Digite o nome de quem paga.'
  else if (limpo.length > tamanhoMaximoDoNome || temCaractereDeControle(limpo)) erros.nome = 'Use até 100 letras, sem símbolos especiais.'
  return erros
}

export function etapaDaCobranca(dados) {
  if (!dados || typeof dados !== 'object' || dados.cobranca_ligada !== true) return 'desligada'
  const cobranca = dados.cobranca
  if (cobranca && (cobranca.status === 'pendente' || cobranca.status === 'vencida')) return 'aberta'
  if (dados.gerando === true) return 'gerando'
  if (cobranca && cobranca.status === 'paga') return 'paga'
  if (!dados.dados) return 'sem_dados'
  return 'aguardando'
}

function quandoVence(cobranca, hoje) {
  const data = formatarDataDoBanco(cobranca.vence_em)
  if (!data) return ''
  if (cobranca.status === 'vencida' || (hoje && cobranca.vence_em < hoje)) return 'Venceu em ' + data + '. Ainda dá para pagar.'
  if (hoje && cobranca.vence_em === hoje) return 'Vence hoje (' + data + ').'
  return 'Vence em ' + data + '.'
}

export function textosDaCobranca(dados, agora = new Date()) {
  const etapa = etapaDaCobranca(dados)
  const cobranca = dados && dados.cobranca
  const hoje = partesEmSaoPaulo(agora).data
  if (etapa === 'aberta') {
    return {
      etapa,
      valor: formatarPreco(Number(cobranca.valor)),
      vencimento: quandoVence(cobranca, hoje),
      pix: typeof cobranca.pix_copia_e_cola === 'string' && cobranca.pix_copia_e_cola ? cobranca.pix_copia_e_cola : '',
      boleto: linkDoBoleto(cobranca.boleto_url),
      linha: typeof cobranca.linha_digitavel === 'string' ? cobranca.linha_digitavel : '',
    }
  }
  if (etapa === 'paga') {
    const forma = cobranca.forma === 'pix' ? 'pelo Pix' : cobranca.forma === 'boleto' ? 'pelo boleto' : ''
    const data = formatarDataDoBanco(cobranca.paga_em)
    return {
      etapa,
      linha: 'Pagamento de ' + formatarPreco(Number(cobranca.valor)) + ' recebido' + (data ? ' em ' + data : '') + (forma ? ' ' + forma : '') + '. Obrigado!',
    }
  }
  return { etapa }
}

export function textoDoDocumento(dados) {
  if (!dados || !dados.dados) return ''
  return (dados.dados.tipo === 'cnpj' ? 'CNPJ ' : 'CPF ') + dados.dados.documento
}

const mensagens = {
  documento_invalido: 'Confira o CPF ou o CNPJ: algum número está errado.',
  nome_invalido: 'Confira o nome de quem paga: de 2 a 100 letras.',
  cobranca_desligada: 'O pagamento pelo app ainda não está ligado. Fale com o suporte.',
  mudancas_demais: 'Os dados de cobrança já foram trocados 10 vezes hoje. Tente de novo amanhã.',
  salao_isento: 'Este salão é isento: não há mensalidade para pagar.',
  sem_mudanca: 'Esses já são os dados de cobrança do salão.',
  nao_encontrado: 'Não encontramos a assinatura do salão. Fale com o suporte.',
}

export function mensagemDaCobranca(codigo, mensagemPadrao) {
  return mensagens[codigo] || mensagemPadrao || 'Algo deu errado. Tente de novo.'
}
