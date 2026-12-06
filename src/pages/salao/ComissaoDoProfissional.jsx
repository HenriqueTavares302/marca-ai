import { useEffect, useRef, useState } from 'react'
import { useBlocker, useNavigate, useParams } from 'react-router-dom'
import { Info } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import RodapeFixo from '../../components/RodapeFixo.jsx'
import {
  listarEquipe,
  listarRegrasDeComissao,
  listarServicosParaComissao,
  salvarComissaoDoProfissional,
} from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import {
  dadosDasRegras,
  errosDasRegras,
  formularioDasRegras,
  mensagemDoErroDaComissao,
} from '../../utils/comissao.js'
import { papelLogado } from '../../utils/sessao.js'

function servicosDaTela(servicos, formulario) {
  const comRegra = new Set(Object.keys(formulario.porServico).map(Number))
  const feitos = servicos.filter((servico) => servico.ativo && servico.faz)
  const base = feitos.length > 0 ? feitos : servicos.filter((servico) => servico.ativo)
  const ids = new Set(base.map((servico) => servico.id))
  return [...base, ...servicos.filter((servico) => !ids.has(servico.id) && comRegra.has(servico.id))]
}

function ComissaoDoProfissional() {
  const ehDono = papelLogado() === 'dono'
  const params = useParams()
  const navegar = useNavigate()
  const id = Number(params.id)
  const [dados, setDados] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [formulario, setFormulario] = useState({ padrao: '', porServico: {} })
  const [inicial, setInicial] = useState('')
  const [tentouSalvar, setTentouSalvar] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [erroGeral, setErroGeral] = useState('')
  const saindoDeProposito = useRef(false)

  useEffect(() => {
    if (!ehDono) return
    let ativo = true
    Promise.all([listarEquipe(), listarRegrasDeComissao(id), listarServicosParaComissao(id)])
      .then(([equipe, regras, servicos]) => {
        if (!ativo) return
        const profissional = equipe.find((item) => item.id === id) || null
        const preenchido = formularioDasRegras(regras)
        setDados({ profissional, servicos })
        setFormulario(preenchido)
        setInicial(JSON.stringify(preenchido))
      })
      .catch((problema) => {
        if (ativo) setErroAoCarregar(codigoDoProblema(problema))
      })
    return () => {
      ativo = false
    }
  }, [ehDono, id, tentativa])

  const sujo = inicial !== '' && JSON.stringify(formulario) !== inicial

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

  function mudarServico(servicoId, valor) {
    setFormulario((atual) => ({ ...atual, porServico: { ...atual.porServico, [servicoId]: valor } }))
  }

  async function salvar() {
    setTentouSalvar(true)
    setErroGeral('')
    const encontrados = errosDasRegras(formulario)
    const primeiro = Object.keys(encontrados)[0]
    if (primeiro) {
      const elemento = document.getElementById('campo-comissao-' + primeiro)
      if (elemento) {
        elemento.scrollIntoView({ block: 'center' })
        elemento.focus({ preventScroll: true })
      }
      return
    }
    const pedido = dadosDasRegras(formulario)
    setSalvando(true)
    const resultado = await salvarComissaoDoProfissional(id, pedido.padrao, pedido.porServico)
    setSalvando(false)
    if (resultado.erro) {
      setErroGeral(mensagemDoErroDaComissao(resultado.erro) || 'Não conseguimos salvar. Tente de novo.')
      return
    }
    saindoDeProposito.current = true
    navegar('/salao/configuracoes/equipe/' + id, { replace: true, state: { aviso: 'Comissão salva.' } })
  }

  if (!ehDono) {
    return (
      <Card>
        <p>Só o dono configura as comissões.</p>
      </Card>
    )
  }

  if (erroAoCarregar) {
    return (
      <ErroAoCarregar
        codigo={erroAoCarregar}
        aoTentarDeNovo={() => {
          setErroAoCarregar(null)
          setTentativa(tentativa + 1)
        }}
      />
    )
  }

  if (!dados) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando
        </p>
        <Esqueleto classes="h-12 w-full" />
        <Esqueleto classes="h-32 w-full" />
      </>
    )
  }

  if (!dados.profissional) {
    return (
      <Card>
        <p className="font-semibold">Profissional não encontrado.</p>
        <Botao para="/salao/configuracoes/equipe" variante="secundario">
          Ver a equipe
        </Botao>
      </Card>
    )
  }

  const erros = tentouSalvar ? errosDasRegras(formulario) : {}
  const lista = servicosDaTela(dados.servicos, formulario)

  return (
    <>
      <p className="text-xl font-semibold break-words">{dados.profissional.nome}</p>
      <p className="flex items-start gap-2 text-texto-suave">
        <Info className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
        A comissão é calculada sobre o valor cobrado de cada atendimento concluído. Mudar aqui vale para os próximos; o que já foi
        concluído não muda.
      </p>

      <CampoTexto
        id="campo-comissao-padrao"
        rotulo="Comissão padrão (%)"
        valor={formulario.padrao}
        aoMudar={(valor) => setFormulario((atual) => ({ ...atual, padrao: valor }))}
        ajuda="Vale para todos os serviços. Vazio é sem comissão."
        erro={erros.padrao || ''}
        placeholder="Ex.: 40"
        modoDeEntrada="decimal"
        autoCompletar="off"
        limite={6}
        opcional
      />

      <section className="flex flex-col gap-3" aria-labelledby="titulo-por-servico">
        <h2 id="titulo-por-servico" className="text-xl font-semibold">
          Percentual diferente por serviço
        </h2>
        <p className="text-texto-suave">Só preencha os serviços que têm outro percentual. Vazio usa o padrão.</p>
        {lista.length === 0 ? (
          <Card>
            <p className="text-texto-suave">O salão ainda não tem serviços ativos.</p>
          </Card>
        ) : (
          <div className="grid grid-cols-1 gap-3 lg:grid-cols-2">
            {lista.map((servico) => (
              <CampoTexto
                key={servico.id}
                id={'campo-comissao-servico-' + servico.id}
                rotulo={servico.nome + ' (%)' + (servico.ativo ? '' : ' · desativado')}
                valor={formulario.porServico[servico.id] ?? ''}
                aoMudar={(valor) => mudarServico(servico.id, valor)}
                erro={erros['servico-' + servico.id] || ''}
                placeholder={formulario.padrao.trim() ? 'Padrão: ' + formulario.padrao : 'Padrão: sem comissão'}
                modoDeEntrada="decimal"
                autoCompletar="off"
                limite={6}
              />
            ))}
          </div>
        )}
      </section>

      <RodapeFixo>
        {erroGeral && <MensagemErro texto={erroGeral} />}
        <Botao larguraTotal grande carregando={salvando} aoClicar={salvar}>
          {salvando ? 'Salvando...' : 'Salvar comissão'}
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
    </>
  )
}

export default ComissaoDoProfissional
