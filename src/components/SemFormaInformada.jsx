import { useState } from 'react'
import { Wallet } from 'lucide-react'
import Botao from './Botao.jsx'
import InformarForma from './InformarForma.jsx'
import PainelInferior from './PainelInferior.jsx'
import { formatarDataCurta, formatarPreco } from '../utils/formatos.js'
import { textoDaFormaSalva } from '../utils/formaRecebida.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'

function SemFormaInformada({ aberto, lista, mostrarProfissional, aoFechar, aoMudar }) {
  const [informando, setInformando] = useState(null)
  const [salva, setSalva] = useState('')

  function fechar() {
    setInformando(null)
    setSalva('')
    aoFechar()
  }

  function pronto({ forma }) {
    setInformando(null)
    setSalva(textoDaFormaSalva(forma))
    aoMudar()
  }

  return (
    <PainelInferior
      aberto={aberto}
      titulo={informando ? 'Como o cliente pagou?' : 'Sem forma informada'}
      subtitulo={informando ? '' : 'Atendimentos concluídos do período sem a forma recebida.'}
      aoFechar={fechar}
    >
      {informando ? (
        <InformarForma key={informando.id} agendamento={informando} aoVoltar={() => setInformando(null)} aoPronto={pronto} />
      ) : (
        <>
          <p role="status" className={salva ? 'font-semibold text-principal' : 'sr-only'}>
            {salva}
          </p>
          {lista.length === 0 ? (
            <p>Todos os atendimentos concluídos do período têm a forma recebida.</p>
          ) : (
            <ul className="flex flex-col gap-3">
              {lista.map((agendamento) => {
                const partes = partesEmSaoPaulo(agendamento.inicio)
                return (
                  <li key={agendamento.id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
                    <p>
                      <span className="block font-semibold">
                        {formatarDataCurta(partes.data)} · {partes.hora}
                      </span>
                      <span className="block break-words">{agendamento.cliente.nome}</span>
                      <span className="block text-texto-suave">
                        {formatarPreco(agendamento.valor_total || 0)}
                        {agendamento.concluido_sozinho_em ? ' · concluído automaticamente' : ''}
                        {mostrarProfissional && agendamento.profissional ? ' · com ' + agendamento.profissional.nome.split(' ')[0] : ''}
                      </span>
                    </p>
                    <Botao
                      variante="secundario"
                      larguraTotal
                      aoClicar={() => {
                        setSalva('')
                        setInformando(agendamento)
                      }}
                    >
                      <Wallet className="size-5" aria-hidden="true" />
                      Informar forma
                    </Botao>
                  </li>
                )
              })}
            </ul>
          )}
        </>
      )}
    </PainelInferior>
  )
}

export default SemFormaInformada
