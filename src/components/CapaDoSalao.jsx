import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { LogIn, Star, UserRound } from 'lucide-react'
import BotaoTema from './BotaoTema.jsx'
import { contaAberta } from '../data/supabase/contaDoCliente.js'
import { profissionalLogado } from '../utils/sessao.js'
import { caminho } from '../lib/salao.js'
import { textoDaMedia, textoDoTotalDeAvaliacoes } from '../utils/avaliacao.js'

function Ornamento() {
  return (
    <svg
      viewBox="0 0 240 240"
      fill="none"
      stroke="currentColor"
      aria-hidden="true"
      className="pointer-events-none absolute -top-20 -right-24 size-80 text-destaque opacity-60"
    >
      <circle cx="120" cy="120" r="46" strokeWidth="1.25" />
      <circle cx="120" cy="120" r="70" strokeWidth="1" />
      <circle cx="120" cy="120" r="94" strokeWidth="0.75" />
      <circle cx="120" cy="120" r="116" strokeWidth="0.5" />
      <path d="M120 104 L124 116 L136 120 L124 124 L120 136 L116 124 L104 120 L116 116 Z" fill="currentColor" stroke="none" />
    </svg>
  )
}

function BotaoDaConta({ sobreFoto }) {
  const [conta, setConta] = useState(null)

  useEffect(() => {
    let ativo = true
    contaAberta().then((aberta) => {
      if (ativo) setConta(aberta)
    })
    return () => {
      ativo = false
    }
  }, [])

  if (profissionalLogado() !== null) return <span />

  const Icone = conta ? UserRound : LogIn
  return (
    <Link
      to={conta ? caminho('/meus-agendamentos') : caminho('/entrar')}
      className={
        'flex min-h-12 items-center gap-2 rounded-full border border-sobre-capa/30 px-4 font-semibold text-sobre-capa focus-visible:outline-sobre-capa ' +
        (sobreFoto ? 'bg-capa/80' : 'bg-sobre-capa/10')
      }
    >
      <Icone className="size-5 shrink-0" aria-hidden="true" />
      {conta ? 'Minha conta' : 'Entrar'}
    </Link>
  )
}

function MediaDasAvaliacoes({ avaliacoes }) {
  const media = textoDaMedia(avaliacoes.media)
  const total = textoDoTotalDeAvaliacoes(avaliacoes.total)
  return (
    <p className="flex items-center gap-2 font-semibold">
      <Star className="size-5 shrink-0 fill-destaque text-destaque" aria-hidden="true" />
      <span aria-hidden="true">
        {media} · {total}
      </span>
      <span className="sr-only">{'Nota média ' + media + ' de 5, em ' + total}</span>
    </p>
  )
}

function CapaDoSalao({ nome, descricao, fotoUrl, carregando, avaliacoes, previa = false }) {
  const Titulo = previa ? 'p' : 'h1'
  return (
    <section
      aria-label={previa ? 'Prévia da capa na vitrine' : undefined}
      className={
        'relative overflow-hidden bg-capa text-sobre-capa ' + (previa ? 'rounded-[2rem]' : '-mx-4 -mt-4 rounded-b-[2rem]')
      }
    >
      {fotoUrl ? (
        <>
          <img src={fotoUrl} alt="" className="absolute inset-0 size-full object-cover" />
          <div className="absolute inset-0 bg-capa/30" aria-hidden="true" />
        </>
      ) : (
        <Ornamento />
      )}

      <div className="relative flex min-h-56 flex-col justify-between gap-8 px-5 pt-4 pb-7">
        {previa ? (
          <span />
        ) : (
          <div className="flex items-center justify-between gap-2">
            <BotaoDaConta sobreFoto={Boolean(fotoUrl)} />
            <BotaoTema naCapa sobreFoto={Boolean(fotoUrl)} />
          </div>
        )}

        <div
          className={
            'flex flex-col gap-3' +
            (fotoUrl ? ' -mx-5 -mt-10 -mb-7 bg-linear-to-b from-transparent to-capa/80 to-[2.5rem] px-5 pt-10 pb-7' : '')
          }
        >
          <span className="flex items-center gap-2 text-destaque" aria-hidden="true">
            <span className="h-px w-10 bg-destaque" />✦
          </span>
          {carregando ? (
            <>
              <span className="h-10 w-3/4 rounded-lg bg-sobre-capa/20 motion-safe:animate-pulse" />
              <span className="h-5 w-2/3 rounded-lg bg-sobre-capa/15 motion-safe:animate-pulse" />
            </>
          ) : (
            <>
              <Titulo className={'text-4xl font-semibold' + (previa ? ' font-titulo' : '')}>{nome}</Titulo>
              <p className="text-sobre-capa/90">{descricao}</p>
              {avaliacoes && avaliacoes.total > 0 && <MediaDasAvaliacoes avaliacoes={avaliacoes} />}
            </>
          )}
        </div>
      </div>
    </section>
  )
}

export default CapaDoSalao
