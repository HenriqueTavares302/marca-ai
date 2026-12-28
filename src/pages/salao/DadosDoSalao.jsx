import { useEffect, useId, useState } from 'react'
import { Link } from 'react-router-dom'
import { Save, Star, Store } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import DivulgarOSalao from '../../components/DivulgarOSalao.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import { buscarAvaliacoesParaAVitrine, buscarDadosDoSalao, salvarDadosDoSalao } from '../../data/consultas.js'
import { codigoDoProblema, mensagemDoErro } from '../../data/supabase/erros.js'
import { caminhoDoSalao, linkDaVitrine, slugDaEquipe } from '../../lib/salao.js'
import { textoDaMedia, textoDoTotalDeAvaliacoes } from '../../utils/avaliacao.js'
import { avisoDoNoveNoCelular, completarCelular, formatarCelular } from '../../utils/cliente.js'
import {
  avisoDoNomeCurto,
  camposQueMudaram,
  concluirSozinhoPadrao,
  dadosParaOBanco,
  errosDosDadosDoSalao,
  faixaPadraoDaAgenda,
  limiteDaDescricao,
  limiteDoEndereco,
  limiteDoNomeCurto,
  limiteDoNomeDoSalao,
  opcoesDaAntecedencia,
  opcoesDoCancelamento,
  opcoesDoConcluirSozinho,
  opcoesDoFimDaAgenda,
  opcoesDoInicioDaAgenda,
  opcoesDoIntervalo,
  opcoesDoLimiteDeAgendamentos,
  opcoesDoPrazoParaAgendar,
  whatsappParaOFormulario,
} from '../../utils/dadosDoSalao.js'
import { papelLogado } from '../../utils/sessao.js'
import FotoDaCapa from './FotoDaCapa.jsx'
import { nomeDaMarca } from '../../utils/marca.js'

const classeDoSeletor = 'min-h-12 w-full rounded-xl border-2 border-texto-suave bg-superficie px-4 text-texto'

function Seletor({ rotulo, ajuda, valor, opcoes, aoMudar, erro }) {
  const id = useId()
  const descricoes = [ajuda ? id + '-ajuda' : '', erro ? id + '-erro' : ''].filter(Boolean).join(' ')
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className="font-medium">
        {rotulo}
      </label>
      <select
        id={id}
        value={valor}
        onChange={(evento) => aoMudar(Number(evento.target.value))}
        aria-describedby={descricoes || undefined}
        aria-invalid={erro ? true : undefined}
        className={classeDoSeletor}
      >
        {opcoes.map((opcao) => (
          <option key={opcao.valor} value={opcao.valor}>
            {opcao.texto}
          </option>
        ))}
      </select>
      {ajuda && (
        <p id={id + '-ajuda'} className="text-texto-suave">
          {ajuda}
        </p>
      )}
      {erro && <MensagemErro id={id + '-erro'} texto={erro} />}
    </div>
  )
}

function AgendaDaEquipe({ desde, ate, erro, aoMudar, aoMudarDesde, aoMudarAte }) {
  const nome = useId()
  const maior = desde !== null
  const classeDaOpcao = 'flex min-h-12 cursor-pointer items-center gap-3'
  return (
    <section className="flex flex-col gap-3">
      <h2 className="text-xl font-semibold">Agenda da equipe</h2>
      <fieldset className="flex flex-col gap-1">
        <legend className="font-medium">Mostrar na agenda</legend>
        <label className={classeDaOpcao}>
          <input
            type="radio"
            name={nome}
            checked={!maior}
            onChange={() => aoMudar(null, null)}
            className="size-6 shrink-0 accent-principal"
          />
          Só o expediente (padrão)
        </label>
        <label className={classeDaOpcao}>
          <input
            type="radio"
            name={nome}
            checked={maior}
            onChange={() => aoMudar(faixaPadraoDaAgenda.desde, faixaPadraoDaAgenda.ate)}
            className="size-6 shrink-0 accent-principal"
          />
          Um horário maior
        </label>
      </fieldset>
      {maior && (
        <div className="grid grid-cols-2 gap-3">
          <Seletor rotulo="Das" valor={desde} opcoes={opcoesDoInicioDaAgenda()} aoMudar={aoMudarDesde} />
          <Seletor rotulo="Às" valor={ate} opcoes={opcoesDoFimDaAgenda()} aoMudar={aoMudarAte} erro={erro} />
        </div>
      )}
      <p className="text-texto-suave">
        {maior
          ? 'Fora do expediente, os horários aparecem como "Fechado para clientes" e a equipe pode marcar um encaixe. '
          : ''}
        Só a equipe vê. Para o cliente, nada muda.
      </p>
    </section>
  )
}

function ListaDeEspera({ ligada, aoMudar }) {
  return (
    <section className="flex flex-col gap-3">
      <h2 className="text-xl font-semibold">Lista de espera</h2>
      <label className="flex min-h-12 cursor-pointer items-center gap-3">
        <input
          type="checkbox"
          checked={ligada}
          onChange={() => aoMudar(!ligada)}
          className="size-6 shrink-0 accent-principal"
        />
        Oferecer lista de espera aos clientes
      </label>
      <p className="text-texto-suave">
        {ligada
          ? 'Nos dias lotados, o cliente pode entrar na lista e a equipe avisa quando abrir um horário.'
          : 'Desligada: no lugar da lista, o cliente vê o convite para chamar o salão no WhatsApp e pedir um encaixe. Quem já está na lista continua até o dia passar.'}
      </p>
    </section>
  )
}

function ConcluirAtendimentos({ valor, aoMudar }) {
  const nome = useId()
  const ligado = valor !== null
  const classeDaOpcao = 'flex min-h-12 cursor-pointer items-center gap-3'
  return (
    <section className="flex flex-col gap-3">
      <h2 className="text-xl font-semibold">Concluir atendimentos</h2>
      <label className={classeDaOpcao}>
        <input
          type="checkbox"
          checked={ligado}
          onChange={() => aoMudar(ligado ? null : concluirSozinhoPadrao)}
          className="size-6 shrink-0 accent-principal"
        />
        Concluir sozinho os atendimentos que ninguém cancelou nem marcou falta
      </label>
      {ligado && (
        <fieldset className="flex flex-col gap-1">
          <legend className="font-medium">Quando concluir</legend>
          {opcoesDoConcluirSozinho.map((opcao) => (
            <label key={opcao.valor} className={classeDaOpcao}>
              <input
                type="radio"
                name={nome}
                checked={valor === opcao.valor}
                onChange={() => aoMudar(opcao.valor)}
                className="size-6 shrink-0 accent-principal"
              />
              {opcao.texto}
            </label>
          ))}
        </fieldset>
      )}
      <p className="text-texto-suave">
        {ligado
          ? 'Vale para os atendimentos que terminarem depois de ligar. Conclui com o valor combinado ou o da tabela, sem a forma de pagamento. Os que estão a combinar ou sob consulta ficam para alguém concluir.'
          : 'Desligado: cada atendimento precisa ser concluído por alguém da equipe.'}
      </p>
    </section>
  )
}

function textoDaPrevia(previa, ligada) {
  const faltam = previa.minimo - previa.total
  if (faltam > 0) {
    const jaTem = previa.total === 0 ? 'Ainda não há avaliações' : 'Por enquanto são ' + textoDoTotalDeAvaliacoes(previa.total)
    const quantasFaltam = faltam === 1 ? 'falta 1' : 'faltam ' + faltam
    return jaTem + ' nos últimos 12 meses. A média só aparece a partir de ' + previa.minimo + ', então ainda ' + quantasFaltam + '.'
  }
  const media = textoDaMedia(previa.media) + ' de média, com ' + textoDoTotalDeAvaliacoes(previa.total)
  return (ligada ? 'A vitrine mostra ' : 'Se ligar, a vitrine vai mostrar ') + media + '.'
}

function AvaliacoesNaVitrine({ ligada, salva, aoMudar }) {
  const [previa, setPrevia] = useState(null)
  const [semPrevia, setSemPrevia] = useState(false)

  useEffect(() => {
    let ativo = true
    buscarAvaliacoesParaAVitrine()
      .then((dados) => {
        if (ativo) setPrevia(dados)
      })
      .catch(() => {
        if (ativo) setSemPrevia(true)
      })
    return () => {
      ativo = false
    }
  }, [])

  return (
    <section className="flex flex-col gap-3">
      <h2 className="text-xl font-semibold">Avaliações na vitrine</h2>
      <label className="flex min-h-12 cursor-pointer items-center gap-3">
        <input
          type="checkbox"
          checked={ligada}
          onChange={(evento) => aoMudar(evento.target.checked)}
          className="size-6 shrink-0 accent-principal"
        />
        Mostrar a média das avaliações na vitrine
      </label>
      <p className="text-texto-suave">
        Aparecem só a média e o total, nunca os comentários. Contam as avaliações dos últimos 12 meses, dos profissionais da equipe.
      </p>
      <div aria-live="polite">
        {previa ? (
          <Card>
            <p className="flex items-start gap-2">
              <Star className="mt-0.5 size-5 shrink-0 fill-destaque text-destaque" aria-hidden="true" />
              {textoDaPrevia(previa, salva)}
            </p>
          </Card>
        ) : semPrevia ? (
          <p className="text-texto-suave">Não conseguimos ver as avaliações agora. A opção funciona mesmo assim.</p>
        ) : (
          <Esqueleto classes="h-16 w-full" />
        )}
      </div>
    </section>
  )
}

function DadosDoSalao() {
  const ehDono = papelLogado() === 'dono'
  const [dados, setDados] = useState(null)
  const [salvos, setSalvos] = useState(null)
  const [opcoes, setOpcoes] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [tentouSalvar, setTentouSalvar] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [aviso, setAviso] = useState(null)
  const [noveColocado, setNoveColocado] = useState(false)

  useEffect(() => {
    if (!ehDono) return
    let ativo = true
    buscarDadosDoSalao()
      .then((salao) => {
        if (!ativo) return
        const formulario = { ...salao, nomeSalvo: salao.nome, nomeCurtoSalvo: salao.nomeCurto, whatsapp: whatsappParaOFormulario(salao.whatsapp), mostrarAvaliacoesSalva: salao.mostrarAvaliacoes }
        setDados(formulario)
        setSalvos(dadosParaOBanco(formulario))
        setOpcoes({
          intervalo: opcoesDoIntervalo(salao.intervalo),
          antecedencia: opcoesDaAntecedencia(salao.antecedencia),
          cancelamento: opcoesDoCancelamento(salao.cancelamento),
          prazoParaAgendar: opcoesDoPrazoParaAgendar(salao.prazoParaAgendar),
        })
      })
      .catch((problema) => {
        if (ativo) setErroAoCarregar(codigoDoProblema(problema))
      })
    return () => {
      ativo = false
    }
  }, [ehDono, tentativa])

  if (!ehDono) {
    return (
      <Card>
        <p>Só o dono altera os dados do salão.</p>
      </Card>
    )
  }

  if (erroAoCarregar) {
    return (
      <ErroAoCarregar
        codigo={erroAoCarregar}
        aoTentarDeNovo={() => {
          setErroAoCarregar(null)
          setTentativa(tentativa + 1)
        }}
      />
    )
  }

  if (!dados) {
    return (
      <>
        <p className="sr-only" role="status">
          Carregando
        </p>
        <Esqueleto classes="h-64 w-full" />
        <Esqueleto classes="h-48 w-full" />
      </>
    )
  }

  const erros = tentouSalvar ? errosDosDadosDoSalao(dados) : {}

  function mudar(campo, valor) {
    setDados({ ...dados, [campo]: valor })
  }

  function completarOCelular() {
    const { celular: completo, corrigido } = completarCelular(dados.whatsapp)
    if (corrigido) {
      mudar('whatsapp', completo)
      setNoveColocado(true)
    }
    return corrigido
  }

  async function salvar() {
    setTentouSalvar(true)
    if (completarOCelular()) {
      const elemento = document.getElementById('campo-whatsapp-do-salao')
      elemento.scrollIntoView({ block: 'center' })
      elemento.focus({ preventScroll: true })
      return
    }
    if (Object.keys(errosDosDadosDoSalao(dados)).length > 0) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Confira os campos marcados.' })
      return
    }
    const campos = dadosParaOBanco(dados)
    const mudaram = camposQueMudaram(campos, salvos)
    if (Object.keys(mudaram).length === 0) {
      setTentouSalvar(false)
      setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Nada mudou desde o último salvamento.' })
      return
    }
    setSalvando(true)
    const resultado = await salvarDadosDoSalao(dados.id, mudaram)
    setSalvando(false)
    if (resultado.erro) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: mensagemDoErro(resultado.erro) })
      return
    }
    setSalvos(campos)
    setDados({
      ...dados,
      nome: campos.nome,
      nomeSalvo: campos.nome,
      nomeCurto: campos.nome_curto,
      nomeCurtoSalvo: campos.nome_curto,
      descricao: campos.descricao || '',
      endereco: campos.endereco || '',
      whatsapp: whatsappParaOFormulario(campos.whatsapp),
      mostrarAvaliacoes: campos.mostrar_avaliacoes,
      mostrarAvaliacoesSalva: campos.mostrar_avaliacoes,
    })
    setTentouSalvar(false)
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Dados salvos. A vitrine já mostra as mudanças.' })
  }

  async function recarregarCapa() {
    try {
      const salao = await buscarDadosDoSalao()
      setDados((atual) => ({ ...atual, fotoCapa: salao.fotoCapa }))
    } catch {
      return
    }
  }

  const vitrine = linkDaVitrine()

  return (
    <>
      <section className="flex flex-col gap-3">
        <h2 className="text-xl font-semibold">Como o salão aparece</h2>
        <CampoTexto
          rotulo="Nome do salão"
          valor={dados.nome}
          aoMudar={(valor) => mudar('nome', valor)}
          limite={limiteDoNomeDoSalao}
          autoCompletar="organization"
          erro={erros.nome}
        />
        <CampoTexto
          rotulo="Nome embaixo do ícone do app"
          valor={dados.nomeCurto}
          aoMudar={(valor) => mudar('nomeCurto', valor)}
          ajuda={['Aparece embaixo do ícone, no celular de quem instala o app do salão. Até ' + limiteDoNomeCurto + ' letras.', avisoDoNomeCurto(dados.nomeCurto)]
            .filter(Boolean)
            .join(' ')}
          limite={limiteDoNomeCurto}
          autoCompletar="off"
          erro={erros.nomeCurto}
        />
        {dados.nomeCurtoSalvo && dados.nomeCurto.trim() !== dados.nomeCurtoSalvo && (
          <p className="text-texto-suave">
            Quem já instalou o app pode continuar vendo o nome antigo por alguns dias. No iPhone, o nome só muda instalando o app
            de novo.
          </p>
        )}
        <CampoTexto
          rotulo="Descrição"
          opcional
          multilinha
          valor={dados.descricao}
          aoMudar={(valor) => mudar('descricao', valor)}
          ajuda={'Aparece embaixo do nome, na vitrine. Até ' + limiteDaDescricao + ' letras.'}
          limite={limiteDaDescricao}
          erro={erros.descricao}
        />
        <CampoTexto
          rotulo="Endereço"
          opcional
          valor={dados.endereco}
          aoMudar={(valor) => mudar('endereco', valor)}
          ajuda="Rua, número, bairro e cidade. Vira o botão do mapa na vitrine."
          limite={limiteDoEndereco}
          autoCompletar="street-address"
          erro={erros.endereco}
        />
        <CampoTexto
          id="campo-whatsapp-do-salao"
          rotulo="WhatsApp do salão"
          tipo="tel"
          valor={dados.whatsapp}
          aoMudar={(valor) => {
            mudar('whatsapp', formatarCelular(valor))
            setNoveColocado(false)
          }}
          aoSair={completarOCelular}
          aviso={noveColocado ? avisoDoNoveNoCelular : ''}
          ajuda="Os clientes falam com o salão por este número."
          placeholder="(DDD) 9XXXX-XXXX"
          modoDeEntrada="tel"
          autoCompletar="tel-national"
          limite={15}
          erro={erros.whatsapp}
        />
      </section>

      <FotoDaCapa
        nome={dados.nome.trim() || dados.nomeSalvo}
        descricao={dados.descricao}
        caminho={dados.fotoCapa}
        aoMudarCaminho={(caminho) => setDados((atual) => ({ ...atual, fotoCapa: caminho }))}
        aoAvisar={(mensagem) => setAviso({ id: Date.now(), tipo: 'sucesso', mensagem })}
        aoRecarregar={recarregarCapa}
      />

      <AvaliacoesNaVitrine
        ligada={dados.mostrarAvaliacoes}
        salva={dados.mostrarAvaliacoesSalva}
        aoMudar={(valor) => mudar('mostrarAvaliacoes', valor)}
      />

      <section className="flex flex-col gap-3">
        <h2 className="text-xl font-semibold">Regras do agendamento</h2>
        <Seletor
          rotulo="Horários na agenda"
          ajuda="De quanto em quanto tempo os horários aparecem para o cliente."
          valor={dados.intervalo}
          opcoes={opcoes.intervalo}
          aoMudar={(valor) => mudar('intervalo', valor)}
        />
        <Seletor
          rotulo="Agendar com antecedência de"
          ajuda="O cliente só vê horários que começam depois deste prazo."
          valor={dados.antecedencia}
          opcoes={opcoes.antecedencia}
          aoMudar={(valor) => mudar('antecedencia', valor)}
        />
        <Seletor
          rotulo="Até quando o cliente pode marcar"
          ajuda="Vale para a vitrine e a lista de espera. Pelo balcão, o salão marca até 1 ano à frente."
          valor={dados.prazoParaAgendar}
          opcoes={opcoes.prazoParaAgendar}
          aoMudar={(valor) => mudar('prazoParaAgendar', valor)}
        />
        <Seletor
          rotulo="Agendamentos futuros por cliente"
          ajuda="Quantos horários marcados à frente o mesmo celular pode ter pela vitrine. Pelo balcão não há limite."
          valor={dados.limiteDeAgendamentos}
          opcoes={opcoesDoLimiteDeAgendamentos}
          aoMudar={(valor) => mudar('limiteDeAgendamentos', valor)}
        />
        <Seletor
          rotulo="Cancelar ou remarcar pelo app até"
          ajuda="Depois deste prazo, o cliente precisa falar com o salão."
          valor={dados.cancelamento}
          opcoes={opcoes.cancelamento}
          aoMudar={(valor) => mudar('cancelamento', valor)}
        />
      </section>

      <AgendaDaEquipe
        desde={dados.agendaDesde}
        ate={dados.agendaAte}
        erro={erros.agendaAte}
        aoMudar={(desde, ate) => setDados((atual) => ({ ...atual, agendaDesde: desde, agendaAte: ate }))}
        aoMudarDesde={(valor) => setDados((atual) => ({ ...atual, agendaDesde: valor }))}
        aoMudarAte={(valor) => setDados((atual) => ({ ...atual, agendaAte: valor }))}
      />

      <ListaDeEspera
        ligada={dados.listaDeEspera}
        aoMudar={(valor) => setDados((atual) => ({ ...atual, listaDeEspera: valor }))}
      />

      <ConcluirAtendimentos
        valor={dados.concluirSozinho}
        aoMudar={(valor) => setDados((atual) => ({ ...atual, concluirSozinho: valor }))}
      />

      <section className="flex flex-col gap-3">
        <Botao larguraTotal grande aoClicar={salvar} carregando={salvando}>
          {!salvando && <Save className="size-5" aria-hidden="true" />}
          Salvar
        </Botao>
        <Card>
          <p className="font-medium">Link do salão</p>
          <p className="break-all text-texto-suave">{vitrine}</p>
          <DivulgarOSalao nome={dados.nomeSalvo} link={vitrine} slug={slugDaEquipe()} />
          <Link
            to={caminhoDoSalao(slugDaEquipe())}
            className="inline-flex min-h-12 items-center gap-2 font-semibold text-principal underline underline-offset-4"
          >
            <Store className="size-5" aria-hidden="true" />
            Ver a vitrine
          </Link>
          <p className="text-texto-suave">O link não muda por aqui. Para trocar, fale com quem te convidou para o {nomeDaMarca}.</p>
        </Card>
      </section>

      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default DadosDoSalao
