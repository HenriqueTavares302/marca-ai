import { formatarPreco } from './formatos.js'

export function formatarDataDoBanco(data) {
  const partes = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(data ?? ''))
  return partes ? partes[3] + '/' + partes[2] + '/' + partes[1] : ''
}

export function textoDoValorDoPlano(valor, periodo) {
  if (valor === null || valor === undefined || valor === '') return ''
  const numero = Number(valor)
  if (!Number.isFinite(numero)) return ''
  return formatarPreco(numero) + (periodo === 'anual' ? '/ano' : '/mês')
}

export function textoDeDias(dias) {
  return dias === 1 ? '1 dia' : dias + ' dias'
}

export function linhasDaAssinatura(assinatura) {
  if (!assinatura || typeof assinatura !== 'object') return null
  if (assinatura.status === 'isenta') return { plano: 'Plano: isento', situacao: '', aviso: '', atrasada: false }

  const nome = typeof assinatura.nome_do_plano === 'string' ? assinatura.nome_do_plano : ''
  if (!nome) return null
  const valor = textoDoValorDoPlano(assinatura.valor_da_proxima_cobranca, assinatura.periodo)
  const plano = 'Plano: ' + nome + (valor ? ' · ' + valor : '')
  const atraso = Number(assinatura.dias_de_atraso) || 0

  if (assinatura.status === 'atrasada' && atraso > 0) {
    return { plano, situacao: 'Atrasada há ' + textoDeDias(atraso), aviso: '', atrasada: true }
  }

  const vencimento = formatarDataDoBanco(assinatura.vencimento)
  if (!vencimento) return { plano, situacao: '', aviso: '', atrasada: false }
  const situacao = assinatura.status === 'teste' ? 'Teste grátis até ' + vencimento : 'Próximo vencimento: ' + vencimento
  const faltam = Number(assinatura.dias_para_vencer)
  let aviso = ''
  if (assinatura.fase === 'aviso' && Number.isInteger(faltam)) {
    aviso = faltam === 0 ? 'Vence hoje.' : 'Faltam ' + textoDeDias(faltam) + '.'
  }
  return { plano, situacao, aviso, atrasada: false }
}
