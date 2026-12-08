import { enderecoDosHorarios, servicosDePush } from './lembretes.js'

function texto(valor, limite) {
  return typeof valor === 'string' ? valor.slice(0, limite) : ''
}

export function conteudoDoAvisoDoCliente(aviso) {
  return JSON.stringify({
    titulo: texto(aviso.titulo, 80) || 'Seu horário',
    corpo: texto(aviso.corpo, 200),
    url: enderecoDosHorarios(aviso.slug),
  })
}

export async function processarAvisosDosClientes({ chamar, enviar }) {
  const lista = await chamar('avisos_do_cliente_para_enviar', {})
  const enviados = []
  const recusados = new Set()
  let falharam = 0

  const avisos = Array.isArray(lista) ? lista : []
  const resultados = await Promise.all(
    avisos.map((aviso) => {
      if (!servicosDePush.test(String(aviso.endpoint))) return 'apagar'
      return enviar(aviso, conteudoDoAvisoDoCliente(aviso), 24 * 60 * 60)
    }),
  )

  avisos.forEach((aviso, posicao) => {
    const resultado = resultados[posicao]
    if (resultado === 'enviado') enviados.push(aviso.id)
    else if (resultado === 'apagar') recusados.add(String(aviso.endpoint))
    else falharam++
  })

  if (enviados.length > 0 || recusados.size > 0) {
    await chamar('marcar_avisos_do_cliente', { p_enviados: enviados, p_endpoints_recusados: [...recusados] })
  }
  return { enviados: enviados.length, aparelhos_apagados: recusados.size, falharam }
}
