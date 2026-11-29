const chavePublica = String(import.meta.env.VITE_VAPID_PUBLIC_KEY || '').trim()

export function lembretesConfigurados() {
  return /^[A-Za-z0-9_-]{86,88}$/.test(chavePublica)
}

function ehIphone() {
  return /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
}

function appInstalado() {
  return window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true
}

function navegadorAceita() {
  return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window
}

export function situacaoDoAparelho() {
  if (ehIphone() && !appInstalado()) return 'iphone'
  if (!navegadorAceita()) return 'sem_suporte'
  if (Notification.permission === 'denied') return 'bloqueado'
  return 'pronto'
}

function chaveEmBytes() {
  const base64 = (chavePublica + '='.repeat((4 - (chavePublica.length % 4)) % 4)).replace(/-/g, '+').replace(/_/g, '/')
  return Uint8Array.from(atob(base64), (letra) => letra.charCodeAt(0))
}

function dadosDaInscricao(inscricao) {
  const json = inscricao.toJSON()
  return { endpoint: json.endpoint, p256dh: json.keys.p256dh, auth: json.keys.auth }
}

export async function inscricaoDoAparelho() {
  if (!navegadorAceita()) return null
  const registro = await navigator.serviceWorker.getRegistration('/')
  if (!registro) return null
  const inscricao = await registro.pushManager.getSubscription()
  return inscricao ? dadosDaInscricao(inscricao) : null
}

export async function inscreverEsteAparelho() {
  const permissao = await Notification.requestPermission()
  if (permissao === 'denied') return { erro: 'bloqueado' }
  if (permissao !== 'granted') return { erro: 'sem_permissao' }
  const registro = await navigator.serviceWorker.register('/sw.js', { scope: '/' })
  await navigator.serviceWorker.ready
  const existente = await registro.pushManager.getSubscription()
  const inscricao = existente || (await registro.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: chaveEmBytes() }))
  return { inscricao: dadosDaInscricao(inscricao) }
}
