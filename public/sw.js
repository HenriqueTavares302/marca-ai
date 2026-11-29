self.addEventListener('push', (evento) => {
  let dados = {}
  try {
    dados = evento.data ? evento.data.json() : {}
  } catch {
    dados = {}
  }
  const titulo = typeof dados.titulo === 'string' ? dados.titulo.slice(0, 80) : 'Lembrete do seu horário'
  const corpo = typeof dados.corpo === 'string' ? dados.corpo.slice(0, 200) : ''
  evento.waitUntil(self.registration.showNotification(titulo, { body: corpo, icon: '/favicon.svg', lang: 'pt-BR' }))
})

self.addEventListener('notificationclick', (evento) => {
  evento.notification.close()
  evento.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((janelas) => {
      const aberta = janelas.find((janela) => new URL(janela.url).origin === self.location.origin)
      if (aberta) {
        return aberta.navigate('/meus-agendamentos').then((janela) => (janela || aberta).focus())
      }
      return self.clients.openWindow('/meus-agendamentos')
    }),
  )
})
