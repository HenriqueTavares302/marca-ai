import { useEffect, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { CalendarOff, LockOpen } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Chip from '../../components/Chip.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import RodapeFixo from '../../components/RodapeFixo.jsx'
import { abrirHorario, listarBloqueiosNoPeriodo, listarProfissionaisAtivos, listarTurnosDoProfissional } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import {
  duracaoDaAbertura,
  duracoesDaAbertura,
  errosDaAbertura,
  fimDaAbertura,
  mensagemDoErroDaAbertura,
  textoDaAbertura,
  textoDoExpediente,
  textoDosBloqueios,
} from '../../utils/abrirHorario.js'
import { formatarDataLonga } from '../../utils/formatos.js'
import { hojeEmSaoPaulo, instanteEmSaoPaulo } from '../../utils/fuso.js'
import { formatarMinutos, minutosDaHora } from '../../utils/horariosLivres.js'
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
  }
}

function primeiroNome(nome) {
  return nome.split(' ')[0]
}

function AbrirHorario() {
  const navegar = useNavigate()
  const [params] = useSearchParams()
  const idLogado = profissionalLogado()
  const [formulario, setFormulario] = useState(() => lerParametros(params, idLogado))
  const [profissionais, setProfissionais] = useState(null)
  const [turnos, setTurnos] = useState({ chave: '', lista: [] })
  const [bloqueios, setBloqueios] = useState({ chave: '', lista: [] })
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentou, setTentou] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [erroGeral, setErroGeral] = useState('')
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

  const chaveDosTurnos = formulario.profissionalId && formulario.data ? formulario.profissionalId + '|' + formulario.data : ''

  useEffect(() => {
    if (!chaveDosTurnos) return
    let atual = true
    const [id, data] = chaveDosTurnos.split('|')
    listarTurnosDoProfissional(data, Number(id))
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

  const turnosDoDia = turnos.chave === chaveDosTurnos ? turnos.lista : []
  const erros = errosDaAbertura(formulario, turnosDoDia, agora)
  const valido = Object.keys(erros).length === 0
  const duracao = duracaoDaAbertura(formulario)
  const chaveDoPeriodo = valido && turnos.chave === chaveDosTurnos ? chaveDosTurnos + '|' + formulario.hora + '|' + duracao : ''

  useEffect(() => {
    if (!chaveDoPeriodo) return
    let atual = true
    const [id, data, hora, minutos] = chaveDoPeriodo.split('|')
    const inicio = instanteEmSaoPaulo(data, minutosDaHora(hora))
    listarBloqueiosNoPeriodo(Number(id), inicio, inicio + Number(minutos) * 60000)
      .then((lista) => {
        if (atual) setBloqueios({ chave: chaveDoPeriodo, lista })
      })
      .catch(() => {
        if (atual) setBloqueios({ chave: chaveDoPeriodo, lista: [] })
      })
    return () => {
      atual = false
    }
  }, [chaveDoPeriodo])

  if (erroAoCarregar) {
    return <ErroAoCarregar codigo={erroAoCarregar} aoTentarDeNovo={() => window.location.reload()} />
  }

  const mostrar = (chave) => (tentou && erros[chave] ? erros[chave] : '')
  const resultado = valido ? textoDaAbertura(formulario.hora, duracao) : ''
  const bloqueiosDoPeriodo = bloqueios.chave === chaveDoPeriodo ? bloqueios.lista : []
  const profissional = profissionais ? profissionais.find((item) => item.id === formulario.profissionalId) || null : null
  const mostrarProfissionais = profissionais && mostrarEscolhaDeProfissional(papelLogado(), profissionais.length)

  function mudar(campo, valor) {
    setFormulario((atual) => ({ ...atual, [campo]: valor }))
    setErroGeral('')
  }

  async function abrir() {
    setTentou(true)
    setErroGeral('')
    if (!valido) return
    setSalvando(true)
    const resposta = await abrirHorario({
      profissionalId: formulario.profissionalId,
      data: formulario.data,
      hora: formulario.hora,
      duracao,
    })
    if (resposta.erro) {
      setSalvando(false)
      setErroGeral(mensagemDoErroDaAbertura(resposta.erro))
      return
    }
    const outro = formulario.profissionalId !== idLogado
    const comBloqueio = Array.isArray(resposta.aberto.bloqueios) && resposta.aberto.bloqueios.length > 0
    navegar('/salao?data=' + formulario.data + (outro ? '&todos=1' : ''), {
      replace: true,
      state: {
        aviso:
          'Horário aberto das ' +
          formulario.hora +
          ' às ' +
          formatarMinutos(fimDaAbertura(formulario.hora, duracao)) +
          (outro && profissional ? ' na agenda de ' + primeiroNome(profissional.nome) : '') +
          '.' +
          (comBloqueio ? ' O bloqueio do período continua.' : ''),
        todos: outro,
      },
    })
  }

  return (
    <>
      <p className="text-texto-suave">
        Os clientes passam a ver e agendar esse período pelo app, só neste dia. O resto do expediente não muda.
      </p>

      {mostrarProfissionais && (
        <div className="flex flex-col gap-2">
          <p className="font-medium" id="rotulo-de-quem">
            De quem
          </p>
          <div className="flex flex-wrap gap-2" role="group" aria-labelledby="rotulo-de-quem">
            {profissionais.map((item) => (
              <Chip key={item.id} selecionado={item.id === formulario.profissionalId} aoClicar={() => mudar('profissionalId', item.id)}>
                {primeiroNome(item.nome)}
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
      {profissional && turnos.chave === chaveDosTurnos && (
        <p className="-mt-2 text-texto-suave">{textoDoExpediente(turnosDoDia, primeiroNome(profissional.nome))}</p>
      )}

      <div className="flex flex-col gap-2">
        <p className="font-medium" id="rotulo-duracao">
          Por quanto tempo
        </p>
        <div className="flex flex-wrap gap-2" role="group" aria-labelledby="rotulo-duracao">
          {duracoesDaAbertura.map((item) => (
            <Chip key={item.minutos} selecionado={formulario.duracao === item.minutos} aoClicar={() => mudar('duracao', item.minutos)}>
              {item.nome}
            </Chip>
          ))}
          <Chip selecionado={formulario.duracao === 'outro'} aoClicar={() => mudar('duracao', 'outro')}>
            Outro
          </Chip>
        </div>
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
                maximo={12}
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
            <p className="text-texto-suave">De 5 min a 12 h, minutos de 5 em 5.</p>
            {mostrar('outro') && <MensagemErro id="erro-outro" texto={mostrar('outro')} />}
          </>
        )}
      </div>

      {resultado && (
        <p className="flex items-start gap-2 rounded-2xl border-2 border-borda bg-superficie p-3" role="status">
          <LockOpen className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          <span>
            <span className="block text-lg font-semibold">{resultado}</span>
            <span className="block text-texto-suave">Vale a antecedência, o prazo e os limites de sempre.</span>
          </span>
        </p>
      )}

      {valido && bloqueiosDoPeriodo.length > 0 && (
        <p className="flex items-start gap-2 rounded-2xl border-2 border-perigo bg-superficie p-3">
          <CalendarOff className="mt-0.5 size-5 shrink-0 text-perigo" aria-hidden="true" />
          <span>{textoDosBloqueios(bloqueiosDoPeriodo)}</span>
        </p>
      )}

      <RodapeFixo>
        {erroGeral && <MensagemErro texto={erroGeral} />}
        <Botao larguraTotal grande carregando={salvando} aoClicar={abrir}>
          <LockOpen className="size-5" aria-hidden="true" />
          {salvando ? 'Abrindo...' : 'Abrir horário'}
        </Botao>
      </RodapeFixo>
    </>
  )
}

export default AbrirHorario
