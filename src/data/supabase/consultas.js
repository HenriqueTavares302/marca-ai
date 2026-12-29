import { ehDoSalaoDoEndereco, slugDoSalao } from '../../lib/salao.js'
import { ErroDosDados } from './erros.js'
import { executar } from './executar.js'
import { enderecoDaFotoDoProfissional } from './fotoDoProfissional.js'
import { codigosProntos, guardarNaConta } from './contaDoCliente.js'
import { esquecerCodigosAntigos, guardarMeuCodigo, lerMeusCodigos } from './meusCodigos.js'
import { traduzirAgendamento, traduzirAvisosDosHorarios, traduzirDias, traduzirHorariosLivres } from './traducoes.js'
import { buscarVitrine, buscarVitrineDoSalao } from './vitrine.js'
import { chamarVitrineProtegida } from './vitrineProtegida.js'
import { assinaturaDoEnvio, chaveDeEnvio, esquecerChaveDeEnvio } from '../../utils/chaveDeEnvio.js'
import { criarAgendamentoNoSalao, listarDatasAbertasDoSalao, listarHorariosLivresDoSalao } from './salao.js'
import { hojeEmSaoPaulo } from '../../utils/fuso.js'
import {
  categoriasComServicos,
  duracaoDosItens,
  hojeJaEncerrou,
  horarioDoSalao,
  horariosEspeciaisDoSalao,
  quemPodeAtender,
  profissionaisComServicos,
  servicosComVariacoes,
  servicosPopulares,
} from './catalogo.js'

async function lerVitrine() {
  const resultado = await buscarVitrine()
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados
}

export async function conferirSalaoDoLink(slug) {
  const resultado = await buscarVitrineDoSalao(slug)
  if (!resultado.erro) return 'existe'
  return resultado.erro === 'salao_nao_encontrado' ? 'nao_existe' : 'sem_resposta'
}

export async function buscarSalao() {
  return (await lerVitrine()).salao
}

export async function listarServicosComVariacoes() {
  return servicosComVariacoes(await lerVitrine())
}

export async function listarCategorias() {
  return categoriasComServicos(await lerVitrine())
}

export async function listarServicosPopulares(quantidade) {
  return servicosPopulares(await lerVitrine(), quantidade)
}

export async function listarHorarioDoSalao() {
  return horarioDoSalao(await lerVitrine())
}

export async function listarHorariosEspeciaisDoSalao() {
  return horariosEspeciaisDoSalao(await lerVitrine(), hojeEmSaoPaulo())
}

export async function listarProfissionaisComServicos() {
  return profissionaisComServicos(await lerVitrine())
}

export async function buscarProfissional(id) {
  return (await lerVitrine()).profissionais.find((profissional) => profissional.id === id) || null
}

async function vitrineSeDer() {
  const resultado = await buscarVitrine()
  return resultado.dados || null
}

async function codigoDoAgendamento(id) {
  await codigosProntos()
  const guardado = lerMeusCodigos().find((item) => item.id === id)
  return guardado ? guardado.codigo : null
}

async function comRemarcacao(parametros, remarcarId) {
  if (!remarcarId) return parametros
  const codigo = await codigoDoAgendamento(remarcarId)
  if (!codigo) throw new ErroDosDados('nao_encontrado')
  return { ...parametros, p_remarcar_id: remarcarId, p_codigo: codigo }
}

async function lerDoBanco(funcao, parametros) {
  const resultado = await executar((cliente) => cliente.rpc(funcao, parametros))
  if (resultado.erro) throw new ErroDosDados(resultado.erro)
  return resultado.dados
}

const validadeDosDiasEmMs = 10000
let diasGuardados = null

async function pedirDias(profissionalId, itens, datas, remarcarId) {
  const ordenadas = [...datas].sort()
  const parametros = await comRemarcacao(
    {
      p_slug: slugDoSalao(),
      p_itens: itens,
      p_profissional_id: profissionalId,
      p_de: ordenadas[0],
      p_ate: ordenadas[ordenadas.length - 1],
    },
    remarcarId,
  )
  return traduzirDias(await lerDoBanco('dias_abertos', parametros))
}

function buscarDias(profissionalId, itens, datas, remarcarId) {
  const chave = JSON.stringify([slugDoSalao(), profissionalId, itens, datas, remarcarId || null])
  if (diasGuardados && diasGuardados.chave === chave && Date.now() - diasGuardados.em < validadeDosDiasEmMs) {
    return diasGuardados.promessa
  }
  const promessa = pedirDias(profissionalId, itens, datas, remarcarId)
  const guardado = { chave, promessa, em: Date.now() }
  diasGuardados = guardado
  promessa.catch(() => {
    if (diasGuardados === guardado) diasGuardados = null
  })
  return promessa
}

export async function listarDatasAbertas(profissionalId, servicoIds, datas, itens = null, remarcarId = null) {
  if (!itens) return listarDatasAbertasDoSalao(profissionalId, datas)
  if (datas.length === 0) return []
  const dias = await buscarDias(profissionalId, itens, datas, remarcarId)
  return datas.filter((data) => dias.some((dia) => dia.data === data && dia.aberto))
}

export async function listarDiasFechados(profissionalId, itens, datas, remarcarId = null) {
  if (!itens || datas.length === 0) return {}
  const dias = await buscarDias(profissionalId, itens, datas, remarcarId)
  return Object.fromEntries(
    dias
      .filter((dia) => datas.includes(dia.data) && !dia.aberto && dia.motivo)
      .map((dia) => [dia.data, { motivo: dia.motivo, outrosAtendem: dia.outrosAtendem }]),
  )
}

async function diasSemVaga(profissionalId, itens, datas, remarcarId) {
  if (!itens || datas.length === 0) return { lotados: [], encerrados: [] }
  const dias = await buscarDias(profissionalId, itens, datas, remarcarId)
  const semVaga = datas.filter((data) => dias.some((dia) => dia.data === data && dia.aberto && !dia.temHorarioLivre))
  const hoje = hojeEmSaoPaulo()
  if (!semVaga.includes(hoje)) return { lotados: semVaga, encerrados: [] }
  const vitrine = await lerVitrine()
  const encerrou = hojeJaEncerrou(
    vitrine,
    quemPodeAtender(vitrine, profissionalId, itens),
    duracaoDosItens(vitrine, itens),
    Date.now(),
  )
  if (!encerrou) return { lotados: semVaga, encerrados: [] }
  return { lotados: semVaga.filter((data) => data !== hoje), encerrados: [hoje] }
}

export async function listarDiasLotados(profissionalId, itens, datas, remarcarId = null) {
  return (await diasSemVaga(profissionalId, itens, datas, remarcarId)).lotados
}

export async function listarDiasEncerrados(profissionalId, itens, datas, remarcarId = null) {
  return (await diasSemVaga(profissionalId, itens, datas, remarcarId)).encerrados
}

export async function listarSituacaoDosDias(profissionalId, itens, datas, remarcarId = null) {
  if (!itens || datas.length === 0) return []
  const [dias, semVaga] = await Promise.all([
    buscarDias(profissionalId, itens, datas, remarcarId),
    diasSemVaga(profissionalId, itens, datas, remarcarId),
  ])
  return datas.map((data) => ({
    data,
    aberto: dias.some((dia) => dia.data === data && dia.aberto),
    lotado: semVaga.lotados.includes(data),
    encerrado: semVaga.encerrados.includes(data),
  }))
}

export async function listarHorariosLivres(
  data,
  profissionalId,
  duracaoMinutos,
  servicoIds = [],
  ignorarAgendamentoId = null,
  semAntecedencia = false,
  itens = null,
) {
  if (semAntecedencia) return listarHorariosLivresDoSalao(data, profissionalId, itens)
  if (!itens) return []
  const parametros = await comRemarcacao(
    { p_slug: slugDoSalao(), p_itens: itens, p_profissional_id: profissionalId, p_data: data },
    ignorarAgendamentoId,
  )
  return traduzirHorariosLivres(await lerDoBanco('horarios_livres', parametros))
}

export async function listarHorariosEAvisos(data, profissionalId, itens, ignorarAgendamentoId = null) {
  if (!itens) return { horarios: [], avisos: traduzirAvisosDosHorarios(null) }
  const parametros = await comRemarcacao(
    { p_slug: slugDoSalao(), p_itens: itens, p_profissional_id: profissionalId, p_data: data },
    ignorarAgendamentoId,
  )
  const resposta = await lerDoBanco('horarios_livres', parametros)
  return { horarios: traduzirHorariosLivres(resposta), avisos: traduzirAvisosDosHorarios(resposta) }
}

export async function criarAgendamento(dados) {
  if (dados.origem !== 'cliente') return criarAgendamentoNoSalao(dados)
  const itens = dados.itens.map((item) => ({ servico_id: item.servico_id, variacao_id: item.variacao_id ?? null }))
  const formaPagamento = dados.formaPagamento === 'pix' ? 'pix' : 'salao'
  const chave = chaveDeEnvio(
    assinaturaDoEnvio({ inicio: dados.inicio, profissionalId: dados.profissionalId, telefone: dados.telefone, itens, formaPagamento }),
  )
  const resultado = await chamarVitrineProtegida({
    acao: 'agendar',
    token: dados.token || '',
    chave,
    dados: {
      slug: slugDoSalao(),
      itens,
      profissional_id: dados.profissionalId ?? null,
      inicio: dados.inicio,
      nome: dados.nome,
      telefone: dados.telefone,
      observacoes: dados.observacoes || null,
      forma_pagamento: formaPagamento,
    },
  })
  if (resultado.erro) {
    if (resultado.erro === 'pedido_invalido') esquecerChaveDeEnvio()
    return { erro: resultado.erro }
  }
  esquecerChaveDeEnvio()
  guardarMeuCodigo(resultado.dados.id, resultado.dados.codigo)
  const naConta = await guardarNaConta([resultado.dados.codigo])
  const agendamento = traduzirAgendamento(resultado.dados, await vitrineSeDer(), enderecoDaFotoDoProfissional)
  if (!agendamento) return { erro: 'erro_inesperado' }
  return { agendamento, naConta }
}

export async function listarMeusAgendamentos() {
  await codigosProntos()
  const codigos = lerMeusCodigos()
  if (codigos.length === 0) return []
  const lista = await lerDoBanco('meus_agendamentos', { p_codigos: codigos.map((item) => item.codigo) })
  const doBanco = Array.isArray(lista) ? lista : []
  esquecerCodigosAntigos(doBanco)
  const vitrine = await vitrineSeDer()
  return doBanco.filter(ehDoSalaoDoEndereco).map((item) => traduzirAgendamento(item, vitrine, enderecoDaFotoDoProfissional)).filter((agendamento) => agendamento)
}

async function alterarComCodigo(funcao, id, parametros) {
  const codigo = await codigoDoAgendamento(id)
  if (!codigo) return { erro: 'nao_encontrado' }
  const resultado = await executar((cliente) =>
    cliente.rpc(funcao, { p_agendamento_id: id, p_codigo: codigo, ...parametros }),
  )
  if (resultado.erro) return { erro: resultado.erro }
  const agendamento = traduzirAgendamento(resultado.dados, await vitrineSeDer(), enderecoDaFotoDoProfissional)
  return agendamento ? { agendamento } : { erro: 'erro_inesperado' }
}

export async function ligarLembrete(id, inscricao) {
  const codigo = await codigoDoAgendamento(id)
  if (!codigo) return { erro: 'nao_encontrado' }
  const resultado = await executar((cliente) =>
    cliente.rpc('ligar_lembrete', {
      p_agendamento_id: id,
      p_codigo: codigo,
      p_endpoint: inscricao.endpoint,
      p_p256dh: inscricao.p256dh,
      p_auth: inscricao.auth,
    }),
  )
  return resultado.erro ? { erro: resultado.erro } : { ligado: true }
}

export async function desligarLembrete(id, endpoint) {
  const codigo = await codigoDoAgendamento(id)
  if (!codigo) return { erro: 'nao_encontrado' }
  const resultado = await executar((cliente) =>
    cliente.rpc('desligar_lembrete', { p_agendamento_id: id, p_codigo: codigo, p_endpoint: endpoint }),
  )
  return resultado.erro ? { erro: resultado.erro } : { ligado: false }
}

export async function listarLembretesLigados(endpoint) {
  await codigosProntos()
  const codigos = lerMeusCodigos()
  if (codigos.length === 0) return []
  const ids = await lerDoBanco('lembretes_ligados', { p_codigos: codigos.map((item) => item.codigo), p_endpoint: endpoint })
  return Array.isArray(ids) ? ids.filter((id) => Number.isInteger(id)) : []
}

export async function cancelarAgendamento(id) {
  return alterarComCodigo('cancelar_agendamento', id, {})
}

export async function remarcarAgendamento(id, profissionalId, novoInicio) {
  return alterarComCodigo('remarcar_agendamento', id, { p_inicio: novoInicio, p_profissional_id: profissionalId })
}

export {
  abrirHorario,
  alterarOrdemServico,
  apagarFichaDoAtendimento,
  apagarHorarioEspecial,
  apagarServico,
  atualizarStatusAgendamento,
  informarFormaRecebida,
  buscarAgendamentoDoSalao,
  buscarFechamento,
  buscarAvisoDoFusivel,
  buscarTermosPendentes,
  aceitarTermos,
  buscarDadosDoSalao,
  buscarFichaDoCliente,
  buscarPixDoSalao,
  buscarPrimeirosPassos,
  buscarResumo,
  buscarServicoDoSalao,
  conferirCliente,
  conferirHorariosDoProfissional,
  conflitosDoBloqueio,
  criarBloqueio,
  fecharHorarioAberto,
  listarTurnosDoProfissional,
  listarBloqueiosNoPeriodo,
  editarAgendamento,
  listarAgendaDoDia,
  listarAgendaEmLista,
  listarBloqueiosFuturos,
  listarClientes,
  listarClientesDoSalao,
  listarHorariosDoProfissional,
  listarHorariosPassados,
  listarFichasDoCliente,
  listarHorariosEspeciais,
  listarHorariosSemServico,
  listarParaConcluir,
  listarProfissionaisAtivos,
  listarProximosDaSerie,
  listarServicosDoSalao,
  listarSituacaoDosDiasDaAgenda,
  listarSituacaoDosDiasDoSalao,
  marcarPixPago,
  previaDaEdicao,
  registrarAtendimento,
  registrarNoFechado,
  removerBloqueio,
  removerDaAgenda,
  removerDadosDoCliente,
  salvarCliente,
  salvarDadosDoSalao,
  salvarFichaDoAtendimento,
  salvarHorarioEspecial,
  salvarHorariosDoProfissional,
  salvarPix,
  salvarServico,
  verificarEncaixe,
} from './salao.js'
export { ouvirAvisosDoSalao } from './tempoReal.js'
export {
  apagarFotoDaGaleria,
  buscarAtendimentoDaFoto,
  enviarFotoDaGaleria,
  esconderFotoDaGaleria,
  listarGaleriaDaVitrine,
  listarGaleriaDoSalao,
} from './galeria.js'
export {
  adicionarFotoDoCorte,
  listarAtendimentosComFoto,
  listarFotosDoCorte,
  listarFotosDoMeuAtendimento,
  listarMeusAtendimentosComFoto,
  tirarFotoDoCorte,
} from './fotosDoCorte.js'
export { enderecoDaCapa, salvarFotoDaCapa, tirarFotoDaCapa } from './capa.js'
export { buscarMinhaFoto, enderecoDaFotoDoProfissional, salvarFotoDoProfissional, tirarFotoDoProfissional } from './fotoDoProfissional.js'
export {
  entrarNaListaDeEspera,
  listarListaDeEsperaDoDia,
  listarMinhasEsperas,
  marcarAvisadoNaEspera,
  sairDaListaDeEspera,
} from './listaDeEspera.js'
export { listarAniversariantes } from './aniversarios.js'
export {
  buscarAgendaDoPainelBloqueado,
  buscarMinhaAssinatura,
  buscarMinhaCobranca,
  buscarSituacaoDoPainel,
  cancelarAssinatura,
  desistirDaExclusao,
  exportarDadosDoSalao,
  pedirExclusaoDoSalao,
  reativarAssinatura,
  salvarDadosDeCobranca,
} from './assinatura.js'
export { buscarRetornoDoCliente, listarRetornos, marcarRetornoAvisado, mudarLembreteDeRetorno } from './retornos.js'
export { buscarSituacaoDoLink, gerarLinkDoHorario, usarLinkDoHorario } from './linkDoHorario.js'
export {
  avaliarAtendimento,
  avaliarPeloLink,
  buscarAtendimentoDoLink,
  buscarAvaliacaoDoAtendimento,
  buscarAvaliacoesParaAVitrine,
  listarMinhasAvaliacoes,
  pedirAvaliacao,
} from './avaliacoes.js'
export { cancelarConvite, convidarProfissional, listarEquipe, salvarProfissional } from './equipe.js'
export { buscarAvisosDaEquipe, desligarAvisosDaEquipe, ligarAvisosDaEquipe, salvarAvisosDeTodos } from './avisosDaEquipe.js'
export { apagarDespesa, buscarCaixa, listarDespesas, listarDespesasFixas, pararDespesaFixa, salvarDespesa } from './despesas.js'
export {
  buscarComissoes,
  desfazerPagamentoDeComissao,
  listarRegrasDeComissao,
  listarServicosParaComissao,
  pagarComissao,
  salvarComissaoDoProfissional,
} from './comissoes.js'
export {
  cancelarEsteEOsProximos,
  criarAgendamentoRepetido,
  previaDaRemarcacao,
  previaDaRepeticao,
  remarcarNoSalao,
  repetirAgendamento,
} from './series.js'
