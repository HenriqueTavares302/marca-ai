export const nomeDeArquivo = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/((capa-|equipe-)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-mini)\.(webp|jpg)$/

export async function limparArquivosSoltos({ chamar, apagarArquivos }) {
  const lista = await chamar('arquivos_soltos_da_galeria', {})
  const nomes = Array.isArray(lista) ? lista.filter((nome) => typeof nome === 'string' && nomeDeArquivo.test(nome)) : []
  if (nomes.length === 0) return { arquivos_apagados: 0 }
  await apagarArquivos(nomes)
  return { arquivos_apagados: nomes.length }
}
