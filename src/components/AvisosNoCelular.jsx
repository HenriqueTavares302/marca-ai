import { useEffect, useState } from 'react'
import { Bell, BellOff, BellRing, LoaderCircle } from 'lucide-react'
import Botao from './Botao.jsx'
import PainelParaInstalar from './PainelParaInstalar.jsx'
import { buscarAvisosDaEquipe, desligarAvisosDaEquipe, ligarAvisosDaEquipe, salvarAvisosDeTodos } from '../data/consultas.js'
import { inscreverEsteAparelho, inscricaoDoAparelho, lembretesConfigurados, situacaoDoAparelho } from '../utils/lembretes.js'

const avisos = {
  iphone: 'No iPhone, os avisos só chegam com o app instalado na tela de início.',
  sem_suporte: 'Este navegador não recebe avisos.',
  bloqueado: 'As notificações estão bloqueadas neste aparelho. Libere nas configurações do navegador para receber os avisos.',
}

const errosAoLigar = {
  bloqueado: avisos.bloqueado,
  sem_permissao: 'Para receber os avisos, toque em "Permitir" quando o celular perguntar.',
}

function AvisosNoCelular({ dono }) {
  const configurado = lembretesConfigurados()
  const [estado, setEstado] = useState('carregando')
  const [endpoint, setEndpoint] = useState(null)
  const [deTodos, setDeTodos] = useState(null)
  const [erro, setErro] = useState('')
  const [salvando, setSalvando] = useState(false)
  const [salvandoTodos, setSalvandoTodos] = useState(false)
  const [instalarAberto, setInstalarAberto] = useState(false)
  const [tentativa, setTentativa] = useState(0)

  useEffect(() => {
    if (!configurado) return
    let ativo = true
    async function conferir() {
      const situacao = situacaoDoAparelho()
      try {
        const inscricao = situacao === 'pronto' ? await inscricaoDoAparelho() : null
        const dados = await buscarAvisosDaEquipe(inscricao ? inscricao.endpoint : null)
        if (!ativo) return
        setEndpoint(inscricao ? inscricao.endpoint : null)
        setDeTodos(dados.avisarDonoDeTodos)
        if (situacao !== 'pronto') setEstado(situacao)
        else setEstado(dados.ligado ? 'ligado' : 'desligado')
      } catch {
        if (ativo) setEstado('erro')
      }
    }
    conferir()
    return () => {
      ativo = false
    }
  }, [configurado, tentativa])

  async function ligar() {
    setSalvando(true)
    setErro('')
    try {
      const pedido = await inscreverEsteAparelho()
      if (pedido.erro) {
        setErro(errosAoLigar[pedido.erro])
        if (pedido.erro === 'bloqueado') setEstado('bloqueado')
        return
      }
      const resultado = await ligarAvisosDaEquipe(pedido.inscricao)
      if (resultado.erro) {
        setErro('Não conseguimos ligar os avisos. Tente de novo.')
        return
      }
      setEndpoint(pedido.inscricao.endpoint)
      setEstado('ligado')
    } catch {
      setErro('Não conseguimos ligar os avisos. Tente de novo.')
    } finally {
      setSalvando(false)
    }
  }

  async function desligar() {
    setSalvando(true)
    setErro('')
    const resultado = await desligarAvisosDaEquipe(endpoint)
    setSalvando(false)
    if (resultado.erro) {
      setErro('Não conseguimos parar os avisos. Tente de novo.')
      return
    }
    setEstado('desligado')
  }

  async function mudarDeTodos(ligado) {
    setSalvandoTodos(true)
    setErro('')
    const resultado = await salvarAvisosDeTodos(ligado)
    setSalvandoTodos(false)
    if (resultado.erro) {
      setErro('Não conseguimos salvar a opção. Tente de novo.')
      return
    }
    setDeTodos(resultado.ligado)
  }

  if (!configurado || estado === 'carregando') return null

  return (
    <section className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4" aria-labelledby="titulo-dos-avisos">
      <h2 id="titulo-dos-avisos" className="text-xl font-semibold">
        Avisos no celular
      </h2>
      <p className="text-texto-suave">
        Receba uma notificação quando um cliente agendar, remarcar, cancelar ou entrar na lista de espera pelo app, mesmo com o app fechado.
      </p>

      {estado === 'erro' ? (
        <div className="flex flex-col gap-2">
          <p className="text-texto-suave">Não conseguimos ver os avisos agora.</p>
          <Botao variante="secundario" aoClicar={() => setTentativa((numero) => numero + 1)}>
            Tentar de novo
          </Botao>
        </div>
      ) : avisos[estado] ? (
        <div className="flex flex-col gap-1">
          <p className="flex items-start gap-2 text-texto-suave">
            <BellOff className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
            {avisos[estado]}
          </p>
          {estado === 'iphone' && (
            <>
              <button
                type="button"
                onClick={() => setInstalarAberto(true)}
                className="min-h-12 self-start px-2 font-semibold text-principal underline underline-offset-4"
              >
                Como instalar
              </button>
              <PainelParaInstalar aberto={instalarAberto} aoFechar={() => setInstalarAberto(false)} area="salao" />
            </>
          )}
        </div>
      ) : estado === 'ligado' ? (
        <div className="flex flex-col gap-2">
          <p className="flex items-center gap-2 font-semibold" role="status">
            <BellRing className="size-5 shrink-0 text-principal" aria-hidden="true" />
            Avisos ligados neste aparelho
          </p>
          <Botao variante="secundario" larguraTotal desabilitado={salvando} aoClicar={desligar}>
            <BellOff className="size-5" aria-hidden="true" />
            Parar de receber neste aparelho
          </Botao>
        </div>
      ) : (
        <button
          type="button"
          onClick={ligar}
          disabled={salvando}
          aria-busy={salvando}
          className="flex min-h-12 w-full items-center justify-center gap-2 rounded-xl border-2 border-principal bg-superficie px-3 font-semibold text-principal disabled:cursor-not-allowed disabled:opacity-50"
        >
          {salvando ? (
            <LoaderCircle className="size-5 shrink-0 animate-spin" aria-hidden="true" />
          ) : (
            <Bell className="size-5 shrink-0" aria-hidden="true" />
          )}
          Receber avisos no celular
        </button>
      )}

      {dono && typeof deTodos === 'boolean' && (
        <div className="flex flex-col gap-1">
          <label className="flex min-h-12 cursor-pointer items-center gap-3">
            <input
              type="checkbox"
              checked={deTodos}
              disabled={salvandoTodos}
              onChange={(evento) => mudarDeTodos(evento.target.checked)}
              className="size-6 shrink-0 accent-principal"
            />
            Avisos de todos os profissionais
          </label>
          <p className="text-texto-suave">Desligado, você recebe só os avisos dos seus atendimentos.</p>
        </div>
      )}

      {erro && (
        <p className="text-perigo" role="alert">
          {erro}
        </p>
      )}
    </section>
  )
}

export default AvisosNoCelular
