import { useState } from 'react'
import { Lock, LockOpen } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import Chip from '../../components/Chip.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import { ligarBloqueio } from '../../data/supabase/admin.js'
import {
  avisoDepoisDoBloqueio,
  avisoDoBloqueioSemMudanca,
  errosDoAcesso,
  explicacaoDoBloqueio,
  gruposDaJanelaDoBloqueio,
  mensagemDoAdmin,
  resumoDoAtraso,
  textoDoCartaoDoBloqueio,
  tituloDaJanelaDoBloqueio,
} from '../../utils/admin.js'

function BloqueioPorAtraso({ ligado, aoBuscarSaloes }) {
  const [janela, setJanela] = useState(null)
  const [preparando, setPreparando] = useState(false)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const [mensagem, setMensagem] = useState('')

  function mostrarErro(codigo) {
    if (!errosDoAcesso.includes(codigo)) setErro(mensagemDoAdmin(codigo))
  }

  async function abrir() {
    if (preparando || enviando) return
    const ligar = !ligado
    setErro('')
    setMensagem('')
    setPreparando(true)
    const resultado = await aoBuscarSaloes()
    setPreparando(false)
    if (resultado.erro) return mostrarErro(resultado.erro)
    if (resultado.bloqueioLigado === ligar) return setMensagem(avisoDoBloqueioSemMudanca)
    setJanela({ ligar, grupos: gruposDaJanelaDoBloqueio(resultado.dados, ligar) })
  }

  async function confirmar(evento) {
    evento.preventDefault()
    if (enviando || !janela) return
    const ligar = janela.ligar
    setErro('')
    setEnviando(true)
    const resultado = await ligarBloqueio(ligar)
    if (resultado.erro === 'sem_mudanca') {
      await aoBuscarSaloes()
      setEnviando(false)
      setJanela(null)
      return setMensagem(avisoDoBloqueioSemMudanca)
    }
    if (resultado.erro) {
      setEnviando(false)
      return mostrarErro(resultado.erro)
    }
    await aoBuscarSaloes()
    setEnviando(false)
    setJanela(null)
    setMensagem(avisoDepoisDoBloqueio(ligar))
  }

  return (
    <div className="flex flex-col gap-3 rounded-2xl border-2 border-borda bg-superficie p-4">
      <div className="flex flex-wrap items-center gap-2">
        <h2 className="text-xl font-semibold">Bloqueio por atraso</h2>
        <Chip variante={ligado ? 'perigo' : 'neutro'}>{ligado ? 'Ligado' : 'Desligado'}</Chip>
      </div>
      <p className="text-texto-suave">{textoDoCartaoDoBloqueio(ligado)}</p>

      {mensagem && (
        <p role="status" className="font-semibold text-principal">
          {mensagem}
        </p>
      )}

      {erro && !janela && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}

      <Botao variante="secundario" carregando={preparando} aoClicar={abrir}>
        {!preparando && (ligado ? <LockOpen className="size-5" aria-hidden="true" /> : <Lock className="size-5" aria-hidden="true" />)}
        {ligado ? 'Desligar' : 'Ligar'}
      </Botao>

      <Dialogo aberto={janela !== null} titulo={janela ? tituloDaJanelaDoBloqueio(janela.ligar) : ''} aoFechar={() => setJanela(null)}>
        {janela && (
          <form noValidate onSubmit={confirmar} className="flex flex-col gap-4">
            <p className="text-texto-suave">{explicacaoDoBloqueio(janela.ligar)}</p>
            <p className="font-semibold">{resumoDoAtraso(janela.grupos)}</p>
            {janela.grupos.map((grupo) => (
              <section key={grupo.chave} className="flex flex-col gap-1">
                <h3 className="font-semibold">{grupo.titulo}</h3>
                <ul className="list-disc pl-5">
                  {grupo.nomes.map((nome, indice) => (
                    <li key={nome + indice}>{nome}</li>
                  ))}
                </ul>
              </section>
            ))}

            {erro && (
              <div role="alert">
                <MensagemErro texto={erro} />
              </div>
            )}

            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setJanela(null)}>
                Voltar
              </Botao>
              <Botao tipo="submit" larguraTotal carregando={enviando}>
                {janela.ligar ? 'Ligar o bloqueio' : 'Desligar o bloqueio'}
              </Botao>
            </div>
          </form>
        )}
      </Dialogo>
    </div>
  )
}

export default BloqueioPorAtraso
