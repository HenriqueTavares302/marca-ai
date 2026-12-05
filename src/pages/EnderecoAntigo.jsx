import { Navigate, useLocation } from 'react-router-dom'
import SemSalao from './SemSalao.jsx'
import { caminhoDoSalao, slugDosEnderecosAntigos } from '../lib/salao.js'

function EnderecoAntigo() {
  const { pathname, search, hash } = useLocation()
  const slug = slugDosEnderecosAntigos()
  if (!slug) return <SemSalao />
  return <Navigate to={caminhoDoSalao(slug, pathname) + search + hash} replace />
}

export default EnderecoAntigo
