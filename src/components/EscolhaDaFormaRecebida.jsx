import MensagemErro from './MensagemErro.jsx'
import OpcaoDeEscolha from './OpcaoDeEscolha.jsx'
import { formasRecebidas } from '../utils/resumo.js'

function EscolhaDaFormaRecebida({ nome = 'forma-recebida', valor, aoEscolher, erro = '' }) {
  return (
    <fieldset className="grid grid-cols-2 gap-x-3">
      <legend className="mb-1 font-medium">
        Forma recebida <span className="font-normal text-texto-suave">(controle do salão)</span>
      </legend>
      {formasRecebidas.map((opcao) => (
        <OpcaoDeEscolha
          key={opcao.valor}
          nome={nome}
          valor={opcao.valor}
          marcado={valor === opcao.valor}
          aoMarcar={() => aoEscolher(opcao.valor)}
          titulo={opcao.rotulo}
        />
      ))}
      {erro && (
        <div className="col-span-2">
          <MensagemErro texto={erro} />
        </div>
      )}
    </fieldset>
  )
}

export default EscolhaDaFormaRecebida
