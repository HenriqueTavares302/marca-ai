import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Store } from 'lucide-react'
import Card from '../../components/Card.jsx'
import DivulgarOSalao from '../../components/DivulgarOSalao.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import { buscarSalao } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { caminhoDoSalao, linkDaVitrine, slugDaEquipe } from '../../lib/salao.js'

function DivulgarSalao() {
  const [nome, setNome] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)

  useEffect(() => {
    let ativo = true
    buscarSalao()
      .then((salao) => {
        if (ativo) setNome((salao && salao.nome) || '')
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

  if (nome === null) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando
        </p>
        <Esqueleto classes="h-56 w-full" />
      </>
    )
  }

  const link = linkDaVitrine()

  return (
    <Card>
      <p className="font-medium">Link do salão</p>
      <p className="break-all text-texto-suave">{link}</p>
      <p className="text-texto-suave">Mande pelo WhatsApp ou pelas redes sociais, ou imprima o QR Code para deixar no balcão. O cliente abre a vitrine e marca sozinho.</p>
      <DivulgarOSalao nome={nome} link={link} slug={slugDaEquipe()} />
      <Link
        to={caminhoDoSalao(slugDaEquipe())}
        className="inline-flex min-h-12 items-center gap-2 font-semibold text-principal underline underline-offset-4"
      >
        <Store className="size-5" aria-hidden="true" />
        Ver a vitrine
      </Link>
    </Card>
  )
}

export default DivulgarSalao
