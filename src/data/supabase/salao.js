import { supabase } from '../../lib/supabase.js'
import { horariosQueCabem, horariosQuePassaram, montarListaDoDia, situacaoDoDiaNaAgenda } from '../../utils/agenda.js'
import { abertosDoProfissional, juntarTurnosComAbertos } from '../../utils/abrirHorario.js'
import { resumirAvaliacoes } from '../../utils/avaliacao.js'
import { lerAniversario } from '../../utils/aniversario.js'
import { apenasDigitosDoCelular, errosDoCliente } from '../../utils/cliente.js'
import { motivosParaOCliente } from '../../utils/diaFechado.js'
import { agendamentosForaDoHorario, errosDosHorarios, horariosDosDias } from '../../utils/expediente.js'
import { limiteDoFechamento } from '../../utils/fecharHorarios.js'
import { listarSemForma } from '../../utils/formaRecebida.js'
import { diaDaSemana, hojeEmSaoPaulo, instanteEmSaoPaulo, partesEmSaoPaulo, somarDias } from '../../utils/fuso.js'
import {
  errosDoHorarioEspecial,
  intervalosDoProfissionalNaData,
  intervalosDoSalaoNaData,
  juntarLinhasPorData,
} from '../../utils/horarioEspecial.js'
import { minutosDaHora } from '../../utils/horariosLivres.js'
import { montarResumo, periodoDoResumo } from '../../utils/resumo.js'
import { errosDoServico, temErros } from '../../utils/servico.js'
import { ErroDosDados } from './erros.js'
import { executar, executarTodas } from './executar.js'
import { traduzirDias, traduzirHorariosLivres } from './traducoes.js'
import { buscarVitrine, limparCacheDaVitrine } from './vitrine.js'

export const colunasDoAgendamento =
  'id, cliente_id, profissional_id, inicio, fim, status, valor_total, valor_combinado, valor_a_combinar, forma_pagamento, pago, valor_pix, forma_recebida, concluido_sozinho_em, observacoes, criado_em, origem, remarcado_em, serie_id, ' +
  'serie:series(frequencia), ' +
  'cliente:clientes(id, nome, telefone, aniversario_dia, aniversario_mes, removido_em), itens:agendamento_servicos(servico_id, variacao_id, preco, duracao_min)'

const colunasDoCliente = 'id, nome, telefone, email, observacoes, aniversario_dia, aniversario_mes, criado_em, removido_em'

function numeroOuNulo(valor) {
  if (valor === null || valor === undefined) return null
  const numero = Number(valor)
  return Number.isFinite(numero) ? numero : null
}

async function ler(pedido) {
  const resultado = await executar(pedido)
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados
}

async function lerTodas(pedido) {
  const resultado = await executarTodas(pedido)
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados
}

let perfilGuardado = null

export async function quemSouEu() {
  if (!supabase) throw new ErroDosDados('sem_configuracao')
  const { data } = await supabase.auth.getSession()
  const usuario = data && data.session ? data.session.user : null
  if (!usuario) throw new ErroDosDados('sessao_vencida')
  if (perfilGuardado && perfilGuardado.usuario === usuario.id) return perfilGuardado.perfil
  const [perfil, salao] = await Promise.all([
    ler((cliente) => cliente.from('profissionais').select('id, nome, papel, ativo, salao_id').eq('user_id', usuario.id).maybeSingle()),
    ler((cliente) => cliente.from('salao').select('slug').maybeSingle()),
  ])
  if (!perfil || !perfil.ativo || !salao) throw new ErroDosDados('sem_permissao')
  perfil.slug = salao.slug
  perfilGuardado = { usuario: usuario.id, perfil }
  return perfil
}

export async function filtroDoProfissional(profissionalId) {
  const eu = await quemSouEu()
  return eu.papel === 'dono' ? profissionalId || null : eu.id
}

async function lerCatalogoDoSalao() {
  const [servicos, variacoes, ligacoes, precosDeVariacao, categorias, profissionais] = await Promise.all([
    ler((c) => c.from('servicos').select('id, categoria_id, nome, descricao, foto_url, duracao_min, preco, tipo_preco, ativo, ordem, criado_em, retorno_dias').order('ordem').order('id')),
    ler((c) => c.from('servico_variacoes').select('id, servico_id, nome, preco, duracao_min, ordem, ativa').order('ordem').order('id')),
    ler((c) => c.from('profissional_servicos').select('profissional_id, servico_id, preco')),
    ler((c) => c.from('profissional_variacoes').select('profissional_id, variacao_id, preco')),
    ler((c) => c.from('categorias').select('id, nome, ordem').order('ordem').order('id')),
    ler((c) => c.from('profissionais').select('id, nome, foto_url, papel, ativo').order('id')),
  ])
  const nomeDaCategoria = new Map(categorias.map((categoria) => [categoria.id, categoria.nome]))
  return {
    servicos: servicos.map((servico) => ({
      id: servico.id,
      nome: servico.nome,
      categoria: nomeDaCategoria.get(servico.categoria_id) || '',
      descricao: servico.descricao,
      foto_url: servico.foto_url,
      duracao_min: servico.duracao_min,
      preco: numeroOuNulo(servico.preco),
      tipo_preco: servico.tipo_preco,
      ativo: servico.ativo,
      ordem: servico.ordem,
      criado_em: servico.criado_em,
      retorno_dias: servico.retorno_dias,
    })),
    variacoes: variacoes.map((variacao) => ({ ...variacao, preco: numeroOuNulo(variacao.preco) })),
    ligacoes: ligacoes.map((ligacao) => ({ ...ligacao, preco: numeroOuNulo(ligacao.preco) })),
    precosDeVariacao: precosDeVariacao.map((linha) => ({ ...linha, preco: numeroOuNulo(linha.preco) })),
    categorias: categorias.map((categoria) => categoria.nome),
    profissionais,
  }
}

function completarAgendamento(agendamento, catalogo) {
  return {
    id: agendamento.id,
    cliente_id: agendamento.cliente_id,
    profissional_id: agendamento.profissional_id,
    inicio: agendamento.inicio,
    fim: agendamento.fim,
    status: agendamento.status,
    valor_total: numeroOuNulo(agendamento.valor_total),
    valor_combinado: numeroOuNulo(agendamento.valor_combinado),
    valor_a_combinar: agendamento.valor_a_combinar === true,
    forma_pagamento: agendamento.forma_pagamento,
    pago: agendamento.pago,
    valor_pix: numeroOuNulo(agendamento.valor_pix),
    forma_recebida: agendamento.forma_recebida,
    concluido_sozinho_em: agendamento.concluido_sozinho_em || null,
    observacoes: agendamento.observacoes,
    criado_em: agendamento.criado_em,
    origem: agendamento.origem || null,
    remarcado_em: agendamento.remarcado_em || null,
    serie_id: agendamento.serie_id || null,
    frequencia: agendamento.serie ? agendamento.serie.frequencia : null,
    cliente: agendamento.cliente || { id: agendamento.cliente_id, nome: 'Cliente', telefone: null, removido_em: null },
    profissional: catalogo.profissionais.find((profissional) => profissional.id === agendamento.profissional_id) || null,
    servicos: (agendamento.itens || []).map((item) => ({
      agendamento_id: agendamento.id,
      servico_id: item.servico_id,
      variacao_id: item.variacao_id,
      preco: numeroOuNulo(item.preco),
      duracao_min: item.duracao_min,
      servico: catalogo.servicos.find((servico) => servico.id === item.servico_id),
      variacao: catalogo.variacoes.find((variacao) => variacao.id === item.variacao_id) || null,
    })),
  }
}

function inicioDoDia(data) {
  return new Date(instanteEmSaoPaulo(data, 0)).toISOString()
}

function inicioDoDiaSeguinte(data) {
  return new Date(instanteEmSaoPaulo(somarDias(data, 1), 0)).toISOString()
}

async function lerAgendamentos(filtrar) {
  return lerTodas((c) => filtrar(c.from('agendamentos').select(colunasDoAgendamento)).order('inicio').order('id'))
}

export async function listarProfissionaisAtivos() {
  return ler((c) => c.from('profissionais').select('id, nome, foto_url, papel, ativo').eq('ativo', true).order('id'))
}

async function notasDosAtendimentos(ids) {
  if (ids.length === 0) return new Map()
  const linhas = await ler((c) => c.from('avaliacoes').select('agendamento_id, nota').in('agendamento_id', ids))
  return new Map(linhas.map((linha) => [linha.agendamento_id, linha.nota]))
}

function faixaDaAgenda(salao) {
  if (!salao || !salao.agenda_desde || !salao.agenda_ate) return null
  return { desde: minutosDaHora(salao.agenda_desde), ate: minutosDaHora(salao.agenda_ate) }
}

export async function listarAgendaDoDia(data, profissionalId) {
  const filtro = await filtroDoProfissional(profissionalId)
  const [catalogo, vitrine] = await Promise.all([lerCatalogoDoSalao(), buscarVitrine()])
  const doDia = catalogo.profissionais.filter((profissional) => profissional.ativo && (!filtro || profissional.id === filtro))
  const ids = doDia.map((profissional) => profissional.id)
  const de = inicioDoDia(data)
  const ate = inicioDoDiaSeguinte(data)
  const ativos = catalogo.profissionais.filter((profissional) => profissional.ativo).map((profissional) => profissional.id)
  const [agendamentos, bloqueios, semana, especiais, horasDaAgenda, abertosDoSalao] = await Promise.all([
    lerAgendamentos((q) => q.in('profissional_id', ids).gte('inicio', de).lt('inicio', ate).is('removido_da_agenda_em', null)),
    ler((c) => c.from('bloqueios').select('id, profissional_id, inicio, fim, motivo, motivo_para_cliente').in('profissional_id', ids).lt('inicio', ate).gt('fim', de).order('inicio')),
    ler((c) => c.from('horarios_trabalho').select('id, profissional_id, dia_semana, inicio, fim').in('profissional_id', ids).eq('dia_semana', diaDaSemana(data)).order('inicio')),
    ler((c) => c.from('horarios_especiais').select('id, profissional_id, data, inicio, fim').in('profissional_id', ids).eq('data', data).order('inicio')),
    ler((c) => c.from('salao').select('agenda_desde, agenda_ate').single()),
    ler((c) => c.from('horarios_abertos').select('id, profissional_id, data, inicio, fim').in('profissional_id', ativos).eq('data', data).order('inicio')),
  ])
  const abertos = abertosDoSalao.filter((aberto) => ids.includes(aberto.profissional_id))
  const turnosNormais = ids.flatMap((id) =>
    intervalosDoProfissionalNaData(semana, especiais, id, data).map((turno) => ({ inicio: turno.inicio, fim: turno.fim, profissional_id: id })),
  )
  const turnos = ids.flatMap((id) =>
    juntarTurnosComAbertos(
      turnosNormais.filter((turno) => turno.profissional_id === id),
      abertosDoProfissional(abertos, id, data),
    ).map((turno) => ({ inicio: turno.inicio, fim: turno.fim, profissional_id: id, dia_semana: diaDaSemana(data) })),
  )
  const salaoAberto =
    turnos.length > 0 ||
    abertosDoSalao.length > 0 ||
    (vitrine.dados ? intervalosDoSalaoNaData(vitrine.dados.horarios_trabalho, vitrine.dados.horarios_especiais, ativos, data).length > 0 : false)
  const comFicha = new Set(
    agendamentos.length === 0
      ? []
      : (
          await ler((c) =>
            c.from('fichas_do_atendimento').select('agendamento_id').in('agendamento_id', agendamentos.map((agendamento) => agendamento.id)),
          )
        ).map((linha) => linha.agendamento_id),
  )
  const notas = await notasDosAtendimentos(agendamentos.map((agendamento) => agendamento.id))
  return {
    profissionais: doDia,
    agendamentos: agendamentos.map((agendamento) => ({
      ...completarAgendamento(agendamento, catalogo),
      tem_ficha: comFicha.has(agendamento.id),
      nota: notas.get(agendamento.id) || null,
    })),
    bloqueios,
    turnos,
    turnosNormais,
    abertos,
    salaoAberto,
    faixa: faixaDaAgenda(horasDaAgenda),
  }
}

export async function listarHorariosSemServico(data, profissionalId, duracao, passados = false) {
  const filtro = await filtroDoProfissional(profissionalId)
  const [dia, vitrine] = await Promise.all([listarAgendaDoDia(data, filtro), buscarVitrine()])
  if (vitrine.erro) throw new ErroDosDados(vitrine.erro)
  const intervalo = vitrine.dados.salao.intervalo_minutos
  const agora = partesEmSaoPaulo(Date.now())
  const lista = montarListaDoDia({
    data,
    agendamentos: dia.agendamentos,
    bloqueios: dia.bloqueios,
    turnos: dia.turnos,
    profissionais: dia.profissionais,
    intervalo,
    hoje: agora.data,
    agoraMinutos: agora.minutosDoDia,
  })
  return (passados ? horariosQuePassaram(lista, intervalo, duracao) : horariosQueCabem(lista, intervalo, duracao)).map((minutos) => ({
    minutos,
    hora: String(Math.floor(minutos / 60)).padStart(2, '0') + ':' + String(minutos % 60).padStart(2, '0'),
    profissionalId: filtro,
  }))
}

export async function listarSituacaoDosDiasDaAgenda(datas, profissionalId) {
  if (datas.length === 0) return []
  const filtro = await filtroDoProfissional(profissionalId)
  const [ativos, vitrine] = await Promise.all([listarProfissionaisAtivos(), buscarVitrine()])
  if (vitrine.erro) throw new ErroDosDados(vitrine.erro)
  const profissionais = ativos.filter((profissional) => !filtro || profissional.id === filtro)
  const ids = profissionais.map((profissional) => profissional.id)
  const ordenadas = [...datas].sort()
  const primeira = ordenadas[0]
  const ultima = ordenadas[ordenadas.length - 1]
  const de = inicioDoDia(primeira)
  const ate = inicioDoDiaSeguinte(ultima)
  const [agendamentos, bloqueios, semana, especiais, abertos] = await Promise.all([
    lerTodas((c) =>
      c.from('agendamentos').select('id, profissional_id, inicio, fim, status').in('profissional_id', ids)
        .gte('inicio', de).lt('inicio', ate).neq('status', 'cancelado').order('inicio').order('id'),
    ),
    ler((c) => c.from('bloqueios').select('id, profissional_id, inicio, fim').in('profissional_id', ids).lt('inicio', ate).gt('fim', de)),
    ler((c) => c.from('horarios_trabalho').select('profissional_id, dia_semana, inicio, fim').in('profissional_id', ids)),
    ler((c) => c.from('horarios_especiais').select('profissional_id, data, inicio, fim').in('profissional_id', ids).gte('data', primeira).lte('data', ultima)),
    ler((c) => c.from('horarios_abertos').select('profissional_id, data, inicio, fim').in('profissional_id', ids).gte('data', primeira).lte('data', ultima)),
  ])
  const hoje = hojeEmSaoPaulo()
  const agoraMinutos = partesEmSaoPaulo(Date.now()).minutosDoDia
  return datas.map((data) => ({
    data,
    situacao: situacaoDoDiaNaAgenda({
      data,
      agendamentos: agendamentos.filter((agendamento) => partesEmSaoPaulo(agendamento.inicio).data === data),
      bloqueios,
      turnos: ids.flatMap((id) =>
        juntarTurnosComAbertos(intervalosDoProfissionalNaData(semana, especiais, id, data), abertosDoProfissional(abertos, id, data)).map(
          (turno) => ({ inicio: turno.inicio, fim: turno.fim, profissional_id: id }),
        ),
      ),
      profissionais,
      intervalo: vitrine.dados.salao.intervalo_minutos,
      hoje,
      agoraMinutos,
    }),
  }))
}

export async function atualizarStatusAgendamento(id, novoStatus, recebimento = null) {
  const resultado = await executar((c) =>
    c.rpc('mudar_status_agendamento', {
      p_agendamento_id: id,
      p_status: novoStatus,
      p_valor: recebimento ? Number(recebimento.valor) : null,
      p_forma_recebida: recebimento ? recebimento.forma : null,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const catalogo = await lerCatalogoDoSalao()
  const [agendamento] = await lerAgendamentos((q) => q.eq('id', id))
  return { agendamento: agendamento ? completarAgendamento(agendamento, catalogo) : null }
}

export async function informarFormaRecebida(id, forma) {
  const resultado = await executar((c) =>
    c.rpc('informar_forma_recebida', { p_agendamento_id: id, p_forma: forma }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const catalogo = await lerCatalogoDoSalao()
  const [agendamento] = await lerAgendamentos((q) => q.eq('id', id))
  return { agendamento: agendamento ? completarAgendamento(agendamento, catalogo) : null }
}

export async function buscarAgendamentoDoSalao(id) {
  const catalogo = await lerCatalogoDoSalao()
  const [agendamento] = await lerAgendamentos((q) => q.eq('id', id))
  return agendamento ? completarAgendamento(agendamento, catalogo) : null
}

export async function listarParaConcluir() {
  const resultado = await executar((c) => c.rpc('atendimentos_para_concluir'))
  if (resultado.erro) return { erro: resultado.erro }
  const dados = resultado.dados || {}
  const lista = Array.isArray(dados.lista) ? dados.lista : []
  return {
    total: Number(dados.total) || 0,
    lista: lista.map((item) => ({
      id: item.id,
      inicio: item.inicio,
      fim: item.fim,
      cliente: item.cliente || 'Cliente',
      profissional: item.profissional || '',
      servicos: item.servicos || '',
      valor: numeroOuNulo(item.valor),
    })),
  }
}

function itensParaOBanco(itens) {
  return itens.map((item) => ({ servico_id: item.servico_id, variacao_id: item.variacao_id || null }))
}

export async function previaDaEdicao(agendamentoId, itens) {
  const resultado = await executar((c) =>
    c.rpc('previa_da_edicao', { p_agendamento_id: agendamentoId, p_itens: itens ? itensParaOBanco(itens) : null }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const dados = resultado.dados || {}
  return {
    itens: (Array.isArray(dados.itens) ? dados.itens : []).map((item) => ({ ...item, preco: numeroOuNulo(item.preco) })),
    duracaoMin: Number(dados.duracao_min) || 0,
    fim: dados.fim,
    precoDaTabela: numeroOuNulo(dados.preco_da_tabela),
    temConsulta: dados.tem_consulta === true,
    situacao: dados.situacao || 'livre',
  }
}

export async function editarAgendamento(agendamentoId, dados, marcarFora = false) {
  const pedido = {}
  if (dados.itens) pedido.itens = itensParaOBanco(dados.itens)
  if ('valor' in dados) pedido.valor = dados.valor === 'tabela' ? 'tabela' : dados.valor === null ? null : Number(dados.valor)
  if ('clienteId' in dados) pedido.cliente_id = dados.clienteId
  if ('observacoes' in dados) pedido.observacoes = dados.observacoes
  const resultado = await executar((c) =>
    c.rpc('editar_agendamento', { p_agendamento_id: agendamentoId, p_dados: pedido, p_marcar_fora: Boolean(marcarFora) }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const mudou = Array.isArray(resultado.dados && resultado.dados.mudou) ? resultado.dados.mudou : []
  const catalogo = await lerCatalogoDoSalao()
  const [agendamento] = await lerAgendamentos((q) => q.eq('id', agendamentoId))
  return { mudou, agendamento: agendamento ? completarAgendamento(agendamento, catalogo) : null }
}

export async function listarProximosDaSerie(agendamento) {
  if (!agendamento.serie_id) return []
  const linhas = await ler((c) =>
    c
      .from('agendamentos')
      .select('inicio')
      .eq('serie_id', agendamento.serie_id)
      .eq('status', 'agendado')
      .gt('inicio', agendamento.inicio)
      .order('inicio'),
  )
  return linhas.map((linha) => linha.inicio)
}

const colunasDaFicha =
  'id, agendamento_id, cliente_id, registrado_por, como_foi_feito, cor_marca, cor_formula, cor_oxidante, cor_pausa_min, observacoes, criado_em, atualizado_em, agendamento:agendamentos(inicio, profissional_id)'

export async function listarFichasDoCliente(clienteId) {
  const [fichas, profissionais] = await Promise.all([
    ler((c) => c.from('fichas_do_atendimento').select(colunasDaFicha).eq('cliente_id', clienteId)),
    ler((c) => c.from('profissionais').select('id, nome')),
  ])
  const nomes = new Map(profissionais.map((profissional) => [profissional.id, profissional.nome]))
  return fichas
    .filter((ficha) => ficha.agendamento)
    .map((ficha) => {
      const { agendamento, ...campos } = ficha
      return {
        ...campos,
        inicio: agendamento.inicio,
        profissional_id: agendamento.profissional_id,
        nome_do_profissional: nomes.get(agendamento.profissional_id) || '',
      }
    })
    .sort((a, b) => b.inicio.localeCompare(a.inicio))
}

export async function salvarFichaDoAtendimento(agendamentoId, dados) {
  return executar((c) => c.rpc('salvar_ficha_do_atendimento', { p_agendamento_id: agendamentoId, p_dados: dados }))
}

export async function apagarFichaDoAtendimento(agendamentoId) {
  return executar((c) => c.rpc('apagar_ficha_do_atendimento', { p_agendamento_id: agendamentoId }))
}

export async function removerDaAgenda(ids) {
  return executar((c) => c.rpc('remover_da_agenda', { p_ids: ids }))
}

const colunasDoPix = 'pix_ativo, pix_tipo_chave, pix_chave, pix_nome, pix_cidade, pix_cobranca, pix_sinal'

export async function buscarPixDoSalao() {
  const salao = await ler((c) => c.from('salao').select(colunasDoPix).single())
  return {
    ativo: salao.pix_ativo === true,
    tipo: salao.pix_tipo_chave || 'aleatoria',
    chave: salao.pix_chave || '',
    nome: salao.pix_nome || '',
    cidade: salao.pix_cidade || '',
    cobranca: salao.pix_cobranca || 'inteiro',
    sinal: numeroOuNulo(salao.pix_sinal),
    completo: Boolean(salao.pix_chave && salao.pix_nome && salao.pix_cidade),
  }
}

export async function salvarPix(dados) {
  const resultado = await executar((c) =>
    c.rpc('salvar_pix', {
      p_ativo: dados.ativo,
      p_tipo_chave: dados.tipo,
      p_chave: dados.chave,
      p_nome: dados.nome,
      p_cidade: dados.cidade,
      p_cobranca: dados.cobranca,
      p_sinal: dados.cobranca === 'inteiro' ? null : dados.sinal,
    }),
  )
  if (!resultado.erro) limparCacheDaVitrine()
  return resultado
}

const colunasDosDadosDoSalao =
  'id, nome, nome_curto, descricao, endereco, whatsapp, intervalo_minutos, antecedencia_minima_minutos, cancelamento_minimo_minutos, prazo_para_agendar_dias, limite_de_agendamentos_futuros, mostrar_avaliacoes, agenda_desde, agenda_ate, concluir_sozinho, oferecer_lista_de_espera, foto_capa_url'

export async function buscarDadosDoSalao() {
  const salao = await ler((c) => c.from('salao').select(colunasDosDadosDoSalao).single())
  return {
    id: salao.id,
    nome: salao.nome || '',
    nomeCurto: salao.nome_curto || '',
    descricao: salao.descricao || '',
    endereco: salao.endereco || '',
    whatsapp: salao.whatsapp || '',
    intervalo: numeroOuNulo(salao.intervalo_minutos),
    antecedencia: numeroOuNulo(salao.antecedencia_minima_minutos),
    cancelamento: numeroOuNulo(salao.cancelamento_minimo_minutos),
    prazoParaAgendar: numeroOuNulo(salao.prazo_para_agendar_dias),
    limiteDeAgendamentos: salao.limite_de_agendamentos_futuros || 0,
    mostrarAvaliacoes: salao.mostrar_avaliacoes === true,
    agendaDesde: salao.agenda_desde ? minutosDaHora(salao.agenda_desde) : null,
    agendaAte: salao.agenda_ate ? minutosDaHora(salao.agenda_ate) : null,
    concluirSozinho: salao.concluir_sozinho || null,
    listaDeEspera: salao.oferecer_lista_de_espera !== false,
    fotoCapa: salao.foto_capa_url || null,
  }
}

export async function salvarDadosDoSalao(id, campos) {
  const resultado = await executar((c) => c.from('salao').update(campos).eq('id', id).select('id'))
  if (resultado.erro) return resultado
  if (!resultado.dados || resultado.dados.length === 0) return { erro: 'sem_permissao' }
  limparCacheDaVitrine()
  return resultado
}

export async function buscarPrimeirosPassos() {
  const [salao, servicos, horarios, profissionais] = await Promise.all([
    ler((c) => c.from('salao').select('whatsapp').single()),
    ler((c) => c.from('servicos').select('id').eq('ativo', true).limit(1)),
    ler((c) => c.from('horarios_trabalho').select('id').limit(1)),
    ler((c) => c.from('profissionais').select('id').eq('ativo', true).limit(2)),
  ])
  return { whatsapp: salao.whatsapp, servicos: servicos.length, horarios: horarios.length, profissionais: profissionais.length }
}

export async function buscarAvisoDoFusivel() {
  const resposta = await ler((c) => c.rpc('aviso_do_fusivel'))
  return resposta && typeof resposta.avisado_em === 'string' ? resposta.avisado_em : null
}

export async function buscarTermosPendentes() {
  const resultado = await executar((c) => c.rpc('termos_pendentes'))
  return resultado.erro ? null : resultado.dados
}

export async function aceitarTermos(versaoDosTermos, versaoDaPrivacidade) {
  return executar((c) =>
    c.rpc('aceitar_termos', { p_versao_dos_termos: versaoDosTermos, p_versao_da_privacidade: versaoDaPrivacidade }),
  )
}

export async function marcarPixPago(id, pago) {
  return executar((c) => c.rpc('marcar_pix_pago', { p_agendamento_id: id, p_pago: pago }))
}

export async function listarClientes() {
  const lista = await lerTodas((c) => c.from('clientes').select(colunasDoCliente).is('removido_em', null).order('id'))
  return lista.sort((a, b) => a.nome.localeCompare(b.nome))
}

export async function verificarEncaixe(profissionalId, data, minutos, duracaoMinutos) {
  const resultado = await executar((c) =>
    c.rpc('conferir_encaixe', {
      p_profissional_id: profissionalId,
      p_inicio: new Date(instanteEmSaoPaulo(data, minutos)).toISOString(),
      p_duracao_min: duracaoMinutos,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const dados = resultado.dados || {}
  if (dados.erro) return { erro: dados.erro, conflito: dados.conflito }
  return { livre: dados.livre === true, foraDoExpediente: dados.fora_do_expediente === true, passou: dados.passou === true }
}

export async function listarHorariosLivresDoSalao(data, profissionalId, itens) {
  if (!itens || itens.length === 0) return []
  const filtro = await filtroDoProfissional(profissionalId)
  return traduzirHorariosLivres(
    await ler((c) => c.rpc('salao_horarios_livres', { p_itens: itens, p_profissional_id: filtro, p_data: data })),
  )
}

export async function listarHorariosPassados(data, profissionalId, itens) {
  if (!itens || itens.length === 0) return []
  const filtro = await filtroDoProfissional(profissionalId)
  return traduzirHorariosLivres(
    await ler((c) => c.rpc('salao_horarios_passados', { p_itens: itens, p_profissional_id: filtro, p_data: data })),
  )
}

function itemDaLista(item) {
  return {
    id: item.id,
    inicio: item.inicio,
    fim: item.fim,
    status: item.status,
    valorTotal: numeroOuNulo(item.valor_total),
    valorACombinar: item.valor_a_combinar === true,
    temSobConsulta: item.tem_sob_consulta === true,
    cliente: item.cliente || 'Cliente',
    clienteRemovido: item.cliente_removido === true,
    profissionalId: item.profissional_id,
    profissional: item.profissional || '',
    servicos: item.servicos || '',
  }
}

export async function listarAgendaEmLista({ filtro, busca, profissionalId, depoisDe = null, limite = 30 }) {
  const parametros = {
    p_filtro: filtro,
    p_busca: busca || null,
    p_profissional_id: await filtroDoProfissional(profissionalId),
    p_limite: limite,
  }
  if (depoisDe) {
    parametros.p_depois_de_inicio = depoisDe.inicio
    parametros.p_depois_de_id = depoisDe.id
  }
  const resultado = await executar((c) => c.rpc('agenda_em_lista', parametros))
  if (resultado.erro) return { erro: resultado.erro }
  const dados = resultado.dados || {}
  return { itens: (Array.isArray(dados.itens) ? dados.itens : []).map(itemDaLista), temMais: dados.tem_mais === true }
}

export async function listarDatasAbertasDoSalao(profissionalId, datas) {
  const filtro = await filtroDoProfissional(profissionalId)
  const vitrine = await buscarVitrine()
  if (vitrine.erro) throw new ErroDosDados(vitrine.erro)
  const ids = filtro ? [filtro] : vitrine.dados.profissionais.map((profissional) => profissional.id)
  const ordenadas = [...datas].sort()
  const [bloqueios, abertos] = ordenadas.length
    ? await Promise.all([
        ler((c) =>
          c.from('bloqueios').select('profissional_id, inicio, fim').in('profissional_id', ids)
            .lt('inicio', inicioDoDiaSeguinte(ordenadas[ordenadas.length - 1])).gt('fim', inicioDoDia(ordenadas[0])),
        ),
        ler((c) =>
          c.from('horarios_abertos').select('profissional_id, data').in('profissional_id', ids)
            .gte('data', ordenadas[0]).lte('data', ordenadas[ordenadas.length - 1]),
        ),
      ])
    : [[], []]
  return datas.filter((data) =>
    ids.some((id) => {
      const atende =
        intervalosDoProfissionalNaData(vitrine.dados.horarios_trabalho, vitrine.dados.horarios_especiais, id, data).length > 0 ||
        abertosDoProfissional(abertos, id, data).length > 0
      const bloqueadoODia = bloqueios.some(
        (b) =>
          b.profissional_id === id &&
          new Date(b.inicio).getTime() <= instanteEmSaoPaulo(data, 0) &&
          new Date(b.fim).getTime() >= instanteEmSaoPaulo(somarDias(data, 1), 0),
      )
      return atende && !bloqueadoODia
    }),
  )
}

export async function listarSituacaoDosDiasDoSalao(profissionalId, itens, datas) {
  if (!itens || itens.length === 0 || datas.length === 0) return []
  const filtro = await filtroDoProfissional(profissionalId)
  const ordenadas = [...datas].sort()
  const dias = traduzirDias(
    await ler((c) =>
      c.rpc('salao_dias_abertos', {
        p_itens: itens,
        p_profissional_id: filtro,
        p_de: ordenadas[0],
        p_ate: ordenadas[ordenadas.length - 1],
      }),
    ),
  )
  return datas.map((data) => {
    const dia = dias.find((item) => item.data === data)
    const aberto = Boolean(dia && dia.aberto)
    return { data, aberto, lotado: aberto && !dia.temHorarioLivre, encerrado: false }
  })
}

export async function criarAgendamentoNoSalao({
  clienteId,
  nome,
  telefone,
  profissionalId,
  inicio,
  itens,
  duracaoMin,
  observacoes,
  formaPagamento,
}) {
  const eu = await quemSouEu()
  const parametros = {
    p_itens: itens.map((item) => ({ servico_id: item.servico_id, variacao_id: item.variacao_id })),
    p_profissional_id: eu.papel === 'dono' ? profissionalId : eu.id,
    p_inicio: inicio,
    p_cliente_id: clienteId || null,
    p_nome: clienteId ? null : nome,
    p_telefone: clienteId ? null : apenasDigitosDoCelular(telefone) || null,
    p_observacoes: observacoes || null,
    p_forma_pagamento: formaPagamento === 'pix' ? 'pix' : 'salao',
  }
  if (itens.length === 0) parametros.p_duracao_min = duracaoMin
  const resultado = await executar((c) => c.rpc('salao_criar_agendamento', parametros))
  if (resultado.erro) return { erro: resultado.erro }
  const catalogo = await lerCatalogoDoSalao()
  const [agendamento] = await lerAgendamentos((q) => q.eq('id', resultado.dados))
  return { agendamento: agendamento ? completarAgendamento(agendamento, catalogo) : { id: resultado.dados } }
}

export async function registrarAtendimento({
  clienteId,
  nome,
  telefone,
  profissionalId,
  inicio,
  itens,
  duracaoMin,
  observacoes,
  status,
  valor,
  forma,
}) {
  const eu = await quemSouEu()
  const resultado = await executar((c) =>
    c.rpc('salao_registrar_atendimento', {
      p_itens: itens.map((item) => ({ servico_id: item.servico_id, variacao_id: item.variacao_id })),
      p_profissional_id: eu.papel === 'dono' ? profissionalId : eu.id,
      p_inicio: inicio,
      p_cliente_id: clienteId || null,
      p_nome: clienteId ? null : nome,
      p_telefone: clienteId ? null : apenasDigitosDoCelular(telefone) || null,
      p_observacoes: observacoes || null,
      p_duracao_min: itens.length === 0 ? duracaoMin : null,
      p_status: status,
      p_valor: status === 'concluido' ? Number(valor) : null,
      p_forma_recebida: status === 'concluido' ? forma : null,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { id: resultado.dados }
}

export async function buscarFechamento(id) {
  const lista = await ler((c) =>
    c.from('bloqueios').select('id, profissional_id, inicio, fim, motivo, motivo_para_cliente').eq('id', id),
  )
  return lista[0] || null
}

export async function registrarNoFechado({
  bloqueioId,
  clienteId,
  nome,
  telefone,
  inicio,
  itens,
  duracaoMin,
  observacoes,
  status,
  valor,
  forma,
}) {
  const resultado = await executar((c) =>
    c.rpc('salao_registrar_no_fechado', {
      p_bloqueio_id: bloqueioId,
      p_itens: itens.map((item) => ({ servico_id: item.servico_id, variacao_id: item.variacao_id })),
      p_inicio: inicio,
      p_cliente_id: clienteId || null,
      p_nome: clienteId ? null : nome,
      p_telefone: clienteId ? null : apenasDigitosDoCelular(telefone) || null,
      p_observacoes: observacoes || null,
      p_duracao_min: itens.length === 0 ? duracaoMin : null,
      p_status: status,
      p_valor: status === 'concluido' ? Number(valor) : null,
      p_forma_recebida: status === 'concluido' ? forma : null,
    }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { id: resultado.dados }
}

function servicoDoSalao(catalogo, servico, usados) {
  const ligacoes = catalogo.ligacoes.filter((ligacao) => ligacao.servico_id === servico.id)
  const ativos = catalogo.profissionais.filter((profissional) => profissional.ativo).map((profissional) => profissional.id)
  const quemFaz = ligacoes.filter((ligacao) => ativos.includes(ligacao.profissional_id))
  const precosDoServico = {}
  for (const ligacao of quemFaz) {
    if (typeof ligacao.preco === 'number') precosDoServico[ligacao.profissional_id] = ligacao.preco
  }
  return {
    ...servico,
    profissional_ids: ligacoes.map((ligacao) => ligacao.profissional_id),
    precos_por_profissional: precosDoServico,
    variacoes: catalogo.variacoes
      .filter((variacao) => variacao.servico_id === servico.id && variacao.ativa)
      .map((variacao) => {
        const precosDaVariacao = {}
        for (const linha of catalogo.precosDeVariacao) {
          const faz = quemFaz.some((ligacao) => ligacao.profissional_id === linha.profissional_id)
          if (linha.variacao_id === variacao.id && faz && typeof linha.preco === 'number') {
            precosDaVariacao[linha.profissional_id] = linha.preco
          }
        }
        return {
          id: variacao.id,
          servico_id: variacao.servico_id,
          nome: variacao.nome,
          preco: variacao.preco,
          duracao_min: variacao.duracao_min,
          ordem: variacao.ordem,
          precos_por_profissional: precosDaVariacao,
        }
      }),
    usado: usados.includes(servico.id),
  }
}

async function servicosUsados() {
  const eu = await quemSouEu()
  if (eu.papel !== 'dono') return []
  const usados = await ler((c) => c.rpc('servicos_usados'))
  return Array.isArray(usados) ? usados : []
}

export async function listarServicosDoSalao() {
  const [catalogo, usados] = await Promise.all([lerCatalogoDoSalao(), servicosUsados()])
  return {
    categorias: catalogo.categorias.filter((categoria) => catalogo.servicos.some((servico) => servico.categoria === categoria)),
    servicos: catalogo.servicos.map((servico) => servicoDoSalao(catalogo, servico, usados)),
  }
}

export async function buscarServicoDoSalao(id) {
  const [catalogo, usados] = await Promise.all([lerCatalogoDoSalao(), servicosUsados()])
  const servico = catalogo.servicos.find((item) => item.id === id)
  return servico ? servicoDoSalao(catalogo, servico, usados) : null
}

export async function salvarServico(dados) {
  const erros = errosDoServico(dados)
  if (temErros(erros)) return { erro: 'invalido', erros }
  const resultado = await executar((c) =>
    c.rpc('salvar_servico', {
      p_dados: {
        id: dados.id || null,
        nome: dados.nome,
        categoria: dados.categoria,
        descricao: dados.descricao,
        tipo_preco: dados.tipo_preco,
        preco: dados.preco,
        duracao_min: dados.duracao_min,
        ativo: dados.ativo !== false,
        retorno_dias: Number.isInteger(dados.retorno_dias) ? dados.retorno_dias : null,
        variacoes: dados.variacoes.map((variacao) => ({
          id: variacao.id || null,
          nome: variacao.nome,
          preco: variacao.preco,
          duracao_min: variacao.duracao_min,
        })),
        profissional_ids: dados.profissional_ids,
        precos_profissionais: Array.isArray(dados.precos_profissionais) ? dados.precos_profissionais : [],
      },
    }),
  )
  if (resultado.erro === 'sem_profissional') {
    return { erro: 'invalido', erros: { profissionais: 'Marque pelo menos um profissional.' } }
  }
  if (resultado.erro) return { erro: resultado.erro === 'servico_invalido' ? 'invalido' : resultado.erro, erros: {} }
  limparCacheDaVitrine()
  return { servico: await buscarServicoDoSalao(resultado.dados) }
}

export async function alterarOrdemServico(id, direcao) {
  const resultado = await executar((c) => c.rpc('trocar_ordem_servico', { p_servico_id: id, p_direcao: direcao }))
  if (resultado.erro) return { erro: resultado.erro }
  limparCacheDaVitrine()
  return { posicao: resultado.dados.posicao, total: resultado.dados.total }
}

export async function apagarServico(id) {
  const antes = await buscarServicoDoSalao(id)
  if (!antes) return { erro: 'nao_encontrado' }
  const resultado = await executar((c) => c.rpc('apagar_servico', { p_servico_id: id }))
  if (resultado.erro) return { erro: resultado.erro === 'servico_usado' ? 'usado' : resultado.erro }
  limparCacheDaVitrine()
  return { apagado: antes }
}

export async function listarHorariosDoProfissional(profissionalId) {
  return ler((c) =>
    c.from('horarios_trabalho').select('id, profissional_id, dia_semana, inicio, fim').eq('profissional_id', profissionalId).order('dia_semana').order('inicio'),
  )
}

export async function conferirHorariosDoProfissional(profissionalId, dias) {
  const agora = Date.now()
  const [catalogo, futuros, especiais] = await Promise.all([
    lerCatalogoDoSalao(),
    lerAgendamentos((q) => q.eq('profissional_id', profissionalId).eq('status', 'agendado').gt('inicio', new Date(agora).toISOString())),
    lerHorariosEspeciais(profissionalId),
  ])
  const datasEspeciais = especiais.map((especial) => especial.data)
  const semDiaEspecial = futuros.filter((agendamento) => !datasEspeciais.includes(partesEmSaoPaulo(agendamento.inicio).data))
  return agendamentosForaDoHorario(semDiaEspecial, horariosDosDias(dias, profissionalId), profissionalId, agora).map((agendamento) =>
    completarAgendamento(agendamento, catalogo),
  )
}

async function lerHorariosEspeciais(profissionalId) {
  return ler((c) =>
    c.from('horarios_especiais').select('id, profissional_id, data, inicio, fim').eq('profissional_id', profissionalId)
      .gte('data', hojeEmSaoPaulo()).order('data').order('inicio'),
  )
}

export async function listarHorariosEspeciais(profissionalId) {
  return juntarLinhasPorData(await lerHorariosEspeciais(profissionalId))
}

async function foraDoHorarioNaData(profissionalId, data, intervalos) {
  const agora = Date.now()
  const [catalogo, doDia, semana] = await Promise.all([
    lerCatalogoDoSalao(),
    lerAgendamentos((q) =>
      q.eq('profissional_id', profissionalId).eq('status', 'agendado').gte('inicio', inicioDoDia(data)).lt('inicio', inicioDoDiaSeguinte(data)),
    ),
    intervalos.length > 0 ? [] : listarHorariosDoProfissional(profissionalId),
  ])
  const dia = diaDaSemana(data)
  const valendo = intervalos.length > 0 ? intervalos : semana.filter((horario) => horario.dia_semana === dia)
  const horarios = valendo.map((intervalo) => ({ profissional_id: profissionalId, dia_semana: dia, inicio: intervalo.inicio, fim: intervalo.fim }))
  return agendamentosForaDoHorario(doDia, horarios, profissionalId, agora).map((agendamento) => completarAgendamento(agendamento, catalogo))
}

async function gravarHorarioEspecial(profissionalId, data, intervalos) {
  const resultado = await executar((c) =>
    c.rpc('salvar_horarios_especiais', {
      p_profissional_id: profissionalId,
      p_data: data,
      p_linhas: intervalos.map((intervalo) => ({ inicio: intervalo.inicio, fim: intervalo.fim })),
    }),
  )
  if (resultado.erro) return { erro: resultado.erro === 'horarios_sobrepostos' ? 'invalido' : resultado.erro }
  limparCacheDaVitrine()
  return { foraDoHorario: await foraDoHorarioNaData(profissionalId, data, intervalos) }
}

export async function salvarHorarioEspecial(profissionalId, data, intervalos) {
  if (!Array.isArray(intervalos) || errosDoHorarioEspecial({ data, intervalos }, hojeEmSaoPaulo()).temErro) return { erro: 'invalido' }
  return gravarHorarioEspecial(profissionalId, data, intervalos)
}

export async function apagarHorarioEspecial(profissionalId, data) {
  return gravarHorarioEspecial(profissionalId, data, [])
}

export async function salvarHorariosDoProfissional(profissionalId, dias) {
  if (!Array.isArray(dias) || dias.length !== 7 || errosDosHorarios(dias).temErro) return { erro: 'invalido' }
  const linhas = horariosDosDias(dias, profissionalId).map((linha) => ({
    dia_semana: linha.dia_semana,
    inicio: linha.inicio,
    fim: linha.fim,
  }))
  const resultado = await executar((c) =>
    c.rpc('salvar_horarios_do_profissional', { p_profissional_id: profissionalId, p_linhas: linhas }),
  )
  if (resultado.erro) return { erro: resultado.erro === 'horarios_sobrepostos' ? 'invalido' : resultado.erro }
  limparCacheDaVitrine()
  return { foraDoHorario: await conferirHorariosDoProfissional(profissionalId, dias) }
}

export async function listarBloqueiosFuturos() {
  const [bloqueios, profissionais] = await Promise.all([
    ler((c) =>
      c
        .from('bloqueios')
        .select('id, profissional_id, inicio, fim, motivo, motivo_para_cliente')
        .gt('fim', new Date().toISOString())
        .order('inicio'),
    ),
    ler((c) => c.from('profissionais').select('id, nome, foto_url, papel, ativo')),
  ])
  return bloqueios.map((bloqueio) => ({
    ...bloqueio,
    profissional: profissionais.find((profissional) => profissional.id === bloqueio.profissional_id) || null,
  }))
}

export async function conflitosDoBloqueio(profissionalId, inicio, fim) {
  const [catalogo, agendamentos] = await Promise.all([
    lerCatalogoDoSalao(),
    lerAgendamentos((q) =>
      q.eq('profissional_id', profissionalId).eq('status', 'agendado').lt('inicio', new Date(fim).toISOString()).gt('fim', new Date(inicio).toISOString()),
    ),
  ])
  return agendamentos.map((agendamento) => completarAgendamento(agendamento, catalogo))
}

export async function criarBloqueio({ profissionalId, inicio, fim, motivo, motivoParaCliente = 'outro' }) {
  const inicioMs = new Date(inicio).getTime()
  const fimMs = new Date(fim).getTime()
  const motivoLimpo = typeof motivo === 'string' ? motivo.trim().slice(0, 40) : ''
  if (!Number.isFinite(inicioMs) || !Number.isFinite(fimMs) || fimMs <= inicioMs) return { erro: 'invalido' }
  if (fimMs <= Date.now()) return { erro: 'ja_passou' }
  if (!motivoLimpo) return { erro: 'invalido' }
  if (motivoParaCliente !== 'ocupado' && !motivosParaOCliente.some((item) => item.valor === motivoParaCliente)) return { erro: 'invalido' }
  if (motivoParaCliente === 'ocupado' && fimMs - inicioMs > limiteDoFechamento * 60000) return { erro: 'invalido' }
  const eu = await quemSouEu()
  const resultado = await executar((c) =>
    c
      .from('bloqueios')
      .insert({
        salao_id: eu.salao_id,
        profissional_id: profissionalId,
        inicio: new Date(inicioMs).toISOString(),
        fim: new Date(fimMs).toISOString(),
        motivo: motivoLimpo,
        motivo_para_cliente: motivoParaCliente,
      })
      .select('id, profissional_id, inicio, fim, motivo, motivo_para_cliente')
      .single(),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { bloqueio: resultado.dados }
}

export async function listarTurnosDoProfissional(data, profissionalId) {
  const [semana, especiais, abertos] = await Promise.all([
    ler((c) => c.from('horarios_trabalho').select('id, profissional_id, dia_semana, inicio, fim').eq('profissional_id', profissionalId).eq('dia_semana', diaDaSemana(data)).order('inicio')),
    ler((c) => c.from('horarios_especiais').select('id, profissional_id, data, inicio, fim').eq('profissional_id', profissionalId).eq('data', data).order('inicio')),
    ler((c) => c.from('horarios_abertos').select('id, profissional_id, data, inicio, fim').eq('profissional_id', profissionalId).eq('data', data).order('inicio')),
  ])
  return juntarTurnosComAbertos(intervalosDoProfissionalNaData(semana, especiais, profissionalId, data), abertos)
}

export async function listarBloqueiosNoPeriodo(profissionalId, inicio, fim) {
  return ler((c) =>
    c.from('bloqueios').select('id, profissional_id, inicio, fim, motivo, motivo_para_cliente').eq('profissional_id', profissionalId)
      .lt('inicio', new Date(fim).toISOString()).gt('fim', new Date(inicio).toISOString()).order('inicio'),
  )
}

export async function abrirHorario({ profissionalId, data, hora, duracao }) {
  const resultado = await executar((c) =>
    c.rpc('abrir_horario', { p_profissional_id: profissionalId, p_data: data, p_inicio: hora, p_duracao_min: duracao }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  return { aberto: resultado.dados }
}

export async function fecharHorarioAberto(id) {
  const resultado = await executar((c) => c.rpc('fechar_horario_aberto', { p_id: id }))
  if (resultado.erro) return { erro: resultado.erro }
  return { fechado: true }
}

export async function removerBloqueio(id) {
  const resultado = await executar((c) => c.from('bloqueios').delete().eq('id', id).select('id'))
  if (resultado.erro) return { erro: resultado.erro }
  if (!resultado.dados || resultado.dados.length === 0) return { erro: 'nao_encontrado' }
  return { removido: true }
}

export async function listarClientesDoSalao() {
  const [clientes, resumo] = await Promise.all([
    lerTodas((c) => c.from('clientes').select(colunasDoCliente).is('removido_em', null).order('id')),
    ler((c) => c.rpc('resumo_dos_clientes')),
  ])
  const porCliente = new Map((Array.isArray(resumo) ? resumo : []).map((linha) => [linha.cliente_id, linha]))
  return clientes.map((cliente) => {
    const linha = porCliente.get(cliente.id)
    return { ...cliente, atendimentos: linha ? linha.atendimentos : 0, ultimo_atendimento: linha ? linha.ultimo_atendimento : null }
  })
}

export async function buscarFichaDoCliente(id) {
  const cliente = await ler((c) => c.from('clientes').select(colunasDoCliente).eq('id', id).maybeSingle())
  if (!cliente || cliente.removido_em) return null
  const [catalogo, dele, fichas] = await Promise.all([
    lerCatalogoDoSalao(),
    lerAgendamentos((q) => q.eq('cliente_id', id)),
    listarFichasDoCliente(id),
  ])
  const agora = Date.now()
  const notas = await notasDosAtendimentos(dele.map((agendamento) => agendamento.id))
  const completos = dele.map((agendamento) => ({ ...completarAgendamento(agendamento, catalogo), nota: notas.get(agendamento.id) || null }))
  const ehProximo = (agendamento) => agendamento.status === 'agendado' && new Date(agendamento.fim).getTime() > agora
  const concluidos = completos.filter((agendamento) => agendamento.status === 'concluido')
  return {
    cliente,
    fichas,
    proximos: completos.filter(ehProximo),
    historico: completos.filter((agendamento) => !ehProximo(agendamento)).reverse(),
    numeros: {
      concluidos: concluidos.length,
      faltas: completos.filter((agendamento) => agendamento.status === 'faltou').length,
      totalGasto: concluidos.reduce((total, agendamento) => total + (agendamento.valor_total || 0), 0),
      temValorACombinar: concluidos.some((agendamento) => agendamento.valor_total === null),
    },
  }
}

async function clientesParaConferir(dados) {
  const telefone = apenasDigitosDoCelular(dados.celular)
  const partes = []
  if (telefone) partes.push('telefone.eq.' + telefone)
  if (dados.id) partes.push('id.eq.' + Number(dados.id))
  if (partes.length === 0) return []
  return ler((c) => c.from('clientes').select('id, nome, telefone, removido_em').or(partes.join(',')))
}

export async function conferirCliente(dados) {
  return errosDoCliente(dados, await clientesParaConferir(dados))
}

const celularDeOutroCliente = 'Já existe um cliente com esse celular. Fale com o dono do salão.'

export async function salvarCliente(dados) {
  const lista = await clientesParaConferir(dados)
  const atual = dados.id ? lista.find((cliente) => cliente.id === dados.id) : null
  if (dados.id && (!atual || atual.removido_em)) return { erro: 'nao_encontrado' }
  const erros = errosDoCliente(dados, lista)
  if (Object.keys(erros).length > 0) return { erro: 'invalido', erros }
  const aniversario = lerAniversario(dados.aniversario)
  if (!aniversario) return { erro: 'invalido', erros: { aniversario: 'Essa data não existe.' } }

  const campos = {
    nome: dados.nome.trim().replace(/\s+/g, ' '),
    telefone: apenasDigitosDoCelular(dados.celular) || null,
    observacoes: String(dados.observacoes || '').trim() || null,
    aniversario_dia: aniversario.dia,
    aniversario_mes: aniversario.mes,
  }
  const eu = await quemSouEu()
  const resultado = await executar((c) =>
    atual
      ? c.from('clientes').update(campos).eq('id', atual.id).select(colunasDoCliente).single()
      : c.from('clientes').insert({ ...campos, salao_id: eu.salao_id }).select(colunasDoCliente).single(),
  )
  if (resultado.erro === 'repetido') return { erro: 'invalido', erros: { celular: celularDeOutroCliente } }
  if (resultado.erro) return { erro: resultado.erro }
  return { cliente: resultado.dados }
}

async function caminhosDasFotosDoCliente(clienteId) {
  const resultado = await executar((c) => c.from('fotos_da_galeria').select('caminho, caminho_miniatura').eq('cliente_id', clienteId))
  if (resultado.erro || !Array.isArray(resultado.dados)) return []
  return resultado.dados.flatMap((foto) => [foto.caminho, foto.caminho_miniatura])
}

async function apagarFotosDoCliente(caminhos) {
  if (!supabase || caminhos.length === 0) return
  try {
    await supabase.storage.from('galeria').remove(caminhos)
  } catch {
    return
  }
}

export async function removerDadosDoCliente(id) {
  const caminhos = await caminhosDasFotosDoCliente(id)
  const resultado = await executar((c) => c.rpc('remover_dados_do_cliente', { p_cliente_id: id }))
  if (resultado.erro === 'tem_agendamento_futuro') return { erro: 'tem_futuros' }
  if (resultado.erro) return { erro: resultado.erro }
  await apagarFotosDoCliente(caminhos)
  return resultado.dados === 'anonimizado' ? { anonimizado: true } : { apagado: true }
}

export async function buscarResumo(tipo, data, profissionalId, ate) {
  const filtro = await filtroDoProfissional(profissionalId)
  const periodo = periodoDoResumo(tipo, data, ate)
  const catalogo = await lerCatalogoDoSalao()
  const doResumo = catalogo.profissionais.filter((profissional) => (filtro ? profissional.ativo && profissional.id === filtro : true))
  const ids = doResumo.map((profissional) => profissional.id)
  const agendamentos = await lerAgendamentos((q) =>
    q.in('profissional_id', ids).gte('inicio', inicioDoDia(periodo.inicio)).lt('inicio', inicioDoDiaSeguinte(periodo.fim)),
  )
  const avaliacoes = await lerTodas((c) =>
    c
      .from('avaliacoes')
      .select('agendamento_id, profissional_id, nota, comentario, atendimento_em')
      .in('profissional_id', ids)
      .gte('atendimento_em', inicioDoDia(periodo.inicio))
      .lt('atendimento_em', inicioDoDiaSeguinte(periodo.fim))
      .order('atendimento_em', { ascending: false })
      .order('agendamento_id', { ascending: false }),
  )
  const completos = agendamentos.map((agendamento) => completarAgendamento(agendamento, catalogo))
  return {
    periodo,
    ...montarResumo(completos, doResumo),
    semForma: listarSemForma(completos),
    avaliacoes: {
      ...resumirAvaliacoes(avaliacoes),
      comentarios: avaliacoes
        .filter((avaliacao) => avaliacao.comentario)
        .slice(0, 5)
        .map((avaliacao) => {
          const agendamento = completos.find((item) => item.id === avaliacao.agendamento_id)
          const profissional = catalogo.profissionais.find((item) => item.id === avaliacao.profissional_id)
          return {
            ...avaliacao,
            cliente: agendamento ? agendamento.cliente.nome : '',
            profissional: profissional ? profissional.nome : '',
          }
        }),
    },
  }
}
