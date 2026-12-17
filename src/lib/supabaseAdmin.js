import { createClient } from '@supabase/supabase-js'
import { chaveDaSessaoDoAdmin } from '../utils/admin.js'

const url = import.meta.env.VITE_SUPABASE_URL
const chavePublica = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY

function armazenamentoDaAba() {
  try {
    return window.sessionStorage
  } catch {
    return undefined
  }
}

export const armazenamentoDoAdmin = armazenamentoDaAba()

export function criarClienteDeConferencia() {
  if (!url || !chavePublica) return null
  return createClient(url, chavePublica, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
      storageKey: chaveDaSessaoDoAdmin + '-conferencia',
    },
  })
}

export const supabaseAdmin =
  url && chavePublica && armazenamentoDoAdmin
    ? createClient(url, chavePublica, {
        auth: {
          storage: armazenamentoDoAdmin,
          storageKey: chaveDaSessaoDoAdmin,
          persistSession: true,
          autoRefreshToken: true,
          detectSessionInUrl: false,
        },
      })
    : null
