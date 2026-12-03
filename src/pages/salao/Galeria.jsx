import { useEffect, useState } from 'react'
import { useLocation } from 'react-router-dom'
import { Eye, EyeOff, ImagePlus, Images, Trash2 } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import Card from '../../components/Card.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import FotoAmpliada from '../../components/FotoAmpliada.jsx'
import {
  apagarFotoDaGaleria,
  esconderFotoDaGaleria,
  listarGaleriaDoSalao,
  listarProfissionaisAtivos,
  listarServicosComVariacoes,
} from '../../data/consultas.js'
import { codigoDoProblema } from '../../data/supabase/erros.js'
import { descricaoDaFoto, limiteDaGaleria, textoDoContador } from '../../utils/fotos.js'
import { formatarDataCurta } from '../../utils/formatos.js'
import { partesEmSaoPaulo } from '../../utils/fuso.js'
import { papelLogado, profissionalLogado } from '../../utils/sessao.js'

function nomeDe(lista, id) {
  const achado = lista.find((item) => item.id === id)
  return achado ? achado.nome : ''
}

function Galeria() {
  const location = useLocation()
  const [dados, setDados] = useState(null)
  const [erro, setErro] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [aberta, setAberta] = useState(null)
  const [apagando, setApagando] = useState(null)
  const [ocupado, setOcupado] = useState(false)
  const [aviso, setAviso] = useState(() =>
    location.state && typeof location.state.aviso === 'string'
      ? { id: Date.now(), tipo: 'sucesso', mensagem: location.state.aviso }
      : null,
  )
  const dono = papelLogado() === 'dono'
  const idLogado = profissionalLogado()

  useEffect(() => {
    let ativo = true
    async function carregar() {
      try {
        const [fotos, profissionais, servicos] = await Promise.all([
          listarGaleriaDoSalao(),
          listarProfissionaisAtivos(),
          listarServicosComVariacoes(),
        ])
        if (ativo) {
          setDados({ fotos, profissionais, servicos })
          setErro(null)
        }
      } catch (problema) {
        if (ativo) setErro(codigoDoProblema(problema))
      }
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [tentativa])

  async function recarregar() {
    setDados({ ...dados, fotos: await listarGaleriaDoSalao() })
  }

  async function esconder(foto) {
    setOcupado(true)
    const resultado = await esconderFotoDaGaleria(foto.id, !foto.escondida)
    setOcupado(false)
    setAberta(null)
    if (resultado.erro) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Não conseguimos mudar a foto. Tente de novo.' })
      return
    }
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: resultado.escondida ? 'Foto escondida da vitrine.' : 'Foto de volta na vitrine.' })
    await recarregar().catch(() => setTentativa(tentativa + 1))
  }

  async function apagar() {
    setOcupado(true)
    const resultado = await apagarFotoDaGaleria(apagando.id)
    setOcupado(false)
    setApagando(null)
    if (resultado.erro) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Não conseguimos apagar a foto. Tente de novo.' })
      return
    }
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Foto apagada.' })
    await recarregar().catch(() => setTentativa(tentativa + 1))
  }

  if (erro) return <ErroAoCarregar codigo={erro} aoTentarDeNovo={() => setTentativa(tentativa + 1)} />

  if (!dados) {
    return (
      <div className="flex flex-col gap-3" aria-hidden="true">
        <Esqueleto classes="h-6 w-40" />
        <Esqueleto classes="h-12 w-full" />
        <div className="grid grid-cols-2 gap-2">
          {[1, 2, 3, 4].map((numero) => (
            <Esqueleto key={numero} classes="aspect-square w-full" />
          ))}
        </div>
      </div>
    )
  }

  const { fotos, profissionais, servicos } = dados
  const cheia = fotos.length >= limiteDaGaleria
  const podeApagar = (foto) => dono || foto.enviado_por === idLogado
  const detalhes = (foto) => {
    const linhas = []
    const quemFez = nomeDe(profissionais, foto.profissional_id)
    const servico = nomeDe(servicos, foto.servico_id)
    if (servico) linhas.push('Serviço: ' + servico)
    if (quemFez) linhas.push('Feito por ' + quemFez)
    const quemEnviou = nomeDe(profissionais, foto.enviado_por)
    linhas.push('Enviada' + (quemEnviou ? ' por ' + quemEnviou : '') + ' em ' + formatarDataCurta(partesEmSaoPaulo(foto.criado_em).data))
    if (foto.agendamento_id) linhas.push('Ligada a um atendimento')
    return linhas
  }

  return (
    <>
      <section className="flex flex-col gap-3" aria-label="Galeria de trabalhos">
        <p className="text-texto-suave">
          <span className="font-semibold text-texto">{textoDoContador(fotos.length)}</span> · aparecem na vitrine, em Trabalhos.
        </p>
        {cheia ? (
          <p className="rounded-2xl border-2 border-borda p-3">A galeria está cheia. Apague uma foto para enviar outra.</p>
        ) : (
          <Botao para="/salao/galeria/enviar" larguraTotal>
            <ImagePlus className="size-5" aria-hidden="true" />
            Adicionar fotos
          </Botao>
        )}
      </section>

      {fotos.length === 0 ? (
        <Card>
          <div className="flex flex-col items-center gap-2 py-4 text-center">
            <span className="flex size-12 items-center justify-center rounded-xl bg-capa text-destaque">
              <Images className="size-6" aria-hidden="true" />
            </span>
            <p className="font-semibold">Nenhuma foto ainda</p>
            <p className="text-texto-suave">Mostre os cortes do salão para quem vai agendar.</p>
          </div>
        </Card>
      ) : (
        <ul className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-4">
          {fotos.map((foto) => (
            <li key={foto.id}>
              <button
                type="button"
                onClick={() => setAberta(foto)}
                aria-label={'Ver foto: ' + descricaoDaFoto(foto, nomeDe(profissionais, foto.profissional_id)) + (foto.escondida ? ', escondida da vitrine' : '')}
                className="relative block aspect-square w-full overflow-hidden rounded-2xl bg-borda"
              >
                <img src={foto.urlMiniatura} alt="" loading="lazy" decoding="async" className={`size-full object-cover ${foto.escondida ? 'opacity-50' : ''}`} />
                {foto.escondida && (
                  <span className="absolute top-2 left-2 flex items-center gap-1 rounded-full bg-superficie px-2 py-1 text-base font-semibold text-texto">
                    <EyeOff className="size-4" aria-hidden="true" />
                    Escondida
                  </span>
                )}
              </button>
            </li>
          ))}
        </ul>
      )}

      <Dialogo aberto={Boolean(aberta)} titulo="Foto da galeria" aoFechar={() => setAberta(null)}>
        {aberta && (
          <>
            <FotoAmpliada foto={aberta} descricao={descricaoDaFoto(aberta, nomeDe(profissionais, aberta.profissional_id))} />
            <ul className="flex flex-col gap-1 text-texto-suave">
              {aberta.escondida && <li className="font-semibold text-texto">Escondida da vitrine</li>}
              {detalhes(aberta).map((linha) => (
                <li key={linha}>{linha}</li>
              ))}
            </ul>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setAberta(null)}>
                Fechar
              </Botao>
              {dono && (
                <Botao variante="secundario" larguraTotal carregando={ocupado} aoClicar={() => esconder(aberta)}>
                  {aberta.escondida ? <Eye className="size-5" aria-hidden="true" /> : <EyeOff className="size-5" aria-hidden="true" />}
                  {aberta.escondida ? 'Mostrar na vitrine' : 'Esconder da vitrine'}
                </Botao>
              )}
              {podeApagar(aberta) && (
                <Botao
                  variante="secundario"
                  larguraTotal
                  aoClicar={() => {
                    setApagando(aberta)
                    setAberta(null)
                  }}
                >
                  <Trash2 className="size-5" aria-hidden="true" />
                  Apagar foto
                </Botao>
              )}
            </div>
          </>
        )}
      </Dialogo>

      <Dialogo aberto={Boolean(apagando)} titulo="Apagar esta foto?" aoFechar={() => setApagando(null)}>
        {apagando && (
          <>
            <p>Ela sai da galeria e da vitrine. Não dá para desfazer.</p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setApagando(null)}>
                Voltar
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={ocupado} aoClicar={apagar}>
                Apagar foto
              </Botao>
            </div>
          </>
        )}
      </Dialogo>

      <Aviso aviso={aviso} definirAviso={setAviso} alto />
    </>
  )
}

export default Galeria
