import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig, loadEnv } from 'vite'
import { responderManifest } from './src/utils/respostaDoManifest.js'

function manifestDoSalaoNoDev() {
  let variaveis = {}

  return {
    name: 'manifest-do-salao-no-dev',
    apply: 'serve',
    configResolved(config) {
      variaveis = loadEnv(config.mode, config.envDir || config.root, 'VITE_')
    },
    configureServer(servidor) {
      servidor.middlewares.use(async (pedido, resposta, seguir) => {
        const endereco = new URL(pedido.url, 'http://localhost')
        const achado = endereco.pathname.match(/^\/manifest-(.+)\.webmanifest$/)
        if (!achado) return seguir()
        const busca = new URLSearchParams(endereco.search)
        busca.append('slug', achado[1])
        const pronto = await responderManifest(new Request('http://localhost/api/manifest-do-salao?' + busca, { method: pedido.method }), {
          url: variaveis.VITE_SUPABASE_URL,
          chave: variaveis.VITE_SUPABASE_PUBLISHABLE_KEY,
        })
        resposta.statusCode = pronto.status
        pronto.headers.forEach((valor, nome) => resposta.setHeader(nome, valor))
        resposta.end(await pronto.text())
      })
    },
  }
}

export default defineConfig({
  plugins: [react(), tailwindcss(), manifestDoSalaoNoDev()],
})
