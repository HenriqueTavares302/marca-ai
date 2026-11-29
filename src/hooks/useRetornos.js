import { useEffect, useState } from 'react'
import { listarRetornos } from '../data/consultas.js'

export function useRetornos(ativo, recarga) {
  const [retornos, setRetornos] = useState([])
  const [versao, setVersao] = useState(0)

  useEffect(() => {
    if (!ativo) return
    let atual = true
    async function carregar() {
      try {
        const lista = await listarRetornos()
        if (atual) setRetornos(lista)
      } catch {
        return
      }
    }
    carregar()
    return () => {
      atual = false
    }
  }, [ativo, recarga, versao])

  return { retornos: ativo ? retornos : [], recarregar: () => setVersao((atual) => atual + 1) }
}
