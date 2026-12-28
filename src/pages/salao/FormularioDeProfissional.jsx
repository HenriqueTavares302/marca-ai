import { useEffect, useRef, useState } from 'react'
import { useBlocker, useLocation, useNavigate, useParams } from 'react-router-dom'
import { HandCoins, Info } from 'lucide-react'
import AcessoDoProfissional from '../../components/AcessoDoProfissional.jsx'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import FotoDoProfissional from '../../components/FotoDoProfissional.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import OpcaoDeEscolha from '../../components/OpcaoDeEscolha.jsx'
import RodapeFixo from '../../components/RodapeFixo.jsx'
import { listarEquipe, listarRegrasDeComissao, salvarProfissional } from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { avisoDoNoveNoCelular, completarCelular, formatarCelular } from '../../utils/cliente.js'
import { textoDaRegra } from '../../utils/comissao.js'
import { errosDoProfissional, mensagemDoErroDaEquipe, papeisDaEquipe } from '../../utils/equipe.js'
import { papelLogado, profissionalLogado } from '../../utils/sessao.js'

const vazio = { nome: '', celular: '', papel: 'profissional', ativo: true }

function FormularioDeProfissional() {
  const ehDono = papelLogado() === 'dono'
  const params = useParams()
  const navegar = useNavigate()
  const location = useLocation()
  const editando = params.id !== undefined
  const id = editando ? Number(params.id) : null
  const souEu = editando && id === profissionalLogado()
  const [profissional, setProfissional] = useState(editando ? undefined : null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [regras, setRegras] = useState(null)
  const [versao, setVersao] = useState(0)
  const [formulario, setFormulario] = useState(vazio)
  const [inicial, setInicial] = useState(JSON.stringify(vazio))
  const [tentouSalvar, setTentouSalvar] = useState(false)
  const [noveColocado, setNoveColocado] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [erroGeral, setErroGeral] = useState('')
  const [aviso, setAviso] = useState(() =>
    location.state && typeof location.state.aviso === 'string'
      ? { id: Date.now(), tipo: 'sucesso', mensagem: location.state.aviso }
      : null,
  )
  const saindoDeProposito = useRef(false)
  const jaPreencheu = useRef(false)

  useEffect(() => {
    if (!ehDono || !editando) return
    let ativo = true
    listarEquipe()
      .then((lista) => {
        if (!ativo) return
        const encontrado = lista.find((item) => item.id === id) || false
        setProfissional(encontrado)
        if (encontrado && !jaPreencheu.current) {
          jaPreencheu.current = true
          const dados = {
            nome: encontrado.nome,
            celular: formatarCelular(encontrado.telefone || ''),
            papel: encontrado.papel,
            ativo: encontrado.ativo,
          }
          setFormulario(dados)
          setInicial(JSON.stringify(dados))
        }
      })
      .catch((problema) => {
        if (ativo) setErroAoCarregar(codigoDoProblema(problema))
      })
    listarRegrasDeComissao(id)
      .then((lista) => {
        if (ativo) setRegras(lista)
      })
      .catch(() => {
        if (ativo) setRegras(null)
      })
    return () => {
      ativo = false
    }
  }, [ehDono, editando, id, versao])

  const sujo = JSON.stringify(formulario) !== inicial
  const telefoneAtual = profissional ? profissional.telefone || '' : ''

  const bloqueio = useBlocker(
    ({ currentLocation, nextLocation }) =>
      sujo && !saindoDeProposito.current && currentLocation.pathname !== nextLocation.pathname,
  )

  useEffect(() => {
    if (!sujo) return
    function avisarAntesDeSair(evento) {
      evento.preventDefault()
      evento.returnValue = ''
    }
    window.addEventListener('beforeunload', avisarAntesDeSair)
    return () => window.removeEventListener('beforeunload', avisarAntesDeSair)
  }, [sujo])

  function mudar(campo, valor) {
    setFormulario((atual) => ({ ...atual, [campo]: valor }))
  }

  function completarOCelular() {
    const { celular: completo, corrigido } = completarCelular(formulario.celular)
    if (corrigido) {
      mudar('celular', completo)
      setNoveColocado(true)
    }
    return corrigido
  }

  async function salvar() {
    setTentouSalvar(true)
    setErroGeral('')
    if (completarOCelular()) {
      const elemento = document.getElementById('campo-profissional-celular')
      elemento.scrollIntoView({ block: 'center' })
      elemento.focus({ preventScroll: true })
      return
    }
    const encontrados = errosDoProfissional(formulario, telefoneAtual)
    const campo = ['nome', 'celular'].find((chave) => encontrados[chave])
    if (campo) {
      const elemento = document.getElementById('campo-profissional-' + campo)
      elemento.scrollIntoView({ block: 'center' })
      elemento.focus({ preventScroll: true })
      return
    }
    setSalvando(true)
    const resultado = await salvarProfissional({ id, ...formulario, telefoneAtual, fotoAtual: profissional ? profissional.foto_url : null })
    setSalvando(false)
    if (resultado.erro) {
      setErroGeral(
        resultado.erro === 'invalido'
          ? 'Confira os campos marcados.'
          : mensagemDoErroDaEquipe(resultado.erro, () => 'Não conseguimos salvar. Tente de novo.'),
      )
      return
    }
    saindoDeProposito.current = true
    if (editando) {
      navegar('/salao/configuracoes/equipe', { replace: true, state: { aviso: 'Dados salvos.' } })
    } else {
      navegar('/salao/configuracoes/equipe/' + resultado.profissional.id, {
        replace: true,
        state: { aviso: 'Profissional cadastrado. Agora você pode convidar por e-mail.' },
      })
    }
  }

  if (!ehDono) {
    return (
      <Card>
        <p>Só o dono cuida da equipe.</p>
      </Card>
    )
  }

  if (erroAoCarregar) {
    return (
      <ErroAoCarregar
        codigo={erroAoCarregar}
        aoTentarDeNovo={() => {
          setErroAoCarregar(null)
          setVersao(versao + 1)
        }}
      />
    )
  }

  if (profissional === undefined) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando
        </p>
        <Esqueleto classes="h-12 w-full" />
        <Esqueleto classes="h-12 w-full" />
        <Esqueleto classes="h-32 w-full" />
      </>
    )
  }

  if (profissional === false) {
    return (
      <Card>
        <p className="font-semibold">Profissional não encontrado.</p>
        <Botao para="/salao/configuracoes/equipe" variante="secundario">
          Ver a equipe
        </Botao>
      </Card>
    )
  }

  const errosVisiveis = tentouSalvar ? errosDoProfissional(formulario, telefoneAtual) : {}

  return (
    <>
      <div className="contents lg:grid lg:grid-cols-2 lg:items-start lg:gap-3">
        <CampoTexto
          id="campo-profissional-nome"
          rotulo="Nome"
          valor={formulario.nome}
          aoMudar={(valor) => mudar('nome', valor)}
          erro={errosVisiveis.nome || ''}
          autoCompletar="off"
          limite={80}
          obrigatorio
        />
        <CampoTexto
          id="campo-profissional-celular"
          rotulo="Celular / WhatsApp"
          tipo="tel"
          valor={formulario.celular}
          aoMudar={(valor) => {
            mudar('celular', formatarCelular(valor))
            setNoveColocado(false)
          }}
          aoSair={completarOCelular}
          aviso={noveColocado ? avisoDoNoveNoCelular : ''}
          erro={errosVisiveis.celular || ''}
          placeholder="(DDD) 9XXXX-XXXX"
          modoDeEntrada="tel"
          autoCompletar="off"
          limite={20}
          opcional
        />
      </div>

      {souEu ? (
        <p className="flex items-start gap-2 text-texto-suave">
          <Info className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
          Para mudar o seu papel ou se desativar, peça a outro dono.
        </p>
      ) : (
        <>
          <fieldset className="flex flex-col gap-1">
            <legend className="mb-1 font-semibold">Papel</legend>
            {papeisDaEquipe.map((papel) => (
              <OpcaoDeEscolha
                key={papel.valor}
                nome="papel-do-profissional"
                valor={papel.valor}
                marcado={formulario.papel === papel.valor}
                aoMarcar={() => mudar('papel', papel.valor)}
                titulo={papel.titulo}
                explicacao={papel.explicacao}
              />
            ))}
          </fieldset>
          {editando && (
            <OpcaoDeEscolha
              tipo="checkbox"
              nome="profissional-ativo"
              valor="ativo"
              marcado={formulario.ativo}
              aoMarcar={() => mudar('ativo', !formulario.ativo)}
              titulo="Ativo"
              explicacao="Aparece na vitrine, recebe agendamentos e entra no app. Desativado perde o acesso na hora."
            />
          )}
        </>
      )}

      {editando && profissional.ativo && (
        <FotoDoProfissional
          profissionalId={id}
          nome={profissional.nome}
          caminho={profissional.foto_url}
          titulo="Foto"
          aoMudarCaminho={(caminho) => setProfissional({ ...profissional, foto_url: caminho })}
          aoAvisar={(mensagem) => setAviso({ id: Date.now(), tipo: 'sucesso', mensagem })}
          aoRecarregar={() => setVersao(versao + 1)}
        />
      )}

      {editando ? (
        <AcessoDoProfissional
          key={profissional.acesso + (profissional.convidado_em || '')}
          profissional={profissional}
          aoMudar={(mensagem) => {
            setAviso({ id: Date.now(), tipo: 'sucesso', mensagem })
            setVersao(versao + 1)
          }}
        />
      ) : (
        <p className="flex items-start gap-2 text-texto-suave">
          <Info className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
          Depois de cadastrar, convide por e-mail e marque os serviços que ele faz.
        </p>
      )}

      {editando && (
        <section className="flex flex-col gap-2" aria-labelledby="titulo-comissao-do-profissional">
          <h2 id="titulo-comissao-do-profissional" className="flex items-center gap-2 text-xl font-semibold">
            <HandCoins className="size-5 shrink-0 text-destaque" aria-hidden="true" />
            Comissão
          </h2>
          {regras && (
            <p className="text-texto-suave">
              {textoDaRegra(
                (regras.find((regra) => regra.servicoId === null) || { percentual: null }).percentual,
                regras.filter((regra) => regra.servicoId !== null).length,
              )}
            </p>
          )}
          <Botao para={'/salao/configuracoes/equipe/' + id + '/comissao'} variante="secundario" larguraTotal>
            Mudar comissão
          </Botao>
        </section>
      )}

      {editando && profissional.ativo && (
        <div className="flex flex-col gap-2">
          <p className="text-texto-suave">Marque os serviços que ele faz e os dias e horas em que atende:</p>
          <div className="grid grid-cols-2 gap-2">
            <Botao para="/salao/servicos" variante="secundario">
              Serviços
            </Botao>
            <Botao para="/salao/configuracoes/horarios" variante="secundario">
              Horários
            </Botao>
          </div>
        </div>
      )}

      <RodapeFixo>
        {erroGeral && <MensagemErro texto={erroGeral} />}
        <Botao larguraTotal grande carregando={salvando} aoClicar={salvar}>
          {salvando ? 'Salvando...' : editando ? 'Salvar dados' : 'Cadastrar profissional'}
        </Botao>
      </RodapeFixo>

      <Dialogo
        aberto={bloqueio.state === 'blocked'}
        titulo="Sair sem salvar?"
        aoFechar={() => {
          if (bloqueio.state === 'blocked') bloqueio.reset()
        }}
      >
        <p className="text-texto-suave">O que você mudou vai ser perdido.</p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal aoClicar={() => bloqueio.reset()}>
            Continuar editando
          </Botao>
          <Botao variante="perigo" larguraTotal aoClicar={() => bloqueio.proceed()}>
            Sair sem salvar
          </Botao>
        </div>
      </Dialogo>
      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default FormularioDeProfissional
