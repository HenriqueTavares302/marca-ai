const formatoDoSlug = /^[a-z0-9]+(-[a-z0-9]+)*$/

export const slugsReservados = [
  'salao',
  'servicos',
  'agendar',
  'meus-agendamentos',
  'avaliar',
  'entrar',
  'cadastro',
  'assets',
  'fontes',
  'icones',
  'api',
  'admin',
  'app',
  'ajuda',
  'conta',
  'login',
  'sair',
  'inicio',
  'novo',
  'termos',
  'privacidade',
  'sobre',
  'suporte',
  'contato',
  'planos',
  'www',
  'marca-ai',
  'marcaai',
]

export function slugValido(slug) {
  const texto = typeof slug === 'string' ? slug : ''
  return texto.length >= 3 && texto.length <= 60 && formatoDoSlug.test(texto) && !slugsReservados.includes(texto)
}
