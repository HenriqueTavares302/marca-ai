import { nomeDaMarca } from './marca.js'
export const versaoDosTermos = '2026-12-16'
export const versaoDaPrivacidade = '2026-12-16'

const nomes = { termos: 'os termos de uso', privacidade: 'a política de privacidade' }

export function textoDaVersao(versao) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(versao || '')) return ''
  return 'Versão de ' + versao.slice(8, 10) + '/' + versao.slice(5, 7) + '/' + versao.slice(0, 4)
}

export function documentosPendentes(resposta, versoes = { termos: versaoDosTermos, privacidade: versaoDaPrivacidade }) {
  if (!resposta || !Array.isArray(resposta.pendentes)) return []
  if (resposta.versao_dos_termos !== versoes.termos || resposta.versao_da_privacidade !== versoes.privacidade) return []
  return ['termos', 'privacidade'].filter((documento) => resposta.pendentes.includes(documento))
}

export function tituloDoAceite(pendentes) {
  if (pendentes.length === 1 && pendentes[0] === 'privacidade') return 'Atualizamos a política de privacidade'
  if (pendentes.length === 1) return 'Atualizamos os termos de uso'
  return 'Termos de uso e política de privacidade'
}

export function textoDoAceite(pendentes) {
  const lista = pendentes.map((documento) => nomes[documento])
  const juntos = lista.length > 1 ? lista.slice(0, -1).join(', ') + ' e ' + lista[lista.length - 1] : lista[0] || ''
  return 'Para continuar usando o ' + nomeDaMarca + ' no seu salão, leia e aceite ' + juntos + '.'
}

export function rotuloDaCaixaDoAceite(pendentes) {
  const lista = pendentes.map((documento) => nomes[documento])
  return 'Li e aceito ' + (lista.length > 1 ? lista.join(' e ') : lista[0] || '') + '.'
}

const errosDoAceite = {
  versao_desatualizada: 'Os termos mudaram enquanto você lia. Recarregue a página para ver a versão nova.',
  aceite_desligado: 'Não há nada para aceitar agora. Recarregue a página.',
}

export function mensagemDoErroDoAceite(codigo, mensagemPadrao) {
  return errosDoAceite[codigo] || mensagemPadrao
}
