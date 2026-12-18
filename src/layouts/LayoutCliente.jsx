import { useEffect, useState } from 'react'
import { useParams } from 'react-router-dom'
import { CalendarCheck, House, Scissors } from 'lucide-react'
import LayoutDaArea from '../components/LayoutDaArea.jsx'
import SalaoNaoEncontrado from '../pages/SalaoNaoEncontrado.jsx'
import { conferirSalaoDoLink } from '../data/consultas.js'
import { caminhoDoSalao, guardarUltimoSalao, slugValido } from '../lib/salao.js'
import { carregarRemarcacao, passoDoProfissionalPulado, trocarDeSalao } from '../utils/agendamento.js'
import { nomeDaMarca } from '../utils/marca.js'

function tituloDoFluxo() {
  return carregarRemarcacao() ? 'Remarcar horário' : 'Agendar horário'
}

function itensDoCliente(slug) {
  const no = (destino) => caminhoDoSalao(slug, destino)
  return [
    { caminho: no('/'), rotulo: 'Início', titulo: nomeDaMarca, icone: House, exato: true, semCabecalho: true, largo: true },
    { caminho: no('/servicos'), rotulo: 'Serviços', titulo: 'Serviços', icone: Scissors, largo: true },
    { caminho: no('/meus-agendamentos'), rotulo: 'Horários', titulo: 'Meus agendamentos', icone: CalendarCheck },
    { caminho: no('/agendar'), titulo: tituloDoFluxo, foraDaBarra: true, semBarra: true, comVoltar: true, voltarPara: no('/servicos') },
    {
      caminho: no('/agendar/horario'),
      titulo: tituloDoFluxo,
      foraDaBarra: true,
      semBarra: true,
      comVoltar: true,
      voltarPara: () => (passoDoProfissionalPulado() ? no('/servicos') : no('/agendar')),
    },
    {
      caminho: no('/agendar/dados'),
      titulo: tituloDoFluxo,
      foraDaBarra: true,
      semBarra: true,
      comVoltar: true,
      voltarPara: no('/agendar/horario'),
    },
    {
      caminho: no('/agendar/confirmacao'),
      titulo: tituloDoFluxo,
      foraDaBarra: true,
      semBarra: true,
      comVoltar: true,
      voltarPara: no('/agendar/dados'),
    },
    { caminho: no('/agendar/sucesso'), titulo: 'Confirmado', foraDaBarra: true },
    { caminho: no('/avaliar'), titulo: 'Avaliar', foraDaBarra: true },
    { caminho: no('/avaliar/:token'), titulo: 'Avaliar', foraDaBarra: true },
  ]
}

function LayoutCliente() {
  const { slug } = useParams()
  const valido = slugValido(slug)
  const [naoExiste, setNaoExiste] = useState(null)

  if (valido) trocarDeSalao(slug)

  useEffect(() => {
    if (!valido) return
    let ativo = true
    async function conferir() {
      const situacao = await conferirSalaoDoLink(slug)
      if (!ativo) return
      if (situacao === 'nao_existe') setNaoExiste(slug)
      if (situacao === 'existe') guardarUltimoSalao(slug)
    }
    conferir()
    return () => {
      ativo = false
    }
  }, [slug, valido])

  if (!valido || naoExiste === slug) return <SalaoNaoEncontrado />
  return <LayoutDaArea itens={itensDoCliente(slug)} />
}

export default LayoutCliente
