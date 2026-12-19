import { useState } from 'react'
import { Save } from 'lucide-react'
import Botao from './Botao.jsx'
import EscolhaDaFormaRecebida from './EscolhaDaFormaRecebida.jsx'
import MensagemErro from './MensagemErro.jsx'
import { informarFormaRecebida } from '../data/consultas.js'
import { formatarDataCurta, formatarPreco } from '../utils/formatos.js'
import { formaValida, mensagemDoErroDaForma } from '../utils/formaRecebida.js'
import { partesEmSaoPaulo } from '../utils/fuso.js'

function InformarForma({ agendamento, aoVoltar, aoPronto }) {
  const [forma, setForma] = useState(formaValida(agendamento.forma_recebida) ? agendamento.forma_recebida : '')
  const [tentou, setTentou] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [erro, setErro] = useState('')
  const partes = partesEmSaoPaulo(agendamento.inicio)

  async function salvar() {
    setTentou(true)
    setErro('')
    if (!forma) {
      document.querySelector('input[name="forma-informada"]').focus()
      return
    }
    setSalvando(true)
    const resultado = await informarFormaRecebida(agendamento.id, forma)
    setSalvando(false)
    if (resultado.erro) {
      setErro(mensagemDoErroDaForma(resultado.erro))
      return
    }
    aoPronto({ forma, agendamento: resultado.agendamento })
  }

  return (
    <>
      <p>
        {agendamento.cliente.nome}, {formatarDataCurta(partes.data)} às {partes.hora}.
        <span className="block text-texto-suave">
          Recebido: {formatarPreco(agendamento.valor_total || 0)}. O valor não muda.
        </span>
      </p>
      <EscolhaDaFormaRecebida
        nome="forma-informada"
        valor={forma}
        aoEscolher={setForma}
        erro={tentou && !forma ? 'Escolha como o cliente pagou.' : ''}
      />
      {erro && <MensagemErro texto={erro} />}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={salvando} aoClicar={salvar}>
          {!salvando && <Save className="size-5" aria-hidden="true" />}
          Salvar forma
        </Botao>
      </div>
    </>
  )
}

export default InformarForma
