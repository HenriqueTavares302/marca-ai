import { useState } from 'react'
import { BellOff, Check, MessageCircle } from 'lucide-react'
import Botao from './Botao.jsx'
import Dialogo from './Dialogo.jsx'
import MensagemErro from './MensagemErro.jsx'
import PainelInferior from './PainelInferior.jsx'
import { marcarRetornoAvisado, mudarLembreteDeRetorno } from '../data/consultas.js'
import { linkDaVitrine } from '../lib/salao.js'
import { apenasDigitosDoCelular, formatarCelular } from '../utils/cliente.js'
import { linkDoWhatsapp } from '../utils/formatos.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'
import { mensagemDeRetorno } from '../utils/mensagens.js'
import { textoDoAtraso } from '../utils/retorno.js'

export function BotaoDoRetorno({ retorno, nomeDoSalao, aoAvisar }) {
  const telefone = apenasDigitosDoCelular(retorno.telefone || '')
  const avisado = Boolean(retorno.avisado_em)
  return (
    <a
      href={linkDoWhatsapp('55' + telefone, mensagemDeRetorno(retorno, nomeDoSalao, linkDaVitrine()))}
      target="_blank"
      rel="noopener noreferrer"
      onClick={aoAvisar}
      className={`flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal px-4 font-semibold ${
        avisado ? 'bg-superficie text-principal' : 'bg-principal text-sobre-principal'
      }`}
    >
      <MessageCircle className="size-5 shrink-0" aria-hidden="true" />
      {avisado ? 'Lembrar de novo' : 'Lembrar pelo WhatsApp'}
      <span className="sr-only"> {retorno.nome} (abre em outra janela)</span>
    </a>
  )
}

function diaEMesCurto(data) {
  const [, mes, dia] = data.split('-')
  return dia + '/' + mes
}

export function ChipDeAvisado({ avisadoEm }) {
  return (
    <span className="inline-flex shrink-0 items-center gap-1 rounded-full border-2 border-principal px-2 py-0.5 text-base font-semibold text-principal">
      <Check className="size-4" aria-hidden="true" />
      Avisado {diaEMesCurto(partesEmSaoPaulo(avisadoEm).data)}
    </span>
  )
}

function HoraDeVoltar({ aberto, retornos, nomeDoSalao, mostrarProfissional, aoFechar, aoMudar }) {
  const [parando, setParando] = useState(null)
  const [ocupado, setOcupado] = useState(false)
  const [erro, setErro] = useState('')

  async function avisar(retorno) {
    await marcarRetornoAvisado(retorno.agendamento_id)
    aoMudar()
  }

  async function pararDeLembrar() {
    setOcupado(true)
    const resultado = await mudarLembreteDeRetorno(parando.cliente_id, false)
    setOcupado(false)
    setParando(null)
    setErro(resultado.erro ? 'Não conseguimos salvar. Tente de novo.' : '')
    aoMudar()
  }

  const avisados = retornos.filter((retorno) => retorno.avisado_em).length

  return (
    <PainelInferior aberto={aberto} titulo="Hora de voltar" subtitulo="Clientes que passaram do prazo de retorno" aoFechar={aoFechar}>
      {erro && <MensagemErro texto={erro} />}
      {retornos.length === 0 ? (
        <p>Nenhum cliente passou do prazo de retorno.</p>
      ) : (
        <>
          <p className="text-texto-suave" role="status">
            {avisados} de {retornos.length} {retornos.length === 1 ? 'cliente avisado' : 'clientes avisados'}
          </p>
          <ul className="flex max-h-[55vh] flex-col gap-2 overflow-y-auto">
            {retornos.map((retorno) => (
              <li key={retorno.agendamento_id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
                <div className="flex items-start justify-between gap-2">
                  <p>
                    <span className="block font-semibold">{retorno.nome}</span>
                    <span className="block">{retorno.servicos}</span>
                    <span className="block text-texto-suave">
                      {textoDoAtraso(retorno)}
                      {mostrarProfissional && retorno.profissional ? ' · com ' + retorno.profissional.split(' ')[0] : ''}
                    </span>
                    <span className="block text-texto-suave">{formatarCelular(apenasDigitosDoCelular(retorno.telefone))}</span>
                  </p>
                  {retorno.avisado_em && <ChipDeAvisado avisadoEm={retorno.avisado_em} />}
                </div>
                <BotaoDoRetorno retorno={retorno} nomeDoSalao={nomeDoSalao} aoAvisar={() => avisar(retorno)} />
                <button
                  type="button"
                  onClick={() => setParando(retorno)}
                  className="flex min-h-12 items-center justify-center gap-2 rounded-xl px-4 font-semibold text-texto-suave"
                >
                  <BellOff className="size-5 shrink-0" aria-hidden="true" />
                  Não lembrar mais
                  <span className="sr-only"> de {retorno.nome}</span>
                </button>
              </li>
            ))}
          </ul>
        </>
      )}

      <Dialogo
        aberto={Boolean(parando)}
        titulo={parando ? 'Não lembrar mais de ' + parando.nome.split(' ')[0] + '?' : ''}
        aoFechar={() => setParando(null)}
      >
        {parando && (
          <>
            <p>
              {parando.nome} sai de Hora de voltar e não aparece mais quando passar o prazo. Use quando o cliente pedir para não
              receber.
            </p>
            <p className="text-texto-suave">Dá para voltar a lembrar na ficha do cliente.</p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setParando(null)}>
                Voltar
              </Botao>
              <Botao larguraTotal carregando={ocupado} aoClicar={pararDeLembrar}>
                {!ocupado && <BellOff className="size-5" aria-hidden="true" />}
                Não lembrar mais
              </Botao>
            </div>
          </>
        )}
      </Dialogo>
    </PainelInferior>
  )
}

export default HoraDeVoltar
