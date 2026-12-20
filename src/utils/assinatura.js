import { formatarDataCurta, formatarPreco, linkDoWhatsapp } from './formatos.js'
import { partesEmSaoPaulo, somarDias } from './fuso.js'
import { nomeDaMarca } from './marca.js'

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
  if (assinatura.cancelada_em) return { plano, situacao: 'Cancelada. O salão funciona até ' + vencimento + '.', aviso: '', atrasada: false }
  const situacao = assinatura.status === 'teste' ? 'Teste grátis até ' + vencimento : 'Próximo vencimento: ' + vencimento
  const faltam = Number(assinatura.dias_para_vencer)
  let aviso = ''
  if (assinatura.fase === 'aviso' && Number.isInteger(faltam)) {
    aviso = faltam === 0 ? 'Vence hoje.' : 'Faltam ' + textoDeDias(faltam) + '.'
  }
  return { plano, situacao, aviso, atrasada: false }
}

export function dataDoInstante(instante) {
  if (!instante) return ''
  const momento = new Date(instante)
  if (Number.isNaN(momento.getTime())) return ''
  return formatarDataDoBanco(partesEmSaoPaulo(momento).data)
}

export function contatoDoSuporte(dados) {
  const whatsapp = dados && /^55\d{10,11}$/.test(String(dados.whatsapp_do_suporte ?? '')) ? dados.whatsapp_do_suporte : ''
  const email =
    dados && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(String(dados.email_do_suporte ?? '')) ? dados.email_do_suporte : ''
  return {
    linkDoWhatsapp: whatsapp ? linkDoWhatsapp(whatsapp) : '',
    linkDoEmail: email ? 'mailto:' + email : '',
    email,
  }
}

function frasePagamento(contato) {
  if (contato.linkDoWhatsapp || contato.linkDoEmail) return 'Para pagar, fale com o suporte do ' + nomeDaMarca + '.'
  return 'Para pagar, fale com quem te convidou para o ' + nomeDaMarca + '.'
}

function quandoVence(faltam) {
  if (faltam === 0) return 'hoje'
  if (faltam === 1) return 'amanhã'
  return 'em ' + textoDeDias(faltam)
}

export const fraseDoPagamentoPeloApp = 'Pague pelo app, com Pix ou boleto: toque em Ver assinatura.'

export function avisoDaAssinatura(assinatura, pagaPeloApp = false) {
  if (!assinatura || typeof assinatura !== 'object' || assinatura.status === 'isenta') return null
  const vencimento = formatarDataDoBanco(assinatura.vencimento)
  if (!vencimento) return null
  const valor = textoDoValorDoPlano(assinatura.valor_da_proxima_cobranca, assinatura.periodo)
  const contato = pagaPeloApp ? { linkDoWhatsapp: '', linkDoEmail: '', email: '' } : contatoDoSuporte(assinatura)

  if (assinatura.cancelada_em) {
    return {
      tipo: 'cancelada',
      titulo: 'Assinatura cancelada',
      linhas: ['O salão funciona normalmente até ' + vencimento + '.', 'Mudou de ideia? Toque em Ver assinatura e depois em Reativar.'],
      contato: { linkDoWhatsapp: '', linkDoEmail: '', email: '' },
    }
  }

  const atraso = Number(assinatura.dias_de_atraso) || 0
  if (atraso > 0) {
    const linhas = ['Venceu em ' + vencimento + ' (há ' + textoDeDias(atraso) + ').' + (valor ? ' Valor: ' + valor + '.' : '')]
    if (assinatura.bloqueio_ligado === true && atraso <= 7) {
      linhas.push('Pague até ' + formatarDataDoBanco(somarDias(assinatura.vencimento, 7)) + ' para a agenda continuar aberta.')
    }
    linhas.push(pagaPeloApp ? fraseDoPagamentoPeloApp : frasePagamento(contato))
    return { tipo: 'atraso', titulo: 'Sua assinatura está atrasada', linhas, contato }
  }

  const faltam = Number(assinatura.dias_para_vencer)
  if (assinatura.fase !== 'aviso' || !Number.isInteger(faltam)) return null
  if (assinatura.status === 'teste') {
    return {
      tipo: 'aviso',
      titulo: 'Seu teste grátis termina ' + quandoVence(faltam),
      linhas: ['Último dia do teste: ' + vencimento + '.' + (valor ? ' Para continuar, o valor é ' + valor + '.' : ''), ...(pagaPeloApp ? [fraseDoPagamentoPeloApp] : [])],
      contato: { linkDoWhatsapp: '', linkDoEmail: '', email: '' },
    }
  }
  return {
    tipo: 'aviso',
    titulo: 'Sua assinatura vence ' + quandoVence(faltam),
    linhas: ['Vencimento: ' + vencimento + '.' + (valor ? ' Valor: ' + valor + '.' : ''), ...(pagaPeloApp ? [fraseDoPagamentoPeloApp] : [])],
    contato: { linkDoWhatsapp: '', linkDoEmail: '', email: '' },
  }
}

export function pagamentoDaAssinatura(assinatura) {
  if (!assinatura || typeof assinatura !== 'object' || assinatura.status === 'isenta' || assinatura.cancelada_em) return null
  const contato = contatoDoSuporte(assinatura)
  return { texto: frasePagamento(contato), contato }
}

export const fraseDoPagamentoNoBloqueio = 'Pague pelo app, com Pix ou boleto, logo abaixo.'

export function textosDoBloqueio(situacao, pagaPeloApp = false) {
  if (!situacao || situacao.bloqueado !== true) return null
  const contato = contatoDoSuporte(situacao)
  if (situacao.dono !== true) {
    return {
      titulo: 'O painel do salão está fechado',
      linhas: ['Por enquanto, a agenda não pode ser mudada por aqui. Seus próximos horários estão abaixo.', 'Fale com o dono do salão.'],
      contato: { linkDoWhatsapp: '', linkDoEmail: '', email: '' },
    }
  }
  if (situacao.motivo === 'exclusao') {
    return {
      titulo: 'O salão será excluído em ' + dataDoInstante(situacao.exclusao_em),
      linhas: [
        'Até lá, o painel e a vitrine ficam fechados.',
        'Mudou de ideia? Toque em Desistir da exclusão.',
        'Depois dessa data, tudo é apagado e não dá para desfazer.',
      ],
      contato,
    }
  }
  const vencimento = formatarDataDoBanco(situacao.vencimento)
  if (situacao.motivo === 'cancelada') {
    return {
      titulo: 'Sua assinatura foi cancelada',
      linhas: [
        'O período pago terminou em ' + vencimento + '.',
        'Os clientes não conseguem marcar pela vitrine.',
        'Seus dados continuam guardados. Para voltar a usar, toque em Reativar a assinatura.',
      ],
      contato,
    }
  }
  const atraso = Number(situacao.dias_de_atraso) || 0
  const valor = situacao.valor_da_proxima_cobranca !== null && situacao.valor_da_proxima_cobranca !== undefined && Number.isFinite(Number(situacao.valor_da_proxima_cobranca))
    ? formatarPreco(Number(situacao.valor_da_proxima_cobranca))
    : ''
  return {
    titulo: 'O painel está fechado por falta de pagamento',
    linhas: [
      'A assinatura venceu em ' + vencimento + (atraso > 0 ? ' (há ' + textoDeDias(atraso) + ')' : '') + '.' + (valor ? ' Valor: ' + valor + '.' : ''),
      situacao.vitrine_fechada === true
        ? 'Os clientes também não conseguem marcar pela vitrine.'
        : 'Os clientes continuam marcando pela vitrine.',
      'Seus dados continuam guardados. Quando o pagamento for registrado, tudo volta na hora.',
      pagaPeloApp ? fraseDoPagamentoNoBloqueio : frasePagamento(contato),
    ],
    contato,
  }
}

const mensagensDaAssinatura = {
  salao_isento: 'Este salão é isento: não há assinatura para cancelar.',
  ja_cancelada: 'A assinatura já estava cancelada.',
  nao_cancelada: 'A assinatura já está ativa.',
  ja_pedida: 'A exclusão do salão já foi pedida.',
  nao_pedida: 'Não há pedido de exclusão.',
  prazo_encerrado: 'O prazo para desistir já terminou.',
  confirmacao_invalida: 'O link digitado não é o do seu salão. Confira e digite de novo.',
  senha_errada: 'Senha incorreta. Digite a senha que você usa para entrar no app.',
  senha_necessaria: 'Não conseguimos conferir a sua senha. Digite de novo e tente outra vez.',
  exportacoes_demais: 'Você já baixou os dados 10 vezes hoje. Tente de novo amanhã.',
  verificacao_falhou: 'Não conseguimos confirmar que você não é um robô. Toque no botão de novo.',
  precisa_de_toque: 'Toque no quadrado "Confirme que você é humano", acima do botão, e tente de novo.',
  verificacao_indisponivel: 'A verificação de segurança não respondeu. Confira a internet e tente de novo.',
  muitas_tentativas: 'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.',
  sem_conexao: 'Não conseguimos falar com o sistema agora. Confira a internet e tente de novo.',
}

export function mensagemDaAssinatura(codigo, mensagemPadrao) {
  return mensagensDaAssinatura[codigo] || mensagemPadrao || 'Algo deu errado. Tente de novo.'
}

export function linkDigitadoConfere(digitado, slug) {
  return typeof slug === 'string' && slug.length > 0 && String(digitado ?? '').trim().toLowerCase() === slug
}

export function agendaDoBloqueio(lista, hoje) {
  if (!Array.isArray(lista)) return []
  const amanha = somarDias(hoje, 1)
  const dias = []
  for (const item of lista) {
    if (!item || !item.inicio) continue
    const inicio = partesEmSaoPaulo(item.inicio)
    const fim = item.fim ? partesEmSaoPaulo(item.fim) : null
    let dia = dias[dias.length - 1]
    if (!dia || dia.data !== inicio.data) {
      const titulo = inicio.data === hoje ? 'Hoje' : inicio.data === amanha ? 'Amanhã' : formatarDataCurta(inicio.data)
      dia = { data: inicio.data, titulo, horarios: [] }
      dias.push(dia)
    }
    dia.horarios.push({
      chave: item.inicio + '-' + dia.horarios.length,
      hora: inicio.hora,
      ate: fim ? fim.hora : '',
      cliente: item.cliente || 'Cliente',
      servicos: item.servicos || 'Sem serviço',
      profissional: item.profissional || '',
    })
  }
  return dias
}
