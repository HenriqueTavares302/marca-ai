import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { ChevronRight, Circle, CircleCheck } from 'lucide-react'
import { buscarPrimeirosPassos } from '../data/consultas.js'
import { situacaoDosPrimeirosPassos } from '../utils/dadosDoSalao.js'

const textos = {
  dados: { titulo: 'Dados do salão', explicacao: 'WhatsApp, endereço e regras do agendamento.', caminho: '/salao/configuracoes/salao' },
  servicos: { titulo: 'Serviços', explicacao: 'O que o salão faz, com preço e duração.', caminho: '/salao/servicos' },
  horarios: { titulo: 'Horários de trabalho', explicacao: 'Dias e horas em que o salão atende.', caminho: '/salao/configuracoes/horarios' },
  equipe: { titulo: 'Equipe', explicacao: 'Convide quem trabalha com você.', caminho: '/salao/configuracoes/equipe' },
}

function PrimeirosPassos() {
  const [situacao, setSituacao] = useState(null)

  useEffect(() => {
    let ativo = true
    buscarPrimeirosPassos()
      .then((resposta) => {
        if (ativo) setSituacao(situacaoDosPrimeirosPassos(resposta))
      })
      .catch(() => {})
    return () => {
      ativo = false
    }
  }, [])

  if (!situacao || situacao.terminou) return null

  return (
    <section aria-labelledby="primeiros-passos" className="flex flex-col gap-3 rounded-2xl border-2 border-principal bg-superficie p-4">
      <div className="flex flex-col gap-1">
        <h2 id="primeiros-passos" className="text-xl font-semibold">
          Primeiros passos
        </h2>
        <p className="text-texto-suave">
          {situacao.feitos} de {situacao.total} feitos. Depois deles, o salão já recebe agendamentos pelo link.
        </p>
      </div>
      <ol className="flex flex-col gap-2">
        {situacao.passos.map((passo) => {
          const texto = textos[passo.chave]
          const Icone = passo.feito ? CircleCheck : Circle
          return (
            <li key={passo.chave}>
              <Link
                to={texto.caminho}
                className="flex min-h-16 items-center gap-3 rounded-xl border-2 border-borda bg-fundo p-3"
              >
                <Icone className={`size-6 shrink-0 ${passo.feito ? 'text-principal' : 'text-texto-suave'}`} aria-hidden="true" />
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="font-semibold">
                    {texto.titulo}
                    {passo.opcional && <span className="font-normal text-texto-suave"> (opcional)</span>}
                  </span>
                  <span className="text-texto-suave">{passo.feito ? 'Feito' : texto.explicacao}</span>
                </span>
                <ChevronRight className="size-5 shrink-0 text-texto-suave" aria-hidden="true" />
              </Link>
            </li>
          )
        })}
      </ol>
      <p className="text-texto-suave">
        Pronto? Divulgue o link para os clientes em{' '}
        <Link to="/salao/configuracoes/divulgar" className="inline-flex min-h-12 items-center font-semibold text-principal underline underline-offset-4">
          Ajustes → Divulgar o salão
        </Link>
        .
      </p>
    </section>
  )
}

export default PrimeirosPassos
