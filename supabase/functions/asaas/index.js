import { criarAtendimento } from './servidor.js'

function chaveSecreta() {
  try {
    const chaves = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}')
    if (typeof chaves.default === 'string' && chaves.default) return chaves.default
  } catch {
    return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
}

Deno.serve(
  criarAtendimento({
    enderecoDoBanco: Deno.env.get('SUPABASE_URL'),
    chaveDoServidor: chaveSecreta(),
    tokenDoWebhook: Deno.env.get('ASAAS_WEBHOOK_TOKEN'),
    chaveDoAsaas: Deno.env.get('ASAAS_API_KEY'),
    ambiente: Deno.env.get('ASAAS_AMBIENTE'),
  }),
)
