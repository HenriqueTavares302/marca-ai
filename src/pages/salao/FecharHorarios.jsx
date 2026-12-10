import { useEffect, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { CalendarOff } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Chip from '../../components/Chip.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import RodapeFixo from '../../components/RodapeFixo.jsx'
import { conflitosDoBloqueio, criarBloqueio, listarProfissionaisAtivos, listarTurnosDoProfissional } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import {
  duracaoEscolhida,
  duracoesProntas,
  errosDoFechamento,
  minutosAteOFimDoDia,
  periodoDoFechamento,
  textoDoFechamento,
  textoDosClientesMarcados,
} from '../../utils/fecharHorarios.js'
import { formatarDataLonga } from '../../utils/formatos.js'
import { hojeEmSaoPaulo, partesEmSaoPaulo } from '../../utils/fuso.js'
import { mostrarEscolhaDeProfissional, papelLogado, profissionalLogado } from '../../utils/sessao.js'

function lerParametros(params, idLogado) {
  const data = params.get('data')
  const hora = params.get('hora')
  const profissional = Number(params.get('profissional'))
  return {
    profissionalId: papelLogado() === 'dono' ? (Number.isInteger(profissional) && profissional > 0 ? profissional : null) : idLogado,
    data: /^\d{4}-\d{2}-\d{2}$/.test(data || '') ? data : hojeEmSaoPaulo(),
    hora: /^([01]\d|2[0-3]):[0-5]\d$/.test(hora || '') ? hora : '',
    duracao: null,
    horas: '',
    minutos: '',
    observacao: '',
  }
}

function FecharHorarios() {
  const navegar = useNavigate()
  const [params] = useSearchParams()
  const idLogado = profissionalLogado()
  const [formulario, setFormulario] = useState(() => lerParametros(params, idLogado))
  const [profissionais, setProfissionais] = useState(null)
  const [turnos, setTurnos] = useState({ chave: '', lista: [] })
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentou, setTentou] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [erroGeral, setErroGeral] = useState('')
  const [marcados, setMarcados] = useState(null)
  const [agora] = useState(() => Date.now())

  useEffect(() => {
    async function carregar() {
      const lista = await listarProfissionaisAtivos()
      setProfissionais(lista)
      setFormulario((atual) => {
        if (atual.profissionalId && lista.some((item) => item.id === atual.profissionalId)) return atual
        if (lista.length === 1) return { ...atual, profissionalId: lista[0].id }
        return { ...atual, profissionalId: papelLogado() === 'dono' ? null : idLogado }
      })
    }
    carregar().catch((problema) => setErroAoCarregar(codigoDoProblema(problema)))
  }, [idLogado])

  const chaveDosTurnos = formulario.profissionalId && formulario.data ? formulario.profissionalId + '-' + formulario.data : ''

  useEffect(() => {
    if (!chaveDosTurnos) return
    let atual = true
    const [id, data] = [Number(chaveDosTurnos.split('-')[0]), chaveDosTurnos.slice(chaveDosTurnos.indexOf('-') + 1)]
    listarTurnosDoProfissional(data, id)
      .then((lista) => {
        if (atual) setTurnos({ chave: chaveDosTurnos, lista })
      })
      .catch(() => {
        if (atual) setTurnos({ chave: chaveDosTurnos, lista: [] })
      })
    return () => {
      atual = false
    }
  }, [chaveDosTurnos])

  if (erroAoCarregar) {
    return <ErroAoCarregar codigo={erroAoCarregar} aoTentarDeNovo={() => window.location.reload()} />
  }

  const turnosDoDia = turnos.chave === chaveDosTurnos ? turnos.lista : []
  const erros = errosDoFechamento(formulario, turnosDoDia, agora)
  const mostrar = (chave) => (tentou && erros[chave] ? erros[chave] : '')
  const duracao = duracaoEscolhida(formulario, turnosDoDia)
  const resultado = Object.keys(erros).length === 0 ? textoDoFechamento(formulario.data, formulario.hora, duracao) : ''
  const ateOFim = minutosAteOFimDoDia(turnosDoDia, formulario.hora)
  const profissional = profissionais ? profissionais.find((item) => item.id === formulario.profissionalId) || null : null
  const mostrarProfissionais = profissionais && mostrarEscolhaDeProfissional(papelLogado(), profissionais.length)

  function mudar(campo, valor) {
    setFormulario((atual) => ({ ...atual, [campo]: valor }))
    setErroGeral('')
  }

  async function mostrarMarcados(periodo) {
    const encontrados = await conflitosDoBloqueio(
      formulario.profissionalId,
      new Date(periodo.inicio).toISOString(),
      new Date(periodo.fim).toISOString(),
    )
    setMarcados(encontrados)
    return encontrados.length > 0
  }

  async function fechar() {
    setTentou(true)
    setErroGeral('')
    if (Object.keys(erros).length > 0) return
    const periodo = periodoDoFechamento(formulario.data, formulario.hora, duracao)
    setSalvando(true)
    try {
      if (await mostrarMarcados(periodo)) {
        setSalvando(false)
        return
      }
    } catch {
      setSalvando(false)
      setErroGeral('Não conseguimos conferir a agenda. Tente de novo.')
      return
    }
    setMarcados(null)
    const resposta = await criarBloqueio({
      profissionalId: formulario.profissionalId,
      inicio: new Date(periodo.inicio).toISOString(),
      fim: new Date(periodo.fim).toISOString(),
      motivo: formulario.observacao.trim() || 'Fechado pela agenda',
      motivoParaCliente: 'ocupado',
    })
    if (resposta.erro === 'tem_agendamento_no_periodo') {
      try {
        await mostrarMarcados(periodo)
      } catch {
        setErroGeral('Já tem clientes marcados nesse período. Remarque ou cancele antes de fechar.')
      }
      setSalvando(false)
      return
    }
    if (resposta.erro) {
      setSalvando(false)
      setErroGeral(resposta.erro === 'ja_passou' ? 'Esse horário já passou.' : 'Não conseguimos fechar os horários. Tente de novo.')
      return
    }
    const outro = formulario.profissionalId !== idLogado
    const fim = partesEmSaoPaulo(periodo.fim).hora
    navegar('/salao?data=' + formulario.data + (outro ? '&todos=1' : ''), {
      replace: true,
      state: {
        aviso:
          'Horários fechados das ' + formulario.hora + ' às ' + fim + (outro && profissional ? ' na agenda de ' + profissional.nome.split(' ')[0] : '') + '.',
        todos: outro,
      },
    })
  }

  return (
    <>
      {mostrarProfissionais && (
        <div className="flex flex-col gap-2">
          <p className="font-medium" id="rotulo-de-quem">
            De quem
          </p>
          <div className="flex flex-wrap gap-2" role="group" aria-labelledby="rotulo-de-quem">
            {profissionais.map((item) => (
              <Chip key={item.id} selecionado={item.id === formulario.profissionalId} aoClicar={() => mudar('profissionalId', item.id)}>
                {item.nome.split(' ')[0]}
                {item.id === idLogado ? ' (você)' : ''}
              </Chip>
            ))}
          </div>
          {mostrar('profissional') && <MensagemErro texto={mostrar('profissional')} />}
        </div>
      )}

      <div className="grid grid-cols-2 gap-3">
        <CampoTexto
          id="campo-dia"
          rotulo="Dia"
          tipo="date"
          valor={formulario.data}
          aoMudar={(valor) => mudar('data', valor)}
          erro={mostrar('data')}
        />
        <CampoTexto
          id="campo-inicio"
          rotulo="Início"
          tipo="time"
          valor={formulario.hora}
          aoMudar={(valor) => mudar('hora', valor)}
          erro={mostrar('hora')}
        />
      </div>
      {formulario.data && <p className="-mt-2 text-texto-suave">{formatarDataLonga(formulario.data)}</p>}

      <div className="flex flex-col gap-2">
        <p className="font-medium" id="rotulo-duracao">
          Por quanto tempo
        </p>
        <div className="flex flex-wrap gap-2" role="group" aria-labelledby="rotulo-duracao">
          {duracoesProntas.map((item) => (
            <Chip key={item.minutos} selecionado={formulario.duracao === item.minutos} aoClicar={() => mudar('duracao', item.minutos)}>
              {item.nome}
            </Chip>
          ))}
          <Chip selecionado={formulario.duracao === 'fim'} aoClicar={() => mudar('duracao', 'fim')}>
            Até o fim do dia
          </Chip>
          <Chip selecionado={formulario.duracao === 'outro'} aoClicar={() => mudar('duracao', 'outro')}>
            Outro
          </Chip>
        </div>
        {formulario.duracao === 'fim' && ateOFim === null && formulario.hora && turnos.chave === chaveDosTurnos && (
          <p className="text-texto-suave">
            {turnosDoDia.length === 0
              ? (profissional ? profissional.nome.split(' ')[0] : 'O profissional') + ' não tem expediente neste dia.'
              : 'O expediente deste dia já terminou nesse horário.'}
          </p>
        )}
        {mostrar('duracao') && <MensagemErro texto={mostrar('duracao')} />}
        {formulario.duracao === 'outro' && (
          <>
            <div className="grid grid-cols-2 gap-3">
              <CampoTexto
                id="campo-horas"
                rotulo="Horas"
                tipo="number"
                modoDeEntrada="numeric"
                minimo={0}
                maximo={20}
                valor={formulario.horas}
                aoMudar={(valor) => mudar('horas', valor)}
                idDoErroExterno={mostrar('outro') ? 'erro-outro' : undefined}
              />
              <CampoTexto
                id="campo-minutos"
                rotulo="Minutos"
                tipo="number"
                modoDeEntrada="numeric"
                minimo={0}
                maximo={55}
                valor={formulario.minutos}
                aoMudar={(valor) => mudar('minutos', valor)}
                idDoErroExterno={mostrar('outro') ? 'erro-outro' : undefined}
              />
            </div>
            <p className="text-texto-suave">De 5 min a 20 h, minutos de 5 em 5.</p>
            {mostrar('outro') && <MensagemErro id="erro-outro" texto={mostrar('outro')} />}
          </>
        )}
      </div>

      {resultado && (
        <p className="flex items-start gap-2 rounded-2xl border-2 border-borda bg-superficie p-3" role="status">
          <CalendarOff className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          <span>
            <span className="block text-lg font-semibold">{resultado}</span>
            <span className="block text-texto-suave">Para o cliente, esses horários aparecem como ocupados.</span>
          </span>
        </p>
      )}

      <CampoTexto
        id="campo-observacao"
        rotulo="Observação para a equipe"
        opcional
        valor={formulario.observacao}
        aoMudar={(valor) => mudar('observacao', valor)}
        ajuda="Só a equipe vê. Sem observação, a Agenda mostra “Fechado pela agenda”."
        autoCompletar="off"
        limite={40}
      />

      <RodapeFixo>
        {erroGeral && <MensagemErro texto={erroGeral} />}
        <Botao larguraTotal grande carregando={salvando} aoClicar={fechar}>
          <CalendarOff className="size-5" aria-hidden="true" />
          {salvando ? 'Fechando...' : 'Fechar horários'}
        </Botao>
      </RodapeFixo>

      <Dialogo aberto={Boolean(marcados && marcados.length > 0)} titulo="Não dá para fechar" aoFechar={() => setMarcados(null)}>
        {marcados && marcados.length > 0 && (
          <>
            <p>{textoDosClientesMarcados(marcados, formulario.data, 'fechar')}</p>
            <Botao variante="secundario" larguraTotal aoClicar={() => setMarcados(null)}>
              Voltar
            </Botao>
          </>
        )}
      </Dialogo>
    </>
  )
}

export default FecharHorarios
