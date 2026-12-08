import { useState } from 'react'
import { CircleCheck, UserX } from 'lucide-react'
import Botao from './Botao.jsx'
import MensagemErro from './MensagemErro.jsx'
import PainelInferior from './PainelInferior.jsx'
import { ValorCobrado } from './PainelDoAtendimento.jsx'
import { atualizarStatusAgendamento, buscarAgendamentoDoSalao } from '../data/consultas.js'
import { formatarDataCurta, formatarPreco } from '../utils/formatos.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'

function textoDosParaConcluir(quantidade) {
  return quantidade === 1 ? '1 atendimento para concluir' : quantidade + ' atendimentos para concluir'
}

export function BotaoParaConcluir({ quantidade, aoAbrir }) {
  if (quantidade <= 0) return null
  return (
    <button
      type="button"
      onClick={aoAbrir}
      aria-haspopup="dialog"
      className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-4 font-semibold text-principal"
    >
      <CircleCheck className="size-5" aria-hidden="true" />
      {textoDosParaConcluir(quantidade)}
    </button>
  )
}

function primeiroNome(nome) {
  return nome.split(' ')[0]
}

function quando(inicio) {
  const partes = partesEmSaoPaulo(inicio)
  return formatarDataCurta(partes.data) + ' · ' + partes.hora
}

function ParaConcluir({ aberto, pendentes, mostrarProfissional, aoFechar, aoMudar }) {
  const [concluindo, setConcluindo] = useState(null)
  const [ocupado, setOcupado] = useState(null)
  const [erro, setErro] = useState('')
  const [feito, setFeito] = useState('')

  function fechar() {
    setConcluindo(null)
    setErro('')
    setFeito('')
    aoFechar()
  }

  async function abrirConclusao(item) {
    setOcupado(item.id)
    setErro('')
    setFeito('')
    try {
      const agendamento = await buscarAgendamentoDoSalao(item.id)
      if (!agendamento || agendamento.status !== 'agendado') {
        setErro('Este atendimento já mudou. A lista foi atualizada.')
        aoMudar()
        return
      }
      setConcluindo(agendamento)
    } catch {
      setErro('Não conseguimos abrir este atendimento. Tente de novo.')
    } finally {
      setOcupado(null)
    }
  }

  async function mudar(id, nome, status, recebimento) {
    setOcupado(id)
    setErro('')
    setFeito('')
    const resultado = await atualizarStatusAgendamento(id, status, recebimento)
    setOcupado(null)
    if (resultado.erro) {
      setErro('Não conseguimos mudar o status. Tente de novo.')
      return
    }
    setConcluindo(null)
    setFeito(nome + ': ' + (status === 'faltou' ? 'marcado como falta.' : 'concluído, ' + formatarPreco(recebimento.valor) + ' recebido.'))
    aoMudar()
  }

  return (
    <PainelInferior aberto={aberto} titulo={concluindo ? 'Concluir: ' + concluindo.cliente.nome : 'Para concluir'} aoFechar={fechar}>
      {concluindo ? (
        <div className="flex flex-col gap-4">
          <ValorCobrado
            agendamento={concluindo}
            salvando={ocupado === concluindo.id}
            aoConfirmar={(recebimento) => mudar(concluindo.id, concluindo.cliente.nome, 'concluido', recebimento)}
            aoVoltar={() => setConcluindo(null)}
          />
          {erro && <MensagemErro texto={erro} />}
        </div>
      ) : (
        <div className="flex flex-col gap-3">
          <p className="text-texto-suave">Atendimentos dos últimos 30 dias que já terminaram e ninguém concluiu nem marcou falta.</p>
          <p className="font-semibold text-principal" role="status">
            {feito}
          </p>
          {erro && <MensagemErro texto={erro} />}
          {pendentes.lista.length === 0 ? (
            <p>Nenhum atendimento para concluir.</p>
          ) : (
            <ul className="flex flex-col gap-3">
              {pendentes.lista.map((item) => (
                <li key={item.id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda bg-superficie p-3">
                  <p className="font-semibold">{quando(item.inicio)}</p>
                  <p className="text-[1.25rem] leading-tight font-semibold">{item.cliente}</p>
                  <p className="text-texto-suave">
                    {item.servicos || 'Sem serviço'}
                    {mostrarProfissional && item.profissional ? ' · com ' + primeiroNome(item.profissional) : ''}
                  </p>
                  <p>{item.valor === null ? 'Sem valor: digite ao concluir' : formatarPreco(item.valor)}</p>
                  <div className="grid grid-cols-2 gap-2">
                    <Botao carregando={ocupado === item.id} aoClicar={() => abrirConclusao(item)}>
                      {ocupado !== item.id && <CircleCheck className="size-5" aria-hidden="true" />}
                      Concluir
                      <span className="sr-only">: {item.cliente}</span>
                    </Botao>
                    <Botao variante="secundario" carregando={ocupado === item.id} aoClicar={() => mudar(item.id, item.cliente, 'faltou')}>
                      {ocupado !== item.id && <UserX className="size-5" aria-hidden="true" />}
                      Faltou
                      <span className="sr-only">: {item.cliente}</span>
                    </Botao>
                  </div>
                </li>
              ))}
            </ul>
          )}
          {pendentes.total > pendentes.lista.length && (
            <p className="text-texto-suave">
              Mostrando os {pendentes.lista.length} mais recentes de {pendentes.total}.
            </p>
          )}
        </div>
      )}
    </PainelInferior>
  )
}

export default ParaConcluir
