import { limiteDoBalcao } from './calendarioDoMes.js'
import { formatarDataCurta } from './formatos.js'
import { partesEmSaoPaulo } from './fuso.js'

export const frequencias = [
  { valor: 'semanal', rotulo: 'Toda semana', texto: 'toda semana' },
  { valor: '2_semanas', rotulo: 'A cada 2 semanas', texto: 'a cada 2 semanas' },
  { valor: '3_semanas', rotulo: 'A cada 3 semanas', texto: 'a cada 3 semanas' },
  { valor: '4_semanas', rotulo: 'A cada 4 semanas', texto: 'a cada 4 semanas' },
  { valor: 'mensal', rotulo: 'Todo mês', texto: 'todo mês, no mesmo dia' },
]

export const menorQuantidade = 2
export const maiorQuantidade = 52

export const repeticaoInicial = { frequencia: '', fim: 'vezes', vezes: '4', ate: '' }

export function textoDaFrequencia(valor) {
  const frequencia = frequencias.find((item) => item.valor === valor)
  return frequencia ? frequencia.texto : ''
}

export function limiteDaRepeticao(hoje) {
  return limiteDoBalcao(hoje)
}

export function errosDaRepeticao(repeticao, hoje, primeiraData) {
  if (!repeticao.frequencia) return ''
  if (!frequencias.some((item) => item.valor === repeticao.frequencia)) return 'Escolha de quanto em quanto tempo repete.'
  if (repeticao.fim === 'vezes') {
    const texto = String(repeticao.vezes).trim()
    if (!/^\d{1,2}$/.test(texto)) return 'Digite quantas vezes, de ' + menorQuantidade + ' a ' + maiorQuantidade + '.'
    const vezes = Number(texto)
    if (vezes < menorQuantidade || vezes > maiorQuantidade) {
      return 'Digite quantas vezes, de ' + menorQuantidade + ' a ' + maiorQuantidade + '.'
    }
    return ''
  }
  if (repeticao.fim === 'ate') {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(repeticao.ate || '')) return 'Escolha até que dia repete.'
    if (repeticao.ate > limiteDaRepeticao(hoje)) return 'Repete no máximo até ' + formatarDataCurta(limiteDaRepeticao(hoje)) + ' (1 ano).'
    if (primeiraData && repeticao.ate <= primeiraData) return 'Escolha um dia depois do primeiro agendamento.'
    return ''
  }
  return 'Escolha quando a repetição termina.'
}

export function repeticaoParaOBanco(repeticao) {
  if (!repeticao.frequencia) return null
  if (repeticao.fim === 'vezes') return { frequencia: repeticao.frequencia, vezes: Number(String(repeticao.vezes).trim()) }
  return { frequencia: repeticao.frequencia, ate: repeticao.ate }
}

const situacoes = {
  livre: 'Livre',
  ocupado: 'Horário ocupado',
  bloqueado: 'Bloqueio',
  folga: 'Folga',
  fora_do_expediente: 'Fora do expediente',
  ja_passou: 'Já passou',
  muito_distante: 'Mais de 1 ano',
  profissional_nao_faz_o_servico: 'Não faz o serviço',
}

export function textoDaSituacao(situacao) {
  return situacoes[situacao] || 'Não dá para marcar'
}

export function ehForaDoHorario(situacao) {
  return situacao === 'folga' || situacao === 'fora_do_expediente'
}

export function podeMarcar(situacao, marcarFora) {
  return situacao === 'livre' || (Boolean(marcarFora) && ehForaDoHorario(situacao))
}

export function resumirPrevia(lista, marcarFora) {
  const marcaveis = lista.filter((item) => podeMarcar(item.situacao, marcarFora))
  return {
    marcaveis: marcaveis.length,
    pulados: lista.length - marcaveis.length,
    temForaDoHorario: lista.some((item) => ehForaDoHorario(item.situacao)),
  }
}

export function dataEHora(instante) {
  const partes = partesEmSaoPaulo(instante)
  return formatarDataCurta(partes.data) + ' · ' + partes.hora
}

function datas(quantidade) {
  return quantidade === 1 ? '1 data' : quantidade + ' datas'
}

export function textoDoResultadoDaSerie(resultado, frequencia) {
  const criados = resultado.criados.length
  const pulados = resultado.pulados.length
  let texto =
    'Repete ' + textoDaFrequencia(frequencia) + ': ' + (criados === 1 ? 'mais 1 agendamento marcado.' : 'mais ' + criados + ' agendamentos marcados.')
  if (pulados > 0) texto += ' ' + datas(pulados) + (pulados === 1 ? ' ficou de fora.' : ' ficaram de fora.')
  return texto
}

export function textoDoResultadoDaRemarcacao(resultado) {
  const movidos = resultado.movidos.length
  const pulados = resultado.pulados.length
  const primeiro = [...resultado.movidos].sort((a, b) => new Date(a.para) - new Date(b.para))[0]
  let texto =
    movidos === 1 ? 'Remarcado para ' + dataEHora(primeiro.para) + '.' : movidos + ' agendamentos remarcados.'
  if (pulados > 0) {
    texto += ' ' + pulados + (pulados === 1 ? ' não coube no horário novo e ficou' : ' não couberam no horário novo e ficaram') + ' onde estava' + (pulados === 1 ? '.' : 'm.')
  }
  return texto
}

export function horariosOrdenados(lista, campo) {
  return lista.map((item) => item[campo]).sort((a, b) => new Date(a) - new Date(b))
}

const errosDaSerie = {
  repeticao_invalida: 'Confira a repetição: de quanto em quanto tempo e até quando.',
  repeticao_muito_longa: 'A repetição vai no máximo até 1 ano a partir de hoje.',
  ja_repete: 'Este agendamento já repete. Para continuar a série, abra o último dela.',
  nenhuma_data_livre: 'Nenhuma das próximas datas dá para marcar. Mude o horário ou a repetição.',
  nao_e_serie: 'Este agendamento não faz parte de uma série.',
  horario_ocupado: 'Esse horário está ocupado. Escolha outro.',
  horario_bloqueado: 'Esse horário está bloqueado. Escolha outro.',
  fora_do_expediente: 'Esse horário fica fora do expediente. Marque a opção para marcar mesmo assim.',
  ja_passou: 'Esse horário já passou. Escolha outro.',
  muito_distante: 'Dá para marcar até 1 ano a partir de hoje.',
  horario_invalido: 'Confira o dia e a hora.',
  profissional_nao_faz_o_servico: 'Esse profissional não faz um dos serviços. Escolha outro.',
  profissional_invalido: 'Esse profissional não está mais ativo.',
  servicos_invalidos: 'Um dos serviços mudou no cardápio. Escolha outro profissional ou mantenha o atual.',
  tamanho_invalido: 'Um dos serviços mudou no cardápio. Escolha outro profissional ou mantenha o atual.',
  cliente_nao_encontrado: 'Os dados deste cliente foram removidos.',
  mudanca_invalida: 'Este agendamento mudou. Feche e abra de novo.',
  nao_encontrado: 'Você só pode mudar agendamentos da sua agenda.',
  sem_permissao: 'Você só pode mudar agendamentos da sua agenda.',
}

export function mensagemDoErroDaSerie(codigo) {
  return errosDaSerie[codigo] || ''
}

export function podeRemarcar(agendamento, agora = Date.now()) {
  return agendamento.status === 'agendado' && new Date(agendamento.inicio).getTime() > agora
}

export function podeRepetir(agendamento) {
  return agendamento.status === 'agendado' || agendamento.status === 'concluido'
}
