import { useState } from 'react'
import { Check, Repeat, Trash2 } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import Chip from './Chip.jsx'
import MensagemErro from './MensagemErro.jsx'
import OpcaoDeEscolha from './OpcaoDeEscolha.jsx'
import {
  categoriasDaDespesa,
  diaDaData,
  errosDaDespesa,
  formasDaDespesa,
  formularioDaDespesa,
  formularioVazio,
  limiteDaDescricao,
  textoDaRepeticao,
} from '../utils/despesas.js'

const ordemDosCampos = ['descricao', 'valor', 'data', 'forma', 'categoria']

function GrupoDeChips({ id, titulo, opcoes, escolhido, aoEscolher, erro }) {
  return (
    <fieldset className="flex flex-col gap-2" aria-describedby={erro ? id + '-erro' : undefined}>
      <legend id={id} tabIndex={-1} className="mb-1 font-medium">
        {titulo}
      </legend>
      <div className="flex flex-wrap gap-2">
        {opcoes.map((opcao) => (
          <Chip key={opcao.valor} selecionado={escolhido === opcao.valor} aoClicar={() => aoEscolher(opcao.valor)}>
            {opcao.rotulo}
          </Chip>
        ))}
      </div>
      {erro && <MensagemErro id={id + '-erro'} texto={erro} />}
    </fieldset>
  )
}

function FormularioDeDespesa({ despesa, hoje, aoSalvar, aoApagar }) {
  const [formulario, setFormulario] = useState(() => (despesa ? formularioDaDespesa(despesa) : formularioVazio(hoje)))
  const [tentouSalvar, setTentouSalvar] = useState(false)
  const [salvando, setSalvando] = useState(false)
  const [confirmandoApagar, setConfirmandoApagar] = useState(false)
  const [apagando, setApagando] = useState(false)
  const [erroDoBanco, setErroDoBanco] = useState('')

  const validacao = errosDaDespesa(formulario, hoje)
  const erros = tentouSalvar ? validacao.erros : {}
  const dataBoa = /^\d{4}-\d{2}-\d{2}$/.test(formulario.data || '')

  function mudar(campo, valor) {
    setFormulario((atual) => ({ ...atual, [campo]: valor }))
    setErroDoBanco('')
  }

  async function salvar() {
    setTentouSalvar(true)
    if (validacao.temErro) {
      const primeiro = ordemDosCampos.find((campo) => validacao.erros[campo])
      const elemento = document.getElementById('despesa-' + primeiro)
      if (elemento) elemento.focus()
      return
    }
    setSalvando(true)
    const mensagem = await aoSalvar(formulario)
    setSalvando(false)
    if (mensagem) setErroDoBanco(mensagem)
  }

  async function apagar() {
    setApagando(true)
    const mensagem = await aoApagar()
    setApagando(false)
    if (mensagem) {
      setConfirmandoApagar(false)
      setErroDoBanco(mensagem)
    }
  }

  return (
    <div className="flex flex-col gap-4">
      {despesa && despesa.despesaFixaId && (
        <p className="flex items-start gap-2 text-texto-suave">
          <Repeat className="mt-0.5 size-5 shrink-0" aria-hidden="true" />
          Esta despesa foi lançada por uma que se repete. Mudar aqui não muda os próximos meses.
        </p>
      )}
      <CampoTexto
        id="despesa-descricao"
        rotulo="Descrição"
        valor={formulario.descricao}
        aoMudar={(valor) => mudar('descricao', valor)}
        erro={erros.descricao}
        placeholder="Ex.: Shampoo, conta de luz"
        limite={limiteDaDescricao}
        autoCompletar="off"
      />
      <CampoTexto
        id="despesa-valor"
        rotulo="Valor (R$)"
        valor={formulario.valor}
        aoMudar={(valor) => mudar('valor', valor)}
        erro={erros.valor}
        placeholder="Ex.: 120,50"
        modoDeEntrada="decimal"
        autoCompletar="off"
        limite={12}
      />
      <CampoTexto
        id="despesa-data"
        rotulo="Data"
        tipo="date"
        valor={formulario.data}
        aoMudar={(valor) => mudar('data', valor)}
        erro={erros.data}
      />
      <GrupoDeChips
        id="despesa-forma"
        titulo="Forma de pagamento"
        opcoes={formasDaDespesa}
        escolhido={formulario.forma}
        aoEscolher={(valor) => mudar('forma', valor)}
        erro={erros.forma}
      />
      <GrupoDeChips
        id="despesa-categoria"
        titulo="Categoria"
        opcoes={categoriasDaDespesa}
        escolhido={formulario.categoria}
        aoEscolher={(valor) => mudar('categoria', valor)}
        erro={erros.categoria}
      />
      {!despesa && (
        <OpcaoDeEscolha
          tipo="checkbox"
          nome="despesa-repetir"
          valor="sim"
          marcado={formulario.repetir}
          aoMarcar={(evento) => mudar('repetir', evento.target.checked)}
          titulo="Repetir todo mês"
          explicacao={
            dataBoa
              ? textoDaRepeticao(diaDaData(formulario.data)) + ', até você parar. Bom para aluguel e internet.'
              : 'Lança sozinha no mesmo dia de cada mês, até você parar.'
          }
        />
      )}

      {erroDoBanco && (
        <div role="alert">
          <MensagemErro texto={erroDoBanco} />
        </div>
      )}

      {confirmandoApagar ? (
        <div className="flex flex-col gap-2 rounded-2xl border-2 border-perigo p-3">
          <p className="font-semibold">Apagar esta despesa?</p>
          <p className="text-texto-suave">Ela sai da lista e das contas do Resumo. Não tem como desfazer.</p>
          <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoApagar(false)}>
            Voltar
          </Botao>
          <Botao variante="perigo" larguraTotal carregando={apagando} aoClicar={apagar}>
            <Trash2 className="size-5" aria-hidden="true" />
            Sim, apagar
          </Botao>
        </div>
      ) : (
        <div className="flex flex-col gap-2">
          <Botao larguraTotal carregando={salvando} aoClicar={salvar}>
            <Check className="size-5" aria-hidden="true" />
            {salvando ? 'Salvando...' : despesa ? 'Salvar mudanças' : 'Salvar despesa'}
          </Botao>
          {despesa && (
            <Botao variante="secundario" larguraTotal aoClicar={() => setConfirmandoApagar(true)}>
              <Trash2 className="size-5" aria-hidden="true" />
              Apagar despesa
            </Botao>
          )}
        </div>
      )}
    </div>
  )
}

export default FormularioDeDespesa
