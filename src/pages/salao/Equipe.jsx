import { useEffect, useState } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { ChevronRight, CircleCheck, CircleOff, Clock, HandCoins, KeyRound, UserRoundPlus } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import { listarEquipe, listarRegrasDeComissao } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { textoDaRegra } from '../../utils/comissao.js'
import { nomeDoPapel, situacaoNaEquipe, textoDaSituacao } from '../../utils/equipe.js'
import { papelLogado, profissionalLogado } from '../../utils/sessao.js'

const iconesDaSituacao = {
  ativo: CircleCheck,
  convite: Clock,
  sem_acesso: KeyRound,
  desativado: CircleOff,
}

function Equipe() {
  const ehDono = papelLogado() === 'dono'
  const location = useLocation()
  const [equipe, setEquipe] = useState(null)
  const [regras, setRegras] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [aviso, setAviso] = useState(() =>
    location.state && typeof location.state.aviso === 'string'
      ? { id: Date.now(), tipo: 'sucesso', mensagem: location.state.aviso }
      : null,
  )

  useEffect(() => {
    if (!ehDono) return
    let ativo = true
    listarEquipe()
      .then((lista) => {
        if (ativo) setEquipe(lista)
      })
      .catch((problema) => {
        if (ativo) setErroAoCarregar(codigoDoProblema(problema))
      })
    listarRegrasDeComissao()
      .then((lista) => {
        if (ativo) setRegras(lista)
      })
      .catch(() => {
        if (ativo) setRegras(null)
      })
    return () => {
      ativo = false
    }
  }, [ehDono, tentativa])

  function textoDaComissao(profissionalId) {
    const doProfissional = regras.filter((regra) => regra.profissionalId === profissionalId)
    const padrao = doProfissional.find((regra) => regra.servicoId === null)
    return textoDaRegra(padrao ? padrao.percentual : null, doProfissional.filter((regra) => regra.servicoId !== null).length)
  }

  if (!ehDono) {
    return (
      <Card>
        <p>Só o dono cuida da equipe.</p>
      </Card>
    )
  }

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

  if (!equipe) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando
        </p>
        <Esqueleto classes="h-20 w-full" />
        <Esqueleto classes="h-20 w-full" />
      </>
    )
  }

  return (
    <>
      <ul className="flex flex-col gap-3 lg:grid lg:grid-cols-2" aria-label="Profissionais do salão">
        {equipe.map((profissional) => {
          const situacao = situacaoNaEquipe(profissional)
          const Icone = iconesDaSituacao[situacao]
          return (
            <li key={profissional.id}>
              <Link
                to={'/salao/configuracoes/equipe/' + profissional.id}
                className="flex min-h-16 items-center gap-3 rounded-2xl border-2 border-borda bg-superficie p-3 lg:h-full"
              >
                <span
                  className="flex size-12 shrink-0 items-center justify-center rounded-full bg-capa font-semibold text-sobre-capa"
                  aria-hidden="true"
                >
                  {profissional.nome.trim().charAt(0).toUpperCase()}
                </span>
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="font-semibold break-words">
                    {profissional.nome}
                    {profissional.id === profissionalLogado() && <span className="font-normal text-texto-suave"> (você)</span>}
                  </span>
                  <span className="text-texto-suave">{nomeDoPapel(profissional.papel)}</span>
                  <span className="flex items-center gap-1.5 text-texto-suave">
                    <Icone className="size-4 shrink-0" aria-hidden="true" />
                    {textoDaSituacao(profissional)}
                  </span>
                  {regras && (
                    <span className="flex items-center gap-1.5 text-texto-suave">
                      <HandCoins className="size-4 shrink-0" aria-hidden="true" />
                      {textoDaComissao(profissional.id)}
                    </span>
                  )}
                </span>
                <ChevronRight className="size-5 shrink-0 text-texto-suave" aria-hidden="true" />
              </Link>
            </li>
          )
        })}
      </ul>
      <Botao para="/salao/configuracoes/equipe/novo" larguraTotal>
        <UserRoundPlus className="size-5" aria-hidden="true" />
        Novo profissional
      </Botao>
      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default Equipe
