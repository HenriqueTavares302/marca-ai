import { useEffect, useState } from 'react'
import { Navigate, useParams } from 'react-router-dom'
import SemSalao from '../SemSalao.jsx'
import { buscarAtendimentoDoLink } from '../../data/consultas.js'
import { esquecerTokenDoLink, guardarTokenDoLink, lerTokenDoLink, tokenValido } from '../../data/supabase/avaliacoes.js'
import { caminhoDoSalao, slugDosEnderecosAntigos, slugValido } from '../../lib/salao.js'

function AvaliacaoAntiga() {
  const { token: tokenDoEndereco } = useParams()
  const [destino, setDestino] = useState(null)

  useEffect(() => {
    if (tokenDoEndereco) return
    let ativo = true
    async function descobrirOSalao() {
      const token = lerTokenDoLink()
      let slug = null
      if (token) {
        try {
          const atendimento = await buscarAtendimentoDoLink(token)
          slug = atendimento && slugValido(atendimento.slug) ? atendimento.slug : null
        } catch {
          slug = null
        }
      }
      if (ativo) setDestino({ slug: slug || slugDosEnderecosAntigos() })
    }
    descobrirOSalao()
    return () => {
      ativo = false
    }
  }, [tokenDoEndereco])

  if (tokenDoEndereco) {
    if (tokenValido(tokenDoEndereco)) guardarTokenDoLink(tokenDoEndereco)
    else esquecerTokenDoLink()
    return <Navigate to="/avaliar" replace />
  }
  if (!destino) {
    return (
      <main className="min-h-screen">
        <p className="sr-only" role="status">
          Abrindo o link de avaliação
        </p>
      </main>
    )
  }
  if (!destino.slug) return <SemSalao />
  return <Navigate to={caminhoDoSalao(destino.slug, '/avaliar')} replace />
}

export default AvaliacaoAntiga
