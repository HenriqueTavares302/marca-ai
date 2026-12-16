const chaveDispensado = 'marca-ai:instalar-dispensado'

let pedidoGuardado = null
let instaladoAgora = false
const ouvintes = new Set()

function avisarOuvintes() {
  ouvintes.forEach((ouvinte) => ouvinte())
}

export function ehIphone() {
  return /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
}

const appsComNavegador = [
  { nome: 'WhatsApp', padrao: /WhatsApp/i },
  { nome: 'Instagram', padrao: /Instagram/i },
  { nome: 'Facebook', padrao: /FBAN|FBAV|FB_IAB|FBIOS/ },
]

export function appDoNavegador(identificacao = navigator.userAgent) {
  const app = appsComNavegador.find((item) => item.padrao.test(identificacao || ''))
  return app ? app.nome : null
}

export function linkParaCopiar(endereco = window.location) {
  return endereco.origin + endereco.pathname
}

export async function copiarLink(link, navegador = globalThis.navigator) {
  try {
    await navegador.clipboard.writeText(link)
    return 'copiado'
  } catch {
    return 'falhou'
  }
}

function ehAndroid() {
  return /Android/.test(navigator.userAgent)
}

export function appInstalado() {
  return window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true
}

export function tipoDeInstalacao({ instalado, temPedido, iphone, android }) {
  if (instalado) return 'instalado'
  if (temPedido) return 'botao'
  if (iphone) return 'iphone'
  if (android) return 'android'
  return 'computador'
}

export function situacaoDaInstalacao() {
  return tipoDeInstalacao({
    instalado: instaladoAgora || appInstalado(),
    temPedido: pedidoGuardado !== null,
    iphone: ehIphone(),
    android: ehAndroid(),
  })
}

const enderecosDoApp = ['/', '/meus-agendamentos', '/servicos']

export function destinoAoAbrirOApp(caminho, busca, profissionalId, slug) {
  if (!enderecosDoApp.includes(caminho)) return null
  if (new URLSearchParams(busca).get('origem') !== 'app') return null
  if (caminho === '/' && profissionalId !== null) return '/salao'
  if (!slug) return caminho
  return '/' + slug + (caminho === '/' ? '' : caminho)
}

export function prepararInstalacao() {
  window.addEventListener('beforeinstallprompt', (evento) => {
    evento.preventDefault()
    pedidoGuardado = evento
    avisarOuvintes()
  })
  window.addEventListener('appinstalled', () => {
    pedidoGuardado = null
    instaladoAgora = true
    avisarOuvintes()
  })
  if (import.meta.env.PROD && 'serviceWorker' in navigator) {
    window.addEventListener('load', () => {
      navigator.serviceWorker.register('/sw.js', { scope: '/', updateViaCache: 'none' }).catch(() => null)
    })
  }
}

export function esquecerPedidoDeInstalacao() {
  if (pedidoGuardado === null) return
  pedidoGuardado = null
  avisarOuvintes()
}

export function ouvirInstalacao(ouvinte) {
  ouvintes.add(ouvinte)
  return () => ouvintes.delete(ouvinte)
}

export async function pedirInstalacao() {
  const pedido = pedidoGuardado
  if (!pedido) return 'sem_pedido'
  pedidoGuardado = null
  avisarOuvintes()
  try {
    await pedido.prompt()
    const escolha = await pedido.userChoice
    return escolha.outcome === 'accepted' ? 'aceito' : 'recusado'
  } catch {
    return 'recusado'
  }
}

export function conviteParaInstalarDispensado() {
  try {
    return localStorage.getItem(chaveDispensado) === 'sim'
  } catch {
    return false
  }
}

export function dispensarConviteParaInstalar() {
  try {
    localStorage.setItem(chaveDispensado, 'sim')
  } catch {
    return
  }
}
