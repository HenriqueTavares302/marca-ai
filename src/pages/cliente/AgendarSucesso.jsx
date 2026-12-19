import { useEffect, useState } from 'react'
import { Navigate } from 'react-router-dom'
import { CalendarCheck, Check, LogIn, MessageCircle, UserCheck } from 'lucide-react'
import AcoesDoAgendamento from '../../components/AcoesDoAgendamento.jsx'
import BlocoDoPix from '../../components/BlocoDoPix.jsx'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import ConviteParaInstalar from '../../components/ConviteParaInstalar.jsx'
import LembreteDoHorario from '../../components/LembreteDoHorario.jsx'
import { buscarSalao } from '../../data/consultas.js'
import { contaAberta } from '../../data/supabase/contaDoCliente.js'
import { carregarUltimoAgendamento } from '../../utils/agendamento.js'
import { conviteDepoisDeAgendar } from '../../utils/horarioQueFalta.js'
import { profissionalLogado } from '../../utils/sessao.js'
import { textoDoMarcadoEm } from '../../utils/marcadoEm.js'
import { formatarDataLonga, linkDoWhatsapp } from '../../utils/formatos.js'
import { partesEmSaoPaulo } from '../../utils/fuso.js'
import { mensagemDeQuemAgendou } from '../../utils/mensagens.js'
import { detalheDoPix, textoDoPixAConfirmar, txidDoAgendamento } from '../../utils/pix.js'
import { caminho } from '../../lib/salao.js'

function AgendarSucesso() {
  const [ultimo] = useState(carregarUltimoAgendamento)
  const [salao, setSalao] = useState(null)
  const [semConta, setSemConta] = useState(false)

  useEffect(() => {
    async function carregar() {
      try {
        setSalao(await buscarSalao())
      } catch {
        setSalao(null)
      }
    }
    carregar()
  }, [])

  useEffect(() => {
    if (profissionalLogado() !== null) return
    let valido = true
    contaAberta().then((conta) => {
      if (valido) setSemConta(!conta)
    })
    return () => {
      valido = false
    }
  }, [])

  if (!ultimo) {
    return <Navigate to={caminho('/')} replace />
  }

  const inicio = partesEmSaoPaulo(ultimo.inicio)
  const fim = partesEmSaoPaulo(ultimo.fim)
  const marcadoEm = textoDoMarcadoEm(ultimo.criadoEm)
  const evento = salao && {
    id: ultimo.id,
    titulo: ultimo.servicos.join(' + ') + ' · ' + salao.nome,
    descricao: 'Com ' + ultimo.profissional + '. Valor: ' + ultimo.valor + '.',
    local: salao.endereco,
    inicio: ultimo.inicio,
    fim: ultimo.fim,
  }

  return (
    <>
      <section className="flex flex-col items-center gap-3 pt-4 text-center" role="status">
        <span className="flex size-20 items-center justify-center rounded-full bg-principal text-sobre-principal ring-4 ring-destaque ring-offset-4 ring-offset-fundo">
          <Check className="size-10" strokeWidth={3} aria-hidden="true" />
        </span>
        <h2 className="text-3xl font-semibold">{ultimo.remarcado ? 'Horário remarcado!' : 'Horário agendado!'}</h2>
        <p className="text-texto-suave">Te esperamos no salão.</p>
      </section>

      {ultimo.formaPagamento === 'pix' && ultimo.pix && typeof ultimo.valorPix === 'number' && (
        <BlocoDoPix
          pix={ultimo.pix}
          valor={ultimo.valorPix}
          detalhe={detalheDoPix(ultimo.valorPix, ultimo.valorTotal)}
          txid={txidDoAgendamento(ultimo.id)}
          rodape={textoDoPixAConfirmar + ' Você também encontra este Pix em Horários.'}
        />
      )}

      <Card>
        <p className="font-semibold">{ultimo.servicos.join(' + ')}</p>
        <p>Com {ultimo.profissional}</p>
        <p className="flex items-start gap-2">
          <CalendarCheck className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          <span>
            <span className="block font-semibold">{formatarDataLonga(inicio.data)}</span>
            <span className="block">
              {inicio.hora} às {fim.hora}
            </span>
            {marcadoEm && <span className="mt-1 block text-texto-suave">{marcadoEm}</span>}
          </span>
        </p>
        <p className="text-texto-suave">
          {ultimo.servicos.length > 1 ? 'Total: ' : ''}
          {ultimo.valor} · {ultimo.formaPagamento === 'pix' ? 'Pix pelo app' : 'pagamento no salão'}
        </p>
        {evento && (
          <AcoesDoAgendamento
            evento={evento}
            nomeDoArquivo={'agendamento-' + inicio.data + '.ics'}
            salao={salao}
            mostrarWhatsapp={false}
          />
        )}
        <LembreteDoHorario agendamentoId={ultimo.id} />
        {ultimo.naConta === true && (
          <p className="flex items-start gap-2">
            <UserCheck className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
            Este agendamento também ficou guardado na sua conta.
          </p>
        )}
      </Card>

      {semConta && ultimo.naConta !== true && (
        <Card>
          <p>{conviteDepoisDeAgendar}</p>
          <Botao para={caminho('/entrar')} variante="secundario" larguraTotal>
            <LogIn className="size-5" aria-hidden="true" />
            Entrar com e-mail
          </Botao>
        </Card>
      )}

      {salao && salao.whatsapp && (
        <Botao
          variante="secundario"
          larguraTotal
          linkExterno={linkDoWhatsapp(
            salao.whatsapp,
            mensagemDeQuemAgendou({
              servicos: ultimo.servicos,
              profissional: ultimo.profissional,
              inicio: ultimo.inicio,
              nomeDoCliente: typeof ultimo.nomeDoCliente === 'string' ? ultimo.nomeDoCliente : '',
              remarcado: ultimo.remarcado,
            }),
          )}
        >
          <MessageCircle className="size-5" aria-hidden="true" />
          Avisar o salão pelo WhatsApp
        </Botao>
      )}

      <ConviteParaInstalar semConta={semConta && ultimo.naConta !== true} onde="sucesso" />

      <section className="flex flex-col gap-3">
        <Botao para={caminho('/meus-agendamentos')} larguraTotal grande>
          Ver meus agendamentos
        </Botao>
        <Botao para={caminho('/')} variante="secundario" larguraTotal>
          Voltar ao início
        </Botao>
      </section>
    </>
  )
}

export default AgendarSucesso
