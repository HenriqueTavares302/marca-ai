import CampoTexto from './CampoTexto.jsx'
import MensagemErro from './MensagemErro.jsx'
import OpcaoDeEscolha from './OpcaoDeEscolha.jsx'
import { frequencias, limiteDaRepeticao, maiorQuantidade, menorQuantidade } from '../utils/repeticao.js'

function EscolhaDaRepeticao({ nome, repeticao, aoMudar, hoje, primeiraData, erro, mostrarNaoRepete = true }) {
  function mudar(campos) {
    aoMudar({ ...repeticao, ...campos })
  }

  const opcoes = mostrarNaoRepete ? [{ valor: '', rotulo: 'Não repete' }, ...frequencias] : frequencias

  return (
    <div className="flex flex-col gap-3">
      <fieldset className="grid grid-cols-1 gap-x-3 min-[400px]:grid-cols-2">
        <legend className="mb-1 font-medium">De quanto em quanto tempo?</legend>
        {opcoes.map((opcao) => (
          <OpcaoDeEscolha
            key={opcao.valor || 'nao'}
            nome={nome + '-frequencia'}
            valor={opcao.valor}
            marcado={repeticao.frequencia === opcao.valor}
            aoMarcar={() => mudar({ frequencia: opcao.valor })}
            titulo={opcao.rotulo}
            explicacao={opcao.valor === 'mensal' ? 'No mesmo dia do mês' : undefined}
          />
        ))}
      </fieldset>

      {repeticao.frequencia && (
        <>
          <fieldset className="grid grid-cols-2 gap-x-3">
            <legend className="mb-1 font-medium">Até quando?</legend>
            <OpcaoDeEscolha
              nome={nome + '-fim'}
              valor="vezes"
              marcado={repeticao.fim === 'vezes'}
              aoMarcar={() => mudar({ fim: 'vezes' })}
              titulo="Quantas vezes"
            />
            <OpcaoDeEscolha
              nome={nome + '-fim'}
              valor="ate"
              marcado={repeticao.fim === 'ate'}
              aoMarcar={() => mudar({ fim: 'ate' })}
              titulo="Até o dia"
            />
          </fieldset>
          {repeticao.fim === 'vezes' ? (
            <CampoTexto
              id={nome + '-vezes'}
              rotulo="Quantas vezes, contando com esta"
              valor={repeticao.vezes}
              aoMudar={(valor) => mudar({ vezes: valor.replace(/\D/g, '').slice(0, 2) })}
              modoDeEntrada="numeric"
              autoCompletar="off"
              limite={2}
              ajuda={'De ' + menorQuantidade + ' a ' + maiorQuantidade + ' vezes. No máximo 1 ano.'}
            />
          ) : (
            <CampoTexto
              id={nome + '-ate'}
              rotulo="Até o dia"
              tipo="date"
              valor={repeticao.ate}
              aoMudar={(valor) => mudar({ ate: valor })}
              minimo={primeiraData || hoje}
              maximo={limiteDaRepeticao(hoje)}
              ajuda="No máximo 1 ano a partir de hoje."
            />
          )}
        </>
      )}
      {erro && <MensagemErro texto={erro} />}
    </div>
  )
}

export default EscolhaDaRepeticao
