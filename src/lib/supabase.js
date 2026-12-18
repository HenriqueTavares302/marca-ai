import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const chavePublica = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY

export const supabase = url && chavePublica ? createClient(url, chavePublica) : null

export function criarClienteDeConferenciaDaEquipe() {
  if (!url || !chavePublica) return null
  return createClient(url, chavePublica, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
      storageKey: 'marca-ai:conferencia-da-equipe',
    },
  })
}
