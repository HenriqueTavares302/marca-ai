export const codigosDoBanco = [
  'aceite_desligado',
  'ainda_nao_comecou',
  'agendamentos_pausados',
  'antecedencia_minima',
  'arquivo_nao_encontrado',
  'atendimento_cancelado',
  'atendimento_mudou',
  'autorizacao_obrigatoria',
  'avaliacao_invalida',
  'bloqueio_longo_demais',
  'busca_invalida',
  'categoria_invalida',
  'chave_pix_invalida',
  'cidade_pix_invalida',
  'cliente_nao_encontrado',
  'cobranca_desligada',
  'codigos_demais',
  'comissao_invalida',
  'comissao_paga',
  'confirmacao_invalida',
  'convites_demais',
  'data_da_repeticao_invalida',
  'data_invalida',
  'descricao_invalida',
  'despesa_invalida',
  'documento_invalido',
  'direcao_invalida',
  'duracao_invalida',
  'email_com_conta',
  'email_da_equipe',
  'email_invalido',
  'exportacoes_demais',
  'ficha_invalida',
  'ficha_vazia',
  'filtro_invalido',
  'fora_do_expediente',
  'fora_do_fechamento',
  'fora_do_prazo',
  'forma_invalida',
  'forma_de_pagamento_invalida',
  'foto_invalida',
  'fotos_demais',
  'galeria_cheia',
  'horario_bloqueado',
  'horario_invalido',
  'horario_ocupado',
  'horarios_abertos_demais',
  'horarios_sobrepostos',
  'inscricao_invalida',
  'ja_avaliado',
  'ja_cancelada',
  'ja_esta_aberto',
  'ja_passou',
  'ja_pedida',
  'ja_repete',
  'ja_tem_acesso',
  'lembretes_demais',
  'limite_da_lista',
  'limite_de_agendamentos_1',
  'limite_de_agendamentos_10',
  'limite_de_agendamentos_2',
  'limite_de_agendamentos_3',
  'limite_de_agendamentos_5',
  'link_invalido',
  'link_vencido',
  'lista_cheia',
  'lista_de_espera_desligada',
  'mudanca_invalida',
  'muito_antigo',
  'muito_distante',
  'nada_a_pagar',
  'nao_agendado',
  'nao_atendido',
  'nao_cancelada',
  'nao_cancelado',
  'nao_passou',
  'nao_pedida',
  'nao_e_serie',
  'nao_encontrado',
  'nenhuma_data_livre',
  'mudancas_demais',
  'nome_invalido',
  'nome_pix_invalido',
  'observacoes_invalidas',
  'passa_do_dia',
  'pedido_invalido',
  'pedidos_demais',
  'percentual_invalido',
  'periodo_invalido',
  'prazo_encerrado',
  'profissional_desativado',
  'profissional_invalido',
  'profissional_nao_faz_o_servico',
  'recebimento_invalido',
  'repeticao_invalida',
  'repeticao_muito_longa',
  'salao_isento',
  'salao_nao_encontrado',
  'sem_convite',
  'sem_mudanca',
  'sem_permissao',
  'sem_profissional',
  'sem_profissional_livre',
  'senha_necessaria',
  'sem_vizinho',
  'servico_invalido',
  'servico_repetido',
  'servico_usado',
  'servicos_invalidos',
  'sinal_invalido',
  'status_invalido',
  'tamanho_invalido',
  'telefone_invalido',
  'tem_agendamento_futuro',
  'tem_agendamento_no_periodo',
  'valor_invalido',
  'versao_desatualizada',
  'ultimo_dono',
]

const mensagens = {
  sem_internet: 'Sem conexão com a internet. Confira a conexão e tente de novo.',
  servidor_indisponivel: 'O sistema do salão está fora do ar agora. Tente de novo em alguns minutos.',
  sessao_vencida: 'Sua sessão terminou. Entre de novo para continuar.',
  sem_permissao: 'Você não tem acesso a isso.',
  muitas_tentativas: 'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.',
  sem_configuracao: 'O app ainda não está configurado neste endereço.',
  verificacao_falhou: 'Não conseguimos confirmar que você não é um robô. Toque no botão para tentar de novo.',
  verificacao_indisponivel: 'A verificação de segurança não respondeu. Confira a internet e tente de novo, ou fale com o salão pelo WhatsApp.',
  muitos_pedidos: 'Foram feitos muitos pedidos desta conexão na última hora. Tente mais tarde ou fale com o salão pelo WhatsApp.',
  agenda_movimentada: 'O salão recebeu muitos agendamentos agora. Tente de novo em alguns minutos ou fale com o salão pelo WhatsApp.',
  agendamentos_pausados: 'No momento, este salão não está recebendo agendamentos pelo app. Fale com o salão pelo WhatsApp.',
  erro_inesperado: 'Algo deu errado. Tente de novo.',
}

function navegadorOnline() {
  return typeof navigator === 'undefined' || navigator.onLine !== false
}

export function traduzirErro(problema, online = navegadorOnline()) {
  if (!problema) return null
  const erro = problema.error ?? problema
  const status = Number(problema.status ?? erro.status ?? 0)
  const mensagem = String(erro.message ?? '')
  const codigo = String(erro.code ?? '')

  if (!online) return 'sem_internet'
  if (codigosDoBanco.includes(mensagem)) return mensagem
  if (status === 401 || codigo === 'PGRST301' || codigo === 'PGRST303' || /jwt expired/i.test(mensagem)) return 'sessao_vencida'
  if (status === 403 || codigo === '42501' || /permission denied/i.test(mensagem)) return 'sem_permissao'
  if (status === 429) return 'muitas_tentativas'
  if (codigo === '23505') return 'repetido'
  if (erro instanceof TypeError || /failed to fetch|networkerror|load failed|fetch failed/i.test(mensagem)) {
    return 'servidor_indisponivel'
  }
  if (status >= 500 || status === 408) return 'servidor_indisponivel'
  return 'erro_inesperado'
}

export function mensagemDoErro(codigo) {
  return mensagens[codigo] || mensagens.erro_inesperado
}

export class ErroDosDados extends Error {
  constructor(codigo) {
    super(codigo)
    this.codigo = codigo
  }
}

export function codigoDoProblema(problema) {
  return problema && typeof problema.codigo === 'string' ? problema.codigo : 'erro_inesperado'
}
