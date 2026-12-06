import { useEffect, useState } from 'react'
import { listarAniversariantes } from '../data/consultas.js'

export function useAniversariantes(ativo, recarga) {
  const [clientes, setClientes] = useState([])

  useEffect(() => {
    if (!ativo) return
    let atual = true
    async function carregar() {
      try {
        const lista = await listarAniversariantes()
        if (atual) setClientes(lista)
      } catch {
        return
      }
    }
    carregar()
    return () => {
      atual = false
    }
  }, [ativo, recarga])

  return ativo ? clientes : []
}
