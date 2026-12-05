import { useEffect, useId, useState } from 'react'
import { Link } from 'react-router-dom'
import { Save, Store } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import { buscarDadosDoSalao, salvarDadosDoSalao } from '../../data/consultas.js'
import { codigoDoProblema, mensagemDoErro } from '../../data/supabase/erros.js'
import { caminhoDoSalao, linkDaVitrine, slugDaEquipe } from '../../lib/salao.js'
import { formatarCelular } from '../../utils/cliente.js'
import {
  dadosParaOBanco,
  errosDosDadosDoSalao,
  limiteDaDescricao,
  limiteDoEndereco,
  limiteDoNomeDoSalao,
  opcoesDaAntecedencia,
  opcoesDoCancelamento,
  opcoesDoIntervalo,
  whatsappParaOFormulario,
} from '../../utils/dadosDoSalao.js'
import { papelLogado } from '../../utils/sessao.js'

const classeDoSeletor = 'min-h-12 w-full rounded-xl border-2 border-texto-suave bg-superficie px-4 text-texto'

function Seletor({ rotulo, ajuda, valor, opcoes, aoMudar }) {
  const id = useId()
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className="font-medium">
        {rotulo}
      </label>
      <select
        id={id}
        value={valor}
        onChange={(evento) => aoMudar(Number(evento.target.value))}
        aria-describedby={id + '-ajuda'}
        className={classeDoSeletor}
      >
        {opcoes.map((opcao) => (
          <option key={opcao.valor} value={opcao.valor}>
            {opcao.texto}
          </option>
        ))}
      </select>
      <p id={id + '-ajuda'} className="text-texto-suave">
        {ajuda}
      </p>
    </div>
  )
}

function DadosDoSalao() {
  const ehDono = papelLogado() === 'dono'
  const [dados, setDados] = useState(null)
  const [opcoes, setOpcoes] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [tentouSalvar, setTentouSalvar] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [aviso, setAviso] = useState(null)

  useEffect(() => {
    if (!ehDono) return
    let ativo = true
    buscarDadosDoSalao()
      .then((salao) => {
        if (!ativo) return
        setDados({ ...salao, whatsapp: whatsappParaOFormulario(salao.whatsapp) })
        setOpcoes({
          intervalo: opcoesDoIntervalo(salao.intervalo),
          antecedencia: opcoesDaAntecedencia(salao.antecedencia),
          cancelamento: opcoesDoCancelamento(salao.cancelamento),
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

  async function salvar() {
    setTentouSalvar(true)
    if (Object.keys(errosDosDadosDoSalao(dados)).length > 0) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Confira os campos marcados.' })
      return
    }
    setSalvando(true)
    const campos = dadosParaOBanco(dados)
    const resultado = await salvarDadosDoSalao(dados.id, campos)
    setSalvando(false)
    if (resultado.erro) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: mensagemDoErro(resultado.erro) })
      return
    }
    setDados({
      ...dados,
      nome: campos.nome,
      descricao: campos.descricao || '',
      endereco: campos.endereco || '',
      whatsapp: whatsappParaOFormulario(campos.whatsapp),
    })
    setTentouSalvar(false)
    setAviso({ id: Date.now(), tipo: 'sucesso', mensagem: 'Dados salvos. A vitrine já mostra as mudanças.' })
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
          rotulo="WhatsApp do salão"
          tipo="tel"
          valor={dados.whatsapp}
          aoMudar={(valor) => mudar('whatsapp', formatarCelular(valor))}
          ajuda="Os clientes falam com o salão por este número."
          placeholder="(DDD) 9XXXX-XXXX"
          modoDeEntrada="tel"
          autoCompletar="tel-national"
          limite={15}
          erro={erros.whatsapp}
        />
      </section>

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
          rotulo="Cancelar ou remarcar pelo app até"
          ajuda="Depois deste prazo, o cliente precisa falar com o salão."
          valor={dados.cancelamento}
          opcoes={opcoes.cancelamento}
          aoMudar={(valor) => mudar('cancelamento', valor)}
        />
      </section>

      <section className="flex flex-col gap-3">
        <Botao larguraTotal grande aoClicar={salvar} carregando={salvando}>
          {!salvando && <Save className="size-5" aria-hidden="true" />}
          Salvar
        </Botao>
        <Card>
          <p className="font-medium">Link do salão</p>
          <p className="break-all text-texto-suave">{vitrine}</p>
          <Link
            to={caminhoDoSalao(slugDaEquipe())}
            className="inline-flex min-h-12 items-center gap-2 font-semibold text-principal underline underline-offset-4"
          >
            <Store className="size-5" aria-hidden="true" />
            Ver a vitrine
          </Link>
          <p className="text-texto-suave">O link e a foto da capa não mudam por aqui. Para trocar, fale com quem te convidou para o Marca Aí.</p>
        </Card>
      </section>

      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default DadosDoSalao
