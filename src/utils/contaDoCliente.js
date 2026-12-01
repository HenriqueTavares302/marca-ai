export const segundosParaReenviar = 60

const mensagens = {
  codigo_errado: 'Código errado ou vencido. Confira os 6 números ou peça outro código.',
  conta_da_equipe: 'Este e-mail é da equipe do salão. Para entrar na área do salão, use "Entrar como profissional".',
  cadastro_fechado: 'O login de clientes ainda não está disponível. Você pode agendar normalmente sem entrar.',
  email_invalido: 'Confira o e-mail: ele precisa ter @ e um domínio, como nome@exemplo.com.',
  muitas_tentativas: 'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.',
  verificacao_falhou: 'Não conseguimos confirmar que você não é um robô. Tente de novo.',
  verificacao_indisponivel: 'A verificação de segurança não respondeu. Confira a internet e tente de novo.',
  precisa_de_toque: 'Toque no quadrado "Confirme que você é humano", acima do botão, e depois tente de novo.',
  sem_internet: 'Sem conexão com a internet. Confira a conexão e tente de novo.',
  sem_configuracao: 'O login ainda não está configurado neste endereço.',
  sem_conta: 'Sua conta não está mais aberta neste aparelho. Entre de novo.',
}

export function mensagemDaConta(codigo) {
  return mensagens[codigo] || 'Não conseguimos agora. Confira a internet e tente de novo.'
}

export function apenasDigitosDoCodigo(texto) {
  return String(texto).replace(/\D/g, '').slice(0, 6)
}

export function erroDoCodigo(texto) {
  const codigo = apenasDigitosDoCodigo(texto)
  if (codigo.length === 0) return 'Digite o código que chegou no seu e-mail.'
  if (codigo.length < 6) return 'O código tem 6 números.'
  return ''
}

export function segundosQueFaltam(enviadoEm, agora = Date.now()) {
  if (!enviadoEm) return 0
  return Math.max(0, Math.ceil((enviadoEm + segundosParaReenviar * 1000 - agora) / 1000))
}

const mensagensDaExclusao = {
  conta_da_equipe: 'Esta conta é da equipe do salão e não pode ser apagada por aqui.',
  sem_conta: 'Sua conta não está mais aberta neste aparelho. Entre de novo para apagar.',
  sem_internet: 'Sem conexão com a internet. Confira a conexão e tente de novo.',
}

export function mensagemDaExclusao(codigo) {
  return mensagensDaExclusao[codigo] || 'Não conseguimos apagar sua conta agora. Tente de novo em alguns minutos.'
}
