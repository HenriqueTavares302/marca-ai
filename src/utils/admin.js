import { formatarPreco } from './formatos.js'
import { formatarDataDoBanco, textoDeDias, textoDoValorDoPlano } from './assinatura.js'

export const chaveDaSessaoDoAdmin = 'marca-ai:admin'
export const minutosSemUso = 30
export const horasDoCodigo = 8
export const minutosDeFolgaDoCodigo = 5

export const formasDoPagamento = [
  { valor: 'pix', rotulo: 'Pix' },
  { valor: 'dinheiro', rotulo: 'Dinheiro' },
  { valor: 'transferencia', rotulo: 'Transferência' },
  { valor: 'cartao', rotulo: 'Cartão' },
  { valor: 'boleto', rotulo: 'Boleto' },
  { valor: 'outra', rotulo: 'Outra' },
]

export const diasParaEstender = [7, 15, 30]

export const codigosDoAdmin = [
  'acesso_negado',
  'assinatura_mudou',
  'data_invalida',
  'dias_invalidos',
  'fora_do_teste',
  'forma_invalida',
  'ja_cancelado',
  'ja_resolvido',
  'nao_e_o_ultimo',
  'nao_encontrado',
  'pagamento_do_asaas',
  'pagamento_repetido',
  'periodo_invalido',
  'prazo_vencido',
  'preco_invalido',
  'preco_obrigatorio',
  'salao_isento',
  'sem_mudanca',
  'valor_invalido',
  'vencimento_invalido',
]

export const errosQueEncerram = ['acesso_negado', 'sem_permissao', 'sessao_vencida', 'sem_uso']

export const errosDoAcesso = [...errosQueEncerram, 'codigo_vencido']

export function avisoAoEncerrar(codigo) {
  if (codigo === 'sem_uso') return 'Sua sessão terminou depois de 30 minutos sem uso.'
  if (codigo === 'sessao_vencida') return 'Sua sessão terminou. Entre de novo.'
  return 'Acesso negado.'
}

const mensagens = {
  acesso_negado: 'Acesso negado.',
  assinatura_mudou: 'A assinatura mudou depois deste pagamento, então ele não pode mais ser cancelado.',
  data_invalida: 'Confira a data do pagamento: de 1 ano atrás até hoje.',
  dias_invalidos: 'Escolha de 1 a 90 dias.',
  fora_do_teste: 'Só dá para estender o teste de um salão que ainda está em teste.',
  forma_invalida: 'Escolha a forma do pagamento.',
  ja_cancelado: 'Este pagamento já foi cancelado.',
  ja_resolvido: 'Este aviso já estava resolvido. A lista foi atualizada.',
  nao_e_o_ultimo: 'Só o último pagamento pode ser cancelado.',
  nao_encontrado: 'Não encontramos este salão ou pagamento. Atualize a lista.',
  pagamento_do_asaas: 'Pagamento que veio do Asaas não se cancela aqui: faça o estorno pelo painel do Asaas.',
  pagamento_repetido: 'Um pagamento deste salão foi registrado há menos de 2 minutos. Confira o histórico antes de registrar de novo.',
  periodo_invalido: 'Escolha mensal ou anual.',
  prazo_vencido: 'O prazo para cancelar este pagamento (24 horas) terminou.',
  preco_invalido: 'Confira o preço: maior que zero, até R$ 100.000,00 e com até 2 casas depois da vírgula.',
  preco_obrigatorio: 'Este salão tem preço combinado: digite o preço do novo período.',
  salao_isento: 'Este salão é isento: não há pagamento para registrar.',
  sem_mudanca: 'Nada mudou.',
  valor_invalido: 'Confira o valor: maior que zero, até R$ 100.000,00 e com até 2 casas depois da vírgula.',
  vencimento_invalido: 'Confira o vencimento: de hoje até 1 ano à frente.',
  codigo_errado: 'Código incorreto ou vencido. Confira o app autenticador e tente de novo.',
  autenticador_ja_existe: 'Esta conta já tem um autenticador ou o sistema pediu o código. Pare aqui: alguém pode ter cadastrado antes. Siga a recuperação do acesso.',
  senha_atual_errada: 'A senha atual não confere.',
  senha_igual: 'A senha nova precisa ser diferente da atual.',
  senha_fraca: 'Senha fraca: use uma senha mais longa, com letras e números.',
  reautenticacao: 'O sistema pediu uma confirmação extra para trocar a senha. Use a recuperação do acesso.',
  credenciais: 'E-mail ou senha incorretos.',
  muitas_tentativas: 'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.',
  sem_configuracao: 'O acesso ainda não está configurado neste endereço.',
  verificacao_falhou: 'Não conseguimos confirmar que você não é um robô. Toque em Entrar de novo.',
  precisa_de_toque: 'Toque no quadrado "Confirme que você é humano", acima do botão, e depois em Entrar.',
  verificacao_indisponivel: 'A verificação de segurança não respondeu. Confira a internet e tente de novo.',
  sem_internet: 'Sem conexão com a internet. Confira a conexão e tente de novo.',
  servidor_indisponivel: 'O sistema está fora do ar agora. Tente de novo em alguns minutos.',
  sem_conexao: 'Não conseguimos falar com o sistema agora. Confira a internet e tente de novo.',
  erro_inesperado: 'Algo deu errado. Tente de novo.',
}

export function mensagemDoAdmin(codigo) {
  return mensagens[codigo] || mensagens.erro_inesperado
}

export function codigoDoErroDoAdmin(mensagem) {
  return codigosDoAdmin.includes(mensagem) ? mensagem : null
}

export function erroDoCodigoDigitado(texto) {
  return /^\d{6}$/.test(String(texto).trim()) ? '' : 'Digite os 6 números do app autenticador.'
}

export const tamanhoMinimoDaSenha = 12

export function errosDaTrocaDeSenha({ atual, nova, repetida }) {
  const erros = { atual: '', nova: '', repetida: '' }
  if (String(atual ?? '').length === 0) erros.atual = 'Digite a senha atual.'
  const texto = String(nova ?? '')
  if (texto.length === 0) erros.nova = 'Digite a senha nova.'
  else if (texto.length < tamanhoMinimoDaSenha) erros.nova = 'A senha nova precisa ter pelo menos ' + tamanhoMinimoDaSenha + ' caracteres.'
  else if (texto === String(atual ?? '')) erros.nova = 'A senha nova precisa ser diferente da atual.'
  if (String(repetida ?? '').length === 0) erros.repetida = 'Digite a senha nova de novo.'
  else if (repetida !== nova) erros.repetida = 'As duas senhas novas não são iguais.'
  return erros
}

export function lerValorEmReais(texto) {
  const limpo = String(texto ?? '').trim().replace(/^R\$\s*/, '')
  if (!/^\d{1,6}([.,]\d{1,2})?$/.test(limpo)) return null
  const valor = Number(limpo.replace(',', '.'))
  if (!(valor > 0) || valor > 100000) return null
  return valor
}

export function valorParaOCampo(valor) {
  const numero = Number(valor)
  if (valor === null || valor === undefined || !Number.isFinite(numero)) return ''
  return numero.toFixed(2).replace('.', ',')
}

export function passoDoAcesso({ temSessao, nivel, fatoresVerificados, codigoVenceu }) {
  if (!temSessao) return 'entrar'
  if (fatoresVerificados === 0) return 'cadastrar'
  if (fatoresVerificados > 1) return 'fatores_demais'
  if (nivel !== 'aal2' || codigoVenceu) return 'codigo'
  return 'pronto'
}

export function codigoDoAutenticadorVenceu(metodos, agora) {
  const horarios = (Array.isArray(metodos) ? metodos : [])
    .filter((metodo) => metodo && metodo.method === 'totp' && Number.isFinite(Number(metodo.timestamp)))
    .map((metodo) => Number(metodo.timestamp) * 1000)
  if (horarios.length === 0) return true
  const limite = (horasDoCodigo * 60 - minutosDeFolgaDoCodigo) * 60 * 1000
  return agora - Math.max(...horarios) >= limite
}

export function passouDoTempoSemUso(ultimoUso, agora) {
  return agora - ultimoUso >= minutosSemUso * 60 * 1000
}

export function chavesDaSessaoDoAdmin(chaves) {
  return chaves.filter((chave) => typeof chave === 'string' && chave.startsWith(chaveDaSessaoDoAdmin))
}

export function segredoEmGrupos(segredo) {
  return String(segredo ?? '').replace(/\s+/g, '').match(/.{1,4}/g)?.join(' ') ?? ''
}

export function ordenarSaloes(saloes) {
  const lista = Array.isArray(saloes) ? saloes : []
  const atrasados = lista.filter((salao) => Number(salao.dias_de_atraso) > 0)
  const outros = lista.filter((salao) => !(Number(salao.dias_de_atraso) > 0))
  atrasados.sort((a, b) => Number(b.dias_de_atraso) - Number(a.dias_de_atraso))
  return [...atrasados, ...outros]
}

const textosDoStatus = {
  teste: 'Em teste',
  ativa: 'Ativa',
  atrasada: 'Atrasada',
  isenta: 'Isenta',
  sem_assinatura: 'Sem assinatura',
}

export function textoDoStatus(status) {
  return textosDoStatus[status] || 'Sem assinatura'
}

const textosDaFase = {
  em_dia: 'Em dia',
  aviso: 'Vence em até 7 dias',
  tolerancia: 'Na tolerância (até 7 dias de atraso)',
  painel_bloqueado: 'Painel pode ser bloqueado (8 dias ou mais)',
  vitrine_fechada: 'Vitrine pode ser fechada (31 dias ou mais)',
  isenta: 'Isenta: nunca é bloqueada',
}

export function textoDaFase(fase) {
  return textosDaFase[fase] || ''
}

export function faseAtrasada(fase) {
  return fase === 'tolerancia' || fase === 'painel_bloqueado' || fase === 'vitrine_fechada'
}

export function linhasDoSalao(salao) {
  if (!salao || salao.status === 'sem_assinatura') return []
  if (salao.status === 'isenta') return ['Plano: isento']
  const linhas = []
  const valor = textoDoValorDoPlano(salao.valor_da_proxima_cobranca, salao.periodo)
  const combinado = salao.preco_personalizado !== null && salao.preco_personalizado !== undefined
  const plano = nomeDoPlano(salao.plano_da_proxima_cobranca) || nomeDoPlano(salao.plano)
  linhas.push('Próxima cobrança: ' + [plano, valor].filter(Boolean).join(' · ') + (combinado ? ' (preço combinado)' : ''))
  const vencimento = formatarDataDoBanco(salao.vencimento)
  if (vencimento) linhas.push((salao.status === 'teste' ? 'Teste até ' : 'Vencimento: ') + vencimento)
  const atraso = Number(salao.dias_de_atraso) || 0
  if (atraso > 0) linhas.push(textoDeDias(atraso) + ' de atraso')
  if (Number.isInteger(salao.profissionais_agora)) {
    linhas.push(salao.profissionais_agora === 1 ? '1 profissional conta hoje' : salao.profissionais_agora + ' profissionais contam hoje')
  }
  return linhas
}

const nomesDosPlanos = { individual: 'Individual', salao: 'Salão', salao_plus: 'Salão Plus' }

export function nomeDoPlano(codigo) {
  return nomesDosPlanos[codigo] || ''
}

export function textoDaForma(forma) {
  const encontrada = formasDoPagamento.find((item) => item.valor === forma)
  return encontrada ? encontrada.rotulo : ''
}

export function textoDoPagamento(pagamento) {
  if (!pagamento) return ''
  const partes = [formatarPreco(Number(pagamento.valor))]
  const forma = textoDaForma(pagamento.forma)
  if (forma) partes.push(forma)
  const data = formatarDataDoBanco(pagamento.pago_em)
  if (data) partes.push('pago em ' + data)
  return partes.join(' · ')
}

export function textoDosVencimentos(pagamento) {
  const antes = formatarDataDoBanco(pagamento && pagamento.vencimento_anterior)
  const depois = formatarDataDoBanco(pagamento && pagamento.vencimento_novo)
  if (!antes || !depois) return ''
  return 'Vencimento de ' + antes + ' para ' + depois
}

export const diasParaFecharOPainel = 8
export const diasParaFecharAVitrine = 31

export const avisoDoBloqueioSemMudanca = 'O bloqueio já estava assim. A tela foi atualizada.'

export function nomesEmAtraso(saloes) {
  const grupos = { vitrine: [], painel: [], tolerancia: [] }
  const lista = Array.isArray(saloes) ? saloes : []
  lista.forEach((salao) => {
    if (!salao || salao.status === 'isenta' || salao.status === 'sem_assinatura') return
    if (salao.cancelada_em || salao.exclusao_pedida_em) return
    const atraso = Number(salao.dias_de_atraso) || 0
    if (atraso < 1) return
    const nome = String(salao.nome || salao.slug || '')
    if (atraso >= diasParaFecharAVitrine) grupos.vitrine.push(nome)
    else if (atraso >= diasParaFecharOPainel) grupos.painel.push(nome)
    else grupos.tolerancia.push(nome)
  })
  Object.values(grupos).forEach((nomes) => nomes.sort((a, b) => a.localeCompare(b, 'pt-BR')))
  return grupos
}

const titulosDosGrupos = {
  ligar: {
    vitrine: 'Fecham o painel e a vitrine agora',
    painel: 'Fecham o painel agora',
    tolerancia: 'Ainda na tolerância, fecham se não pagarem',
  },
  desligar: {
    vitrine: 'Voltam a abrir agora o painel e a vitrine',
    painel: 'Voltam a abrir agora o painel',
    tolerancia: 'Ainda na tolerância, não fecham mais por atraso',
  },
}

export function gruposDaJanelaDoBloqueio(saloes, ligar) {
  const grupos = nomesEmAtraso(saloes)
  const titulos = titulosDosGrupos[ligar ? 'ligar' : 'desligar']
  return ['vitrine', 'painel', 'tolerancia']
    .filter((chave) => grupos[chave].length > 0)
    .map((chave) => ({ chave, titulo: titulos[chave] + ' (' + grupos[chave].length + ')', nomes: grupos[chave] }))
}

export function resumoDoAtraso(grupos) {
  const total = (Array.isArray(grupos) ? grupos : []).reduce((soma, grupo) => soma + grupo.nomes.length, 0)
  if (total === 0) return 'Nenhum salão em atraso hoje.'
  if (total === 1) return '1 salão não isento está em atraso hoje:'
  return total + ' salões não isentos estão em atraso hoje:'
}

export function tituloDaJanelaDoBloqueio(ligar) {
  return ligar ? 'Ligar o bloqueio por atraso?' : 'Desligar o bloqueio por atraso?'
}

export function explicacaoDoBloqueio(ligar) {
  if (ligar) {
    return 'Com o bloqueio ligado, o salão que não pagar tem o painel fechado a partir do 8º dia de atraso e a vitrine fechada a partir do 31º. O dono ainda consegue baixar os dados do salão. Salão isento nunca é bloqueado.'
  }
  return 'Com o bloqueio desligado, nenhum salão é fechado por atraso, mesmo sem pagar. Salão cancelado ou com exclusão pedida continua fechado, porque isso não depende do bloqueio. Salão isento nunca é bloqueado.'
}

export function textoDoCartaoDoBloqueio(ligado) {
  return ligado
    ? 'Salão em atraso fecha o painel no 8º dia e a vitrine no 31º.'
    : 'Nenhum salão é fechado por atraso.'
}

export function avisoDepoisDoBloqueio(ligar) {
  return ligar ? 'Bloqueio ligado.' : 'Bloqueio desligado.'
}
