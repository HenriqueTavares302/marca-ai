import { mediaDasAvaliacoes } from '../../utils/avaliacao.js'

function numeroOuNulo(valor) {
  if (valor === null || valor === undefined) return null
  const numero = Number(valor)
  return Number.isFinite(numero) ? numero : null
}

function lista(valor) {
  return Array.isArray(valor) ? valor : []
}

function porOrdem(a, b) {
  return (a.ordem ?? 0) - (b.ordem ?? 0) || a.id - b.id
}

export function traduzirVitrine(resposta, enderecoDaFoto = () => null) {
  if (!resposta || typeof resposta !== 'object' || !resposta.salao) return null

  const categorias = lista(resposta.categorias).slice().sort(porOrdem)
  const nomeDaCategoria = new Map(categorias.map((categoria) => [categoria.id, categoria.nome]))
  const salao = resposta.salao

  return {
    salao: {
      id: salao.id,
      nome: salao.nome,
      descricao: salao.descricao ?? null,
      foto_capa_url: salao.foto_capa_url ? enderecoDaFoto(salao.foto_capa_url) : null,
      endereco: salao.endereco ?? null,
      telefone: salao.telefone ?? null,
      whatsapp: salao.whatsapp ?? null,
      intervalo_minutos: numeroOuNulo(salao.intervalo_minutos),
      antecedencia_minima_minutos: numeroOuNulo(salao.antecedencia_minima_minutos),
      cancelamento_minimo_minutos: numeroOuNulo(salao.cancelamento_minimo_minutos),
      prazo_para_agendar_dias: numeroOuNulo(salao.prazo_para_agendar_dias),
      pix_ativo: salao.pix_ativo === true,
      pix_cobranca: salao.pix_ativo === true ? salao.pix_cobranca || 'inteiro' : null,
      pix_sinal: numeroOuNulo(salao.pix_sinal),
      fuso_horario: salao.fuso_horario || 'America/Sao_Paulo',
      lista_de_espera: salao.lista_de_espera !== false,
      aceita_agendamentos: salao.aceita_agendamentos !== false,
      avaliacoes: resposta.avaliacoes ? mediaDasAvaliacoes(resposta.avaliacoes) : null,
    },
    profissionais: lista(resposta.profissionais).map((profissional) => ({
      id: profissional.id,
      nome: profissional.nome,
      foto_url: profissional.foto_url ? enderecoDaFoto(profissional.foto_url) : null,
      ativo: true,
    })),
    categorias: categorias.map((categoria) => categoria.nome),
    servicos: lista(resposta.servicos)
      .map((servico) => ({
        id: servico.id,
        nome: servico.nome,
        categoria: nomeDaCategoria.get(servico.categoria_id) ?? null,
        descricao: servico.descricao ?? null,
        foto_url: servico.foto_url ?? null,
        duracao_min: numeroOuNulo(servico.duracao_min),
        preco: numeroOuNulo(servico.preco),
        tipo_preco: servico.tipo_preco,
        ativo: true,
        ordem: servico.ordem ?? 0,
      }))
      .sort(porOrdem),
    servico_variacoes: lista(resposta.variacoes)
      .map((variacao) => ({
        id: variacao.id,
        servico_id: variacao.servico_id,
        nome: variacao.nome,
        preco: numeroOuNulo(variacao.preco),
        duracao_min: numeroOuNulo(variacao.duracao_min),
        ordem: variacao.ordem ?? 0,
      }))
      .sort((a, b) => a.servico_id - b.servico_id || porOrdem(a, b)),
    profissional_servicos: lista(resposta.profissional_servicos).map((ligacao) => ({
      profissional_id: ligacao.profissional_id,
      servico_id: ligacao.servico_id,
      preco: numeroOuNulo(ligacao.preco),
    })),
    profissional_variacoes: lista(resposta.profissional_variacoes).map((ligacao) => ({
      profissional_id: ligacao.profissional_id,
      variacao_id: ligacao.variacao_id,
      preco: numeroOuNulo(ligacao.preco),
    })),
    mais_pedidos: lista(resposta.mais_pedidos).filter((id) => Number.isInteger(id)),
    horarios_trabalho: lista(resposta.horarios_trabalho).map((horario) => ({
      profissional_id: horario.profissional_id,
      dia_semana: horario.dia_semana,
      inicio: horario.inicio,
      fim: horario.fim,
    })),
    horarios_especiais: lista(resposta.horarios_especiais).map((horario) => ({
      profissional_id: horario.profissional_id,
      data: horario.data,
      inicio: horario.inicio,
      fim: horario.fim,
    })),
  }
}

function horaEmMinutos(hora) {
  const partes = /^(\d{2}):(\d{2})/.exec(String(hora))
  return partes ? Number(partes[1]) * 60 + Number(partes[2]) : null
}

export function traduzirHorariosLivres(resposta) {
  const horarios = resposta && Array.isArray(resposta.horarios) ? resposta.horarios : []
  return horarios
    .map((horario) => ({
      minutos: horaEmMinutos(horario.hora),
      hora: String(horario.hora).slice(0, 5),
      profissionalId: horario.profissional ? horario.profissional.id : null,
    }))
    .filter((horario) => horario.minutos !== null && Number.isInteger(horario.profissionalId))
}

const motivosDaPausa = ['folga', 'ferias', 'feriado', 'compromisso', 'curso', 'outro']

function horaValida(texto) {
  return typeof texto === 'string' && /^\d{2}:\d{2}$/.test(texto)
}

export function traduzirAvisosDosHorarios(resposta) {
  const pausas = resposta && Array.isArray(resposta.pausas) ? resposta.pausas : []
  const antecedencia = resposta && resposta.antecedencia
  return {
    pausas: pausas
      .filter((pausa) => pausa && horaValida(pausa.inicio) && horaValida(pausa.fim))
      .slice(0, 3)
      .map((pausa) => ({
        inicio: pausa.inicio,
        fim: pausa.fim,
        motivo: motivosDaPausa.includes(pausa.motivo) ? pausa.motivo : 'outro',
        desdeOInicio: pausa.desde_o_inicio === true,
        ateOFim: pausa.ate_o_fim === true,
      })),
    candidatos: resposta && Number.isInteger(resposta.candidatos) ? resposta.candidatos : 0,
    duracao: resposta && Number.isInteger(resposta.duracao_min) ? resposta.duracao_min : null,
    antecedencia:
      antecedencia && Number.isInteger(antecedencia.minutos)
        ? { aPartir: horaValida(antecedencia.a_partir) ? antecedencia.a_partir : null, minutos: antecedencia.minutos }
        : null,
  }
}

export function traduzirDias(resposta) {
  return lista(resposta).map((dia) => ({
    data: dia.data,
    aberto: dia.aberto === true,
    temHorarioLivre: dia.tem_horario_livre === true,
    motivo: typeof dia.motivo === 'string' ? dia.motivo : null,
    outrosAtendem: dia.outros_atendem === true,
  }))
}

function traduzirItem(item, vitrine) {
  const doCardapio = vitrine ? vitrine.servicos.find((servico) => servico.id === item.servico_id) : null
  const variacaoId = item.variacao_id ?? null
  const variacaoDoCardapio =
    vitrine && variacaoId !== null ? vitrine.servico_variacoes.find((variacao) => variacao.id === variacaoId) : null
  const preco = numeroOuNulo(item.preco)
  return {
    id: item.servico_id,
    servico_id: item.servico_id,
    variacao_id: variacaoId,
    preco,
    duracao_min: numeroOuNulo(item.duracao_min),
    servico: doCardapio
      ? { ...doCardapio, nome: item.nome }
      : { id: item.servico_id, nome: item.nome, tipo_preco: preco === null ? 'consulta' : 'fixo', ativo: false },
    variacao: variacaoId === null ? null : variacaoDoCardapio || { id: variacaoId, nome: item.variacao },
  }
}

function traduzirPix(pix) {
  if (!pix || typeof pix.chave !== 'string' || typeof pix.nome !== 'string' || typeof pix.cidade !== 'string') return null
  return { chave: pix.chave, nome: pix.nome, cidade: pix.cidade }
}

export function traduzirAgendamento(resposta, vitrine, enderecoDaFoto = () => null) {
  if (!resposta || typeof resposta !== 'object' || !Number.isInteger(resposta.id)) return null
  const profissional = resposta.profissional || {}
  return {
    id: resposta.id,
    inicio: resposta.inicio,
    fim: resposta.fim,
    criado_em: typeof resposta.criado_em === 'string' ? resposta.criado_em : null,
    status: resposta.status,
    valor_total: numeroOuNulo(resposta.valor_total),
    valor_combinado: numeroOuNulo(resposta.valor_combinado),
    valor_a_combinar: resposta.valor_a_combinar === true,
    forma_pagamento: resposta.forma_pagamento,
    pago: resposta.pago === true,
    valor_pix: numeroOuNulo(resposta.valor_pix),
    pix: traduzirPix(resposta.pix),
    pode_alterar: resposta.pode_alterar === true,
    profissional_id: profissional.id ?? null,
    profissional: {
      id: profissional.id ?? null,
      nome: profissional.nome || '',
      foto_url: profissional.foto_url ? enderecoDaFoto(profissional.foto_url) : null,
    },
    cliente: resposta.cliente ? { nome: resposta.cliente.nome, telefone: resposta.cliente.telefone } : null,
    observacoes: null,
    servicos: lista(resposta.servicos).map((item) => traduzirItem(item, vitrine)),
  }
}
