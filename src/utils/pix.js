import { formatarPreco } from './formatos.js'

export const tiposDeChave = [
  {
    valor: 'aleatoria',
    titulo: 'Chave aleatória',
    detalhe: 'Recomendada. Você cria no app do banco em segundos.',
    exemplo: '123e4567-e89b-12d3-a456-426614174000',
    modoDeEntrada: 'text',
  },
  { valor: 'celular', titulo: 'Celular', detalhe: '', exemplo: '(00) 90000-0000', modoDeEntrada: 'tel' },
  { valor: 'email', titulo: 'E-mail', detalhe: '', exemplo: 'pix@exemplo.com', modoDeEntrada: 'email' },
  { valor: 'cnpj', titulo: 'CNPJ', detalhe: '', exemplo: '00.000.000/0000-00', modoDeEntrada: 'text' },
  { valor: 'cpf', titulo: 'CPF', detalhe: '', exemplo: '000.000.000-00', modoDeEntrada: 'numeric' },
]

export const avisoDaChave = {
  cpf: 'Todo cliente que pagar pelo Pix vai ver este CPF. Prefira uma chave aleatória.',
  celular: 'Todo cliente que pagar pelo Pix vai ver este celular.',
  email: 'Todo cliente que pagar pelo Pix vai ver este e-mail.',
}

export const limiteDoNome = 25
export const limiteDaCidade = 15

function cpfValido(cpf) {
  if (!/^[0-9]{11}$/.test(cpf) || /^(.)\1{10}$/.test(cpf)) return false
  for (const posicao of [9, 10]) {
    let soma = 0
    for (let i = 0; i < posicao; i++) soma += Number(cpf[i]) * (posicao + 1 - i)
    if (((soma * 10) % 11) % 10 !== Number(cpf[posicao])) return false
  }
  return true
}

function cnpjValido(cnpj) {
  if (!/^[0-9A-Z]{12}[0-9]{2}$/.test(cnpj) || /^(.)\1{13}$/.test(cnpj)) return false
  for (const posicao of [12, 13]) {
    let soma = 0
    for (let i = 0; i < posicao; i++) soma += (cnpj.charCodeAt(i) - 48) * (((posicao - 1 - i) % 8) + 2)
    const resto = soma % 11
    if ((resto < 2 ? 0 : 11 - resto) !== Number(cnpj[posicao])) return false
  }
  return true
}

export function normalizarChavePix(tipo, chave) {
  const texto = String(chave ?? '').trim()
  let digitos = texto.replace(/[^0-9]/g, '')
  if (tipo === 'aleatoria') {
    const minusculas = texto.toLowerCase()
    return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(minusculas) ? minusculas : null
  }
  if (tipo === 'celular') {
    if (digitos.length === 13 && digitos.startsWith('55')) digitos = digitos.slice(2)
    return /^[0-9+() .-]+$/.test(texto) && /^[0-9]{2}9[0-9]{8}$/.test(digitos) ? '+55' + digitos : null
  }
  if (tipo === 'email') {
    const minusculas = texto.toLowerCase()
    return minusculas.length <= 77 && /^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(minusculas) ? minusculas : null
  }
  if (tipo === 'cpf') {
    return /^[0-9 .-]+$/.test(texto) && cpfValido(digitos) ? digitos : null
  }
  if (tipo === 'cnpj') {
    const maiusculas = texto.toUpperCase()
    const limpo = maiusculas.replace(/[^0-9A-Z]/g, '')
    return /^[0-9A-Z ./-]+$/.test(maiusculas) && cnpjValido(limpo) ? limpo : null
  }
  return null
}

export function limparEspacos(texto) {
  return String(texto ?? '')
    .replace(/\s+/g, ' ')
    .trim()
}

export function textoParaOPix(texto, limite) {
  return limparEspacos(
    String(texto ?? '')
      .normalize('NFD')
      .replace(/[̀-ͯ]/g, '')
      .replace(/[^A-Za-z0-9 ]/g, ' '),
  )
    .slice(0, limite)
    .trim()
}

function campo(id, valor) {
  return id + String(valor.length).padStart(2, '0') + valor
}

export function crc16(texto) {
  let crc = 0xffff
  for (const byte of new TextEncoder().encode(texto)) {
    crc ^= byte << 8
    for (let bit = 0; bit < 8; bit++) {
      crc = crc & 0x8000 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff
    }
  }
  return crc.toString(16).toUpperCase().padStart(4, '0')
}

export const textoDoPixAConfirmar = 'O salão confirma o Pix assim que receber.'

export function txidDoAgendamento(id) {
  return 'MARCAAI' + id
}

export function montarBrCode({ chave, nome, cidade, valor, txid }) {
  const conta = campo('00', 'br.gov.bcb.pix') + campo('01', chave)
  const texto =
    campo('00', '01') +
    campo('26', conta) +
    campo('52', '0000') +
    campo('53', '986') +
    (typeof valor === 'number' && valor > 0 ? campo('54', valor.toFixed(2)) : '') +
    campo('58', 'BR') +
    campo('59', textoParaOPix(nome, limiteDoNome)) +
    campo('60', textoParaOPix(cidade, limiteDaCidade)) +
    campo('62', campo('05', txid || '***')) +
    '6304'
  return texto + crc16(texto)
}

export function valorDoPix(cobranca, sinal, precos) {
  const temTodos = precos.length > 0 && precos.every((preco) => typeof preco === 'number')
  const centavosDaBase = temTodos ? precos.reduce((total, preco) => total + Math.round(preco * 100), 0) : null
  let centavos = null
  if (cobranca === 'inteiro') centavos = centavosDaBase
  if (cobranca === 'porcentagem' && centavosDaBase !== null) {
    centavos = Math.max(Math.round((centavosDaBase * sinal) / 100), 100)
  }
  if (cobranca === 'fixo' && typeof sinal === 'number') centavos = Math.round(sinal * 100)
  if (centavos !== null && centavosDaBase !== null) centavos = Math.min(centavos, centavosDaBase)
  if (centavos === null || centavos < 100) return null
  return centavos / 100
}

export function ehSinal(valor, valorTotal) {
  return typeof valorTotal !== 'number' || valor < valorTotal
}

export function detalheDoPix(valor, valorTotal) {
  return ehSinal(valor, valorTotal) ? 'Sinal. O resto você paga no salão.' : 'Valor do atendimento.'
}

export function textoDoValorDoPix(valor, valorTotal) {
  if (ehSinal(valor, valorTotal)) {
    return 'Sinal de ' + formatarPreco(valor) + ' pelo Pix agora, o resto no salão'
  }
  return formatarPreco(valor) + ' pelo Pix agora'
}

export function exemploDaCobranca(cobranca, sinal) {
  const valor = valorDoPix(cobranca, sinal, [80])
  if (valor === null) return ''
  const servico = 'Exemplo: num serviço de ' + formatarPreco(80) + ', o cliente paga ' + formatarPreco(valor) + ' pelo Pix'
  return valor === 80 ? servico + '.' : servico + ' e o resto no salão.'
}
