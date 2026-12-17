import { describe, it } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { slugsReservados } from '../lib/slug.js'
import {
  documentosPendentes,
  mensagemDoErroDoAceite,
  rotuloDaCaixaDoAceite,
  textoDaVersao,
  textoDoAceite,
  tituloDoAceite,
  versaoDaPrivacidade,
  versaoDosTermos,
} from './termos.js'

const versoes = { termos: '2026-12-16', privacidade: '2026-12-16' }

function resposta(pendentes, termos = '2026-12-16', privacidade = '2026-12-16') {
  return { pendentes, versao_dos_termos: termos, versao_da_privacidade: privacidade }
}

describe('aceite dos termos', () => {
  it('as versões do front têm o formato que o banco aceita', () => {
    assert.match(versaoDosTermos, /^\d{4}-\d{2}-\d{2}$/)
    assert.match(versaoDaPrivacidade, /^\d{4}-\d{2}-\d{2}$/)
  })

  it('as versões do front são as mesmas que o script 53 grava', () => {
    const sql = readFileSync(new URL('../../supabase/53_termos_e_link.sql', import.meta.url), 'utf8')
    assert.match(sql, new RegExp("values \\('" + versaoDosTermos + "', '" + versaoDaPrivacidade + "', false\\)"))
  })

  it('a chave começa desligada no script 53', () => {
    const sql = readFileSync(new URL('../../supabase/53_termos_e_link.sql', import.meta.url), 'utf8')
    assert.match(sql, /pedir_aceite boolean not null default false/)
    assert.match(sql, /insert into privado\.termos_em_vigor \(versao_dos_termos, versao_da_privacidade, pedir_aceite\)\r?\nvalues \('[0-9-]+', '[0-9-]+', false\)/)
  })

  it('sem resposta ou com a chave desligada, nada fica pendente', () => {
    assert.deepEqual(documentosPendentes(null, versoes), [])
    assert.deepEqual(documentosPendentes({ pendentes: [] }, versoes), [])
    assert.deepEqual(documentosPendentes(resposta([]), versoes), [])
    assert.deepEqual(documentosPendentes({ erro: 'sem_permissao' }, versoes), [])
  })

  it('mostra os documentos pendentes na ordem termos e privacidade', () => {
    assert.deepEqual(documentosPendentes(resposta(['privacidade', 'termos']), versoes), ['termos', 'privacidade'])
    assert.deepEqual(documentosPendentes(resposta(['privacidade']), versoes), ['privacidade'])
  })

  it('ignora documento desconhecido', () => {
    assert.deepEqual(documentosPendentes(resposta(['termos', 'outro']), versoes), ['termos'])
  })

  it('não pede o aceite quando a versão do banco é outra que a do texto deste app', () => {
    assert.deepEqual(documentosPendentes(resposta(['termos'], '2027-01-10'), versoes), [])
    assert.deepEqual(documentosPendentes(resposta(['privacidade'], '2026-12-16', '2027-01-10'), versoes), [])
  })

  it('escreve a versão como data', () => {
    assert.equal(textoDaVersao('2026-12-16'), 'Versão de 16/12/2026')
    assert.equal(textoDaVersao(''), '')
    assert.equal(textoDaVersao(undefined), '')
  })

  it('título, texto e caixa conforme o que está pendente', () => {
    assert.equal(tituloDoAceite(['termos', 'privacidade']), 'Termos de uso e política de privacidade')
    assert.equal(tituloDoAceite(['termos']), 'Atualizamos os termos de uso')
    assert.equal(tituloDoAceite(['privacidade']), 'Atualizamos a política de privacidade')
    assert.equal(
      textoDoAceite(['termos', 'privacidade']),
      'Para continuar usando o Marca Aí no seu salão, leia e aceite os termos de uso e a política de privacidade.',
    )
    assert.equal(textoDoAceite(['privacidade']), 'Para continuar usando o Marca Aí no seu salão, leia e aceite a política de privacidade.')
    assert.equal(rotuloDaCaixaDoAceite(['termos', 'privacidade']), 'Li e aceito os termos de uso e a política de privacidade.')
    assert.equal(rotuloDaCaixaDoAceite(['termos']), 'Li e aceito os termos de uso.')
  })

  it('mensagens dos erros do aceite', () => {
    assert.match(mensagemDoErroDoAceite('versao_desatualizada', 'padrão'), /Recarregue a página/)
    assert.match(mensagemDoErroDoAceite('aceite_desligado', 'padrão'), /Recarregue a página/)
    assert.equal(mensagemDoErroDoAceite('sem_internet', 'padrão'), 'padrão')
  })
})

describe('links reservados', () => {
  it('a lista do front é a mesma do banco', () => {
    const sql = readFileSync(new URL('../../supabase/53_termos_e_link.sql', import.meta.url), 'utf8')
    const lista = sql.match(/create function privado\.links_reservados\(\)[\s\S]*?array\[([\s\S]*?)\]/)[1]
    const doBanco = [...lista.matchAll(/'([a-z-]+)'/g)].map((item) => item[1]).sort()
    assert.deepEqual([...slugsReservados].sort(), doBanco)
  })

  it('termos e privacidade são links reservados', () => {
    assert.ok(slugsReservados.includes('termos'))
    assert.ok(slugsReservados.includes('privacidade'))
  })
})
