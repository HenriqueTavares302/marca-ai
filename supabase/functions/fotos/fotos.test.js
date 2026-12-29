import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { criarAtendimento } from './servidor.js'

const endereco = 'https://banco.exemplo.com'
const salao = '00000000-0000-4000-8000-000000000001'
const codigo = (letra) => letra.repeat(64)
const arquivo = (n, mini = '') => salao + '/equipe-00000000-0000-4000-8000-' + String(n).padStart(12, '0') + mini + '.webp'
const foto = (n, posicao) => ({
  posicao,
  caminho: arquivo(n),
  caminho_miniatura: arquivo(n, '-mini'),
  largura: 960,
  altura: 1280,
})

function montar({ fotos = [], assinatura, bancoFalha = false, chave = 'sb_secret_exemplo' } = {}) {
  const chamadas = []
  const atender = criarAtendimento({
    enderecoDoBanco: endereco,
    chaveDoServidor: chave,
    buscar: async (url, opcoes) => {
      const corpo = JSON.parse(opcoes.body)
      chamadas.push({ url, corpo, cabecalhos: opcoes.headers })
      if (url.includes('/rpc/')) return bancoFalha ? Response.json({ message: 'segredo' }, { status: 500 }) : Response.json(fotos)
      if (assinatura) return assinatura(corpo)
      return Response.json(corpo.paths.map((path) => ({ error: null, path, signedURL: '/object/sign/cortes/' + path + '?token=t' })))
    },
  })
  return { atender, chamadas }
}

const pedir = (corpo, opcoes = {}) =>
  new Request(endereco + '/functions/v1/fotos', {
    method: 'POST',
    body: typeof corpo === 'string' ? corpo : JSON.stringify(corpo),
    ...opcoes,
  })

describe('o que a função fotos recusa antes de chamar o banco', () => {
  const recusados = {
    'corpo vazio': '',
    'corpo que não é JSON': 'x',
    'corpo nulo': 'null',
    'sem codigos': {},
    'codigos que não é lista': { codigos: codigo('a') },
    'lista vazia': { codigos: [] },
    'código curto': { codigos: ['a'.repeat(63)] },
    'código comprido': { codigos: ['a'.repeat(65)] },
    'letra fora do hexadecimal': { codigos: ['g'.repeat(64)] },
    'letra maiúscula': { codigos: [codigo('A')] },
    'código com quebra de linha': { codigos: [codigo('a') + '\n'] },
    'um código errado no meio dos certos': { codigos: [codigo('a'), 'x', codigo('b')] },
    'código que não é texto': { codigos: [7] },
    'lista dentro da lista': { codigos: [[codigo('a')]] },
    'mais de 100 códigos': { codigos: Array.from({ length: 101 }, () => codigo('a')) },
    'mais de 8 KB': { codigos: [codigo('a')], sobra: 'x'.repeat(8192) },
    'mais de 8 KB em letras acentuadas': { codigos: [codigo('a')], sobra: 'é'.repeat(4096) },
  }
  for (const [nome, corpo] of Object.entries(recusados)) {
    it(nome, async () => {
      const { atender, chamadas } = montar({ fotos: [foto(1, 0)] })
      const resposta = await atender(pedir(corpo))
      assert.equal(resposta.status, 400)
      assert.deepEqual(await resposta.json(), { erro: 'pedido_invalido' })
      assert.equal(chamadas.length, 0)
    })
  }

  it('corpo grande enviado em partes, sem dizer o tamanho', async () => {
    const { atender, chamadas } = montar()
    let partes = 0
    const corpo = new ReadableStream({
      pull(controle) {
        partes += 1
        if (partes > 100) controle.close()
        else controle.enqueue(new Uint8Array(1024).fill(32))
      },
    })
    const resposta = await atender(pedir('', { body: corpo, duplex: 'half' }))
    assert.equal(resposta.status, 400)
    assert.equal(chamadas.length, 0)
    assert.ok(partes < 15)
  })

  for (const metodo of ['GET', 'PUT', 'PATCH', 'DELETE']) {
    it('método ' + metodo, async () => {
      const { atender, chamadas } = montar()
      const resposta = await atender(new Request(endereco + '/functions/v1/fotos', { method: metodo }))
      assert.equal(resposta.status, 405)
      assert.equal(chamadas.length, 0)
    })
  }

  it('OPTIONS responde só a permissão do navegador', async () => {
    const { atender, chamadas } = montar()
    const resposta = await atender(new Request(endereco, { method: 'OPTIONS' }))
    assert.equal(resposta.status, 204)
    assert.equal(resposta.headers.get('access-control-allow-methods'), 'POST, OPTIONS')
    assert.equal(chamadas.length, 0)
  })

  it('sem a chave do servidor não chama nada', async () => {
    const { atender, chamadas } = montar({ chave: '' })
    const resposta = await atender(pedir({ codigos: [codigo('a')] }))
    assert.equal(resposta.status, 500)
    assert.equal(chamadas.length, 0)
  })
})

describe('os links da função fotos', () => {
  it('100 códigos cabem no limite e vão todos ao banco, na ordem', async () => {
    const { atender, chamadas } = montar()
    const codigos = Array.from({ length: 100 }, (_, i) => i.toString(16).padStart(64, '0'))
    const resposta = await atender(pedir({ codigos }))
    assert.equal(resposta.status, 200)
    assert.deepEqual(chamadas[0].corpo, { p_codigos: codigos })
  })

  it('assina por 5 minutos só os arquivos que o banco devolveu', async () => {
    const { atender, chamadas } = montar({ fotos: [foto(1, 0), foto(2, 1)] })
    const resposta = await atender(pedir({ codigos: [codigo('a'), codigo('b')], caminho: arquivo(9) }))
    assert.equal(resposta.status, 200)
    assert.equal(resposta.headers.get('cache-control'), 'no-store')
    assert.equal(chamadas.length, 2)
    assert.equal(chamadas[1].url, endereco + '/storage/v1/object/sign/cortes')
    assert.deepEqual(chamadas[1].corpo, {
      expiresIn: 300,
      paths: [arquivo(1), arquivo(1, '-mini'), arquivo(2), arquivo(2, '-mini')],
    })
  })

  it('a resposta tem só posição, links e tamanho, mesmo se o banco devolver mais', async () => {
    const { atender } = montar({ fotos: [{ ...foto(1, 0), cliente: 'Cliente Exemplo', telefone: '00900000001', agendamento_id: 5 }] })
    const resposta = await atender(pedir({ codigos: [codigo('a')] }))
    assert.deepEqual(await resposta.json(), {
      fotos: [
        {
          posicao: 0,
          url: endereco + '/storage/v1/object/sign/cortes/' + arquivo(1) + '?token=t',
          urlMiniatura: endereco + '/storage/v1/object/sign/cortes/' + arquivo(1, '-mini') + '?token=t',
          largura: 960,
          altura: 1280,
        },
      ],
    })
  })

  it('código sem foto devolve lista vazia e não chama o Storage', async () => {
    const { atender, chamadas } = montar()
    const resposta = await atender(pedir({ codigos: [codigo('a')] }))
    assert.deepEqual(await resposta.json(), { fotos: [] })
    assert.equal(chamadas.length, 1)
  })

  it('nunca assina caminho fora do formato nem posição que não foi pedida', async () => {
    const { atender, chamadas } = montar({
      fotos: [
        { ...foto(1, 0), caminho: salao + '/../segredo.webp' },
        { ...foto(2, 0), caminho_miniatura: null },
        foto(3, 1),
        foto(4, -1),
        null,
      ],
    })
    const resposta = await atender(pedir({ codigos: [codigo('a')] }))
    assert.deepEqual(await resposta.json(), { fotos: [] })
    assert.equal(chamadas.length, 1)
  })

  it('foto cujo arquivo sumiu fica de fora', async () => {
    const { atender } = montar({
      fotos: [foto(1, 0), foto(2, 0)],
      assinatura: (corpo) =>
        Response.json(
          corpo.paths.map((path) =>
            path === arquivo(2) ? { error: 'Either the object does not exist', path, signedURL: null } : { error: null, path, signedURL: '/x/' + path },
          ),
        ),
    })
    const { fotos } = await (await atender(pedir({ codigos: [codigo('a')] }))).json()
    assert.equal(fotos.length, 1)
    assert.ok(fotos[0].url.includes(arquivo(1)))
  })

  it('muitas fotos são assinadas em grupos de até 500 arquivos', async () => {
    const { atender, chamadas } = montar({ fotos: Array.from({ length: 500 }, (_, i) => foto(i, i % 100)) })
    const codigos = Array.from({ length: 100 }, (_, i) => i.toString(16).padStart(64, '0'))
    const { fotos } = await (await atender(pedir({ codigos }))).json()
    assert.equal(fotos.length, 500)
    assert.deepEqual(chamadas.slice(1).map((c) => c.corpo.paths.length), [500, 500])
  })

  it('falha do banco ou do Storage não mostra o motivo', async () => {
    for (const opcoes of [{ bancoFalha: true }, { fotos: [foto(1, 0)], assinatura: () => new Response('segredo', { status: 500 }) }]) {
      const { atender } = montar(opcoes)
      const resposta = await atender(pedir({ codigos: [codigo('a')] }))
      assert.equal(resposta.status, 502)
      assert.deepEqual(await resposta.json(), { erro: 'falha_nas_fotos' })
    }
  })

  it('a chave do servidor vai só nos cabeçalhos', async () => {
    const { atender, chamadas } = montar({ fotos: [foto(1, 0)] })
    const texto = await (await atender(pedir({ codigos: [codigo('a')] }))).text()
    assert.ok(!texto.includes('sb_secret'))
    assert.ok(chamadas.every((c) => c.cabecalhos.apikey === 'sb_secret_exemplo' && !c.cabecalhos.Authorization))
  })
})
