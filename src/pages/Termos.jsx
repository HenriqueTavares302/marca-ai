import DocumentoLegal from '../components/DocumentoLegal.jsx'
import { versaoDosTermos } from '../utils/termos.js'
import { nomeDaMarca } from '../utils/marca.js'

const secoes = [
  {
    titulo: 'O que é o ' + nomeDaMarca,
    paragrafos: [
      'O ' + nomeDaMarca + ' é um app de agendamento para salões de beleza e barbearias. O salão usa o app para organizar a agenda, os serviços, os clientes e a equipe, e os clientes usam o link do salão para marcar, remarcar e cancelar horários.',
    ],
  },
  {
    titulo: 'Quem usa',
    paragrafos: [
      'O dono do salão é quem contrata o ' + nomeDaMarca + ' e aceita estes termos em nome do salão. A equipe usa o app com a conta que o dono convidou. O cliente não precisa de conta para agendar.',
    ],
  },
  {
    titulo: 'Responsabilidades do salão',
    paragrafos: [
      'O salão é responsável pelas informações que coloca no app: serviços, preços, horários e os dados dos clientes que cadastra. O salão só deve cadastrar clientes com quem tem relação e deve usar os dados deles apenas para o atendimento.',
      'Cada pessoa da equipe é responsável pela própria senha. Quando alguém sai da equipe, o dono deve desativar o acesso dessa pessoa.',
    ],
  },
  {
    titulo: 'Uso permitido',
    paragrafos: [
      'Não é permitido usar o app para enviar mensagens em massa, publicar conteúdo ofensivo ou de terceiros sem autorização, se passar por outra empresa ou tentar acessar dados de outros salões.',
    ],
  },
  {
    titulo: 'Disponibilidade',
    paragrafos: [
      'O ' + nomeDaMarca + ' busca manter o app funcionando o tempo todo, mas pode haver interrupções para manutenção ou por falhas de serviços de terceiros. Os agendamentos ficam guardados e voltam a aparecer quando o app volta.',
    ],
  },
  {
    titulo: 'Mudanças nestes termos',
    paragrafos: [
      'Quando estes termos mudarem, o dono do salão verá o texto novo ao entrar no app e precisará aceitar para continuar usando.',
    ],
  },
]

function Termos() {
  return <DocumentoLegal titulo="Termos de uso" versao={versaoDosTermos} secoes={secoes} />
}

export default Termos
