import { useState } from 'react'
import { Download, FileSpreadsheet } from 'lucide-react'
import Botao from './Botao.jsx'
import MensagemErro from './MensagemErro.jsx'
import { exportarDadosDoSalao } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import { mensagemDaAssinatura } from '../utils/assinatura.js'
import { nomeDoArquivo, planilhaDeAgendamentos, planilhaDeClientes, textoDaQuantidade } from '../utils/exportacao.js'
import { hojeEmSaoPaulo } from '../utils/fuso.js'

function baixarArquivo(conteudo, nome) {
  const arquivo = new Blob([conteudo], { type: 'text/csv;charset=utf-8' })
  const endereco = URL.createObjectURL(arquivo)
  const ancora = document.createElement('a')
  ancora.href = endereco
  ancora.download = nome
  document.body.appendChild(ancora)
  ancora.click()
  ancora.remove()
  window.setTimeout(() => URL.revokeObjectURL(endereco), 10000)
}

function BaixarDadosDoSalao({ slug }) {
  const [preparando, setPreparando] = useState(false)
  const [dados, setDados] = useState(null)
  const [erro, setErro] = useState('')

  async function preparar() {
    setPreparando(true)
    setErro('')
    const resultado = await exportarDadosDoSalao()
    setPreparando(false)
    if (resultado.erro) {
      setErro(mensagemDaAssinatura(resultado.erro, mensagemDoErro(resultado.erro)))
      return
    }
    setDados({
      clientes: Array.isArray(resultado.dados.clientes) ? resultado.dados.clientes : [],
      agendamentos: Array.isArray(resultado.dados.agendamentos) ? resultado.dados.agendamentos : [],
    })
  }

  function baixar(tipo) {
    const conteudo = tipo === 'clientes' ? planilhaDeClientes(dados.clientes) : planilhaDeAgendamentos(dados.agendamentos)
    baixarArquivo(conteudo, nomeDoArquivo(tipo, slug, hojeEmSaoPaulo()))
  }

  return (
    <section aria-labelledby="titulo-baixar-dados" className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
      <h2 id="titulo-baixar-dados" className="flex items-center gap-2 text-xl font-semibold">
        <FileSpreadsheet className="size-6 shrink-0 text-destaque" aria-hidden="true" />
        Baixar os dados do salão
      </h2>
      <p>Duas planilhas: uma com os clientes e outra com os agendamentos. Elas abrem no Excel e no Google Planilhas.</p>
      {!dados && (
        <Botao variante="secundario" larguraTotal carregando={preparando} aoClicar={preparar}>
          {!preparando && <Download className="size-5" aria-hidden="true" />}
          {preparando ? 'Preparando...' : 'Preparar as planilhas'}
        </Botao>
      )}
      {dados && (
        <>
          <p role="status" className="font-semibold">
            Pronto. Toque para baixar cada planilha:
          </p>
          <Botao larguraTotal aoClicar={() => baixar('clientes')}>
            <Download className="size-5" aria-hidden="true" />
            Baixar {textoDaQuantidade(dados.clientes.length, 'cliente', 'clientes')}
          </Botao>
          <Botao larguraTotal aoClicar={() => baixar('agendamentos')}>
            <Download className="size-5" aria-hidden="true" />
            Baixar {textoDaQuantidade(dados.agendamentos.length, 'agendamento', 'agendamentos')}
          </Botao>
        </>
      )}
      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}
    </section>
  )
}

export default BaixarDadosDoSalao
