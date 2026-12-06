import { CircleAlert, CircleCheck, CircleMinus } from 'lucide-react'
import OpcaoDeEscolha from './OpcaoDeEscolha.jsx'
import { ehForaDoHorario, podeMarcar, textoDaSituacao } from '../utils/repeticao.js'

function PreviaDasDatas({ nome, linhas, marcarFora, aoMudarMarcarFora, textoDoPulado = 'fica de fora' }) {
  const temForaDoHorario = linhas.some((linha) => !linha.fixa && ehForaDoHorario(linha.situacao))

  return (
    <div className="flex flex-col gap-3">
      <ul
        aria-label="Datas"
        className="flex max-h-72 flex-col divide-y divide-borda overflow-y-auto rounded-2xl border-2 border-borda px-3"
      >
        {linhas.map((linha) => {
          const marca = linha.fixa || podeMarcar(linha.situacao, marcarFora)
          const Icone = marca ? CircleCheck : ehForaDoHorario(linha.situacao) ? CircleMinus : CircleAlert
          const cor = marca ? 'text-principal' : ehForaDoHorario(linha.situacao) ? 'text-texto-suave' : 'text-perigo'
          return (
            <li key={linha.chave} className="flex items-start gap-2 py-2">
              <Icone className={`mt-0.5 size-5 shrink-0 ${cor}`} aria-hidden="true" />
              <span className="flex min-w-0 flex-col">
                <span className="font-semibold break-words">{linha.texto}</span>
                {linha.detalhe && <span className="text-texto-suave break-words">{linha.detalhe}</span>}
                <span className="text-texto-suave">
                  {linha.fixa
                    ? linha.fixa
                    : linha.situacao === 'livre'
                      ? 'Livre'
                      : textoDaSituacao(linha.situacao) + ' · ' + (marca ? 'marca mesmo assim' : textoDoPulado)}
                </span>
              </span>
            </li>
          )
        })}
      </ul>
      {temForaDoHorario && (
        <OpcaoDeEscolha
          tipo="checkbox"
          nome={nome + '-marcar-fora'}
          valor="sim"
          marcado={marcarFora}
          aoMarcar={() => aoMudarMarcarFora(!marcarFora)}
          titulo="Marcar mesmo assim nas folgas e fora do expediente"
          explicacao="Horário ocupado e bloqueio sempre ficam de fora."
        />
      )}
    </div>
  )
}

export default PreviaDasDatas
