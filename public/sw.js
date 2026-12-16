const arquivos = 'marca-ai-arquivos-v1'
const paginas = 'marca-ai-paginas-v1'
const limiteDeArquivos = 60

self.addEventListener('install', (evento) => {
  evento.waitUntil(self.skipWaiting())
})

self.addEventListener('activate', (evento) => {
  evento.waitUntil(
    caches
      .keys()
      .then((nomes) => Promise.all(nomes.filter((nome) => nome !== arquivos && nome !== paginas).map((nome) => caches.delete(nome))))
      .then(() => self.clients.claim()),
  )
})

function ehHtml(resposta) {
  return (resposta.headers.get('content-type') || '').includes('text/html')
}

const cabecalhosGuardados = [
  'content-type',
  'content-security-policy',
  'x-content-type-options',
  'referrer-policy',
  'permissions-policy',
  'x-frame-options',
  'cross-origin-opener-policy',
  'cross-origin-resource-policy',
]

async function guardarPagina(resposta) {
  const cabecalhos = {}
  for (const nome of cabecalhosGuardados) {
    const valor = resposta.headers.get(nome)
    if (valor) cabecalhos[nome] = valor
  }
  const copia = new Response(await resposta.blob(), { status: 200, headers: cabecalhos })
  const cache = await caches.open(paginas)
  await cache.put('/', copia)
}

async function abrirPagina(evento) {
  try {
    const resposta = await fetch(evento.request)
    if (resposta.ok && resposta.type === 'basic' && !resposta.redirected && ehHtml(resposta)) {
      evento.waitUntil(guardarPagina(resposta.clone()))
    }
    return resposta
  } catch {
    const cache = await caches.open(paginas)
    const guardada = await cache.match('/')
    return guardada || Response.error()
  }
}

async function apararArquivos(cache) {
  const chaves = await cache.keys()
  const sobrando = chaves.slice(0, Math.max(0, chaves.length - limiteDeArquivos))
  await Promise.all(sobrando.map((chave) => cache.delete(chave)))
}

async function arquivoDoCache(pedido) {
  const cache = await caches.open(arquivos)
  const guardado = await cache.match(pedido)
  if (guardado) return guardado
  const resposta = await fetch(pedido)
  if (resposta.ok && resposta.type === 'basic' && !ehHtml(resposta)) {
    await cache.put(pedido, resposta.clone())
    await apararArquivos(cache)
  }
  return resposta
}

async function arquivoDaRede(pedido) {
  const cache = await caches.open(arquivos)
  try {
    const resposta = await fetch(pedido)
    if (resposta.ok && resposta.type === 'basic' && !ehHtml(resposta)) await cache.put(pedido, resposta.clone())
    return resposta
  } catch {
    const guardado = await cache.match(pedido)
    return guardado || Response.error()
  }
}

self.addEventListener('fetch', (evento) => {
  const pedido = evento.request
  if (pedido.method !== 'GET') return
  const endereco = new URL(pedido.url)
  if (endereco.origin !== self.location.origin) return
  if (pedido.mode === 'navigate') {
    evento.respondWith(abrirPagina(evento))
    return
  }
  if (endereco.search === '' && (endereco.pathname.startsWith('/assets/') || endereco.pathname.startsWith('/fontes/'))) {
    evento.respondWith(arquivoDoCache(pedido))
    return
  }
  if (endereco.search === '' && endereco.pathname === '/tema.js') {
    evento.respondWith(arquivoDaRede(pedido))
  }
})

const formatoDoEndereco = /^\/[a-z0-9]+(-[a-z0-9]+)*\/meus-agendamentos$/
const formatoDaAgenda = /^\/salao\?data=\d{4}-\d{2}-\d{2}(&todos=1)?(&espera=1)?$/

function enderecoDaNotificacao(url) {
  if (typeof url !== 'string' || url.length > 80) return '/meus-agendamentos'
  return formatoDoEndereco.test(url) || formatoDaAgenda.test(url) ? url : '/meus-agendamentos'
}

self.addEventListener('push', (evento) => {
  let dados = {}
  try {
    dados = evento.data ? evento.data.json() : {}
  } catch {
    dados = {}
  }
  const titulo = typeof dados.titulo === 'string' ? dados.titulo.slice(0, 80) : 'Lembrete do seu horário'
  const corpo = typeof dados.corpo === 'string' ? dados.corpo.slice(0, 200) : ''
  const url = enderecoDaNotificacao(dados.url)
  evento.waitUntil(
    self.registration.showNotification(titulo, {
      body: corpo,
      icon: '/icones/icone-192.png',
      badge: '/icones/notificacao-96.png',
      lang: 'pt-BR',
      data: { url },
    }),
  )
})

function escopoDoEndereco(url) {
  const caminho = new URL(url, self.location.origin).pathname
  if (caminho === '/salao' || caminho.startsWith('/salao/')) return '/salao'
  return '/' + (caminho.split('/')[1] || '')
}

function janelaDoEscopo(janela, escopo) {
  const endereco = new URL(janela.url)
  if (endereco.origin !== self.location.origin) return false
  return endereco.pathname === escopo || endereco.pathname.startsWith(escopo + '/')
}

function levarJanela(janela, url) {
  return janela.navigate(url).then((nova) => (nova || janela).focus())
}

self.addEventListener('notificationclick', (evento) => {
  evento.notification.close()
  const dados = evento.notification.data || {}
  const url = enderecoDaNotificacao(dados.url)
  const escopo = escopoDoEndereco(url)
  evento.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((janelas) => {
      const doEscopo = janelas.find((janela) => janelaDoEscopo(janela, escopo))
      if (doEscopo) return levarJanela(doEscopo, url)
      return self.clients
        .openWindow(url)
        .catch(() => null)
        .then((nova) => {
          if (nova) return nova
          const qualquer = janelas.find((janela) => new URL(janela.url).origin === self.location.origin)
          return qualquer ? levarJanela(qualquer, url) : null
        })
    }),
  )
})
