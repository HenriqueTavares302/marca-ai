import DocumentoLegal from '../components/DocumentoLegal.jsx'
import { versaoDaPrivacidade } from '../utils/termos.js'

const secoes = [
  {
    titulo: 'Quais dados o app guarda',
    paragrafos: [
      'Do cliente: nome, celular, os horários marcados, os serviços e, quando o salão anota, observações sobre o atendimento. Se o cliente cria uma conta, também o e-mail.',
      'Da equipe do salão: nome, celular, e-mail de acesso e os atendimentos de cada pessoa.',
      'Do salão: nome, endereço, WhatsApp, serviços, preços, horários, despesas e comissões.',
    ],
  },
  {
    titulo: 'Para que os dados são usados',
    paragrafos: [
      'Para marcar e organizar os atendimentos, mandar lembretes do horário, mostrar ao salão o histórico de cada cliente e manter o app seguro contra uso indevido.',
      'Os dados não são vendidos nem usados para propaganda.',
    ],
  },
  {
    titulo: 'Quem vê os dados',
    paragrafos: [
      'Os dados de um salão só aparecem para a equipe daquele salão. O cliente vê apenas os próprios horários. As observações do atendimento só aparecem para a equipe.',
    ],
  },
  {
    titulo: 'Onde os dados ficam',
    paragrafos: [
      'Os dados ficam em serviços de nuvem contratados para o funcionamento do app: o banco de dados e o login, a hospedagem do site, a verificação contra robôs e o envio de e-mails.',
    ],
  },
  {
    titulo: 'Por quanto tempo',
    paragrafos: [
      'Os dados ficam guardados enquanto o salão usa o app. Quando um cliente pede a remoção, o salão apaga os dados dele, e as cópias de segurança são apagadas em até 6 meses.',
    ],
  },
  {
    titulo: 'Seus direitos',
    paragrafos: [
      'Pela Lei Geral de Proteção de Dados, você pode pedir para ver, corrigir ou apagar os seus dados. O cliente pode pedir diretamente ao salão onde agendou.',
    ],
  },
]

function Privacidade() {
  return <DocumentoLegal titulo="Política de privacidade" versao={versaoDaPrivacidade} secoes={secoes} />
}

export default Privacidade
