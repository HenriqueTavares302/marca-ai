import { Cake, MessageCircle } from 'lucide-react'
import PainelInferior from './PainelInferior.jsx'
import { linkDaVitrine } from '../lib/salao.js'
import { textoDeQuando } from '../utils/aniversario.js'
import { apenasDigitosDoCelular, formatarCelular } from '../utils/cliente.js'
import { linkDoWhatsapp } from '../utils/formatos.js'
import { mensagemDeAniversario } from '../utils/mensagens.js'

function Aniversariantes({ aberto, lista, nomeDoSalao, aoFechar }) {
  return (
    <PainelInferior aberto={aberto} titulo="Aniversariantes" subtitulo="Hoje e nos próximos 7 dias" aoFechar={aoFechar}>
      {lista.length === 0 ? (
        <p>Ninguém faz aniversário nos próximos 7 dias.</p>
      ) : (
        <ul className="flex max-h-[55vh] flex-col gap-2 overflow-y-auto">
          {lista.map((pessoa) => {
            const telefone = apenasDigitosDoCelular(pessoa.telefone || '')
            const hoje = pessoa.faltam === 0
            return (
              <li key={pessoa.id} className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
                <p className="flex items-start gap-2">
                  <Cake className={`mt-0.5 size-5 shrink-0 ${hoje ? 'text-principal' : 'text-texto-suave'}`} aria-hidden="true" />
                  <span className="min-w-0">
                    <span className="block font-semibold break-words">{pessoa.nome}</span>
                    <span className={`block ${hoje ? 'font-semibold text-principal' : 'text-texto-suave'}`}>
                      {textoDeQuando(pessoa.faltam, pessoa.data)}
                    </span>
                    <span className="block text-texto-suave">{telefone ? formatarCelular(telefone) : 'Sem celular cadastrado'}</span>
                  </span>
                </p>
                {telefone && (
                  <a
                    href={linkDoWhatsapp('55' + telefone, mensagemDeAniversario(pessoa.nome, nomeDoSalao, linkDaVitrine()))}
                    target="_blank"
                    rel="noopener noreferrer"
                    className={`flex min-h-12 items-center justify-center gap-2 rounded-xl border-2 border-principal px-4 font-semibold ${
                      hoje ? 'bg-principal text-sobre-principal' : 'bg-superficie text-principal'
                    }`}
                  >
                    <MessageCircle className="size-5 shrink-0" aria-hidden="true" />
                    Dar parabéns pelo WhatsApp
                    <span className="sr-only"> para {pessoa.nome} (abre em outra janela)</span>
                  </a>
                )}
              </li>
            )
          })}
        </ul>
      )}
    </PainelInferior>
  )
}

export default Aniversariantes
