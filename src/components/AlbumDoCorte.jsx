import { useEffect, useState } from 'react'
import { RotateCcw, Trash2 } from 'lucide-react'
import Botao from './Botao.jsx'
import Esqueleto from './Esqueleto.jsx'
import FotoAmpliada from './FotoAmpliada.jsx'
import MensagemErro from './MensagemErro.jsx'
import PainelInferior from './PainelInferior.jsx'
import { codigoDoProblema, mensagemDoErro } from '../data/supabase/erros.js'
import { descricaoDaFotoDoCorte, linhaDoPrazo, mensagemDasFotosDoCorte } from '../utils/fotosDoCorte.js'

function ConteudoDoAlbum({ carregar, aoTirar, aoFechar }) {
  const [fotos, setFotos] = useState(null)
  const [erro, setErro] = useState('')
  const [versao, setVersao] = useState(0)
  const [confirmandoId, setConfirmandoId] = useState(null)
  const [tirando, setTirando] = useState(false)

  useEffect(() => {
    let ativo = true
    carregar()
      .then((lista) => {
        if (ativo) setFotos(lista)
      })
      .catch((problema) => {
        if (ativo) setErro(mensagemDoErro(codigoDoProblema(problema)))
      })
    return () => {
      ativo = false
    }
  }, [carregar, versao])

  async function tirar(foto) {
    setErro('')
    setTirando(true)
    const resultado = await aoTirar(foto)
    setTirando(false)
    setConfirmandoId(null)
    if (resultado.erro) {
      setErro(mensagemDasFotosDoCorte(resultado.erro) || mensagemDoErro(resultado.erro))
      setVersao((atual) => atual + 1)
      return
    }
    const restantes = fotos.filter((item) => item.id !== foto.id)
    if (restantes.length === 0) aoFechar()
    else setFotos(restantes)
  }

  return (
    <>
      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}
      {fotos === null && !erro && (
        <>
          <p className="sr-only" role="status">
            Carregando as fotos
          </p>
          <Esqueleto classes="h-72 w-full" />
        </>
      )}
      {fotos === null && erro && (
        <Botao
          variante="secundario"
          larguraTotal
          aoClicar={() => {
            setErro('')
            setVersao(versao + 1)
          }}
        >
          <RotateCcw className="size-5" aria-hidden="true" />
          Tentar de novo
        </Botao>
      )}
      {fotos && fotos.length === 0 && <p>Estas fotos não estão mais guardadas.</p>}
      {fotos && fotos.length > 0 && (
        <ul className="flex flex-col gap-4">
          {fotos.map((foto, posicao) => (
            <li key={foto.id || posicao} className="flex flex-col gap-2">
              <FotoAmpliada foto={foto} descricao={descricaoDaFotoDoCorte(posicao, fotos.length)} />
              {aoTirar && foto.origem === 'equipe' && confirmandoId !== foto.id && (
                <Botao variante="secundario" larguraTotal desabilitado={tirando} aoClicar={() => setConfirmandoId(foto.id)}>
                  <Trash2 className="size-5" aria-hidden="true" />
                  Tirar foto
                </Botao>
              )}
              {confirmandoId === foto.id && (
                <div className="flex flex-col gap-2 rounded-2xl border-2 border-perigo p-3">
                  <p role="status">
                    <span className="font-semibold">Tirar esta foto?</span> Ela some para o salão e para o cliente. Não dá para
                    desfazer.
                  </p>
                  <div className="grid grid-cols-2 gap-2">
                    <Botao variante="secundario" desabilitado={tirando} aoClicar={() => setConfirmandoId(null)}>
                      Voltar
                    </Botao>
                    <Botao variante="perigo" carregando={tirando} aoClicar={() => tirar(foto)}>
                      Tirar
                    </Botao>
                  </div>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
      {aoTirar && fotos && fotos.length > 0 && <p className="text-texto-suave">{linhaDoPrazo}</p>}
      <Botao variante="secundario" larguraTotal aoClicar={aoFechar}>
        Fechar
      </Botao>
    </>
  )
}

function AlbumDoCorte({ aberto, subtitulo, carregar, aoTirar, aoFechar }) {
  return (
    <PainelInferior aberto={aberto} titulo="Fotos do corte" subtitulo={subtitulo} aoFechar={aoFechar}>
      {aberto && <ConteudoDoAlbum carregar={carregar} aoTirar={aoTirar} aoFechar={aoFechar} />}
    </PainelInferior>
  )
}

export default AlbumDoCorte
