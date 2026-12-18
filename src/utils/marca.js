export const nomeDaMarca = 'Marca Aí'
export const nomeDaEquipe = 'Marca Aí Equipe'

export function tituloDaPagina(titulo) {
  if (!titulo || titulo === nomeDaMarca) return nomeDaMarca
  return titulo + ' · ' + nomeDaMarca
}
