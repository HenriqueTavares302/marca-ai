try {
  var temaSalvo = localStorage.getItem('tema')
  var prefereEscuro = window.matchMedia('(prefers-color-scheme: dark)').matches
  if (temaSalvo === 'escuro' || (!temaSalvo && prefereEscuro)) {
    document.documentElement.dataset.tema = 'escuro'
  }
} catch {}
