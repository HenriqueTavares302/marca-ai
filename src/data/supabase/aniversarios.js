import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'

export async function listarAniversariantes() {
  const resultado = await executar((c) =>
    c
      .from('clientes')
      .select('id, nome, telefone, aniversario_dia, aniversario_mes')
      .is('removido_em', null)
      .not('aniversario_mes', 'is', null),
  )
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return Array.isArray(resultado.dados) ? resultado.dados : []
}
