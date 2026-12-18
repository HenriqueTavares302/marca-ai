import { useEffect, useState } from 'react'
import { LogOut, RotateCw, ShieldCheck } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import BotaoTema from '../../components/BotaoTema.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import CodigoDoAutenticador from './CodigoDoAutenticador.jsx'
import EntrarDoAdmin from './EntrarDoAdmin.jsx'
import PainelDoAdmin from './PainelDoAdmin.jsx'
import {
  aoEncerrarSessaoDoAdmin,
  aoPerderAcesso,
  conferirTempoDoAcesso,
  registrarUso,
  reiniciarUso,
  sairDoAdmin,
  situacaoDoAcesso,
} from '../../data/supabase/admin.js'
import { avisoAoEncerrar, mensagemDoAdmin } from '../../utils/admin.js'
import { nomeDaMarca, tituloDaPagina } from '../../utils/marca.js'

const eventosDeUso = ['pointerdown', 'keydown', 'scroll', 'touchstart']

async function lerSituacao() {
  const situacao = await situacaoDoAcesso()
  if (situacao.encerrar) await sairDoAdmin()
  reiniciarUso()
  return situacao
}

function Admin() {
  const [passo, setPasso] = useState('carregando')
  const [fatorId, setFatorId] = useState(null)
  const [aviso, setAviso] = useState('')

  async function conferir() {
    setPasso('carregando')
    const situacao = await lerSituacao()
    setFatorId(situacao.fatorId || null)
    setPasso(situacao.passo)
  }

  async function sairAgora() {
    setPasso('carregando')
    await sairDoAdmin()
    setFatorId(null)
    setAviso('')
    setPasso('entrar')
  }

  useEffect(() => {
    document.title = tituloDaPagina('Admin')
    const robos = document.createElement('meta')
    robos.setAttribute('name', 'robots')
    robos.setAttribute('content', 'noindex, nofollow')
    document.head.appendChild(robos)

    let ativo = true
    let tratando = false

    async function aplicar() {
      const situacao = await lerSituacao()
      if (!ativo) return
      setFatorId(situacao.fatorId || null)
      setPasso(situacao.passo)
    }

    aplicar()

    const pararSessao = aoEncerrarSessaoDoAdmin(() => {
      if (!ativo) return
      setFatorId(null)
      setPasso('entrar')
    })

    const pararAcesso = aoPerderAcesso(async (codigo) => {
      if (tratando || !ativo) return
      tratando = true
      setPasso('carregando')
      if (codigo === 'codigo_vencido') {
        await aplicar()
      } else {
        await sairDoAdmin()
        if (ativo) {
          setFatorId(null)
          setAviso(avisoAoEncerrar(codigo))
          setPasso('entrar')
        }
      }
      tratando = false
    })

    return () => {
      ativo = false
      pararSessao()
      pararAcesso()
      robos.remove()
    }
  }, [])

  const comSessao = passo !== 'entrar' && passo !== 'carregando'

  useEffect(() => {
    if (!comSessao) return
    const verCodigo = passo === 'pronto'
    function marcarUso() {
      if (!registrarUso()) conferirTempoDoAcesso(false)
    }
    function aoVoltarParaAAba() {
      if (document.visibilityState === 'visible') conferirTempoDoAcesso(verCodigo)
    }
    eventosDeUso.forEach((evento) => window.addEventListener(evento, marcarUso, { passive: true, capture: true }))
    document.addEventListener('visibilitychange', aoVoltarParaAAba)
    const relogio = setInterval(() => conferirTempoDoAcesso(verCodigo), 30000)
    return () => {
      eventosDeUso.forEach((evento) => window.removeEventListener(evento, marcarUso, { capture: true }))
      document.removeEventListener('visibilitychange', aoVoltarParaAAba)
      clearInterval(relogio)
    }
  }, [comSessao, passo])

  return (
    <main className="min-h-screen">
      <div className="mx-auto flex max-w-2xl flex-col gap-6 px-4 pt-4 pb-10">
        <div className="flex items-center justify-between gap-3">
          <p className="flex items-center gap-2 font-semibold">
            <ShieldCheck className="size-6 text-destaque" aria-hidden="true" />
            {nomeDaMarca} · Admin
          </p>
          <BotaoTema />
        </div>

        {passo === 'carregando' && (
          <div aria-busy="true" className="flex flex-col gap-3">
            <span className="sr-only">Carregando...</span>
            <Esqueleto classes="h-10 w-2/3" />
            <Esqueleto classes="h-32 w-full" />
          </div>
        )}

        {passo === 'entrar' && (
          <EntrarDoAdmin
            aviso={aviso}
            aoEntrar={() => {
              setAviso('')
              conferir()
            }}
          />
        )}

        {(passo === 'cadastrar' || passo === 'codigo') && (
          <CodigoDoAutenticador cadastrar={passo === 'cadastrar'} fatorId={fatorId} aoConfirmar={conferir} aoSair={sairAgora} />
        )}

        {passo === 'fatores_demais' && (
          <section className="flex flex-col gap-4">
            <h1 className="text-3xl font-semibold">Mais de um autenticador</h1>
            <MensagemErro texto="Esta conta tem mais de um autenticador cadastrado. Siga a recuperação do acesso." />
            <Botao variante="secundario" larguraTotal aoClicar={sairAgora}>
              <LogOut className="size-5" aria-hidden="true" />
              Sair
            </Botao>
          </section>
        )}

        {passo === 'falhou' && (
          <section className="flex flex-col gap-4">
            <h1 className="text-3xl font-semibold">Admin</h1>
            <div role="alert">
              <MensagemErro texto={mensagemDoAdmin('sem_conexao')} />
            </div>
            <Botao larguraTotal aoClicar={conferir}>
              <RotateCw className="size-5" aria-hidden="true" />
              Tentar de novo
            </Botao>
            <Botao variante="secundario" larguraTotal aoClicar={sairAgora}>
              <LogOut className="size-5" aria-hidden="true" />
              Sair
            </Botao>
          </section>
        )}

        {passo === 'pronto' && <PainelDoAdmin aoSair={sairAgora} />}
      </div>
    </main>
  )
}

export default Admin
