import { useEffect, useState } from 'react'
import Aviso from '../../components/Aviso.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import FotoDoProfissional from '../../components/FotoDoProfissional.jsx'
import { buscarMinhaFoto } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'

function MinhaFoto() {
  const [eu, setEu] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [aviso, setAviso] = useState(null)

  useEffect(() => {
    let ativo = true
    buscarMinhaFoto()
      .then((dados) => {
        if (ativo) setEu(dados)
      })
      .catch((problema) => {
        if (ativo) setErroAoCarregar(codigoDoProblema(problema))
      })
    return () => {
      ativo = false
    }
  }, [tentativa])

  if (erroAoCarregar) {
    return (
      <ErroAoCarregar
        codigo={erroAoCarregar}
        aoTentarDeNovo={() => {
          setErroAoCarregar(null)
          setTentativa(tentativa + 1)
        }}
      />
    )
  }

  if (!eu) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando
        </p>
        <Esqueleto classes="h-28 w-28 rounded-full" />
        <Esqueleto classes="h-12 w-full" />
      </>
    )
  }

  return (
    <>
      <FotoDoProfissional
        profissionalId={eu.id}
        nome={eu.nome}
        caminho={eu.foto_url}
        titulo="Sua foto"
        aoMudarCaminho={(caminho) => setEu({ ...eu, foto_url: caminho })}
        aoAvisar={(mensagem) => setAviso({ id: Date.now(), tipo: 'sucesso', mensagem })}
        aoRecarregar={() => setTentativa(tentativa + 1)}
      />
      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default MinhaFoto
