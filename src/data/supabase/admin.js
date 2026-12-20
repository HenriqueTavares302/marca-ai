import { armazenamentoDoAdmin, criarClienteDeConferencia, supabaseAdmin } from '../../lib/supabaseAdmin.js'
import {
  chavesDaSessaoDoAdmin,
  codigoDoAutenticadorVenceu,
  codigoDoErroDoAdmin,
  errosDoAcesso,
  passoDoAcesso,
  passouDoTempoSemUso,
} from '../../utils/admin.js'
import { traduzirErro } from './erros.js'
import { nomeDaMarca } from '../../utils/marca.js'

let ultimoUso = 0
const ouvintesDoAcesso = new Set()

export function reiniciarUso() {
  ultimoUso = Date.now()
}

export function registrarUso() {
  if (passouDoTempoSemUso(ultimoUso, Date.now())) return false
  ultimoUso = Date.now()
  return true
}

export function aoPerderAcesso(funcao) {
  ouvintesDoAcesso.add(funcao)
  return () => ouvintesDoAcesso.delete(funcao)
}

function perderAcesso(codigo) {
  ouvintesDoAcesso.forEach((funcao) => funcao(codigo))
  return { erro: codigo }
}

export async function conferirTempoDoAcesso(conferirCodigo) {
  if (passouDoTempoSemUso(ultimoUso, Date.now())) return perderAcesso('sem_uso')
  if (conferirCodigo && !(await codigoAindaVale())) return perderAcesso('codigo_vencido')
  return {}
}

function codigoDoProblema(problema) {
  const erro = problema && (problema.error ?? problema)
  const codigo = codigoDoErroDoAdmin(String((erro && erro.message) || ''))
  return codigo || traduzirErro(problema)
}

async function chamar(funcao, argumentos) {
  if (!supabaseAdmin) return { erro: 'sem_configuracao' }
  const tempo = await conferirTempoDoAcesso(true)
  if (tempo.erro) return tempo
  let codigo
  try {
    const resposta = await supabaseAdmin.rpc(funcao, argumentos)
    const dados = resposta.data
    if (!resposta.error && dados && typeof dados === 'object' && dados.erro === 'acesso_negado') codigo = 'acesso_negado'
    else if (resposta.error) codigo = codigoDoProblema(resposta)
    else return { dados }
  } catch (problema) {
    codigo = codigoDoProblema(problema)
  }
  return errosDoAcesso.includes(codigo) ? perderAcesso(codigo) : { erro: codigo }
}

function erroDoLogin(error) {
  if (error.code === 'captcha_failed') return 'verificacao_falhou'
  if (error.status === 429 || error.code === 'over_request_rate_limit') return 'muitas_tentativas'
  if (error.code === 'invalid_credentials' || error.code === 'email_not_confirmed' || error.status === 400) return 'credenciais'
  return 'sem_conexao'
}

function erroDoAutenticador(error) {
  if (error.status === 429 || error.code === 'over_request_rate_limit') return 'muitas_tentativas'
  if (error.code === 'mfa_verification_failed' || error.code === 'mfa_challenge_expired' || error.status === 400 || error.status === 422) {
    return 'codigo_errado'
  }
  return 'sem_conexao'
}

const errosDeFatorExistente = ['insufficient_aal', 'mfa_factor_name_conflict', 'too_many_enrolled_mfa_factors']

function erroDoCadastroDoAutenticador(error) {
  if (error.status === 429 || error.code === 'over_request_rate_limit') return 'muitas_tentativas'
  if (errosDeFatorExistente.includes(error.code) || [401, 403, 422].includes(Number(error.status))) return 'autenticador_ja_existe'
  return 'sem_conexao'
}

function erroDaConferenciaDaSenha(error) {
  if (error.code === 'captcha_failed') return 'verificacao_falhou'
  if (error.status === 429 || error.code === 'over_request_rate_limit') return 'muitas_tentativas'
  if (error.code === 'invalid_credentials' || error.status === 400) return 'senha_atual_errada'
  return 'sem_conexao'
}

function erroDaTrocaDeSenha(error) {
  if (error.code === 'insufficient_aal') return perderAcesso('codigo_vencido').erro
  if (error.code === 'session_not_found' || error.status === 401) return perderAcesso('sessao_vencida').erro
  if (error.code === 'same_password') return 'senha_igual'
  if (error.code === 'weak_password') return 'senha_fraca'
  if (error.code === 'current_password_mismatch' || error.code === 'current_password_required') return 'senha_atual_errada'
  if (error.code === 'reauthentication_needed') return 'reautenticacao'
  if (error.status === 429 || error.code === 'over_request_rate_limit') return 'muitas_tentativas'
  return 'sem_conexao'
}

export async function trocarSenhaDoAdmin(senhaAtual, novaSenha, token) {
  if (!supabaseAdmin) return { erro: 'sem_configuracao' }
  const tempo = await conferirTempoDoAcesso(true)
  if (tempo.erro) return tempo

  let email = ''
  try {
    const { data } = await supabaseAdmin.auth.getSession()
    email = (data.session && data.session.user && data.session.user.email) || ''
  } catch {
    return { erro: 'sem_conexao' }
  }
  if (!email) return perderAcesso('sessao_vencida')

  const conferencia = criarClienteDeConferencia()
  if (!conferencia) return { erro: 'sem_configuracao' }
  try {
    const { data, error } = await conferencia.auth.signInWithPassword({
      email,
      password: senhaAtual,
      options: { captchaToken: token || undefined },
    })
    if (error || !data.session) return { erro: error ? erroDaConferenciaDaSenha(error) : 'sem_conexao' }
  } catch {
    return { erro: 'sem_conexao' }
  }
  try {
    await conferencia.auth.signOut({ scope: 'local' })
  } catch {
    return { erro: 'sem_conexao' }
  }

  try {
    const { error } = await supabaseAdmin.auth.updateUser({ password: novaSenha, current_password: senhaAtual })
    if (error) return { erro: erroDaTrocaDeSenha(error) }
  } catch {
    return { erro: 'sem_conexao' }
  }
  return {}
}

export async function entrarComoAdmin(email, senha, token) {
  if (!supabaseAdmin) return { erro: 'sem_configuracao' }
  try {
    const { data, error } = await supabaseAdmin.auth.signInWithPassword({
      email: String(email).trim(),
      password: senha,
      options: { captchaToken: token || undefined },
    })
    if (error || !data.user) return { erro: error ? erroDoLogin(error) : 'sem_conexao' }
    return {}
  } catch {
    return { erro: 'sem_conexao' }
  }
}

async function nivelDaSessao() {
  const { data, error } = await supabaseAdmin.auth.mfa.getAuthenticatorAssuranceLevel()
  if (error) throw error
  return data
}

export async function codigoAindaVale() {
  if (!supabaseAdmin) return false
  try {
    const nivel = await nivelDaSessao()
    return nivel.currentLevel === 'aal2' && !codigoDoAutenticadorVenceu(nivel.currentAuthenticationMethods, Date.now())
  } catch {
    return false
  }
}

export async function situacaoDoAcesso() {
  if (!supabaseAdmin) return { passo: 'entrar', erro: 'sem_configuracao' }
  try {
    const { data } = await supabaseAdmin.auth.getSession()
    if (!data.session) return { passo: 'entrar' }
    const fatores = await supabaseAdmin.auth.mfa.listFactors()
    if (fatores.error) {
      const status = Number(fatores.error.status)
      return status === 401 || status === 403 ? { passo: 'entrar', encerrar: true } : { passo: 'falhou' }
    }
    const verificados = (fatores.data.all || []).filter((fator) => fator.factor_type === 'totp' && fator.status === 'verified')
    const nivel = await nivelDaSessao()
    const passo = passoDoAcesso({
      temSessao: true,
      nivel: nivel.currentLevel,
      fatoresVerificados: verificados.length,
      codigoVenceu: codigoDoAutenticadorVenceu(nivel.currentAuthenticationMethods, Date.now()),
    })
    return { passo, fatorId: verificados.length === 1 ? verificados[0].id : null }
  } catch {
    return { passo: 'falhou' }
  }
}

export async function prepararAutenticador() {
  if (!supabaseAdmin) return { erro: 'sem_configuracao' }
  try {
    const fatores = await supabaseAdmin.auth.mfa.listFactors()
    if (fatores.error) return { erro: 'sem_conexao' }
    const pendentes = (fatores.data.all || []).filter((fator) => fator.factor_type === 'totp' && fator.status !== 'verified')
    for (const fator of pendentes) {
      const { error } = await supabaseAdmin.auth.mfa.unenroll({ factorId: fator.id })
      if (error) return { erro: 'sem_conexao' }
    }
    const { data, error } = await supabaseAdmin.auth.mfa.enroll({ factorType: 'totp', friendlyName: nomeDaMarca + ' admin' })
    if (error || !data || !data.totp) return { erro: error ? erroDoCadastroDoAutenticador(error) : 'sem_conexao' }
    return { fatorId: data.id, endereco: data.totp.uri, segredo: data.totp.secret }
  } catch {
    return { erro: 'sem_conexao' }
  }
}

export async function confirmarCodigo(fatorId, codigo) {
  if (!supabaseAdmin) return { erro: 'sem_configuracao' }
  try {
    const { error } = await supabaseAdmin.auth.mfa.challengeAndVerify({ factorId: fatorId, code: String(codigo).trim() })
    if (error) return { erro: erroDoAutenticador(error) }
    return {}
  } catch {
    return { erro: 'sem_conexao' }
  }
}

function apagarSessaoDaAba() {
  if (!armazenamentoDoAdmin) return
  try {
    const chaves = []
    for (let indice = 0; indice < armazenamentoDoAdmin.length; indice++) chaves.push(armazenamentoDoAdmin.key(indice))
    chavesDaSessaoDoAdmin(chaves).forEach((chave) => armazenamentoDoAdmin.removeItem(chave))
  } catch {
    return
  }
}

export async function sairDoAdmin() {
  if (supabaseAdmin) {
    try {
      await Promise.race([supabaseAdmin.auth.signOut(), new Promise((resolver) => setTimeout(resolver, 3000))])
    } catch {
      apagarSessaoDaAba()
    }
  }
  apagarSessaoDaAba()
}

export function aoEncerrarSessaoDoAdmin(funcao) {
  if (!supabaseAdmin) return () => {}
  const { data } = supabaseAdmin.auth.onAuthStateChange((evento) => {
    if (evento === 'SIGNED_OUT') funcao()
  })
  return () => data.subscription.unsubscribe()
}

export async function listarSaloesDoAdmin() {
  const resultado = await chamar('admin_saloes')
  if (resultado.erro) return resultado
  return {
    dados: Array.isArray(resultado.dados && resultado.dados.saloes) ? resultado.dados.saloes : [],
    bloqueioLigado: Boolean(resultado.dados && resultado.dados.bloqueio_ligado === true),
    cobrancaLigada: Boolean(resultado.dados && resultado.dados.cobranca_ligada === true),
    ambienteDaCobranca: (resultado.dados && resultado.dados.ambiente_da_cobranca) || '',
    avisosDoAsaas: Number(resultado.dados && resultado.dados.avisos_do_asaas) || 0,
  }
}

export async function listarAvisosDoAsaas() {
  const resultado = await chamar('admin_avisos_do_asaas')
  if (resultado.erro) return resultado
  return { dados: Array.isArray(resultado.dados && resultado.dados.avisos) ? resultado.dados.avisos : [] }
}

export function resolverAvisoDoAsaas(avisoId) {
  return chamar('admin_resolver_aviso_do_asaas', { p_aviso: avisoId })
}

export function ligarBloqueio(ligado) {
  return chamar('admin_ligar_bloqueio', { p_ligado: ligado === true })
}

export function registrarPagamento(salaoId, valor, pagoEm, forma) {
  return chamar('admin_registrar_pagamento', { p_salao: salaoId, p_valor: valor, p_pago_em: pagoEm, p_forma: forma })
}

export function mudarPreco(salaoId, preco) {
  return chamar('admin_mudar_preco', { p_salao: salaoId, p_preco: preco })
}

export function mudarPeriodo(salaoId, periodo, preco) {
  return chamar('admin_mudar_periodo', { p_salao: salaoId, p_periodo: periodo, p_preco: preco })
}

export function mudarIsencao(salaoId, isenta, vencimento) {
  return chamar('admin_isentar', { p_salao: salaoId, p_isenta: isenta, p_vencimento: vencimento })
}

export function estenderTeste(salaoId, dias) {
  return chamar('admin_estender_teste', { p_salao: salaoId, p_dias: dias })
}

export async function listarPagamentosDoSalao(salaoId) {
  const resultado = await chamar('admin_pagamentos', { p_salao: salaoId })
  if (resultado.erro) return resultado
  const dados = resultado.dados || {}
  return {
    dados: Array.isArray(dados.pagamentos) ? dados.pagamentos : [],
    cobrancas: Array.isArray(dados.cobrancas) ? dados.cobrancas : [],
    dadosDeCobranca: dados.dados_de_cobranca && typeof dados.dados_de_cobranca === 'object' ? dados.dados_de_cobranca : null,
  }
}

export function cancelarPagamento(pagamentoId) {
  return chamar('admin_cancelar_pagamento', { p_pagamento: pagamentoId })
}
