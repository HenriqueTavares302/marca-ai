import { partesEmSaoPaulo } from './fuso.js'

export const camposVazios = {
  como_foi_feito: '',
  cor_marca: '',
  cor_formula: '',
  cor_oxidante: '',
  cor_pausa_min: '',
  observacoes: '',
}

export function camposDaFicha(ficha) {
  if (!ficha) return { ...camposVazios }
  return {
    como_foi_feito: ficha.como_foi_feito || '',
    cor_marca: ficha.cor_marca || '',
    cor_formula: ficha.cor_formula || '',
    cor_oxidante: ficha.cor_oxidante || '',
    cor_pausa_min: ficha.cor_pausa_min ? String(ficha.cor_pausa_min) : '',
    observacoes: ficha.observacoes || '',
  }
}

export function temColoracao(ficha) {
  return Boolean(ficha && (ficha.cor_marca || ficha.cor_formula || ficha.cor_oxidante || ficha.cor_pausa_min))
}

export function resumoDaColoracao(ficha) {
  return [ficha.cor_marca, ficha.cor_formula, ficha.cor_oxidante, ficha.cor_pausa_min ? ficha.cor_pausa_min + ' min' : '']
    .filter(Boolean)
    .join(' · ')
}

export function diaEMes(inicio) {
  const [, mes, dia] = partesEmSaoPaulo(inicio).data.split('-')
  return dia + '/' + mes
}

export function ultimaFichaAntes(fichas, agendamento) {
  return fichas.find((ficha) => ficha.agendamento_id !== agendamento.id && ficha.inicio < agendamento.inicio) || null
}

export function lerPausa(texto) {
  const limpo = String(texto).trim()
  if (!limpo) return null
  return /^\d{1,3}$/.test(limpo) ? Number(limpo) : NaN
}

export function errosDaFicha(campos) {
  const erros = {}
  const pausa = lerPausa(campos.cor_pausa_min)
  if (pausa !== null && (Number.isNaN(pausa) || pausa < 1 || pausa > 240)) {
    erros.cor_pausa_min = 'Tempo de pausa: de 1 a 240 minutos.'
  }
  const algumTexto = ['como_foi_feito', 'cor_marca', 'cor_formula', 'cor_oxidante', 'observacoes'].some((campo) => campos[campo].trim())
  if (!algumTexto && pausa === null) erros.geral = 'Preencha pelo menos um campo.'
  return erros
}

export function dadosParaOBanco(campos) {
  const texto = (valor) => valor.trim() || null
  return {
    como_foi_feito: texto(campos.como_foi_feito),
    cor_marca: texto(campos.cor_marca),
    cor_formula: texto(campos.cor_formula),
    cor_oxidante: texto(campos.cor_oxidante),
    cor_pausa_min: lerPausa(campos.cor_pausa_min),
    observacoes: texto(campos.observacoes),
  }
}
