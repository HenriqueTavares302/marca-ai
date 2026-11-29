import { useEffect, useState } from 'react'
import { Bell, BellOff, BellRing } from 'lucide-react'
import Botao from './Botao.jsx'
import { desligarLembrete, ligarLembrete, listarLembretesLigados } from '../data/consultas.js'
import { inscreverEsteAparelho, inscricaoDoAparelho, lembretesConfigurados, situacaoDoAparelho } from '../utils/lembretes.js'

const avisos = {
  iphone: 'No iPhone, o lembrete chega com o app instalado na tela de início, que vem numa próxima versão.',
  sem_suporte: 'Este navegador não recebe lembretes.',
  bloqueado: 'As notificações estão bloqueadas neste aparelho. Libere nas configurações do navegador para receber o lembrete.',
}

const errosAoLigar = {
  bloqueado: avisos.bloqueado,
  sem_permissao: 'Para receber o lembrete, toque em "Permitir" quando o celular perguntar.',
  nao_agendado: 'Este horário não recebe mais lembrete.',
  lembretes_demais: 'Este horário já tem lembrete em 3 aparelhos.',
}

function LembreteDoHorario({ agendamentoId }) {
  const configurado = lembretesConfigurados()
  const [estado, setEstado] = useState('carregando')
  const [endpoint, setEndpoint] = useState(null)
  const [erro, setErro] = useState('')
  const [salvando, setSalvando] = useState(false)

  useEffect(() => {
    if (!configurado) return
    let ativo = true
    async function conferir() {
      const situacao = situacaoDoAparelho()
      if (situacao !== 'pronto') {
        if (ativo) setEstado(situacao)
        return
      }
      try {
        const inscricao = await inscricaoDoAparelho()
        const ligados = inscricao ? await listarLembretesLigados(inscricao.endpoint) : []
        if (!ativo) return
        setEndpoint(inscricao ? inscricao.endpoint : null)
        setEstado(ligados.includes(agendamentoId) ? 'ligado' : 'desligado')
      } catch {
        if (ativo) setEstado('desligado')
      }
    }
    conferir()
    return () => {
      ativo = false
    }
  }, [configurado, agendamentoId])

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
      const resultado = await ligarLembrete(agendamentoId, pedido.inscricao)
      if (resultado.erro) {
        setErro(errosAoLigar[resultado.erro] || 'Não conseguimos ligar o lembrete. Tente de novo.')
        return
      }
      setEndpoint(pedido.inscricao.endpoint)
      setEstado('ligado')
    } catch {
      setErro('Não conseguimos ligar o lembrete. Tente de novo.')
    } finally {
      setSalvando(false)
    }
  }

  async function desligar() {
    setSalvando(true)
    setErro('')
    const resultado = await desligarLembrete(agendamentoId, endpoint)
    setSalvando(false)
    if (resultado.erro) {
      setErro('Não conseguimos desligar o lembrete. Tente de novo.')
      return
    }
    setEstado('desligado')
  }

  if (!configurado || estado === 'carregando') return null

  if (avisos[estado]) {
    return (
      <p className="flex items-start gap-2 text-texto-suave">
        <BellOff className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
        {avisos[estado]}
      </p>
    )
  }

  return (
    <div className="flex flex-col gap-2">
      {estado === 'ligado' ? (
        <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border-2 border-principal p-3">
          <p className="flex items-center gap-2 font-semibold" role="status">
            <BellRing className="size-5 shrink-0 text-principal" aria-hidden="true" />
            Lembrete ligado: 1 dia e 2 horas antes
          </p>
          <button
            type="button"
            onClick={desligar}
            disabled={salvando}
            className="min-h-12 px-2 font-semibold text-principal underline underline-offset-4 disabled:opacity-50"
          >
            Desligar
          </button>
        </div>
      ) : (
        <Botao variante="secundario" larguraTotal carregando={salvando} aoClicar={ligar}>
          {!salvando && <Bell className="size-5" aria-hidden="true" />}
          Me lembrar 1 dia e 2 horas antes
        </Botao>
      )}
      {erro && (
        <p className="text-perigo" role="alert">
          {erro}
        </p>
      )}
    </div>
  )
}

export default LembreteDoHorario
