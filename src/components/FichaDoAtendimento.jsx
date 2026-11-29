import { useEffect, useState } from 'react'
import { ChevronDown, ClipboardList, Copy, History, Palette, Pencil, Trash2 } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import Dialogo from './Dialogo.jsx'
import MensagemErro from './MensagemErro.jsx'
import { apagarFichaDoAtendimento, listarFichasDoCliente, salvarFichaDoAtendimento } from '../data/consultas.js'
import {
  camposDaFicha,
  camposVazios,
  dadosParaOBanco,
  diaEMes,
  errosDaFicha,
  resumoDaColoracao,
  temColoracao,
  ultimaFichaAntes,
} from '../utils/fichaDoAtendimento.js'
import { papelLogado, profissionalLogado } from '../utils/sessao.js'

const errosDoBanco = {
  ficha_vazia: 'Preencha pelo menos um campo.',
  ficha_invalida: 'Confira os campos: algum passou do tamanho.',
  atendimento_cancelado: 'Atendimento cancelado ou com falta não recebe ficha.',
  sem_permissao: 'Só quem registrou ou o dono pode mudar esta ficha.',
  cliente_nao_encontrado: 'Os dados deste cliente foram removidos.',
}

export function ConteudoDaFicha({ ficha }) {
  return (
    <div className="flex flex-col gap-1">
      {ficha.como_foi_feito && <p className="whitespace-pre-line">{ficha.como_foi_feito}</p>}
      {temColoracao(ficha) && (
        <p className="flex items-start gap-2">
          <Palette className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          <span>
            <span className="font-semibold">Cor:</span> {resumoDaColoracao(ficha)}
          </span>
        </p>
      )}
      {ficha.observacoes && (
        <p className="whitespace-pre-line text-texto-suave">
          <span className="font-semibold">Observações:</span> {ficha.observacoes}
        </p>
      )}
    </div>
  )
}

function UltimaVez({ ficha, deColega }) {
  return (
    <div className="flex flex-col gap-1 rounded-2xl border-2 border-principal p-3" role="note">
      <p className="flex items-start gap-2">
        <History className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
        <span>
          <span className="font-semibold">Última vez: {diaEMes(ficha.inicio)}</span>
          {ficha.como_foi_feito ? ' · ' + ficha.como_foi_feito : ''}
          {deColega && ficha.nome_do_profissional ? ' (com ' + ficha.nome_do_profissional.split(' ')[0] + ')' : ''}
        </span>
      </p>
      {temColoracao(ficha) && (
        <p className="flex items-start gap-2">
          <Palette className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
          <span>
            <span className="font-semibold">Cor:</span> {resumoDaColoracao(ficha)}
          </span>
        </p>
      )}
    </div>
  )
}

function FormularioDaFicha({ inicial, ultima, salvando, erroDoBanco, aoSalvar, aoVoltar }) {
  const [campos, setCampos] = useState(inicial)
  const [corAberta, setCorAberta] = useState(temColoracao(inicial))
  const [tentou, setTentou] = useState(false)
  const erros = errosDaFicha(campos)

  function mudar(campo) {
    return (valor) => setCampos((atuais) => ({ ...atuais, [campo]: valor }))
  }

  function repetir() {
    const copia = camposDaFicha(ultima)
    setCampos(copia)
    if (temColoracao(ultima)) setCorAberta(true)
  }

  function salvar() {
    setTentou(true)
    if (Object.keys(erros).length > 0) {
      if (erros.cor_pausa_min) setCorAberta(true)
      return
    }
    aoSalvar(dadosParaOBanco(campos))
  }

  return (
    <>
      {ultima && (
        <Botao variante="secundario" larguraTotal aoClicar={repetir}>
          <Copy className="size-5" aria-hidden="true" />
          Repetir a última ({diaEMes(ultima.inicio)})
        </Botao>
      )}
      <CampoTexto
        id="ficha-como-foi-feito"
        rotulo="Como foi feito"
        valor={campos.como_foi_feito}
        aoMudar={mudar('como_foi_feito')}
        placeholder="Ex.: máquina 2 nas laterais, tesoura em cima, risco do lado esquerdo"
        multilinha
        limite={500}
      />
      <div className="flex flex-col gap-3 rounded-2xl border-2 border-borda">
        <button
          type="button"
          onClick={() => setCorAberta(!corAberta)}
          aria-expanded={corAberta}
          aria-controls="ficha-coloracao"
          className="flex min-h-12 items-center justify-between gap-2 px-3 text-left font-semibold"
        >
          <span className="flex items-center gap-2">
            <Palette className="size-5 shrink-0 text-principal" aria-hidden="true" />
            Coloração <span className="font-normal text-texto-suave">(opcional)</span>
          </span>
          <ChevronDown className={`size-5 shrink-0 ${corAberta ? 'rotate-180' : ''}`} aria-hidden="true" />
        </button>
        {corAberta && (
          <div id="ficha-coloracao" className="flex flex-col gap-3 px-3 pb-3">
            <CampoTexto id="ficha-cor-marca" rotulo="Marca" valor={campos.cor_marca} aoMudar={mudar('cor_marca')} placeholder="Ex.: Wella Koleston" limite={60} />
            <CampoTexto
              id="ficha-cor-formula"
              rotulo="Fórmula"
              valor={campos.cor_formula}
              aoMudar={mudar('cor_formula')}
              placeholder="Ex.: 60 g 7.1 + 30 g 7.0"
              limite={200}
            />
            <CampoTexto id="ficha-cor-oxidante" rotulo="Oxidante" valor={campos.cor_oxidante} aoMudar={mudar('cor_oxidante')} placeholder="Ex.: 20 vol" limite={30} />
            <CampoTexto
              id="ficha-cor-pausa"
              rotulo="Tempo de pausa (min)"
              valor={campos.cor_pausa_min}
              aoMudar={mudar('cor_pausa_min')}
              placeholder="Ex.: 35"
              modoDeEntrada="numeric"
              limite={3}
              erro={tentou ? erros.cor_pausa_min : ''}
            />
          </div>
        )}
      </div>
      <CampoTexto
        id="ficha-observacoes"
        rotulo="Observações"
        valor={campos.observacoes}
        aoMudar={mudar('observacoes')}
        ajuda="Só a equipe do salão vê. Pode ter dado de saúde, como alergias."
        multilinha
        limite={500}
      />
      {tentou && erros.geral && <MensagemErro texto={erros.geral} />}
      {erroDoBanco && <MensagemErro texto={erroDoBanco} />}
      <div className="flex flex-col gap-2">
        <Botao variante="secundario" larguraTotal aoClicar={aoVoltar}>
          Voltar
        </Botao>
        <Botao larguraTotal carregando={salvando} aoClicar={salvar}>
          Salvar ficha
        </Botao>
      </div>
    </>
  )
}

function FichaDoAtendimento({ agendamento, aoMudar }) {
  const [fichas, setFichas] = useState(null)
  const [editando, setEditando] = useState(false)
  const [apagando, setApagando] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [erroDoBanco, setErroDoBanco] = useState('')
  const [versao, setVersao] = useState(0)
  const removido = Boolean(agendamento.cliente.removido_em)

  useEffect(() => {
    if (removido) return
    let ativo = true
    async function carregar() {
      try {
        const lista = await listarFichasDoCliente(agendamento.cliente_id)
        if (ativo) setFichas(lista)
      } catch {
        if (ativo) setFichas([])
      }
    }
    carregar()
    return () => {
      ativo = false
    }
  }, [agendamento.cliente_id, removido, versao])

  if (removido || !fichas) return null

  const eu = profissionalLogado()
  const dono = papelLogado() === 'dono'
  const desta = fichas.find((ficha) => ficha.agendamento_id === agendamento.id) || null
  const ultima = ultimaFichaAntes(fichas, agendamento)
  const podeRegistrar =
    (agendamento.status === 'agendado' || agendamento.status === 'concluido') && (dono || (eu && agendamento.profissional_id === eu.id))
  const podeMudar = desta && (dono || (eu && desta.registrado_por === eu.id))

  async function salvar(dados) {
    setSalvando(true)
    setErroDoBanco('')
    const resultado = await salvarFichaDoAtendimento(agendamento.id, dados)
    setSalvando(false)
    if (resultado.erro) {
      setErroDoBanco(errosDoBanco[resultado.erro] || 'Não conseguimos salvar a ficha. Tente de novo.')
      return
    }
    setEditando(false)
    setVersao(versao + 1)
    aoMudar({ erro: false, mensagem: 'Ficha salva.' })
  }

  async function apagar() {
    setSalvando(true)
    const resultado = await apagarFichaDoAtendimento(agendamento.id)
    setSalvando(false)
    setApagando(false)
    if (resultado.erro) {
      aoMudar({ erro: true, mensagem: errosDoBanco[resultado.erro] || 'Não conseguimos apagar a ficha. Tente de novo.' })
      return
    }
    setVersao(versao + 1)
    aoMudar({ erro: false, mensagem: 'Ficha apagada.' })
  }

  return (
    <>
      {ultima && <UltimaVez ficha={ultima} deColega={ultima.profissional_id !== agendamento.profissional_id} />}

      {desta ? (
        <section className="flex flex-col gap-2 rounded-2xl border-2 border-borda p-3" aria-label="Ficha deste atendimento">
          <h3 className="flex items-center gap-2 text-lg font-semibold">
            <ClipboardList className="size-5 shrink-0 text-principal" aria-hidden="true" />
            Ficha deste atendimento
          </h3>
          <ConteudoDaFicha ficha={desta} />
          {podeMudar && (
            <div className="grid grid-cols-2 gap-2">
              <Botao variante="secundario" aoClicar={() => setEditando(true)}>
                <Pencil className="size-5" aria-hidden="true" />
                Editar
              </Botao>
              <Botao variante="secundario" aoClicar={() => setApagando(true)}>
                <Trash2 className="size-5" aria-hidden="true" />
                Apagar
              </Botao>
            </div>
          )}
        </section>
      ) : (
        podeRegistrar && (
          <Botao variante="secundario" larguraTotal aoClicar={() => setEditando(true)}>
            <ClipboardList className="size-5" aria-hidden="true" />
            Registrar como foi feito
          </Botao>
        )
      )}

      <Dialogo
        aberto={editando}
        titulo="Ficha do atendimento"
        aoFechar={() => {
          setEditando(false)
          setErroDoBanco('')
        }}
      >
        {editando && (
          <FormularioDaFicha
            inicial={desta ? camposDaFicha(desta) : { ...camposVazios }}
            ultima={ultima}
            salvando={salvando}
            erroDoBanco={erroDoBanco}
            aoSalvar={salvar}
            aoVoltar={() => {
              setEditando(false)
              setErroDoBanco('')
            }}
          />
        )}
      </Dialogo>

      <Dialogo aberto={apagando} titulo="Apagar a ficha deste atendimento?" aoFechar={() => setApagando(false)}>
        {apagando && (
          <>
            <p>O que foi registrado some da ficha do cliente. Não dá para desfazer.</p>
            <div className="flex flex-col gap-2">
              <Botao variante="secundario" larguraTotal aoClicar={() => setApagando(false)}>
                Voltar
              </Botao>
              <Botao variante="perigo" larguraTotal carregando={salvando} aoClicar={apagar}>
                Apagar ficha
              </Botao>
            </div>
          </>
        )}
      </Dialogo>
    </>
  )
}

export default FichaDoAtendimento
