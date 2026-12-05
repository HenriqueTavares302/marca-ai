import { enderecoDosHorarios, servicosDePush } from './lembretes.js'

export function conteudoDaEspera(espera) {
  return JSON.stringify({
    titulo: 'Abriu horário',
    corpo: 'Abriu horário em ' + espera.dia + ', no ' + espera.salao + '. Toque para agendar.',
    url: enderecoDosHorarios(espera.slug),
  })
}

export async function processarEsperas({ chamar, enviar }) {
  const lista = await chamar('esperas_para_avisar', {})
  const enviados = []
  const semNotificacao = []
  let falharam = 0

  for (const espera of Array.isArray(lista) ? lista : []) {
    if (!servicosDePush.test(String(espera.endpoint))) {
      semNotificacao.push(espera.id)
      continue
    }
    const resultado = await enviar(espera, conteudoDaEspera(espera), 6 * 60 * 60)
    if (resultado === 'enviado') enviados.push(espera.id)
    else if (resultado === 'apagar') semNotificacao.push(espera.id)
    else falharam++
  }

  if (enviados.length > 0 || semNotificacao.length > 0) {
    await chamar('marcar_esperas_avisadas', { p_enviados: enviados, p_sem_notificacao: semNotificacao })
  }
  return { enviados: enviados.length, desligados: semNotificacao.length, falharam }
}
