import { Suspense, lazy } from 'react'
import { Route, RouterProvider, createBrowserRouter, createRoutesFromElements } from 'react-router-dom'
import LayoutCliente from './layouts/LayoutCliente.jsx'
import LayoutSalao from './layouts/LayoutSalao.jsx'
import EnderecoAntigo from './pages/EnderecoAntigo.jsx'
import NaoEncontrada from './pages/NaoEncontrada.jsx'
import Privacidade from './pages/Privacidade.jsx'
import Termos from './pages/Termos.jsx'
import Agendar from './pages/cliente/Agendar.jsx'
import AgendarConfirmacao from './pages/cliente/AgendarConfirmacao.jsx'
import AgendarDados from './pages/cliente/AgendarDados.jsx'
import AgendarHorario from './pages/cliente/AgendarHorario.jsx'
import AgendarSucesso from './pages/cliente/AgendarSucesso.jsx'
import EntrarCliente from './pages/cliente/EntrarCliente.jsx'
import AvaliacaoAntiga from './pages/cliente/AvaliacaoAntiga.jsx'
import Avaliar from './pages/cliente/Avaliar.jsx'
import LinkDoHorario from './pages/cliente/LinkDoHorario.jsx'
import Inicio from './pages/cliente/Inicio.jsx'
import MeusAgendamentos from './pages/cliente/MeusAgendamentos.jsx'
import ServicosDoCliente from './pages/cliente/Servicos.jsx'
import Agenda from './pages/salao/Agenda.jsx'
import Clientes from './pages/salao/Clientes.jsx'
import Bloqueios from './pages/salao/Bloqueios.jsx'
import Configuracoes from './pages/salao/Configuracoes.jsx'
import Entrar from './pages/salao/Entrar.jsx'
import EsqueciSenha from './pages/salao/EsqueciSenha.jsx'
import NovaSenha from './pages/salao/NovaSenha.jsx'
import FichaDoCliente from './pages/salao/FichaDoCliente.jsx'
import FormularioDeCliente from './pages/salao/FormularioDeCliente.jsx'
import EnviarFotos from './pages/salao/EnviarFotos.jsx'
import Equipe from './pages/salao/Equipe.jsx'
import FormularioDeProfissional from './pages/salao/FormularioDeProfissional.jsx'
import Galeria from './pages/salao/Galeria.jsx'
import NovoAgendamento from './pages/salao/NovoAgendamento.jsx'
import NovoBloqueio from './pages/salao/NovoBloqueio.jsx'
import AbrirHorario from './pages/salao/AbrirHorario.jsx'
import FecharHorarios from './pages/salao/FecharHorarios.jsx'
import Resumo from './pages/salao/Resumo.jsx'
import FormularioDeServico from './pages/salao/FormularioDeServico.jsx'
import HorariosEspeciais from './pages/salao/HorariosEspeciais.jsx'
import DadosDoSalao from './pages/salao/DadosDoSalao.jsx'
import Despesas from './pages/salao/Despesas.jsx'
import Comissoes from './pages/salao/Comissoes.jsx'
import ComissaoDoProfissional from './pages/salao/ComissaoDoProfissional.jsx'
import DivulgarSalao from './pages/salao/DivulgarSalao.jsx'
import MinhaFoto from './pages/salao/MinhaFoto.jsx'
import PagamentoPix from './pages/salao/PagamentoPix.jsx'
import Assinatura from './pages/salao/Assinatura.jsx'
import ExcluirSalao from './pages/salao/ExcluirSalao.jsx'
import HorariosDeTrabalho from './pages/salao/HorariosDeTrabalho.jsx'
import ServicosDoSalao from './pages/salao/Servicos.jsx'
import { slugDosEnderecosAntigos, ultimoSalao } from './lib/salao.js'
import { atualizarAppDaPagina, iniciarAppDaPagina } from './utils/appDoSalao.js'
import { destinoAoAbrirOApp } from './utils/instalar.js'
import { profissionalLogado } from './utils/sessao.js'

const Admin = lazy(() => import('./pages/admin/Admin.jsx'))

iniciarAppDaPagina(window.location.pathname, window.location.search)

const destinoDoApp = destinoAoAbrirOApp(
  window.location.pathname,
  window.location.search,
  profissionalLogado(),
  ultimoSalao() || slugDosEnderecosAntigos(),
)
if (destinoDoApp) window.history.replaceState(null, '', destinoDoApp)

const enderecosAntigos = [
  '/',
  '/servicos',
  '/agendar',
  '/agendar/horario',
  '/agendar/dados',
  '/agendar/confirmacao',
  '/agendar/sucesso',
  '/meus-agendamentos',
  '/entrar',
]

const rotas = createBrowserRouter(
  createRoutesFromElements(
    <>
      <Route path="/termos" element={<Termos />} />
      <Route path="/privacidade" element={<Privacidade />} />
      <Route
        path="/admin"
        element={
          <Suspense fallback={<p className="p-4 text-texto-suave">Carregando...</p>}>
            <Admin />
          </Suspense>
        }
      />
      <Route path="/:slug" element={<LayoutCliente />}>
        <Route index element={<Inicio />} />
        <Route path="servicos" element={<ServicosDoCliente />} />
        <Route path="agendar" element={<Agendar />} />
        <Route path="agendar/horario" element={<AgendarHorario />} />
        <Route path="agendar/dados" element={<AgendarDados />} />
        <Route path="agendar/confirmacao" element={<AgendarConfirmacao />} />
        <Route path="agendar/sucesso" element={<AgendarSucesso />} />
        <Route path="meus-agendamentos" element={<MeusAgendamentos />} />
        <Route path="avaliar" element={<Avaliar />} />
        <Route path="horario" element={<LinkDoHorario />} />
        <Route path="avaliar/:token" element={<Avaliar />} />
      </Route>
      <Route path="/:slug/entrar" element={<EntrarCliente />} />
      <Route path="/:slug/*" element={<NaoEncontrada />} />

      {enderecosAntigos.map((endereco) => (
        <Route key={endereco} path={endereco} element={<EnderecoAntigo />} />
      ))}
      <Route path="/avaliar" element={<AvaliacaoAntiga />} />
      <Route path="/avaliar/:token" element={<AvaliacaoAntiga />} />
      <Route path="/salao/entrar" element={<Entrar />} />
      <Route path="/salao/esqueci-senha" element={<EsqueciSenha />} />
      <Route path="/salao/nova-senha" element={<NovaSenha />} />
      <Route path="/salao" element={<LayoutSalao />}>
        <Route index element={<Agenda />} />
        <Route path="servicos" element={<ServicosDoSalao />} />
        <Route path="servicos/novo" element={<FormularioDeServico />} />
        <Route path="servicos/:id" element={<FormularioDeServico />} />
        <Route path="clientes" element={<Clientes />}>
          <Route path=":id" element={<FichaDoCliente />} />
        </Route>
        <Route path="clientes/novo" element={<FormularioDeCliente />} />
        <Route path="clientes/:id/editar" element={<FormularioDeCliente />} />
        <Route path="configuracoes" element={<Configuracoes />} />
        <Route path="configuracoes/horarios" element={<HorariosDeTrabalho />} />
        <Route path="configuracoes/horarios-especiais" element={<HorariosEspeciais />} />
        <Route path="configuracoes/salao" element={<DadosDoSalao />} />
        <Route path="configuracoes/divulgar" element={<DivulgarSalao />} />
        <Route path="configuracoes/minha-foto" element={<MinhaFoto />} />
        <Route path="configuracoes/pix" element={<PagamentoPix />} />
        <Route path="assinatura" element={<Assinatura />} />
        <Route path="assinatura/excluir" element={<ExcluirSalao />} />
        <Route path="configuracoes/equipe" element={<Equipe />} />
        <Route path="configuracoes/equipe/novo" element={<FormularioDeProfissional />} />
        <Route path="configuracoes/equipe/:id" element={<FormularioDeProfissional key="editar" />} />
        <Route path="configuracoes/equipe/:id/comissao" element={<ComissaoDoProfissional />} />
        <Route path="configuracoes/bloqueios" element={<Bloqueios />} />
        <Route path="configuracoes/bloqueios/novo" element={<NovoBloqueio />} />
        <Route path="galeria" element={<Galeria />} />
        <Route path="galeria/enviar" element={<EnviarFotos />} />
        <Route path="novo" element={<NovoAgendamento />} />
        <Route path="fechar-horarios" element={<FecharHorarios />} />
        <Route path="abrir-horario" element={<AbrirHorario />} />
        <Route path="resumo" element={<Resumo />} />
        <Route path="despesas" element={<Despesas />} />
        <Route path="comissoes" element={<Comissoes />} />
      </Route>

      <Route path="*" element={<NaoEncontrada />} />
    </>,
  ),
)

rotas.subscribe((estado) => atualizarAppDaPagina(estado.location.pathname))

function App() {
  return <RouterProvider router={rotas} />
}

export default App
