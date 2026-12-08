import { servicosDePush } from './lembretes.js'

const enderecoDaAgenda = /^\/salao\?data=\d{4}-\d{2}-\d{2}(&todos=1)?(&espera=1)?$/

function texto(valor, limite) {
  return typeof valor === 'string' ? valor.slice(0, limite) : ''
}

export function conteudoDoAviso(aviso) {
  const url = typeof aviso.url === 'string' && enderecoDaAgenda.test(aviso.url) ? aviso.url : '/salao'
  return JSON.stringify({ titulo: texto(aviso.titulo, 80) || 'Agenda', corpo: texto(aviso.corpo, 200), url })
}

export async function processarAvisosDaEquipe({ chamar, enviar }) {
  const lista = await chamar('avisos_da_equipe_para_enviar', {})
  const enviados = []
  const recusados = new Set()
  let falharam = 0

  const avisos = Array.isArray(lista) ? lista : []
  const resultados = await Promise.all(
    avisos.map((aviso) => {
      if (!servicosDePush.test(String(aviso.endpoint))) return 'apagar'
      return enviar(aviso, conteudoDoAviso(aviso), 6 * 60 * 60)
    }),
  )

  avisos.forEach((aviso, posicao) => {
    const resultado = resultados[posicao]
    if (resultado === 'enviado') enviados.push(aviso.id)
    else if (resultado === 'apagar') recusados.add(aviso.aparelho)
    else falharam++
  })

  if (enviados.length > 0 || recusados.size > 0) {
    await chamar('marcar_avisos_da_equipe', { p_enviados: enviados, p_aparelhos_recusados: [...recusados] })
  }
  return { enviados: enviados.length, aparelhos_apagados: recusados.size, falharam }
}
