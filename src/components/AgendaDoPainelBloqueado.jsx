import { useEffect, useState } from 'react'
import { CalendarDays } from 'lucide-react'
import Botao from './Botao.jsx'
import Esqueleto from './Esqueleto.jsx'
import { buscarAgendaDoPainelBloqueado } from '../data/consultas.js'
import { agendaDoBloqueio } from '../utils/assinatura.js'
import { hojeEmSaoPaulo } from '../utils/fuso.js'

function AgendaDoPainelBloqueado({ dono }) {
  const [lista, setLista] = useState(null)
  const [erro, setErro] = useState(false)
  const [tentativa, setTentativa] = useState(0)

  useEffect(() => {
    let ativo = true
    async function carregar() {
      const resposta = await buscarAgendaDoPainelBloqueado()
      if (!ativo) return
      setLista(resposta)
      setErro(!resposta)
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [tentativa])

  const dias = lista ? agendaDoBloqueio(lista, hojeEmSaoPaulo()) : []

  return (
    <section aria-labelledby="titulo-dos-proximos" className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
      <h3 id="titulo-dos-proximos" className="flex items-center gap-2 text-xl font-semibold">
        <CalendarDays className="size-5 shrink-0 text-destaque" aria-hidden="true" />
        {dono ? 'Próximos horários marcados' : 'Seus próximos horários'}
      </h3>
      <p className="text-texto-suave">Dos próximos 30 dias. Só para consultar: nada pode ser mudado por aqui.</p>

      {!lista && !erro && (
        <div className="flex flex-col gap-2" role="status" aria-label="Carregando os horários">
          <Esqueleto classes="h-16 w-full" />
          <Esqueleto classes="h-16 w-full" />
        </div>
      )}

      {erro && (
        <div className="flex flex-col gap-2">
          <p role="alert">Não foi possível carregar os horários.</p>
          <Botao
            variante="secundario"
            larguraTotal
            aoClicar={() => {
              setErro(false)
              setTentativa(tentativa + 1)
            }}
          >
            Tentar de novo
          </Botao>
        </div>
      )}

      {lista && dias.length === 0 && <p>Nenhum horário marcado nos próximos 30 dias.</p>}

      {dias.map((dia) => (
        <div key={dia.data} className="flex flex-col gap-2">
          <h4 className="font-semibold">{dia.titulo}</h4>
          <ul className="flex flex-col gap-2">
            {dia.horarios.map((horario) => (
              <li key={horario.chave} className="flex gap-3 rounded-xl border border-borda p-3">
                <div className="flex w-20 shrink-0 flex-col whitespace-nowrap">
                  <span className="text-lg font-semibold">{horario.hora}</span>
                  {horario.ate && <span className="text-texto-suave">até {horario.ate}</span>}
                </div>
                <div className="flex min-w-0 flex-col">
                  <span className="font-semibold break-words">{horario.cliente}</span>
                  <span className="break-words">{horario.servicos}</span>
                  {horario.profissional && <span className="text-texto-suave break-words">com {horario.profissional}</span>}
                </div>
              </li>
            ))}
          </ul>
        </div>
      ))}
    </section>
  )
}

export default AgendaDoPainelBloqueado
