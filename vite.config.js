import { existsSync } from 'node:fs'
import { join } from 'node:path'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig, loadEnv } from 'vite'
import { iconesDoApp, lerAppsDosSaloes, manifestsParaGerar } from './src/utils/appsDosSaloes.js'

function manifestsDosApps() {
  let arquivos = []

  return {
    name: 'manifests-dos-apps',
    configResolved(config) {
      const variaveis = loadEnv(config.mode, config.envDir || config.root, 'VITE_')
      const apps = lerAppsDosSaloes(variaveis.VITE_APPS_DOS_SALOES)
      for (const app of apps) {
        for (const icone of Object.values(iconesDoApp(app))) {
          if (!existsSync(join(config.publicDir, icone))) throw new Error('VITE_APPS_DOS_SALOES: falta o ícone public' + icone)
        }
      }
      arquivos = manifestsParaGerar(apps)
    },
    configureServer(servidor) {
      servidor.middlewares.use((pedido, resposta, seguir) => {
        const arquivo = arquivos.find((item) => pedido.url === '/' + item.arquivo)
        if (!arquivo) return seguir()
        resposta.setHeader('Content-Type', 'application/manifest+json')
        resposta.end(JSON.stringify(arquivo.conteudo))
      })
    },
    generateBundle() {
      for (const arquivo of arquivos) {
        this.emitFile({ type: 'asset', fileName: arquivo.arquivo, source: JSON.stringify(arquivo.conteudo, null, 2) + '\n' })
      }
    },
  }
}

export default defineConfig({
  plugins: [react(), tailwindcss(), manifestsDosApps()],
})
