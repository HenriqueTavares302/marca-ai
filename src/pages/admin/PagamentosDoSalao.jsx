import { useEffect, useState } from 'react'
import { Undo2 } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import { cancelarPagamento, listarPagamentosDoSalao } from '../../data/supabase/admin.js'
import { errosDoAcesso, mensagemDoAdmin, textoDoPagamento, textoDosVencimentos } from '../../utils/admin.js'
import { formatarDataDoBanco } from '../../utils/assinatura.js'
import { partesEmSaoPaulo } from '../../utils/fuso.js'

function quando(instante) {
  if (!instante) return ''
  const partes = partesEmSaoPaulo(instante)
  return formatarDataDoBanco(partes.data) + ' às ' + partes.hora
}

function PagamentosDoSalao({ salaoId, aoMudar }) {
  const [pagamentos, setPagamentos] = useState(null)
  const [erro, setErro] = useState('')
  const [versao, setVersao] = useState(0)
  const [cancelando, setCancelando] = useState(null)
  const [enviando, setEnviando] = useState(false)
  const [erroDoCancelamento, setErroDoCancelamento] = useState('')
  const [mensagem, setMensagem] = useState('')

  useEffect(() => {
    let ativo = true
    async function carregar() {
      const resultado = await listarPagamentosDoSalao(salaoId)
      if (!ativo) return
      if (resultado.erro) {
        if (!errosDoAcesso.includes(resultado.erro)) setErro(mensagemDoAdmin(resultado.erro))
        return
      }
      setErro('')
      setPagamentos(resultado.dados)
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [salaoId, versao])

  async function confirmarCancelamento() {
    if (enviando || !cancelando) return
    setErroDoCancelamento('')
    setEnviando(true)
    const resultado = await cancelarPagamento(cancelando.id)
    setEnviando(false)
    if (resultado.erro) {
      if (!errosDoAcesso.includes(resultado.erro)) setErroDoCancelamento(mensagemDoAdmin(resultado.erro))
      return
    }
    setCancelando(null)
    setMensagem('Pagamento cancelado. O vencimento voltou a ser o de antes.')
    setVersao(versao + 1)
    aoMudar()
  }

  return (
    <section aria-labelledby="titulo-dos-pagamentos" className="flex flex-col gap-3">
      <h2 id="titulo-dos-pagamentos" className="text-2xl font-semibold">
        Histórico de pagamentos
      </h2>

      {mensagem && (
        <p role="status" className="font-semibold text-principal">
          {mensagem}
        </p>
      )}

      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}

      {!pagamentos && !erro && (
        <div aria-busy="true">
          <span className="sr-only">Carregando os pagamentos...</span>
          <Esqueleto classes="h-20 w-full" />
        </div>
      )}

      {pagamentos && pagamentos.length === 0 && <p className="text-texto-suave">Nenhum pagamento registrado.</p>}

      {pagamentos && pagamentos.length > 0 && (
        <ul className="flex flex-col gap-3">
          {pagamentos.map((pagamento) => (
            <li key={pagamento.id} className="flex flex-col gap-1 rounded-2xl border-2 border-borda bg-superficie p-4">
              <p className={pagamento.cancelado_em ? 'font-semibold line-through' : 'font-semibold'}>{textoDoPagamento(pagamento)}</p>
              <p className="text-texto-suave">{textoDosVencimentos(pagamento)}</p>
              <p className="text-texto-suave">Registrado em {quando(pagamento.registrado_em)}</p>
              {pagamento.cancelado_em && <p className="font-semibold text-perigo">Cancelado em {quando(pagamento.cancelado_em)}</p>}
              {pagamento.pode_cancelar && (
                <Botao
                  variante="secundario"
                  aoClicar={() => {
                    setErroDoCancelamento('')
                    setMensagem('')
                    setCancelando(pagamento)
                  }}
                >
                  <Undo2 className="size-5" aria-hidden="true" />
                  Cancelar pagamento
                </Botao>
              )}
            </li>
          ))}
        </ul>
      )}

      <Dialogo aberto={cancelando !== null} titulo="Cancelar este pagamento?" aoFechar={() => setCancelando(null)}>
        {cancelando && <p className="font-semibold">{textoDoPagamento(cancelando)}</p>}
        <p className="text-texto-suave">
          O vencimento e a situação voltam a ser como antes. O pagamento continua no histórico, marcado como cancelado.
        </p>
        {erroDoCancelamento && (
          <div role="alert">
            <MensagemErro texto={erroDoCancelamento} />
          </div>
        )}
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setCancelando(null)}>
            Voltar
          </Botao>
          <Botao variante="perigo" larguraTotal carregando={enviando} aoClicar={confirmarCancelamento}>
            Cancelar pagamento
          </Botao>
        </div>
      </Dialogo>
    </section>
  )
}

export default PagamentosDoSalao
