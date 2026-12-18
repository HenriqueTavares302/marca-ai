import { responderManifest } from '../src/utils/respostaDoManifest.js'

function configuracao() {
  return { url: process.env.VITE_SUPABASE_URL, chave: process.env.VITE_SUPABASE_PUBLISHABLE_KEY }
}

export function GET(pedido) {
  return responderManifest(pedido, configuracao())
}

export function HEAD(pedido) {
  return responderManifest(pedido, configuracao())
}
