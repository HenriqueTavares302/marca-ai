import { useEffect, useState } from 'react'
import { BadgeCheck, RotateCcw, Trash2, XCircle } from 'lucide-react'
import BaixarDadosDoSalao from '../../components/BaixarDadosDoSalao.jsx'
import Botao from '../../components/Botao.jsx'
import ContatoDoSuporte from '../../components/ContatoDoSuporte.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import PagarPeloApp from '../../components/PagarPeloApp.jsx'
import { buscarMinhaAssinatura, cancelarAssinatura, reativarAssinatura } from '../../data/consultas.js'
import { mensagemDoErro } from '../../data/supabase/erros.js'
import { formatarDataDoBanco, linhasDaAssinatura, mensagemDaAssinatura, pagamentoDaAssinatura } from '../../utils/assinatura.js'
import { papelLogado, slugLogado } from '../../utils/sessao.js'

function Assinatura() {
  const [assinatura, setAssinatura] = useState(null)
  const [carregando, setCarregando] = useState(true)
  const [erroAoCarregar, setErroAoCarregar] = useState(false)
  const [tentativa, setTentativa] = useState(0)
  const [confirmandoCancelamento, setConfirmandoCancelamento] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const [aviso, setAviso] = useState('')
  const dono = papelLogado() === 'dono'

  useEffect(() => {
    if (!dono) return
    let ativo = true
    async function carregar() {
      const resposta = await buscarMinhaAssinatura()
      if (!ativo) return
      setAssinatura(resposta)
      setErroAoCarregar(!resposta)
      setCarregando(false)
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [dono, tentativa])

  if (!dono) return <p className="text-texto-suave">Só o dono do salão vê a assinatura.</p>

  if (carregando) {
    return (
      <div className="flex flex-col gap-3" role="status" aria-label="Carregando a assinatura">
        <Esqueleto classes="h-24 w-full" />
        <Esqueleto classes="h-40 w-full" />
      </div>
    )
  }

  if (erroAoCarregar) {
    return (
      <ErroAoCarregar
        codigo="erro_inesperado"
        aoTentarDeNovo={() => {
          setCarregando(true)
          setTentativa(tentativa + 1)
        }}
      />
    )
  }

  const linhas = linhasDaAssinatura(assinatura)
  const pagamento = pagamentoDaAssinatura(assinatura)
  const isenta = assinatura.status === 'isenta'
  const cancelada = Boolean(assinatura.cancelada_em)
  const vencimento = formatarDataDoBanco(assinatura.vencimento)

  async function recarregarDepois(acao, textoDoAviso) {
    setEnviando(true)
    setErro('')
    setAviso('')
    const resultado = await acao()
    setEnviando(false)
    setConfirmandoCancelamento(false)
    if (resultado.erro) {
      setErro(mensagemDaAssinatura(resultado.erro, mensagemDoErro(resultado.erro)))
      return
    }
    setAviso(textoDoAviso)
    setTentativa(tentativa + 1)
  }

  return (
    <div className="flex flex-col gap-5">
      {linhas && (
        <section aria-labelledby="titulo-do-plano" className="flex gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
          <span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-capa text-destaque">
            <BadgeCheck className="size-6" aria-hidden="true" />
          </span>
          <div className="flex min-w-0 flex-1 flex-col gap-1">
            <h2 id="titulo-do-plano" className="font-semibold">
              Seu plano
            </h2>
            <p>{linhas.plano}</p>
            {linhas.situacao && (
              <p className={linhas.atrasada ? 'font-semibold text-perigo' : 'text-texto-suave'}>{linhas.situacao}</p>
            )}
            {linhas.aviso && <p className="font-semibold">{linhas.aviso}</p>}
          </div>
        </section>
      )}

      {pagamento && (
        <PagarPeloApp
          seDesligada={
            <section aria-labelledby="titulo-como-pagar" className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
              <h2 id="titulo-como-pagar" className="text-xl font-semibold">
                Como pagar
              </h2>
              <p>{pagamento.texto}</p>
              <ContatoDoSuporte contato={pagamento.contato} />
            </section>
          }
        />
      )}

      {aviso && (
        <p role="status" className="rounded-xl bg-fundo p-3 font-semibold">
          {aviso}
        </p>
      )}
      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}

      {isenta && <p>Este salão é isento: não há cobrança nem assinatura para cancelar.</p>}

      {!isenta && !cancelada && (
        <section aria-labelledby="titulo-cancelar" className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
          <h2 id="titulo-cancelar" className="text-xl font-semibold">
            Cancelar a assinatura
          </h2>
          <p>
            Se cancelar, o salão continua funcionando normalmente até {vencimento}. Depois disso, os clientes não conseguem
            marcar pela vitrine e o painel fica só com Baixar os dados e Reativar.
          </p>
          <p className="text-texto-suave">Nada é apagado. Você pode reativar quando quiser.</p>
          <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoCancelamento(true)}>
            <XCircle className="size-5" aria-hidden="true" />
            Cancelar a assinatura
          </Botao>
        </section>
      )}

      {!isenta && cancelada && (
        <section aria-labelledby="titulo-reativar" className="flex flex-col gap-3 rounded-2xl border-2 border-destaque bg-superficie p-4">
          <h2 id="titulo-reativar" className="text-xl font-semibold">
            Assinatura cancelada
          </h2>
          <p>O salão funciona normalmente até {vencimento}.</p>
          <p className="text-texto-suave">Mudou de ideia? Reative e tudo continua como antes.</p>
          <Botao
            larguraTotal
            carregando={enviando}
            aoClicar={() => recarregarDepois(reativarAssinatura, 'Pronto! A assinatura foi reativada.')}
          >
            {!enviando && <RotateCcw className="size-5" aria-hidden="true" />}
            Reativar a assinatura
          </Botao>
        </section>
      )}

      <BaixarDadosDoSalao slug={slugLogado()} />

      {!isenta && (
        <section aria-labelledby="titulo-excluir" className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
          <h2 id="titulo-excluir" className="text-xl font-semibold">
            Excluir o salão
          </h2>
          <p>Apaga o salão, a agenda, os clientes, os serviços e as fotos. Você tem 30 dias para desistir.</p>
          <Botao para="/salao/assinatura/excluir" variante="secundario" larguraTotal>
            <Trash2 className="size-5" aria-hidden="true" />
            Quero excluir o salão
          </Botao>
        </section>
      )}

      <Dialogo
        aberto={confirmandoCancelamento}
        titulo="Cancelar a assinatura?"
        aoFechar={() => setConfirmandoCancelamento(false)}
      >
        <p>O salão continua funcionando normalmente até {vencimento}.</p>
        <p>Depois disso, os clientes não conseguem marcar pela vitrine e o painel fica só com Baixar os dados e Reativar.</p>
        <p className="text-texto-suave">Nada é apagado.</p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoCancelamento(false)}>
            Voltar
          </Botao>
          <Botao
            variante="perigo"
            larguraTotal
            carregando={enviando}
            aoClicar={() => recarregarDepois(cancelarAssinatura, 'A assinatura foi cancelada. O salão funciona até ' + vencimento + '.')}
          >
            Sim, cancelar
          </Botao>
        </div>
      </Dialogo>
    </div>
  )
}

export default Assinatura
