import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { BellRing, CalendarSearch, Hourglass, LogOut, Sparkles } from 'lucide-react'
import Botao from './Botao.jsx'
import Dialogo from './Dialogo.jsx'
import { listarMinhasEsperas, sairDaListaDeEspera } from '../data/consultas.js'
import { salvarEscolha, salvarHorario, salvarProfissional } from '../utils/agendamento.js'
import { formatarDiaComData } from '../utils/formatos.js'
import { comLetraMaiuscula, escolhaDaEspera, textoDoPeriodo } from '../utils/listaDeEspera.js'
import { caminho } from '../lib/salao.js'

function CartaoDaEspera({ espera, aoVerHorarios, aoSair }) {
  return (
    <article
      className={`flex flex-col gap-2 rounded-2xl border-2 bg-superficie p-4 ${espera.tem_vaga ? 'border-principal' : 'border-dashed border-texto-suave'}`}
    >
      <p className="text-lg font-semibold">{comLetraMaiuscula(formatarDiaComData(espera.data))}</p>
      <p>
        {textoDoPeriodo(espera.periodo)} · {espera.servicos}
      </p>
      <p className="text-texto-suave">{espera.profissional ? 'Com ' + espera.profissional.nome : 'Sem preferência de profissional'}</p>
      {espera.notificacao && (
        <p className="flex items-center gap-2 text-texto-suave">
          <BellRing className="size-4 shrink-0" aria-hidden="true" />
          Aviso por notificação neste aparelho
        </p>
      )}
      {espera.tem_vaga ? (
        <>
          <p className="flex items-center gap-2 font-semibold text-principal">
            <Sparkles className="size-5 shrink-0" aria-hidden="true" />
            Abriu horário neste dia!
          </p>
          <Botao larguraTotal aoClicar={aoVerHorarios}>
            <CalendarSearch className="size-5" aria-hidden="true" />
            Ver horários
          </Botao>
        </>
      ) : (
        <p className="flex items-center gap-2 text-texto-suave">
          <Hourglass className="size-4 shrink-0" aria-hidden="true" />
          Esperando vaga. Avisamos se abrir.
        </p>
      )}
      <Botao variante="secundario" larguraTotal aoClicar={aoSair}>
        <LogOut className="size-5" aria-hidden="true" />
        Sair da lista
      </Botao>
    </article>
  )
}

function MinhasEsperas({ aoAvisar }) {
  const navegar = useNavigate()
  const [esperas, setEsperas] = useState([])
  const [saindo, setSaindo] = useState(null)
  const [ocupado, setOcupado] = useState(false)
  const [versao, setVersao] = useState(0)

  useEffect(() => {
    let ativo = true
    async function carregar() {
      try {
        const lista = await listarMinhasEsperas()
        if (ativo) setEsperas(lista)
      } catch {
        if (ativo) setEsperas([])
      }
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [versao])

  if (esperas.length === 0) return null

  function verHorarios(espera) {
    salvarEscolha(escolhaDaEspera(espera))
    salvarProfissional(espera.profissional ? espera.profissional.id : null)
    salvarHorario(null)
    navegar(caminho('/agendar/horario'), { state: { dataDaEspera: espera.data } })
  }

  async function sair() {
    setOcupado(true)
    const resultado = await sairDaListaDeEspera(saindo.id)
    setOcupado(false)
    setSaindo(null)
    if (resultado.erro) {
      aoAvisar({ id: Date.now(), tipo: 'erro', mensagem: 'Não conseguimos tirar você da lista. Tente de novo.' })
      return
    }
    aoAvisar({ id: Date.now(), tipo: 'sucesso', mensagem: 'Você saiu da lista de espera.' })
    setVersao(versao + 1)
  }

  return (
    <section className="flex flex-col gap-3" aria-labelledby="titulo-lista-de-espera">
      <h2 id="titulo-lista-de-espera" className="text-2xl font-semibold">
        Lista de espera
      </h2>
      <ul className="flex flex-col gap-3">
        {esperas.map((espera) => (
          <li key={espera.id}>
            <CartaoDaEspera espera={espera} aoVerHorarios={() => verHorarios(espera)} aoSair={() => setSaindo(espera)} />
          </li>
        ))}
      </ul>

      <Dialogo aberto={Boolean(saindo)} titulo="Sair da lista de espera?" aoFechar={() => setSaindo(null)}>
        {saindo && (
          <>
            <p>Você deixa de ser avisado se abrir horário em {formatarDiaComData(saindo.data)}.</p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setSaindo(null)}>
                Voltar
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={ocupado} aoClicar={sair}>
                Sair da lista
              </Botao>
            </div>
          </>
        )}
      </Dialogo>
    </section>
  )
}

export default MinhasEsperas
