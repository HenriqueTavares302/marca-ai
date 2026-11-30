import { useState } from 'react'
import { Send } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import MensagemErro from './MensagemErro.jsx'
import { EscolhaDaNota } from './Estrelas.jsx'
import { limiteDoComentario } from '../utils/avaliacao.js'

function FormularioDeAvaliacao({ inicial, enviando, erro, aoEnviar }) {
  const [nota, setNota] = useState(inicial ? inicial.nota : null)
  const [comentario, setComentario] = useState(inicial && inicial.comentario ? inicial.comentario : '')
  const [tentou, setTentou] = useState(false)

  function enviar() {
    setTentou(true)
    if (!nota || comentario.trim().length > limiteDoComentario) return
    aoEnviar(nota, comentario.trim())
  }

  return (
    <div className="flex flex-col gap-4">
      <EscolhaDaNota valor={nota} aoMudar={setNota} nome="nota-da-avaliacao" />
      {tentou && !nota && <MensagemErro texto="Escolha uma nota de 1 a 5." />}
      <CampoTexto
        id="comentario-da-avaliacao"
        rotulo="Comentário"
        opcional
        multilinha
        valor={comentario}
        aoMudar={setComentario}
        limite={limiteDoComentario}
        ajuda={comentario.length + ' de ' + limiteDoComentario + ' letras. O salão vê seu nome junto com a avaliação.'}
      />
      {erro && <MensagemErro texto={erro} />}
      <Botao larguraTotal grande carregando={enviando} aoClicar={enviar}>
        {!enviando && <Send className="size-5" aria-hidden="true" />}
        Enviar avaliação
      </Botao>
    </div>
  )
}

export default FormularioDeAvaliacao
