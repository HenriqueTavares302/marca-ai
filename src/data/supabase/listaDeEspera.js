import { slugDoSalao } from '../../lib/salao.js'
import { hojeEmSaoPaulo } from '../../utils/fuso.js'
import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'

const chave = 'marca-ai:minhas-esperas'
const limite = 20
const formatoDoCodigo = /^[0-9a-f]{64}$/
const formatoDaData = /^\d{4}-\d{2}-\d{2}$/

function valido(item) {
  return item && Number.isInteger(item.id) && item.id > 0 && formatoDoCodigo.test(String(item.codigo)) && formatoDaData.test(String(item.data))
}

function lerCodigos() {
  try {
    const salvo = JSON.parse(localStorage.getItem(chave))
    return Array.isArray(salvo) ? salvo.filter(valido) : []
  } catch {
    return []
  }
}

function gravarCodigos(lista) {
  try {
    localStorage.setItem(chave, JSON.stringify(lista.map((item) => ({ id: item.id, codigo: item.codigo, data: item.data }))))
    return true
  } catch {
    return false
  }
}

function guardarCodigo(id, codigo, data) {
  const novo = { id, codigo, data }
  if (!valido(novo)) return false
  return gravarCodigos([...lerCodigos().filter((item) => item.id !== id), novo].slice(-limite))
}

function esquecerCodigo(id) {
  gravarCodigos(lerCodigos().filter((item) => item.id !== id))
}

export async function entrarNaListaDeEspera({ data, profissionalId, itens, periodo, nome, telefone, inscricao }) {
  const slug = slugDoSalao()
  if (!slug) return { erro: 'sem_configuracao' }
  const resultado = await executar((c) =>
    c.rpc('entrar_na_lista_de_espera', {
      p_slug: slug,
      p_itens: itens,
      p_profissional_id: profissionalId || null,
      p_data: data,
      p_periodo: periodo,
      p_nome: nome,
      p_telefone: telefone,
      p_endpoint: inscricao ? inscricao.endpoint : null,
      p_p256dh: inscricao ? inscricao.p256dh : null,
      p_auth: inscricao ? inscricao.auth : null,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const { codigo, ...espera } = resultado.dados
  guardarCodigo(espera.id, codigo, espera.data)
  return { espera }
}

export async function listarMinhasEsperas() {
  const hoje = hojeEmSaoPaulo()
  const codigos = lerCodigos().filter((item) => item.data >= hoje)
  if (codigos.length !== lerCodigos().length) gravarCodigos(codigos)
  if (codigos.length === 0) return []
  const resultado = await executar((c) => c.rpc('minhas_esperas', { p_codigos: codigos.map((item) => item.codigo) }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  const esperas = Array.isArray(resultado.dados) ? resultado.dados : []
  const ids = esperas.map((espera) => espera.id)
  gravarCodigos(codigos.filter((item) => ids.includes(item.id)))
  return esperas
}

export async function sairDaListaDeEspera(id) {
  const guardado = lerCodigos().find((item) => item.id === id)
  if (!guardado) return { erro: 'nao_encontrado' }
  const resultado = await executar((c) => c.rpc('sair_da_lista_de_espera', { p_id: id, p_codigo: guardado.codigo }))
  if (resultado.erro && resultado.erro !== 'nao_encontrado') return { erro: resultado.erro }
  esquecerCodigo(id)
  return { saiu: true }
}

export async function listarListaDeEsperaDoDia(data) {
  const resultado = await executar((c) => c.rpc('lista_de_espera_do_dia', { p_data: data }))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return Array.isArray(resultado.dados) ? resultado.dados : []
}

export async function marcarAvisadoNaEspera(id) {
  const resultado = await executar((c) => c.rpc('marcar_avisado_na_espera', { p_id: id }))
  if (resultado.erro) return { erro: resultado.erro }
  return { marcado: true }
}
