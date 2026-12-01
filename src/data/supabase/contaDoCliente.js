import { supabase } from '../../lib/supabase.js'
import { profissionalLogado } from '../../utils/sessao.js'
import { traduzirErro } from './erros.js'
import { definirCodigosDaConta, lerCodigosDoAparelho, lerMeusCodigos } from './meusCodigos.js'

let carregamento = null
let contaDoCarregamento = null

if (supabase) {
  supabase.auth.onAuthStateChange((evento) => {
    if (evento === 'SIGNED_IN' || evento === 'SIGNED_OUT' || evento === 'USER_UPDATED') {
      carregamento = null
      contaDoCarregamento = null
      if (evento === 'SIGNED_OUT') definirCodigosDaConta([])
    }
  })
}

function erroDoAuth(error) {
  const codigo = String(error.code || '')
  const status = Number(error.status || 0)
  if (codigo === 'captcha_failed') return 'verificacao_falhou'
  if (codigo === 'otp_expired' || codigo === 'otp_disabled') return 'codigo_errado'
  if (codigo === 'signup_disabled') return 'cadastro_fechado'
  if (codigo === 'email_address_invalid' || codigo === 'validation_failed') return 'email_invalido'
  if (status === 429 || codigo.startsWith('over_')) return 'muitas_tentativas'
  if (status === 403 && /token/i.test(String(error.message || ''))) return 'codigo_errado'
  return traduzirErro(error) === 'sem_internet' ? 'sem_internet' : 'servidor_indisponivel'
}

export async function contaAberta() {
  if (!supabase || profissionalLogado() !== null) return null
  try {
    const { data } = await supabase.auth.getSession()
    const sessao = data.session
    if (!sessao || !sessao.user) return null
    return { id: sessao.user.id, email: sessao.user.email || '' }
  } catch {
    return null
  }
}

export async function pedirCodigo(email, token) {
  if (!supabase) return { erro: 'sem_configuracao' }
  try {
    const { error } = await supabase.auth.signInWithOtp({
      email: String(email).trim(),
      options: { shouldCreateUser: true, captchaToken: token || undefined },
    })
    if (error) return { erro: erroDoAuth(error) }
    return {}
  } catch (problema) {
    return { erro: erroDoAuth(problema) }
  }
}

async function chamar(funcao, parametros) {
  try {
    const { data, error } = await supabase.rpc(funcao, parametros)
    if (error) {
      const mensagem = String(error.message || '')
      if (mensagem === 'conta_da_equipe' || mensagem === 'sem_conta') return { erro: mensagem }
      return { erro: traduzirErro(error) }
    }
    return { dados: data }
  } catch (problema) {
    return { erro: traduzirErro(problema) }
  }
}

async function sairSoDaqui() {
  try {
    await supabase.auth.signOut({ scope: 'local' })
  } catch {
    return
  }
}

async function sincronizar(conta) {
  const lidos = await chamar('codigos_da_conta', {})
  if (lidos.erro) return lidos
  const daConta = Array.isArray(lidos.dados) ? lidos.dados : []
  const idsDaConta = new Set(daConta.map((item) => item.id))
  const faltando = lerCodigosDoAparelho().filter((item) => !idsDaConta.has(item.id))
  if (faltando.length > 0) {
    const guardados = await chamar('guardar_codigos_na_conta', { p_codigos: faltando.map((item) => item.codigo) })
    if (guardados.erro) return guardados
  }
  if (contaDoCarregamento === conta) definirCodigosDaConta([...daConta, ...faltando])
  return {}
}

export async function codigosProntos() {
  const conta = await contaAberta()
  if (!conta) {
    definirCodigosDaConta([])
    return {}
  }
  if (!carregamento || contaDoCarregamento !== conta.id) {
    contaDoCarregamento = conta.id
    carregamento = sincronizar(conta.id).then(async (resultado) => {
      if (resultado.erro === 'conta_da_equipe' || resultado.erro === 'sem_conta') {
        await sairSoDaqui()
      }
      if (resultado.erro) carregamento = null
      return resultado
    })
  }
  return carregamento
}

export async function confirmarCodigo(email, codigo) {
  if (!supabase) return { erro: 'sem_configuracao' }
  try {
    const { data, error } = await supabase.auth.verifyOtp({
      email: String(email).trim(),
      token: String(codigo).trim(),
      type: 'email',
    })
    if (error) return { erro: erroDoAuth(error) }
    if (!data || !data.session) return { erro: 'codigo_errado' }
  } catch (problema) {
    return { erro: erroDoAuth(problema) }
  }
  carregamento = null
  contaDoCarregamento = null
  const resultado = await codigosProntos()
  if (resultado.erro === 'conta_da_equipe') return { erro: 'conta_da_equipe' }
  return {}
}

export async function guardarNaConta(codigos) {
  const conta = await contaAberta()
  if (!conta || codigos.length === 0) return false
  const resultado = await chamar('guardar_codigos_na_conta', { p_codigos: codigos })
  return !resultado.erro
}

export async function esquecerNaConta(ids) {
  const conta = await contaAberta()
  if (!conta) return true
  const tirar = new Set(ids)
  const codigos = lerMeusCodigos()
    .filter((item) => tirar.has(item.id))
    .map((item) => item.codigo)
  if (codigos.length === 0) return true
  const resultado = await chamar('esquecer_codigos_da_conta', { p_codigos: codigos })
  return !resultado.erro
}

export async function sairDaConta() {
  definirCodigosDaConta([])
  carregamento = null
  contaDoCarregamento = null
  if (supabase) await sairSoDaqui()
}

export async function apagarConta() {
  if (!supabase) return { erro: 'sem_configuracao' }
  try {
    const { error } = await supabase.functions.invoke('conta', { body: { acao: 'apagar' } })
    if (error) {
      const resposta = error.context
      if (resposta && typeof resposta.json === 'function') {
        const conteudo = await resposta.json().catch(() => null)
        if (conteudo && typeof conteudo.erro === 'string') return { erro: conteudo.erro }
      }
      return { erro: traduzirErro(error) === 'sem_internet' ? 'sem_internet' : 'servidor_indisponivel' }
    }
  } catch (problema) {
    return { erro: traduzirErro(problema) }
  }
  await sairDaConta()
  return {}
}
