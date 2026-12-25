import { useEffect, useRef, useState } from 'react'
import { ImagePlus, Save, Trash2 } from 'lucide-react'
import Botao from './Botao.jsx'
import Dialogo from './Dialogo.jsx'
import MensagemErro from './MensagemErro.jsx'
import RetratoDoProfissional from './RetratoDoProfissional.jsx'
import { enderecoDaFotoDoProfissional, salvarFotoDoProfissional, tirarFotoDoProfissional } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import { comprimirFotoDoProfissional } from '../utils/fotos.js'
import {
  avisoDepoisDaFoto,
  linhaDaPaginaDoSalao,
  mensagemDaFotoDoProfissional,
  textoDaSituacaoDaFoto,
} from '../utils/fotoDoProfissional.js'

function FotoDoProfissional({ profissionalId, nome, caminho, titulo, aoMudarCaminho, aoAvisar, aoRecarregar }) {
  const entrada = useRef(null)
  const [escolhida, setEscolhida] = useState(null)
  const [preparando, setPreparando] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [tirando, setTirando] = useState(false)
  const [confirmandoTirar, setConfirmandoTirar] = useState(false)
  const [erro, setErro] = useState('')

  useEffect(() => {
    if (!escolhida) return undefined
    return () => URL.revokeObjectURL(escolhida.url)
  }, [escolhida])

  function mensagem(codigo) {
    return mensagemDaFotoDoProfissional(codigo) || mensagemDoErro(codigo)
  }

  function depoisDoErro(codigo) {
    setErro(mensagem(codigo))
    if (codigo === 'sem_mudanca') aoRecarregar()
  }

  async function escolher(evento) {
    const arquivo = evento.target.files && evento.target.files[0]
    evento.target.value = ''
    if (!arquivo) return
    setErro('')
    setPreparando(true)
    try {
      const reduzida = await comprimirFotoDoProfissional(arquivo)
      setEscolhida({ blob: reduzida.blob, url: URL.createObjectURL(reduzida.blob) })
    } catch (problema) {
      setErro(mensagem(problema && problema.message === 'grande_demais' ? 'grande_demais' : 'nao_abriu'))
    }
    setPreparando(false)
  }

  async function salvar() {
    if (!escolhida) return
    setErro('')
    setSalvando(true)
    const resultado = await salvarFotoDoProfissional(profissionalId, escolhida.blob)
    setSalvando(false)
    if (resultado.erro) {
      depoisDoErro(resultado.erro)
      return
    }
    setEscolhida(null)
    aoMudarCaminho(resultado.caminho)
    aoAvisar(avisoDepoisDaFoto('salvar'))
  }

  async function tirar() {
    setErro('')
    setTirando(true)
    const resultado = await tirarFotoDoProfissional(profissionalId)
    setTirando(false)
    setConfirmandoTirar(false)
    if (resultado.erro) {
      depoisDoErro(resultado.erro)
      return
    }
    aoMudarCaminho(null)
    aoAvisar(avisoDepoisDaFoto('tirar'))
  }

  const fotoUrl = escolhida ? escolhida.url : caminho ? enderecoDaFotoDoProfissional(caminho) : null
  const ocupado = preparando || salvando || tirando

  return (
    <section className="flex flex-col gap-3" aria-labelledby="titulo-foto-do-profissional">
      <h2 id="titulo-foto-do-profissional" className="text-xl font-semibold">
        {titulo}
      </h2>
      <p className="text-texto-suave">{linhaDaPaginaDoSalao}</p>
      <div className="flex items-center gap-4">
        <RetratoDoProfissional
          key={fotoUrl || 'sem-foto'}
          nome={nome}
          fotoUrl={fotoUrl}
          classes="size-28 ring-2 ring-destaque ring-offset-2 ring-offset-fundo"
          classesDoTexto="text-3xl font-semibold"
        />
        <p role="status" className="min-w-0 flex-1 font-medium">
          {preparando ? 'Preparando a foto…' : textoDaSituacaoDaFoto({ temFoto: Boolean(caminho), temPrevia: Boolean(escolhida) })}
        </p>
      </div>
      {erro && <MensagemErro texto={erro} />}
      <input
        ref={entrada}
        type="file"
        accept="image/*"
        onChange={escolher}
        className="sr-only"
        tabIndex={-1}
        aria-hidden="true"
      />
      {escolhida ? (
        <div className="flex flex-col gap-2">
          <Botao larguraTotal grande aoClicar={salvar} carregando={salvando}>
            {!salvando && <Save className="size-5" aria-hidden="true" />}
            Salvar foto
          </Botao>
          <Botao variante="secundario" larguraTotal desabilitado={salvando} aoClicar={() => setEscolhida(null)}>
            Cancelar
          </Botao>
        </div>
      ) : (
        <div className="flex flex-col gap-2">
          <Botao
            variante={caminho ? 'secundario' : 'principal'}
            larguraTotal
            carregando={preparando}
            desabilitado={ocupado}
            aoClicar={() => entrada.current && entrada.current.click()}
          >
            {!preparando && <ImagePlus className="size-5" aria-hidden="true" />}
            {caminho ? 'Trocar foto' : 'Escolher foto'}
          </Botao>
          {caminho && (
            <Botao variante="secundario" larguraTotal desabilitado={ocupado} aoClicar={() => setConfirmandoTirar(true)}>
              <Trash2 className="size-5" aria-hidden="true" />
              Tirar foto
            </Botao>
          )}
        </div>
      )}

      <Dialogo aberto={confirmandoTirar} titulo="Tirar a foto?" aoFechar={() => setConfirmandoTirar(false)}>
        <p>No lugar da foto, voltam a aparecer as iniciais do nome.</p>
        <div className="flex flex-col gap-2">
          <Botao variante="secundario" larguraTotal desabilitado={tirando} aoClicar={() => setConfirmandoTirar(false)}>
            Voltar
          </Botao>
          <Botao variante="perigo" larguraTotal carregando={tirando} aoClicar={tirar}>
            Tirar foto
          </Botao>
        </div>
      </Dialogo>
    </section>
  )
}

export default FotoDoProfissional
