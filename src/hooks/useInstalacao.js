import { useEffect, useState } from 'react'
import { ouvirInstalacao, situacaoDaInstalacao } from '../utils/instalar.js'

export function useInstalacao() {
  const [situacao, setSituacao] = useState(situacaoDaInstalacao)

  useEffect(() => ouvirInstalacao(() => setSituacao(situacaoDaInstalacao())), [])

  return situacao
}
