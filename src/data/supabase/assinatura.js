import { criarClienteDeConferenciaDaEquipe, supabase } from '../../lib/supabase.js'
import { executar } from './executar.js'
import { traduzirErro } from './erros.js'

export const eventoDoPainel = 'marca-ai:painel-mudou'

export function avisarMudancaNoPainel() {
  if (typeof window !== 'undefined') window.dispatchEvent(new Event(eventoDoPainel))
}

export async function buscarMinhaAssinatura() {
  const resultado = await executar((c) => c.rpc('minha_assinatura'))
  if (resultado.erro || !resultado.dados || typeof resultado.dados !== 'object') return null
  return resultado.dados
}

export async function buscarMinhaCobranca() {
  const resultado = await executar((c) => c.rpc('minha_cobranca'))
  if (resultado.erro || !resultado.dados || typeof resultado.dados !== 'object') return null
  return resultado.dados
}

export async function salvarDadosDeCobranca(documento, nome) {
  const resultado = await executar((c) => c.rpc('salvar_dados_de_cobranca', { p_documento: documento, p_nome: nome }))
  if (resultado.erro) return resultado
  if (!resultado.dados || typeof resultado.dados !== 'object') return { erro: 'erro_inesperado' }
  return resultado
}

export async function buscarAgendaDoPainelBloqueado() {
  const resultado = await executar((c) => c.rpc('agenda_do_painel_bloqueado'))
  if (resultado.erro || !resultado.dados || !Array.isArray(resultado.dados.agendamentos)) return null
  return resultado.dados.agendamentos
}

export async function buscarSituacaoDoPainel() {
  const resultado = await executar((c) => c.rpc('situacao_do_painel'))
  if (resultado.erro || !resultado.dados || typeof resultado.dados !== 'object') return null
  return resultado.dados
}

export async function cancelarAssinatura() {
  const resultado = await executar((c) => c.rpc('cancelar_assinatura'))
  if (!resultado.erro) avisarMudancaNoPainel()
  return resultado
}

export async function reativarAssinatura() {
  const resultado = await executar((c) => c.rpc('reativar_assinatura'))
  if (!resultado.erro) avisarMudancaNoPainel()
  return resultado
}

export async function desistirDaExclusao() {
  const resultado = await executar((c) => c.rpc('desistir_da_exclusao'))
  if (!resultado.erro) avisarMudancaNoPainel()
  return resultado
}

export async function exportarDadosDoSalao() {
  const resultado = await executar((c) => c.rpc('exportar_dados_do_salao'))
  if (resultado.erro) return resultado
  if (!resultado.dados || typeof resultado.dados !== 'object') return { erro: 'erro_inesperado' }
  return resultado
}

function erroDaConferencia(error) {
  if (error.code === 'captcha_failed') return 'verificacao_falhou'
  if (error.status === 429 || error.code === 'over_request_rate_limit') return 'muitas_tentativas'
  if (error.code === 'invalid_credentials' || error.status === 400) return 'senha_errada'
  return 'sem_conexao'
}

async function sairDaConferencia(conferencia) {
  try {
    await conferencia.auth.signOut({ scope: 'local' })
  } catch {
    return
  }
}

export async function pedirExclusaoDoSalao(link, senha, token) {
  if (!supabase) return { erro: 'sem_configuracao' }
  let email = ''
  try {
    const { data } = await supabase.auth.getSession()
    email = (data.session && data.session.user && data.session.user.email) || ''
  } catch {
    return { erro: 'sem_conexao' }
  }
  if (!email) return { erro: 'sessao_vencida' }

  const conferencia = criarClienteDeConferenciaDaEquipe()
  if (!conferencia) return { erro: 'sem_configuracao' }
  try {
    const { data, error } = await conferencia.auth.signInWithPassword({
      email,
      password: senha,
      options: { captchaToken: token || undefined },
    })
    if (error || !data.session) return { erro: error ? erroDaConferencia(error) : 'sem_conexao' }
  } catch {
    return { erro: 'sem_conexao' }
  }

  let resposta
  try {
    const { data, error } = await conferencia.rpc('pedir_exclusao_do_salao', { p_link: link })
    resposta = error ? { erro: traduzirErro({ error, status: error.status }) } : { dados: data }
  } catch (problema) {
    resposta = { erro: traduzirErro(problema) }
  }
  await sairDaConferencia(conferencia)
  if (!resposta.erro) avisarMudancaNoPainel()
  return resposta
}
