export function mensagemDeDivulgacao(nome) {
  const nomeLimpo = typeof nome === 'string' ? nome.trim() : ''
  return nomeLimpo ? 'Agende seu horário no ' + nomeLimpo + ' pelo link:' : 'Agende seu horário pelo link:'
}

export function textoParaCopiar(nome, link) {
  return mensagemDeDivulgacao(nome) + '\n' + link
}

export function nomeDoArquivoDoQrCode(slug) {
  const parte = typeof slug === 'string' && /^[a-z0-9-]{1,60}$/.test(slug) ? slug : 'salao'
  return 'qr-code-' + parte + '.png'
}

function telaDeToque(janela) {
  return typeof janela.matchMedia === 'function' && janela.matchMedia('(pointer: coarse)').matches
}

export function usaCompartilhamento(navegador = globalThis.navigator, janela = globalThis.window) {
  return Boolean(navegador && janela && typeof navegador.share === 'function' && telaDeToque(janela))
}

function foiCancelado(problema) {
  return Boolean(problema && problema.name === 'AbortError')
}

export async function compartilharOuCopiar({ nome, link }, navegador = globalThis.navigator, janela = globalThis.window) {
  if (usaCompartilhamento(navegador, janela)) {
    try {
      await navegador.share({ title: nome, text: mensagemDeDivulgacao(nome), url: link })
      return 'compartilhado'
    } catch (problema) {
      if (foiCancelado(problema)) return 'cancelado'
    }
  }
  try {
    await navegador.clipboard.writeText(textoParaCopiar(nome, link))
    return 'copiado'
  } catch {
    return 'falhou'
  }
}

export async function entregarImagem(arquivo, nomeDoArquivo, titulo, navegador = globalThis.navigator, janela = globalThis.window) {
  if (usaCompartilhamento(navegador, janela) && typeof navegador.canShare === 'function' && typeof File === 'function') {
    const imagem = new File([arquivo], nomeDoArquivo, { type: 'image/png' })
    if (navegador.canShare({ files: [imagem] })) {
      try {
        await navegador.share({ files: [imagem], title: titulo })
        return 'compartilhado'
      } catch (problema) {
        if (foiCancelado(problema)) return 'cancelado'
      }
    }
  }
  const endereco = URL.createObjectURL(arquivo)
  const ancora = janela.document.createElement('a')
  ancora.href = endereco
  ancora.download = nomeDoArquivo
  janela.document.body.appendChild(ancora)
  ancora.click()
  ancora.remove()
  janela.setTimeout(() => URL.revokeObjectURL(endereco), 10000)
  return 'baixado'
}
