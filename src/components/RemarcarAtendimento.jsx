import { useEffect, useState } from 'react'
import { CalendarClock } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import Chip from './Chip.jsx'
import MensagemErro from './MensagemErro.jsx'
import OpcaoDeEscolha from './OpcaoDeEscolha.jsx'
import PreviaDasDatas from './PreviaDasDatas.jsx'
import { listarProfissionaisAtivos, previaDaRemarcacao, remarcarNoSalao } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import { limiteDoBalcao } from '../utils/calendarioDoMes.js'
import { formatarDataCurta } from '../utils/formatos.js'
import { hojeEmSaoPaulo, instanteEmSaoPaulo, partesEmSaoPaulo } from '../utils/fuso.js'
import { minutosDaHora } from '../utils/horariosLivres.js'
import { dataEHora, mensagemDoErroDaSerie, podeMarcar, textoDaSituacao } from '../utils/repeticao.js'
import { papelLogado } from '../utils/sessao.js'

function RemarcarAtendimento({ agendamento, aoVoltar, aoPronto }) {
  const [hoje] = useState(hojeEmSaoPaulo)
  const atual = partesEmSaoPaulo(agendamento.inicio)
  const [profissionalId, setProfissionalId] = useState(agendamento.profissional_id)
  const [profissionais, setProfissionais] = useState([])
  const [data, setData] = useState(atual.data)
  const [hora, setHora] = useState(atual.hora)
  const [proximos, setProximos] = useState(false)
  const [tentou, setTentou] = useState(false)
  const [previa, setPrevia] = useState(null)
  const [marcarFora, setMarcarFora] = useState(false)
  const [carregando, setCarregando] = useState(false)
  const [erro, setErro] = useState('')
  const limite = limiteDoBalcao(hoje)
  const ehDono = papelLogado() === 'dono'

  useEffect(() => {
    if (!ehDono) return
    let valido = true
    listarProfissionaisAtivos()
      .then((lista) => {
        if (valido) setProfissionais(lista)
      })
      .catch(() => {
        if (valido) setProfissionais([])
      })
    return () => {
      valido = false
    }
  }, [ehDono])

  const erroDaData = !/^\d{4}-\d{2}-\d{2}$/.test(data)
    ? 'Escolha o dia.'
    : data < hoje
      ? 'Esse dia já passou.'
      : data > limite
        ? 'Escolha um dia até ' + formatarDataCurta(limite) + '.'
        : ''
  const erroDaHora = /^\d{2}:\d{2}$/.test(hora) ? '' : 'Digite a hora, como 15:10.'
  const mesmoHorario = !erroDaData && !erroDaHora && data === atual.data && hora === atual.hora && profissionalId === agendamento.profissional_id

  function textoDoErro(codigo) {
    return mensagemDoErroDaSerie(codigo) || mensagemDoErro(codigo)
  }

  function mudou(funcao) {
    return (valor) => {
      funcao(valor)
      setPrevia(null)
      setErro('')
    }
  }

  function novoInicio() {
    return new Date(instanteEmSaoPaulo(data, minutosDaHora(hora))).toISOString()
  }

  async function verComoFica() {
    setTentou(true)
    setErro('')
    if (erroDaData || erroDaHora) return
    if (mesmoHorario) {
      setErro('Escolha outro dia, hora ou profissional.')
      return
    }
    setCarregando(true)
    const resultado = await previaDaRemarcacao(agendamento.id, novoInicio(), profissionalId, proximos)
    setCarregando(false)
    if (resultado.erro) {
      setErro(textoDoErro(resultado.erro))
      return
    }
    setMarcarFora(false)
    setPrevia(resultado.lista)
  }

  async function confirmar() {
    setCarregando(true)
    setErro('')
    const resultado = await remarcarNoSalao(agendamento.id, novoInicio(), profissionalId, proximos, marcarFora)
    setCarregando(false)
    if (resultado.erro) {
      setErro(textoDoErro(resultado.erro))
      return
    }
    aoPronto(resultado)
  }

  if (previa) {
    const deste = previa.find((item) => item.id === agendamento.id) || previa[0]
    const desteMarca = deste && podeMarcar(deste.situacao, marcarFora)
    const desteNaoDa = deste && !podeMarcar(deste.situacao, true)
    const quantos = previa.filter((item) => podeMarcar(item.situacao, marcarFora)).length
    return (
      <>
        {desteNaoDa ? (
          <MensagemErro texto={'O horário novo não dá: ' + textoDaSituacao(deste.situacao).toLowerCase() + '. Escolha outro.'} />
        ) : (
          <p>{previa.length === 1 ? 'Confira o horário novo.' : 'Confira os horários novos. Os que não couberem ficam onde estão.'}</p>
        )}
        <PreviaDasDatas
          nome="remarcar"
          linhas={previa.map((item) => ({
            chave: item.id,
            texto: dataEHora(item.para),
            detalhe: 'Antes: ' + dataEHora(item.de),
            situacao: item.situacao,
          }))}
          marcarFora={marcarFora}
          aoMudarMarcarFora={setMarcarFora}
          textoDoPulado="fica onde está"
        />
        {erro && <MensagemErro texto={erro} />}
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => setPrevia(null)}>
            Voltar
          </Botao>
          <Botao larguraTotal carregando={carregando} desabilitado={!desteMarca} aoClicar={confirmar}>
            {!carregando && <CalendarClock className="size-5" aria-hidden="true" />}
            {quantos > 1 ? 'Remarcar ' + quantos : 'Remarcar'}
          </Botao>
        </div>
      </>
    )
  }

  return (
    <>
      <p className="text-texto-suave">Agora: {dataEHora(agendamento.inicio)}</p>
      {ehDono && profissionais.length > 1 && (
        <fieldset className="flex flex-col gap-2">
          <legend className="mb-1 font-medium">Profissional</legend>
          <div className="flex flex-wrap gap-2">
            {profissionais.map((item) => (
              <Chip key={item.id} aoClicar={() => mudou(setProfissionalId)(item.id)} selecionado={item.id === profissionalId}>
                {item.nome.split(' ')[0]}
              </Chip>
            ))}
          </div>
        </fieldset>
      )}
      <div className="grid grid-cols-1 gap-3 min-[400px]:grid-cols-2">
        <CampoTexto
          id="remarcar-dia"
          rotulo="Dia"
          tipo="date"
          valor={data}
          aoMudar={mudou(setData)}
          minimo={hoje}
          maximo={limite}
          erro={tentou ? erroDaData : ''}
        />
        <CampoTexto
          id="remarcar-hora"
          rotulo="Hora"
          tipo="time"
          valor={hora}
          aoMudar={mudou(setHora)}
          erro={tentou ? erroDaHora : ''}
        />
      </div>
      {agendamento.serie_id && (
        <fieldset className="flex flex-col">
          <legend className="mb-1 font-medium">Este agendamento repete. Mudar quais?</legend>
          <OpcaoDeEscolha
            nome="remarcar-quais"
            valor="este"
            marcado={!proximos}
            aoMarcar={() => mudou(setProximos)(false)}
            titulo="Só este"
          />
          <OpcaoDeEscolha
            nome="remarcar-quais"
            valor="proximos"
            marcado={proximos}
            aoMarcar={() => mudou(setProximos)(true)}
            titulo="Este e os próximos"
            explicacao="Todos mudam a mesma diferença de dia e hora. Os que já passaram não mudam."
          />
        </fieldset>
      )}
      {erro && <MensagemErro texto={erro} />}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={carregando} aoClicar={verComoFica}>
          Ver como fica
        </Botao>
      </div>
    </>
  )
}

export default RemarcarAtendimento
