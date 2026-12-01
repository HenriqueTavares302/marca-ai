import { Check, MessageCircle, Sparkles } from 'lucide-react'
import PainelInferior from './PainelInferior.jsx'
import { marcarAvisadoNaEspera } from '../data/consultas.js'
import { linkDaVitrine } from '../lib/salao.js'
import { apenasDigitosDoCelular, formatarCelular } from '../utils/cliente.js'
import { formatarDataCurta, formatarDataLonga, linkDoWhatsapp } from '../utils/formatos.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'
import { textoDoPeriodo } from '../utils/listaDeEspera.js'
import { mensagemDeVagaNaEspera } from '../utils/mensagens.js'

function ListaDeEsperaDoDia({ aberto, data, esperas, nomeDoSalao, aoFechar, aoMarcar }) {
  async function marcar(espera) {
    await marcarAvisadoNaEspera(espera.id)
    aoMarcar()
  }

  const avisados = esperas.filter((espera) => espera.avisado_whatsapp_em).length

  return (
    <PainelInferior aberto={aberto} titulo="Lista de espera" subtitulo={data ? formatarDataLonga(data) : ''} aoFechar={aoFechar}>
      {esperas.length === 0 ? (
        <p>Ninguém na lista de espera deste dia.</p>
      ) : (
        <>
          <p className="text-texto-suave" role="status">
            {avisados} de {esperas.length} {esperas.length === 1 ? 'pessoa avisada' : 'pessoas avisadas'}. Quem agendar primeiro fica com o
            horário.
          </p>
          <ul className="flex max-h-[55vh] flex-col gap-2 overflow-y-auto">
            {esperas.map((espera, posicao) => {
              const telefone = apenasDigitosDoCelular(espera.telefone)
              const desde = partesEmSaoPaulo(espera.criado_em)
              const avisado = espera.avisado_whatsapp_em ? partesEmSaoPaulo(espera.avisado_whatsapp_em) : null
              return (
                <li key={espera.id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
                  <div className="flex items-start justify-between gap-2">
                    <p>
                      <span className="block font-semibold">
                        {posicao + 1}. {espera.nome}
                      </span>
                      <span className="block">
                        {textoDoPeriodo(espera.periodo)} · {espera.servicos}
                      </span>
                      <span className="block text-texto-suave">
                        {espera.profissional ? 'Com ' + espera.profissional : 'Sem preferência'} ·{' '}
                        {formatarCelular(telefone)}
                      </span>
                      <span className="block text-texto-suave">
                        Na lista desde {formatarDataCurta(desde.data)}, {desde.hora}
                      </span>
                    </p>
                    {avisado && (
                      <span className="inline-flex shrink-0 items-center gap-1 rounded-full border-2 border-principal px-2 py-0.5 text-base font-semibold text-principal">
                        <Check className="size-4" aria-hidden="true" />
                        Avisado
                      </span>
                    )}
                  </div>
                  {espera.tem_vaga && (
                    <p className="flex items-center gap-2 font-semibold text-principal">
                      <Sparkles className="size-5 shrink-0" aria-hidden="true" />
                      Tem horário livre para este pedido agora
                    </p>
                  )}
                  <a
                    href={linkDoWhatsapp('55' + telefone, mensagemDeVagaNaEspera(espera, nomeDoSalao, linkDaVitrine()))}
                    target="_blank"
                    rel="noopener noreferrer"
                    onClick={() => marcar(espera)}
                    className={`flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal px-4 font-semibold ${
                      avisado ? 'bg-superficie text-principal' : 'bg-principal text-sobre-principal'
                    }`}
                  >
                    <MessageCircle className="size-5 shrink-0" aria-hidden="true" />
                    {avisado ? 'Avisar de novo' : 'Avisar pelo WhatsApp'}
                    <span className="sr-only"> {espera.nome} (abre em outra janela)</span>
                  </a>
                </li>
              )
            })}
          </ul>
        </>
      )}
    </PainelInferior>
  )
}

export default ListaDeEsperaDoDia
