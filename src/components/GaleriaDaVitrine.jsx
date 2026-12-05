import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { CalendarPlus, Images } from 'lucide-react'
import Botao from './Botao.jsx'
import Dialogo from './Dialogo.jsx'
import FotoAmpliada from './FotoAmpliada.jsx'
import { listarGaleriaDaVitrine, listarServicosComVariacoes } from '../data/consultas.js'
import { carregarEscolha, encerrarRemarcacao, salvarEscolha } from '../utils/agendamento.js'
import { descricaoDaFoto } from '../utils/fotos.js'
import { caminho } from '../lib/salao.js'

const primeiras = 6

async function escolherServico(servicoId) {
  try {
    const servicos = await listarServicosComVariacoes()
    const servico = servicos.find((item) => item.id === servicoId)
    const escolha = carregarEscolha()
    if (servico && servico.variacoes.length === 0 && !escolha.some((item) => item.servico_id === servico.id)) {
      salvarEscolha([...escolha, { servico_id: servico.id, variacao_id: null }])
    }
  } catch {
    return
  }
}

function GaleriaDaVitrine() {
  const navegar = useNavigate()
  const [fotos, setFotos] = useState([])
  const [todas, setTodas] = useState(false)
  const [aberta, setAberta] = useState(null)

  useEffect(() => {
    let ativo = true
    async function carregar() {
      try {
        const lista = await listarGaleriaDaVitrine()
        if (ativo) setFotos(lista)
      } catch {
        if (ativo) setFotos([])
      }
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [])

  if (fotos.length === 0) return null

  const visiveis = todas ? fotos : fotos.slice(0, primeiras)

  async function agendar(foto) {
    encerrarRemarcacao()
    await escolherServico(foto.servico_id)
    navegar(caminho('/servicos'))
  }

  return (
    <section className="flex flex-col gap-3" aria-labelledby="titulo-trabalhos">
      <h2 id="titulo-trabalhos" className="text-2xl font-semibold">
        Trabalhos
      </h2>
      <ul className="grid grid-cols-2 gap-2 sm:grid-cols-3">
        {visiveis.map((foto) => (
          <li key={foto.id}>
            <button
              type="button"
              onClick={() => setAberta(foto)}
              aria-label={'Ver foto: ' + descricaoDaFoto(foto, foto.profissional)}
              className="block aspect-square w-full overflow-hidden rounded-2xl bg-borda"
            >
              <img src={foto.urlMiniatura} alt="" loading="lazy" decoding="async" className="size-full object-cover" />
            </button>
          </li>
        ))}
      </ul>
      {!todas && fotos.length > primeiras && (
        <Botao variante="secundario" larguraTotal aoClicar={() => setTodas(true)}>
          <Images className="size-5" aria-hidden="true" />
          Ver todas as {fotos.length} fotos
        </Botao>
      )}

      <Dialogo aberto={Boolean(aberta)} titulo={aberta && aberta.servico ? aberta.servico : 'Trabalho do salão'} aoFechar={() => setAberta(null)}>
        {aberta && (
          <>
            <FotoAmpliada foto={aberta} descricao={descricaoDaFoto(aberta, aberta.profissional)} />
            {aberta.profissional && <p className="text-texto-suave">Feito por {aberta.profissional}</p>}
            <div className="flex flex-col gap-2">
              {aberta.servico_id && (
                <Botao larguraTotal aoClicar={() => agendar(aberta)}>
                  <CalendarPlus className="size-5" aria-hidden="true" />
                  Agendar este serviço
                </Botao>
              )}
              <Botao variante="secundario" larguraTotal aoClicar={() => setAberta(null)}>
                Fechar
              </Botao>
            </div>
          </>
        )}
      </Dialogo>
    </section>
  )
}

export default GaleriaDaVitrine
