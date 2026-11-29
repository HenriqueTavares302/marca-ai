import { useState } from 'react'
import { Bell, BellOff, History } from 'lucide-react'
import Botao from './Botao.jsx'
import Dialogo from './Dialogo.jsx'
import MensagemErro from './MensagemErro.jsx'
import { BotaoDoRetorno, ChipDeAvisado } from './HoraDeVoltar.jsx'
import { marcarRetornoAvisado, mudarLembreteDeRetorno } from '../data/consultas.js'
import { formatarDataCurta } from '../utils/formatos.js'
import { textoDeDias } from '../utils/retorno.js'

function situacaoDoRetorno(dados) {
  if (dados.sem_retorno) return 'parado'
  if (!dados.retorno) return null
  if (dados.tem_horario_marcado) return 'marcado'
  if (dados.retorno.dias < dados.retorno.prazo) return 'antes'
  if (dados.retorno.dias <= dados.retorno.prazo + 60) return 'agora'
  return 'passou'
}

function RetornoDoCliente({ cliente, dados, nomeDoSalao, aoMudar }) {
  const [parando, setParando] = useState(false)
  const [ocupado, setOcupado] = useState(false)
  const [erro, setErro] = useState('')

  const situacao = dados && cliente.telefone ? situacaoDoRetorno(dados) : null
  if (!situacao) return null

  const retorno = dados.retorno ? { ...dados.retorno, nome: cliente.nome, telefone: cliente.telefone } : null
  const primeiroNome = cliente.nome.split(' ')[0]

  async function mudar(ligado) {
    setOcupado(true)
    const resultado = await mudarLembreteDeRetorno(cliente.id, ligado)
    setOcupado(false)
    setParando(false)
    setErro(resultado.erro ? 'Não conseguimos salvar. Tente de novo.' : '')
    aoMudar()
  }

  async function avisar() {
    await marcarRetornoAvisado(retorno.agendamento_id)
    aoMudar()
  }

  return (
    <section className="flex flex-col gap-2 rounded-2xl border-2 border-borda bg-superficie p-3">
      <div className="flex items-center justify-between gap-2">
        <h2 className="flex items-center gap-2 text-xl font-semibold">
          <History className="size-5 shrink-0 text-principal" aria-hidden="true" />
          Retorno
        </h2>
        {situacao === 'agora' && retorno.avisado_em && <ChipDeAvisado avisadoEm={retorno.avisado_em} />}
      </div>

      {situacao === 'parado' && (
        <>
          <p>{primeiroNome} pediu para não receber lembrete de retorno.</p>
          <Botao variante="secundario" larguraTotal carregando={ocupado} aoClicar={() => mudar(true)}>
            {!ocupado && <Bell className="size-5" aria-hidden="true" />}
            Voltar a lembrar
          </Botao>
        </>
      )}

      {situacao === 'marcado' && <p>Já tem horário marcado. O retorno volta a contar depois dele.</p>}

      {situacao === 'antes' && (
        <p>
          Hora de voltar a partir de <strong>{formatarDataCurta(retorno.vence_em)}</strong> ({retorno.servicos}, a cada{' '}
          {textoDeDias(retorno.prazo)}).
        </p>
      )}

      {situacao === 'agora' && (
        <>
          <p>
            <strong>Hora de voltar:</strong> faz {textoDeDias(retorno.dias)} do último atendimento ({retorno.servicos}, prazo de{' '}
            {retorno.prazo}).
          </p>
          <BotaoDoRetorno retorno={retorno} nomeDoSalao={nomeDoSalao} aoAvisar={avisar} />
        </>
      )}

      {situacao === 'passou' && (
        <p className="text-texto-suave">
          O prazo venceu em {formatarDataCurta(retorno.vence_em)}, há mais de 60 dias. {primeiroNome} saiu de Hora de voltar.
        </p>
      )}

      {erro && <MensagemErro texto={erro} />}

      {situacao !== 'parado' && (
        <button
          type="button"
          onClick={() => setParando(true)}
          className="flex min-h-12 items-center justify-center gap-2 rounded-xl px-4 font-semibold text-texto-suave"
        >
          <BellOff className="size-5 shrink-0" aria-hidden="true" />
          Não lembrar mais
        </button>
      )}

      <Dialogo aberto={parando} titulo={'Não lembrar mais de ' + primeiroNome + '?'} aoFechar={() => setParando(false)}>
        <p>
          {cliente.nome} sai de Hora de voltar e não aparece mais quando passar o prazo. Use quando o cliente pedir para não
          receber.
        </p>
        <p className="text-texto-suave">Dá para voltar a lembrar aqui na ficha.</p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setParando(false)}>
            Voltar
          </Botao>
          <Botao larguraTotal carregando={ocupado} aoClicar={() => mudar(false)}>
            {!ocupado && <BellOff className="size-5" aria-hidden="true" />}
            Não lembrar mais
          </Botao>
        </div>
      </Dialogo>
    </section>
  )
}

export default RetornoDoCliente
