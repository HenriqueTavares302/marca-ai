import { formatarDataDoBanco } from './assinatura.js'
import { formatarPreco } from './formatos.js'

function preco(valor) {
  const numero = Number(valor)
  return valor !== null && valor !== undefined && valor !== '' && Number.isFinite(numero) ? formatarPreco(numero) : ''
}

function dia(texto) {
  return formatarDataDoBanco(String(texto ?? '').slice(0, 10))
}

function nomeDoAmbiente(ambiente) {
  return ambiente === 'producao' ? 'produção' : ambiente === 'sandbox' ? 'sandbox' : ''
}

const comoParou = {
  ACCESS_TOKEN_DISABLED: 'foi desativada',
  ACCESS_TOKEN_DELETED: 'foi apagada',
  ACCESS_TOKEN_EXPIRED: 'venceu',
}

export function textoDoAviso(aviso) {
  const detalhe = aviso && aviso.detalhe && typeof aviso.detalhe === 'object' ? aviso.detalhe : {}
  const ambiente = nomeDoAmbiente(detalhe.ambiente)
  const daChave = 'A chave do Asaas' + (ambiente ? ' (' + ambiente + ')' : '')
  const cobranca = typeof detalhe.asaas_id === 'string' ? detalhe.asaas_id : ''
  switch (aviso && aviso.tipo) {
    case 'chave_vai_vencer': {
      const data = dia(detalhe.expira_em) || dia(detalhe.expira_por_falta_de_uso)
      return daChave + ' vai vencer' + (data ? ' em ' + data : '') + '. Troque a chave antes, pelo guia de publicação.'
    }
    case 'chave_parou':
      return daChave + ' ' + (comoParou[detalhe.evento] || 'parou') + '. Nenhuma cobrança sai até trocar a chave.'
    case 'chave_recusada':
      return 'O Asaas recusou a chave' + (ambiente ? ' (' + ambiente + ')' : '') + '. Confira o secret ASAAS_API_KEY.'
    case 'estorno':
      return detalhe.vencimento_desfeito === false
        ? 'Pagamento de ' + (preco(detalhe.valor) || '?') + ' estornado no Asaas. O vencimento não voltou sozinho (a assinatura mudou depois): confira e ajuste.'
        : 'Pagamento de ' + (preco(detalhe.valor) || '?') + ' estornado no Asaas. O vencimento voltou a ser o de antes.'
    case 'estorno_parcial':
      return 'Estorno parcial no Asaas. A assinatura não mudou: confira e decida.'
    case 'contestacao':
      return 'Contestação do pagamento no Asaas. A assinatura não mudou: acompanhe pelo painel do Asaas.'
    case 'pagamento_sem_uso':
      return 'Pagamento de ' + (preco(detalhe.valor_pago) || 'valor desconhecido') + ' que não serviu para nenhum vencimento. A assinatura não mudou.'
    case 'valor_diferente':
      return 'Pagamento de ' + (preco(detalhe.valor_pago) || '?') + ' numa cobrança de ' + (preco(detalhe.valor_da_cobranca) || '?') + '. A assinatura não mudou.'
    case 'baixa_manual_no_asaas':
      return 'Alguém deu baixa manual nesta cobrança pelo painel do Asaas. A assinatura não mudou: se o pagamento foi feito, registre aqui.'
    case 'falha_ao_gerar':
      return 'A cobrança não foi gerada depois de ' + (Number(detalhe.falhas) || 3) + ' tentativas' + (detalhe.ultimo_erro ? ' (último erro: ' + String(detalhe.ultimo_erro).slice(0, 80) + ')' : '') + '.'
    case 'cobranca_restaurada':
      return 'Uma cobrança cancelada foi restaurada no Asaas. O app cancelou de novo.'
    case 'cobranca_desconhecida':
      return 'A cobrança ' + (cobranca || 'do aviso') + ' não foi criada pelo app (feita à mão no painel do Asaas ou de outro salão). Nada mudou.'
    case 'cobranca_nao_confere':
      return 'A cobrança ' + (cobranca || 'do aviso') + ' não confere com o salão (referência ou cliente diferentes). Nada mudou.'
    default:
      return 'Aviso do Asaas.'
  }
}

export function avisosAbertos(avisos) {
  return Array.isArray(avisos) ? avisos.filter((aviso) => aviso && !aviso.resolvido_em) : []
}

export function textoDoInterruptor(ligada, ambiente) {
  if (!ligada) return 'Cobrança pelo Asaas: desligada'
  return 'Cobrança pelo Asaas: ligada (' + (nomeDoAmbiente(ambiente) || '?') + ')'
}

export function textoDaCobrancaAberta(cobranca) {
  if (!cobranca || typeof cobranca !== 'object') return ''
  const valor = preco(cobranca.valor)
  const vence = formatarDataDoBanco(cobranca.vence_em)
  if (cobranca.status === 'criando') return 'Gerando cobrança' + (valor ? ' de ' + valor : '')
  if (cobranca.status === 'vencida') return 'Cobrança vencida: ' + valor + (vence ? ' · venceu em ' + vence : '')
  return 'Cobrança aberta: ' + valor + (vence ? ' · vence em ' + vence : '')
}

const nomesDosStatus = {
  criando: 'Gerando',
  pendente: 'Aberta',
  vencida: 'Vencida',
  cancelando: 'Cancelando',
  cancelada: 'Cancelada',
  paga: 'Paga',
  estornada: 'Estornada',
  falhou: 'Falhou',
}

export function textoDaCobrancaDoAdmin(cobranca) {
  if (!cobranca) return ''
  const partes = [nomesDosStatus[cobranca.status] || cobranca.status, preco(cobranca.valor)]
  const vence = formatarDataDoBanco(cobranca.vence_em)
  if (vence) partes.push('vence em ' + vence)
  const paga = formatarDataDoBanco(cobranca.paga_em)
  if (paga) partes.push('paga em ' + paga + (cobranca.forma ? ' (' + (cobranca.forma === 'pix' ? 'Pix' : 'boleto') + ')' : ''))
  if (cobranca.status === 'paga' && cobranca.aplicada === false) partes.push('não mudou a assinatura')
  if (cobranca.ambiente === 'sandbox') partes.push('sandbox')
  return partes.filter(Boolean).join(' · ')
}

export function textoDosDadosDeCobranca(dados) {
  if (!dados || typeof dados !== 'object') return 'O dono ainda não informou CPF ou CNPJ.'
  return (dados.tipo === 'cnpj' ? 'CNPJ ' : 'CPF ') + dados.documento + (dados.cliente_no_asaas ? ' · cliente criado no Asaas' : '')
}
