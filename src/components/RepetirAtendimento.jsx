import { useState } from 'react'
import { Repeat } from 'lucide-react'
import Botao from './Botao.jsx'
import EscolhaDaRepeticao from './EscolhaDaRepeticao.jsx'
import MensagemErro from './MensagemErro.jsx'
import PreviaDasDatas from './PreviaDasDatas.jsx'
import { previaDaRepeticao, repetirAgendamento } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo } from '../utils/fuso.js'
import {
  dataEHora,
  errosDaRepeticao,
  mensagemDoErroDaSerie,
  repeticaoInicial,
  repeticaoParaOBanco,
  resumirPrevia,
} from '../utils/repeticao.js'

function RepetirAtendimento({ agendamento, aoVoltar, aoPronto }) {
  const [hoje] = useState(hojeEmSaoPaulo)
  const [repeticao, setRepeticao] = useState({ ...repeticaoInicial, frequencia: 'semanal' })
  const [tentou, setTentou] = useState(false)
  const [previa, setPrevia] = useState(null)
  const [marcarFora, setMarcarFora] = useState(false)
  const [carregando, setCarregando] = useState(false)
  const [erro, setErro] = useState('')
  const primeiraData = partesEmSaoPaulo(agendamento.inicio).data
  const erroDaRepeticao = errosDaRepeticao(repeticao, hoje, primeiraData)
  const duracao = Math.round((new Date(agendamento.fim) - new Date(agendamento.inicio)) / 60000)

  function textoDoErro(codigo) {
    return mensagemDoErroDaSerie(codigo) || mensagemDoErro(codigo)
  }

  async function verDatas() {
    setTentou(true)
    setErro('')
    if (erroDaRepeticao) return
    setCarregando(true)
    const resultado = await previaDaRepeticao(
      agendamento.profissional_id,
      agendamento.inicio,
      duracao,
      repeticaoParaOBanco(repeticao),
    )
    setCarregando(false)
    if (resultado.erro) {
      setErro(textoDoErro(resultado.erro))
      return
    }
    setMarcarFora(false)
    setPrevia(resultado.datas)
  }

  async function confirmar() {
    setCarregando(true)
    setErro('')
    const resultado = await repetirAgendamento(agendamento.id, repeticaoParaOBanco(repeticao), marcarFora)
    setCarregando(false)
    if (resultado.erro) {
      setErro(textoDoErro(resultado.erro))
      return
    }
    aoPronto(resultado, repeticao.frequencia)
  }

  if (previa) {
    const resumo = resumirPrevia(previa, marcarFora)
    return (
      <>
        <p>
          A partir de <span className="font-semibold">{dataEHora(agendamento.inicio)}</span>:{' '}
          dá para marcar {resumo.marcaveis === 1 ? '1 data' : resumo.marcaveis + ' datas'}
          {resumo.pulados > 0 && '; ' + resumo.pulados + (resumo.pulados === 1 ? ' fica' : ' ficam') + ' de fora'}.
        </p>
        <PreviaDasDatas
          nome="repetir"
          linhas={previa.map((item) => ({ chave: item.inicio, texto: dataEHora(item.inicio), situacao: item.situacao }))}
          marcarFora={marcarFora}
          aoMudarMarcarFora={setMarcarFora}
        />
        {erro && <MensagemErro texto={erro} />}
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setPrevia(null)}>
            Voltar
          </Botao>
          <Botao larguraTotal carregando={carregando} desabilitado={resumo.marcaveis === 0} aoClicar={confirmar}>
            {!carregando && <Repeat className="size-5" aria-hidden="true" />}
            {resumo.marcaveis === 0
              ? 'Nenhuma data livre'
              : resumo.marcaveis === 1
                ? 'Marcar 1 data'
                : 'Marcar ' + resumo.marcaveis + ' datas'}
          </Botao>
        </div>
      </>
    )
  }

  return (
    <>
      <p className="text-texto-suave">
        Mesmo cliente, profissional, serviços e horário. Cada data vira um agendamento.
      </p>
      <EscolhaDaRepeticao
        nome="repetir"
        repeticao={repeticao}
        aoMudar={setRepeticao}
        hoje={hoje}
        primeiraData={primeiraData}
        erro={tentou ? erroDaRepeticao : ''}
        mostrarNaoRepete={false}
      />
      {erro && <MensagemErro texto={erro} />}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={carregando} aoClicar={verDatas}>
          Ver as datas
        </Botao>
      </div>
    </>
  )
}

export default RepetirAtendimento
