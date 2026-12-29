export const nomeDeArquivo = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/((capa-|equipe-)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}-mini)\.(webp|jpg)$/

export const nomeDeFotoDoCorte = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/(equipe|cliente)-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(-mini)?\.(webp|jpg)$/

async function limpar({ chamar, apagarArquivos, funcao, formato, bucket }) {
  const lista = await chamar(funcao, {})
  const nomes = Array.isArray(lista) ? lista.filter((nome) => typeof nome === 'string' && formato.test(nome)) : []
  if (nomes.length === 0) return { arquivos_apagados: 0 }
  await apagarArquivos(bucket, nomes)
  return { arquivos_apagados: nomes.length }
}

export function limparArquivosSoltos({ chamar, apagarArquivos }) {
  return limpar({ chamar, apagarArquivos, funcao: 'arquivos_soltos_da_galeria', formato: nomeDeArquivo, bucket: 'galeria' })
}

export function limparFotosDoCorte({ chamar, apagarArquivos }) {
  return limpar({ chamar, apagarArquivos, funcao: 'limpar_fotos_do_corte', formato: nomeDeFotoDoCorte, bucket: 'cortes' })
}
