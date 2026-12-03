import { useEffect, useState } from 'react'

const consulta = '(min-width: 64rem)'

function telaEhGrande() {
  return typeof window.matchMedia === 'function' && window.matchMedia(consulta).matches
}

export function useTelaGrande() {
  const [grande, setGrande] = useState(telaEhGrande)

  useEffect(() => {
    if (typeof window.matchMedia !== 'function') return undefined
    const lista = window.matchMedia(consulta)
    const aoMudar = () => setGrande(lista.matches)
    lista.addEventListener('change', aoMudar)
    return () => lista.removeEventListener('change', aoMudar)
  }, [])

  return grande
}
