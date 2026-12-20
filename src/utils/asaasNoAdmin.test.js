import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  avisosAbertos,
  textoDaCobrancaAberta,
  textoDaCobrancaDoAdmin,
  textoDoAviso,
  textoDoInterruptor,
  textoDosDadosDeCobranca,
} from './asaasNoAdmin.js'
import { avisoDaAssinatura, fraseDoPagamentoNoBloqueio, fraseDoPagamentoPeloApp, textosDoBloqueio } from './assinatura.js'

test('os avisos do Asaas dizem o que aconteceu e se a assinatura mudou', () => {
  assert.equal(textoDoAviso({ tipo: 'cobranca_desconhecida', detalhe: { asaas_id: 'pay_mao1' } }),
    'A cobrança pay_mao1 não foi criada pelo app (feita à mão no painel do Asaas ou de outro salão). Nada mudou.')
  assert.equal(textoDoAviso({ tipo: 'cobranca_nao_confere', detalhe: { asaas_id: 'pay_b1' } }),
    'A cobrança pay_b1 não confere com o salão (referência ou cliente diferentes). Nada mudou.')
  assert.equal(textoDoAviso({ tipo: 'chave_vai_vencer', detalhe: { ambiente: 'producao', expira_por_falta_de_uso: '2027-06-01T00:00:00' } }),
    'A chave do Asaas (produção) vai vencer em 01/06/2027. Troque a chave antes, pelo guia de publicação.')
  assert.equal(textoDoAviso({ tipo: 'chave_parou', detalhe: { ambiente: 'sandbox', evento: 'ACCESS_TOKEN_EXPIRED' } }),
    'A chave do Asaas (sandbox) venceu. Nenhuma cobrança sai até trocar a chave.')
  assert.match(textoDoAviso({ tipo: 'valor_diferente', detalhe: { valor_pago: 10, valor_da_cobranca: 29.9 } }), /10,00 numa cobrança de R\$\s29,90/)
  assert.match(textoDoAviso({ tipo: 'estorno', detalhe: { valor: 29.9, vencimento_desfeito: false } }), /não voltou sozinho/)
  assert.match(textoDoAviso({ tipo: 'estorno', detalhe: { valor: 29.9, vencimento_desfeito: true } }), /voltou a ser o de antes/)
  assert.equal(textoDoAviso({ tipo: 'falha_ao_gerar', detalhe: { falhas: 3, ultimo_erro: 'asaas_400:invalid_cpfCnpj' } }),
    'A cobrança não foi gerada depois de 3 tentativas (último erro: asaas_400:invalid_cpfCnpj).')
  assert.equal(textoDoAviso({ tipo: 'outro' }), 'Aviso do Asaas.')
  assert.equal(textoDoAviso(null), 'Aviso do Asaas.')
})

test('só os avisos abertos aparecem na faixa', () => {
  assert.deepEqual(avisosAbertos([{ id: 1, resolvido_em: null }, { id: 2, resolvido_em: '2027-01-01' }]), [{ id: 1, resolvido_em: null }])
  assert.deepEqual(avisosAbertos(null), [])
})

test('interruptor, cobrança aberta e lista de cobranças', () => {
  assert.equal(textoDoInterruptor(false, 'sandbox'), 'Cobrança pelo Asaas: desligada')
  assert.equal(textoDoInterruptor(true, 'sandbox'), 'Cobrança pelo Asaas: ligada (sandbox)')
  assert.match(textoDaCobrancaAberta({ status: 'pendente', valor: 29.9, vence_em: '2027-01-15' }), /^Cobrança aberta: R\$\s29,90 · vence em 15\/01\/2027$/)
  assert.match(textoDaCobrancaAberta({ status: 'vencida', valor: 29.9, vence_em: '2027-01-15' }), /^Cobrança vencida: .* · venceu em 15\/01\/2027$/)
  assert.match(textoDaCobrancaAberta({ status: 'criando', valor: 29.9 }), /^Gerando cobrança de R\$\s29,90$/)
  assert.equal(textoDaCobrancaAberta(null), '')
  assert.match(textoDaCobrancaDoAdmin({ status: 'paga', valor: 29.9, vence_em: '2027-01-15', paga_em: '2027-01-12', forma: 'pix', aplicada: false, ambiente: 'sandbox' }),
    /^Paga · R\$\s29,90 · vence em 15\/01\/2027 · paga em 12\/01\/2027 \(Pix\) · não mudou a assinatura · sandbox$/)
  assert.equal(textoDosDadosDeCobranca(null), 'O dono ainda não informou CPF ou CNPJ.')
  assert.equal(textoDosDadosDeCobranca({ tipo: 'cpf', documento: '***.000.001-**', cliente_no_asaas: true }), 'CPF ***.000.001-** · cliente criado no Asaas')
})

test('com o pagamento pelo app ligado, o aviso da Agenda manda pagar pelo app, sem o suporte', () => {
  const atrasada = {
    status: 'atrasada',
    vencimento: '2027-01-05',
    dias_de_atraso: 3,
    valor_da_proxima_cobranca: 29.9,
    periodo: 'mensal',
    whatsapp_do_suporte: '5500900000000',
  }
  const pelo = avisoDaAssinatura(atrasada, true)
  assert.equal(pelo.linhas.at(-1), fraseDoPagamentoPeloApp)
  assert.equal(pelo.contato.linkDoWhatsapp, '')
  const semApp = avisoDaAssinatura(atrasada)
  assert.notEqual(semApp.linhas.at(-1), fraseDoPagamentoPeloApp)
  assert.notEqual(semApp.contato.linkDoWhatsapp, '')
  const aviso = avisoDaAssinatura({ status: 'ativa', vencimento: '2027-01-15', fase: 'aviso', dias_para_vencer: 5, valor_da_proxima_cobranca: 29.9, periodo: 'mensal' }, true)
  assert.equal(aviso.linhas.at(-1), fraseDoPagamentoPeloApp)
})

test('painel bloqueado manda pagar pelo app quando a cobrança está ligada', () => {
  const situacao = { bloqueado: true, dono: true, motivo: 'atraso', vencimento: '2026-12-10', dias_de_atraso: 10, valor_da_proxima_cobranca: 29.9 }
  assert.equal(textosDoBloqueio(situacao, true).linhas.at(-1), fraseDoPagamentoNoBloqueio)
  assert.notEqual(textosDoBloqueio(situacao).linhas.at(-1), fraseDoPagamentoNoBloqueio)
})
