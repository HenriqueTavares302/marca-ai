const chaveDoSite = String(import.meta.env.VITE_TURNSTILE_SITE_KEY || '').trim()
const enderecoDoScript = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit'

let carregamento = null

export function verificacaoConfigurada() {
  return chaveDoSite.length > 0
}

export function chaveDoSiteDaVerificacao() {
  return chaveDoSite
}

export function tamanhoDaCaixinha(largura) {
  return largura < 300 ? 'compact' : 'flexible'
}

export function temaDaCaixinha() {
  return document.documentElement.dataset.tema === 'escuro' ? 'dark' : 'light'
}

export function carregarVerificacao() {
  if (window.turnstile) return Promise.resolve(window.turnstile)
  if (!carregamento) {
    carregamento = new Promise((resolver, rejeitar) => {
      const script = document.createElement('script')
      script.src = enderecoDoScript
      script.async = true
      script.onload = () => {
        if (window.turnstile) {
          resolver(window.turnstile)
        } else {
          carregamento = null
          rejeitar(new Error('verificacao'))
        }
      }
      script.onerror = () => {
        carregamento = null
        script.remove()
        rejeitar(new Error('verificacao'))
      }
      document.head.appendChild(script)
    })
  }
  return carregamento
}

export const validadeDoToken = 270000

export const esperaPorTentativa = 25000

export const tempoAteAvisarQueEstaConferindo = 3000

export function tokenAindaVale(hora, agora = Date.now()) {
  return typeof hora === 'number' && agora - hora >= 0 && agora - hora < validadeDoToken
}
