import { useEffect, useRef, useState } from 'react'
import { ImagePlus, Save, Trash2 } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import CapaDoSalao from '../../components/CapaDoSalao.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import { enderecoDaCapa, salvarFotoDaCapa, tirarFotoDaCapa } from '../../data/consultas.js'
import { mensagemDoErro } from '../../data/supabase/erros.js'
import { avisoDepoisDaCapa, mensagemDaCapa, textoDaSituacaoDaCapa } from '../../utils/capa.js'
import { comprimirCapa } from '../../utils/fotos.js'

function FotoDaCapa({ nome, descricao, caminho, aoMudarCaminho, aoAvisar, aoRecarregar }) {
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
    return mensagemDaCapa(codigo) || mensagemDoErro(codigo)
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
      const reduzida = await comprimirCapa(arquivo)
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
    const resultado = await salvarFotoDaCapa(escolhida.blob)
    setSalvando(false)
    if (resultado.erro) {
      depoisDoErro(resultado.erro)
      return
    }
    setEscolhida(null)
    aoMudarCaminho(resultado.caminho)
    aoAvisar(avisoDepoisDaCapa('salvar'))
  }

  async function tirar() {
    setErro('')
    setTirando(true)
    const resultado = await tirarFotoDaCapa()
    setTirando(false)
    setConfirmandoTirar(false)
    if (resultado.erro) {
      depoisDoErro(resultado.erro)
      return
    }
    aoMudarCaminho(null)
    aoAvisar(avisoDepoisDaCapa('tirar'))
  }

  const fotoUrl = escolhida ? escolhida.url : caminho ? enderecoDaCapa(caminho) : null
  const ocupado = preparando || salvando || tirando

  return (
    <section className="flex flex-col gap-3">
      <h2 className="text-xl font-semibold">Foto da capa</h2>
      <p className="text-texto-suave">
        Aparece no topo da vitrine, atrás do nome do salão. A foto é reduzida neste aparelho antes de subir.
      </p>
      <CapaDoSalao previa nome={nome} descricao={descricao} fotoUrl={fotoUrl} />
      <p role="status" className="font-medium">
        {preparando ? 'Preparando a foto…' : textoDaSituacaoDaCapa({ temFoto: Boolean(caminho), temPrevia: Boolean(escolhida) })}
      </p>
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
            Salvar foto da capa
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

      <Dialogo aberto={confirmandoTirar} titulo="Tirar a foto da capa?" aoFechar={() => setConfirmandoTirar(false)}>
        <p>A vitrine volta para a capa verde, sem foto.</p>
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

export default FotoDaCapa
