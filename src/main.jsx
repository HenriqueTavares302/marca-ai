import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import App from './App.jsx'
import { limparDadosDeExemplo } from './data/supabase/meusCodigos.js'
import { prepararInstalacao } from './utils/instalar.js'

limparDadosDeExemplo()
prepararInstalacao()

createRoot(document.getElementById('root')).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
