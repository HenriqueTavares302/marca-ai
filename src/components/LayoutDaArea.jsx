import { useEffect } from 'react'
import { Navigate, Outlet, matchPath, useLocation, useNavigate } from 'react-router-dom'
import BarraInferior from './BarraInferior.jsx'
import BarraLateral from './BarraLateral.jsx'
import BotaoTema from './BotaoTema.jsx'
import Cabecalho from './Cabecalho.jsx'
import { nomeDaMarca, tituloDaPagina } from '../utils/marca.js'

function LayoutDaArea({ itens }) {
  const { pathname } = useLocation()
  const navegar = useNavigate()
  const caminho = pathname.length > 1 ? pathname.replace(/\/$/, '') : pathname
  const itemAtual = itens.find((item) => matchPath(item.caminho, caminho))
  let titulo = nomeDaMarca
  if (itemAtual) {
    titulo = typeof itemAtual.titulo === 'function' ? itemAtual.titulo() : itemAtual.titulo
  }
  const itensDaBarra = itens.filter((item) => !item.foraDaBarra)

  useEffect(() => {
    document.title = tituloDaPagina(titulo)
  }, [titulo])

  useEffect(() => {
    window.scrollTo(0, 0)
  }, [pathname])

  if (caminho !== pathname) {
    return <Navigate to={caminho} replace />
  }

  function voltar() {
    const temPaginaAnterior = window.history.state && window.history.state.idx > 0
    if (temPaginaAnterior) {
      navegar(-1)
    } else {
      navegar(typeof itemAtual.voltarPara === 'function' ? itemAtual.voltarPara() : itemAtual.voltarPara)
    }
  }

  const mostrarCabecalho = !(itemAtual && itemAtual.semCabecalho)
  const mostrarBarra = !(itemAtual && itemAtual.semBarra)
  const aoVoltar = itemAtual && itemAtual.comVoltar ? voltar : undefined
  const largo = Boolean(itemAtual && itemAtual.largo)

  return (
    <div
      className={`min-h-screen md:pl-64 md:[--largura:42rem] ${largo ? 'lg:[--largura:72rem]' : ''} ${mostrarBarra ? 'pb-[calc(7rem+env(safe-area-inset-bottom))]' : 'pb-4'}`}
    >
      <BarraLateral itens={itensDaBarra} />
      {mostrarCabecalho && <Cabecalho titulo={titulo} aoVoltar={aoVoltar} acao={<BotaoTema />} />}
      <main className="mx-auto flex max-w-lg flex-col gap-6 p-4 md:max-w-(--largura)">
        <Outlet />
      </main>
      {mostrarBarra && <BarraInferior itens={itensDaBarra} />}
    </div>
  )
}

export default LayoutDaArea
