import { useEffect, useRef, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { ImagePlus, ShieldCheck, Upload, X } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import {
  buscarAtendimentoDaFoto,
  enviarFotoDaGaleria,
  listarGaleriaDoSalao,
  listarProfissionaisAtivos,
  listarServicosComVariacoes,
} from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { comprimirFoto, limiteDaLegenda, novoNomeDeArquivo, quantasCabem, textoDoEnvio } from '../../utils/fotos.js'
import { formatarDataCurta } from '../../utils/formatos.js'
import { partesEmSaoPaulo } from '../../utils/fuso.js'
import { papelLogado, profissionalLogado } from '../../utils/sessao.js'

const errosDoEnvio = {
  galeria_cheia: 'A galeria chegou a 60 fotos. Apague alguma para enviar outra.',
  autorizacao_obrigatoria: 'Confirme a autorização do cliente antes de enviar.',
  atendimento_cancelado: 'Atendimento cancelado ou com falta não recebe fotos.',
  cliente_nao_encontrado: 'Os dados deste cliente foram removidos.',
  sem_permissao: 'Você não pode enviar fotos para este atendimento.',
  sem_internet: 'Sem conexão com a internet. As fotos continuam aqui para tentar de novo.',
}

const classeDoSeletor = 'min-h-12 w-full rounded-xl border-2 border-texto-suave bg-superficie px-4 text-texto'

function atendimentoServe(atendimento, dono, idLogado) {
  if (!atendimento || atendimento.cliente.removido_em) return false
  if (atendimento.status !== 'agendado' && atendimento.status !== 'concluido') return false
  return dono || atendimento.profissional_id === idLogado
}

function EnviarFotos() {
  const navegar = useNavigate()
  const [parametros] = useSearchParams()
  const agendamentoId = Number(parametros.get('agendamento')) || null
  const entrada = useRef(null)
  const dono = papelLogado() === 'dono'
  const idLogado = profissionalLogado()

  const [dados, setDados] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [fotos, setFotos] = useState([])
  const [preparando, setPreparando] = useState(false)
  const [avisoDaEscolha, setAvisoDaEscolha] = useState('')
  const [legenda, setLegenda] = useState('')
  const [servicoId, setServicoId] = useState('')
  const [profissionalId, setProfissionalId] = useState(idLogado ? String(idLogado) : '')
  const [autorizada, setAutorizada] = useState(false)
  const [tentou, setTentou] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [andamento, setAndamento] = useState('')
  const [erroDoEnvio, setErroDoEnvio] = useState('')
  const previas = useRef([])

  useEffect(() => {
    let ativo = true
    async function carregar() {
      try {
        const [galeria, servicos, profissionais, atendimento] = await Promise.all([
          listarGaleriaDoSalao(),
          listarServicosComVariacoes(),
          listarProfissionaisAtivos(),
          agendamentoId ? buscarAtendimentoDaFoto(agendamentoId) : null,
        ])
        if (ativo) {
          setDados({ total: galeria.length, servicos, profissionais, atendimento })
          setErroAoCarregar(null)
        }
      } catch (problema) {
        if (ativo) setErroAoCarregar(codigoDoProblema(problema))
      }
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [agendamentoId, tentativa])

  useEffect(() => {
    const lista = previas.current
    return () => lista.forEach((endereco) => URL.revokeObjectURL(endereco))
  }, [])

  if (erroAoCarregar) return <ErroAoCarregar codigo={erroAoCarregar} aoTentarDeNovo={() => setTentativa(tentativa + 1)} />

  if (!dados) {
    return (
      <div className="flex flex-col gap-3" aria-hidden="true">
        <Esqueleto classes="h-12 w-full" />
        <Esqueleto classes="h-24 w-full" />
        <Esqueleto classes="h-12 w-full" />
      </div>
    )
  }

  if (agendamentoId && !atendimentoServe(dados.atendimento, dono, idLogado)) {
    return (
      <div className="flex flex-col gap-3">
        <MensagemErro texto="Este atendimento não recebe fotos." />
        <Botao para="/salao/galeria" variante="secundario" larguraTotal>
          Ir para a galeria
        </Botao>
      </div>
    )
  }

  const atendimento = agendamentoId ? dados.atendimento : null
  const cabem = quantasCabem(dados.total, fotos.length)
  const escolherQuem = dono && !atendimento && dados.profissionais.length > 1
  const quemAtendeu = atendimento ? dados.profissionais.find((item) => item.id === atendimento.profissional_id) : null

  async function escolher(evento) {
    const arquivos = Array.from(evento.target.files || [])
    evento.target.value = ''
    if (arquivos.length === 0) return
    const usar = arquivos.slice(0, cabem)
    setPreparando(true)
    setAvisoDaEscolha('')
    setErroDoEnvio('')
    const novas = []
    let falharam = 0
    for (const arquivo of usar) {
      try {
        const comprimida = await comprimirFoto(arquivo)
        const previa = URL.createObjectURL(comprimida.miniatura)
        previas.current.push(previa)
        novas.push({ id: novoNomeDeArquivo(), previa, comprimida })
      } catch {
        falharam++
      }
    }
    setFotos((atuais) => [...atuais, ...novas])
    setPreparando(false)
    const avisos = []
    if (falharam === 1) avisos.push('Não conseguimos abrir 1 foto. Tente outra.')
    if (falharam > 1) avisos.push('Não conseguimos abrir ' + falharam + ' fotos. Tente outras.')
    if (arquivos.length > usar.length) avisos.push('Cabiam só ' + usar.length + ' agora; as outras ficaram de fora.')
    setAvisoDaEscolha(avisos.join(' '))
  }

  function tirar(id) {
    setFotos(fotos.filter((foto) => foto.id !== id))
  }

  async function enviar() {
    setTentou(true)
    setErroDoEnvio('')
    if (fotos.length === 0 || !autorizada) return
    setEnviando(true)
    const restantes = []
    let enviadas = 0
    let erro = ''
    for (const [posicao, foto] of fotos.entries()) {
      if (erro === 'galeria_cheia') {
        restantes.push(foto)
        continue
      }
      setAndamento('Enviando ' + (posicao + 1) + ' de ' + fotos.length + '…')
      const resultado = await enviarFotoDaGaleria(foto.comprimida, {
        legenda: legenda.trim(),
        servicoId: servicoId ? Number(servicoId) : null,
        profissionalId: escolherQuem && profissionalId ? Number(profissionalId) : null,
        agendamentoId: atendimento ? atendimento.id : null,
        autorizada,
      })
      if (resultado.erro) {
        erro = resultado.erro
        restantes.push(foto)
      } else {
        enviadas++
      }
    }
    setEnviando(false)
    setAndamento('')
    if (restantes.length === 0) {
      navegar('/salao/galeria', { state: { aviso: enviadas === 1 ? '1 foto enviada.' : enviadas + ' fotos enviadas.' } })
      return
    }
    setFotos(restantes)
    setDados({ ...dados, total: dados.total + enviadas })
    const inicio = enviadas > 0 ? enviadas + ' enviada' + (enviadas === 1 ? '' : 's') + '. ' : ''
    setErroDoEnvio(inicio + (errosDoEnvio[erro] || 'Não conseguimos enviar ' + (restantes.length === 1 ? '1 foto' : restantes.length + ' fotos') + '. Tente de novo.'))
  }

  const faltaFoto = tentou && fotos.length === 0
  const faltaAutorizacao = tentou && !autorizada

  return (
    <>
      {atendimento && (
        <p className="rounded-2xl border-2 border-borda p-3">
          Do atendimento de <span className="font-semibold">{atendimento.cliente.nome}</span> ·{' '}
          {formatarDataCurta(partesEmSaoPaulo(atendimento.inicio).data)}
          {quemAtendeu ? ' · com ' + quemAtendeu.nome : ''}
        </p>
      )}

      <section className="flex flex-col gap-3" aria-labelledby="titulo-das-fotos">
        <h2 id="titulo-das-fotos" className="text-xl font-semibold">
          Fotos
        </h2>
        <input
          ref={entrada}
          type="file"
          accept="image/*"
          multiple
          onChange={escolher}
          className="sr-only"
          tabIndex={-1}
          aria-hidden="true"
        />
        {fotos.length > 0 && (
          <ul className="grid grid-cols-3 gap-2">
            {fotos.map((foto, posicao) => (
              <li key={foto.id} className="relative">
                <img src={foto.previa} alt={'Foto ' + (posicao + 1)} className="aspect-square w-full rounded-xl bg-borda object-cover" />
                <button
                  type="button"
                  onClick={() => tirar(foto.id)}
                  disabled={enviando}
                  aria-label={'Tirar a foto ' + (posicao + 1)}
                  className="absolute top-0 right-0 flex size-12 items-center justify-center"
                >
                  <span className="flex size-8 items-center justify-center rounded-full bg-superficie text-texto shadow">
                    <X className="size-5" aria-hidden="true" />
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {cabem > 0 ? (
          <Botao variante="secundario" larguraTotal carregando={preparando} desabilitado={enviando} aoClicar={() => entrada.current.click()}>
            {!preparando && <ImagePlus className="size-5" aria-hidden="true" />}
            {preparando ? 'Preparando as fotos…' : fotos.length === 0 ? 'Escolher fotos' : 'Escolher mais fotos'}
          </Botao>
        ) : (
          <p className="text-texto-suave">{fotos.length > 0 ? 'Este envio já está completo.' : 'A galeria está cheia.'}</p>
        )}
        <p className="text-texto-suave">
          Até 10 por vez. As fotos são reduzidas no celular antes de enviar.
        </p>
        {avisoDaEscolha && <MensagemErro texto={avisoDaEscolha} />}
        {faltaFoto && <MensagemErro texto="Escolha pelo menos uma foto." />}
      </section>

      <CampoTexto
        id="foto-legenda"
        rotulo="Legenda"
        opcional
        valor={legenda}
        aoMudar={setLegenda}
        placeholder="Ex.: degradê com risco na lateral"
        ajuda="Vale para todas as fotos deste envio."
        limite={limiteDaLegenda}
      />

      <div className="flex flex-col gap-1">
        <label htmlFor="foto-servico" className="font-medium">
          Serviço <span className="font-normal text-texto-suave">(opcional)</span>
        </label>
        <select id="foto-servico" value={servicoId} onChange={(evento) => setServicoId(evento.target.value)} className={classeDoSeletor}>
          <option value="">Nenhum</option>
          {dados.servicos.map((servico) => (
            <option key={servico.id} value={servico.id}>
              {servico.nome}
            </option>
          ))}
        </select>
      </div>

      {escolherQuem && (
        <div className="flex flex-col gap-1">
          <label htmlFor="foto-profissional" className="font-medium">
            Quem fez
          </label>
          <select
            id="foto-profissional"
            value={profissionalId}
            onChange={(evento) => setProfissionalId(evento.target.value)}
            className={classeDoSeletor}
          >
            {dados.profissionais.map((profissional) => (
              <option key={profissional.id} value={profissional.id}>
                {profissional.nome}
              </option>
            ))}
          </select>
        </div>
      )}

      <section
        className={`flex flex-col gap-2 rounded-2xl border-2 p-3 ${faltaAutorizacao ? 'border-perigo' : 'border-borda'}`}
        aria-labelledby="titulo-da-autorizacao"
      >
        <h2 id="titulo-da-autorizacao" className="flex items-center gap-2 font-semibold">
          <ShieldCheck className="size-5 shrink-0 text-principal" aria-hidden="true" />
          Autorização do cliente
        </h2>
        <p className="text-texto-suave">As fotos ficam públicas na vitrine do salão.</p>
        <label className="flex min-h-12 cursor-pointer items-center gap-3">
          <input
            type="checkbox"
            checked={autorizada}
            onChange={(evento) => setAutorizada(evento.target.checked)}
            aria-invalid={faltaAutorizacao ? true : undefined}
            className="size-6 shrink-0 accent-principal"
          />
          O cliente autorizou mostrar estas fotos, ou o rosto dele não aparece.
        </label>
        {faltaAutorizacao && <MensagemErro texto="Confirme a autorização antes de enviar." />}
      </section>

      {erroDoEnvio && <MensagemErro texto={erroDoEnvio} />}
      <p className="sr-only" role="status">
        {andamento}
      </p>

      <Botao larguraTotal grande carregando={enviando} desabilitado={preparando} aoClicar={enviar}>
        {!enviando && <Upload className="size-5" aria-hidden="true" />}
        {enviando ? andamento : fotos.length > 0 ? textoDoEnvio(fotos.length) : 'Enviar fotos'}
      </Botao>
    </>
  )
}

export default EnviarFotos
