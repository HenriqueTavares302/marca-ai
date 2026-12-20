import { useEffect, useState } from 'react'
import { ChevronRight, KeyRound, LogOut, RotateCw } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import AvisosDoAsaas from './AvisosDoAsaas.jsx'
import BloqueioPorAtraso from './BloqueioPorAtraso.jsx'
import SalaoDoAdmin from './SalaoDoAdmin.jsx'
import SituacaoDoSalao from './SituacaoDoSalao.jsx'
import TrocarSenhaDoAdmin from './TrocarSenhaDoAdmin.jsx'
import { listarSaloesDoAdmin } from '../../data/supabase/admin.js'
import { errosDoAcesso, mensagemDoAdmin, ordenarSaloes } from '../../utils/admin.js'

function PainelDoAdmin({ aoSair }) {
  const [saloes, setSaloes] = useState(null)
  const [bloqueioLigado, setBloqueioLigado] = useState(false)
  const [cobranca, setCobranca] = useState({ ligada: false, ambiente: '', avisos: 0 })
  const [carregando, setCarregando] = useState(true)
  const [erro, setErro] = useState('')
  const [escolhido, setEscolhido] = useState(null)
  const [versao, setVersao] = useState(0)
  const [trocandoSenha, setTrocandoSenha] = useState(false)

  useEffect(() => {
    let ativo = true
    async function carregar() {
      const resultado = await listarSaloesDoAdmin()
      if (!ativo) return
      setCarregando(false)
      if (resultado.erro) {
        if (!errosDoAcesso.includes(resultado.erro)) setErro(mensagemDoAdmin(resultado.erro))
        return
      }
      setErro('')
      setSaloes(ordenarSaloes(resultado.dados))
      setBloqueioLigado(resultado.bloqueioLigado)
      setCobranca({ ligada: resultado.cobrancaLigada, ambiente: resultado.ambienteDaCobranca, avisos: resultado.avisosDoAsaas })
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [versao])

  async function buscarSaloes() {
    const resultado = await listarSaloesDoAdmin()
    if (!resultado.erro) {
      setSaloes(ordenarSaloes(resultado.dados))
      setBloqueioLigado(resultado.bloqueioLigado)
      setCobranca({ ligada: resultado.cobrancaLigada, ambiente: resultado.ambienteDaCobranca, avisos: resultado.avisosDoAsaas })
    }
    return resultado
  }

  function atualizar() {
    setCarregando(true)
    setErro('')
    setVersao(versao + 1)
  }

  const salao = escolhido && saloes ? saloes.find((item) => item.salao_id === escolhido) : null

  if (trocandoSenha) {
    return <TrocarSenhaDoAdmin aoVoltar={() => setTrocandoSenha(false)} />
  }

  if (salao) {
    return <SalaoDoAdmin salao={salao} aoMudar={atualizar} aoVoltar={() => setEscolhido(null)} />
  }

  return (
    <section className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-semibold">Salões{saloes ? ' (' + saloes.length + ')' : ''}</h1>
        <div className="flex flex-wrap gap-2">
          <Botao variante="secundario" carregando={carregando} aoClicar={atualizar}>
            {!carregando && <RotateCw className="size-5" aria-hidden="true" />}
            Atualizar
          </Botao>
          <Botao variante="secundario" aoClicar={() => setTrocandoSenha(true)}>
            <KeyRound className="size-5" aria-hidden="true" />
            Trocar a senha
          </Botao>
          <Botao variante="secundario" aoClicar={aoSair}>
            <LogOut className="size-5" aria-hidden="true" />
            Sair
          </Botao>
        </div>
      </div>

      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}

      {!saloes && carregando && (
        <div aria-busy="true" className="flex flex-col gap-3">
          <span className="sr-only">Carregando os salões...</span>
          <Esqueleto classes="h-28 w-full" />
          <Esqueleto classes="h-28 w-full" />
        </div>
      )}

      {saloes && (
        <AvisosDoAsaas ligada={cobranca.ligada} ambiente={cobranca.ambiente} quantos={cobranca.avisos} aoMudar={buscarSaloes} />
      )}

      {saloes && <BloqueioPorAtraso ligado={bloqueioLigado} aoBuscarSaloes={buscarSaloes} />}

      {saloes && saloes.length === 0 && <p className="text-texto-suave">Nenhum salão cadastrado.</p>}

      {saloes && saloes.length > 0 && (
        <ul className="flex flex-col gap-3">
          {saloes.map((item) => (
            <li key={item.salao_id}>
              <button
                type="button"
                onClick={() => setEscolhido(item.salao_id)}
                className="flex w-full items-center gap-3 rounded-2xl border-2 border-borda bg-superficie p-4 text-left"
              >
                <span className="flex min-w-0 flex-1 flex-col gap-1">
                  <span className="text-lg font-semibold">{item.nome}</span>
                  <span className="text-texto-suave break-all">/{item.slug}</span>
                  <SituacaoDoSalao salao={item} />
                </span>
                <ChevronRight className="size-5 shrink-0 text-texto-suave" aria-hidden="true" />
              </button>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

export default PainelDoAdmin
