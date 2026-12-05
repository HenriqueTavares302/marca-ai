export const servicosDePush = /^https:\/\/(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)\//

const formatoDoSlug = /^[a-z0-9]+(-[a-z0-9]+)*$/

export function enderecoDosHorarios(slug) {
  const valido = typeof slug === 'string' && slug.length >= 3 && slug.length <= 60 && formatoDoSlug.test(slug)
  return valido ? '/' + slug + '/meus-agendamentos' : '/meus-agendamentos'
}

export function textoDoLembrete(lembrete) {
  const servicos = lembrete.servicos ? lembrete.servicos : 'seu horário'
  if (lembrete.tipo === '2h') {
    return 'Daqui a 2 horas (' + lembrete.hora + '): ' + servicos + ' no ' + lembrete.salao + '.'
  }
  const dia = lembrete.dia === 'hoje' ? 'Hoje' : 'Amanhã'
  return dia + ' às ' + lembrete.hora + ': ' + servicos + ' no ' + lembrete.salao + '.'
}

export function conteudoDoLembrete(lembrete) {
  return JSON.stringify({ titulo: 'Lembrete do seu horário', corpo: textoDoLembrete(lembrete), url: enderecoDosHorarios(lembrete.slug) })
}

export function validadeEmSegundos(lembrete) {
  return lembrete.tipo === '2h' ? 2 * 60 * 60 : 12 * 60 * 60
}

export function conferirSegredo(recebido, esperado) {
  if (typeof esperado !== 'string' || esperado.length < 32 || typeof recebido !== 'string') return false
  const a = new TextEncoder().encode(recebido)
  const b = new TextEncoder().encode(esperado)
  let diferenca = a.length ^ b.length
  for (let i = 0; i < b.length; i++) diferenca |= (a[i] || 0) ^ b[i]
  return diferenca === 0
}

export async function processarLembretes({ chamar, enviar }) {
  const lista = await chamar('lembretes_para_enviar', {})
  const enviados = []
  const apagar = []
  let falharam = 0

  for (const lembrete of Array.isArray(lista) ? lista : []) {
    if (!servicosDePush.test(String(lembrete.endpoint))) {
      apagar.push(lembrete.id)
      continue
    }
    const resultado = await enviar(lembrete, conteudoDoLembrete(lembrete), validadeEmSegundos(lembrete))
    if (resultado === 'enviado') enviados.push({ id: lembrete.id, tipo: lembrete.tipo })
    else if (resultado === 'apagar') apagar.push(lembrete.id)
    else falharam++
  }

  if (enviados.length > 0 || apagar.length > 0) {
    await chamar('marcar_lembretes', { p_enviados: enviados, p_apagar: apagar })
  }
  return { enviados: enviados.length, apagados: apagar.length, falharam }
}
