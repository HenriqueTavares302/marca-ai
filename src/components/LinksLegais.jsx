import { Link } from 'react-router-dom'

const estilo = 'flex min-h-12 items-center px-4 text-texto-suave underline underline-offset-4'

function LinksLegais({ classes = '' }) {
  return (
    <div className={`flex flex-wrap justify-center gap-x-2 ${classes}`}>
      <Link to="/termos" className={estilo}>
        Termos de uso
      </Link>
      <Link to="/privacidade" className={estilo}>
        Privacidade
      </Link>
    </div>
  )
}

export default LinksLegais
