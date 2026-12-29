import { useCallback, useEffect, useId, useRef, useState } from 'react'
import { Camera } from 'lucide-react'
import AlbumDoCorte from './AlbumDoCorte.jsx'
import Botao from './Botao.jsx'
import BotaoDasFotos from './BotaoDasFotos.jsx'
import MensagemErro from './MensagemErro.jsx'
import { adicionarFotoDoCorte, listarFotosDoCorte, tirarFotoDoCorte } from '../data/consultas.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import { comprimirFotoDoCorte } from '../utils/fotos.js'
import {
  avisoDoLimite,
  chegouNoLimite,
  linhaDoPrazo,
  mensagemDasFotosDoCorte,
  mexeNasFotosDoCorte,
  recebeFotoDoCorte,
} from '../utils/fotosDoCorte.js'
import { papelLogado, profissionalLogado } from '../utils/sessao.js'

function FotosDoCorte({ agendamento, aoMudar }) {
  const entrada = useRef(null)
  const idDoTitulo = useId()
  const [fotos, setFotos] = useState(null)
  const [versao, setVersao] = useState(0)
  const [enviando, setEnviando] = useState(false)
  const [erro, setErro] = useState('')
  const [aberto, setAberto] = useState(false)
  const [agora] = useState(() => Date.now())
  const id = agendamento.id
  const carregar = useCallback(() => listarFotosDoCorte(id), [id])

  useEffect(() => {
    let ativo = true
    carregar()
      .then((lista) => {
        if (ativo) setFotos(lista)
      })
      .catch(() => {
        if (ativo) setFotos((atuais) => atuais || [])
      })
    return () => {
      ativo = false
    }
  }, [carregar, versao])

  if (!fotos) return null

  const eu = { papel: papelLogado(), profissionalId: profissionalLogado(), agora }
  const recebe = recebeFotoDoCorte(agendamento, eu)
  const mexe = mexeNasFotosDoCorte(agendamento, eu)
  const cheio = chegouNoLimite(fotos)
  if (fotos.length === 0 && !recebe) return null

  async function escolher(evento) {
    const arquivo = evento.target.files && evento.target.files[0]
    evento.target.value = ''
    if (!arquivo) return
    setErro('')
    setEnviando(true)
    let reduzida
    try {
      reduzida = await comprimirFotoDoCorte(arquivo)
    } catch (problema) {
      setEnviando(false)
      setErro(mensagemDasFotosDoCorte(problema && problema.message === 'grande_demais' ? 'grande_demais' : 'nao_abriu'))
      return
    }
    const resultado = await adicionarFotoDoCorte(id, reduzida)
    setEnviando(false)
    setVersao((atual) => atual + 1)
    if (resultado.erro) {
      setErro(mensagemDasFotosDoCorte(resultado.erro) || mensagemDoErro(resultado.erro))
      return
    }
    aoMudar({ erro: false, mensagem: 'Foto do corte guardada.' })
  }

  async function tirar(foto) {
    setErro('')
    const resultado = await tirarFotoDoCorte(foto.id)
    setVersao((atual) => atual + 1)
    if (!resultado.erro) aoMudar({ erro: false, mensagem: 'Foto do corte tirada.' })
    return resultado
  }

  return (
    <section aria-labelledby={idDoTitulo} className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3">
      <h3 id={idDoTitulo} className="flex items-center gap-2 text-lg font-semibold">
        <Camera className="size-5 shrink-0 text-principal" aria-hidden="true" />
        Fotos do corte
      </h3>
      {fotos.length > 0 && (
        <>
          <BotaoDasFotos
            texto="Ver fotos do corte"
            total={fotos.length}
            urlMiniatura={fotos[0].urlMiniatura}
            aoAbrir={() => setAberto(true)}
          />
          <p className="text-texto-suave">{linhaDoPrazo}</p>
        </>
      )}
      {recebe && !cheio && (
        <>
          <input
            ref={entrada}
            type="file"
            accept="image/*"
            onChange={escolher}
            className="sr-only"
            tabIndex={-1}
            aria-hidden="true"
          />
          <Botao
            variante="secundario"
            larguraTotal
            carregando={enviando}
            aoClicar={() => entrada.current && entrada.current.click()}
          >
            {!enviando && <Camera className="size-5" aria-hidden="true" />}
            {enviando ? 'Enviando a foto…' : 'Adicionar foto'}
          </Botao>
        </>
      )}
      {recebe && cheio && !erro && <p>{avisoDoLimite}</p>}
      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}
      <AlbumDoCorte
        aberto={aberto}
        subtitulo={agendamento.cliente.nome}
        carregar={carregar}
        aoTirar={mexe ? tirar : null}
        aoFechar={() => setAberto(false)}
      />
    </section>
  )
}

export default FotosDoCorte
