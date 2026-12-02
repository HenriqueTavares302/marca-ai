import { NavLink } from 'react-router-dom'

function BarraLateral({ itens }) {
  return (
    <nav
      aria-label="Navegação principal"
      className="fixed inset-y-0 left-0 z-10 hidden w-64 overflow-y-auto border-r border-borda bg-superficie px-3 pt-20 pb-4 md:block"
    >
      <ul className="flex flex-col gap-1">
        {itens.map((item) => {
          const Icone = item.icone

          return (
            <li key={item.caminho}>
              <NavLink
                to={item.caminho}
                end={item.exato}
                className={({ isActive }) =>
                  `relative flex min-h-12 w-full items-center gap-3 rounded-2xl px-4 py-2 ${
                    isActive ? 'bg-fundo font-semibold text-principal' : 'text-texto-suave hover:bg-fundo hover:text-texto'
                  }`
                }
              >
                {({ isActive }) => (
                  <>
                    {isActive && (
                      <span className="absolute inset-y-2 left-0 w-1 rounded-r-full bg-principal" aria-hidden="true" />
                    )}
                    <Icone className="size-6 shrink-0" strokeWidth={isActive ? 2.5 : 2} aria-hidden="true" />
                    <span className="min-w-0 break-words">{item.rotulo}</span>
                  </>
                )}
              </NavLink>
            </li>
          )
        })}
      </ul>
    </nav>
  )
}

export default BarraLateral
