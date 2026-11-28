import { useEffect, useState } from 'react'
import { CircleAlert, Info, QrCode, Save } from 'lucide-react'
import Aviso from '../../components/Aviso.jsx'
import BlocoDoPix from '../../components/BlocoDoPix.jsx'
import Botao from '../../components/Botao.jsx'
import CampoTexto from '../../components/CampoTexto.jsx'
import Card from '../../components/Card.jsx'
import Dialogo from '../../components/Dialogo.jsx'
import ErroAoCarregar from '../../components/ErroAoCarregar.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import OpcaoDeEscolha from '../../components/OpcaoDeEscolha.jsx'
import { buscarPixDoSalao, salvarPix } from '../../data/consultas.js'
import { codigoDoProblema, mensagemDoErro } from '../../data/supabase/erros.js'
import {
  avisoDaChave,
  exemploDaCobranca,
  limiteDaCidade,
  limiteDoNome,
  limparEspacos,
  normalizarChavePix,
  tiposDeChave,
} from '../../utils/pix.js'
import { papelLogado } from '../../utils/sessao.js'

const formasDeCobranca = [
  { valor: 'inteiro', titulo: 'Valor inteiro', explicacao: 'O cliente paga todo o atendimento pelo Pix.' },
  { valor: 'fixo', titulo: 'Sinal de valor fixo', explicacao: 'Por exemplo, R$ 20,00 em qualquer serviço.' },
  { valor: 'porcentagem', titulo: 'Sinal em porcentagem', explicacao: 'Por exemplo, 30% do valor do serviço.' },
]

const errosDoBanco = {
  chave_pix_invalida: 'chave',
  nome_pix_invalido: 'nome',
  cidade_pix_invalida: 'cidade',
  sinal_invalido: 'sinal',
}

function numeroDoSinal(texto) {
  const limpo = String(texto ?? '').trim().replace(',', '.')
  if (!/^[0-9]+(\.[0-9]{1,2})?$/.test(limpo)) return null
  return Number(limpo)
}

function textoDoSinal(sinal) {
  return sinal === null ? '' : String(sinal).replace('.', ',')
}

function errosDoPix(dados) {
  const erros = {}
  const tipo = tiposDeChave.find((item) => item.valor === dados.tipo)
  if ((dados.ativo || dados.chave.trim()) && !normalizarChavePix(dados.tipo, dados.chave)) {
    erros.chave = 'Confira a chave. Exemplo: ' + tipo.exemplo
  }
  const nome = limparEspacos(dados.nome)
  if ((dados.ativo && !nome) || (nome && (nome.length < 2 || nome.length > limiteDoNome))) {
    erros.nome = 'Escreva o nome de quem recebe, de 2 a ' + limiteDoNome + ' letras.'
  }
  const cidade = limparEspacos(dados.cidade)
  if ((dados.ativo && !cidade) || (cidade && (cidade.length < 2 || cidade.length > limiteDaCidade))) {
    erros.cidade = 'Escreva a cidade, de 2 a ' + limiteDaCidade + ' letras.'
  }
  const sinal = numeroDoSinal(dados.sinal)
  if (dados.cobranca === 'fixo' && (sinal === null || sinal < 1 || sinal > 100000)) {
    erros.sinal = 'Escreva um valor a partir de R$ 1,00.'
  }
  if (dados.cobranca === 'porcentagem' && (sinal === null || !Number.isInteger(sinal) || sinal < 1 || sinal > 100)) {
    erros.sinal = 'Escreva um número inteiro de 1 a 100.'
  }
  return erros
}

function AvisoDaChave({ tipo }) {
  const texto = avisoDaChave[tipo]
  if (!texto) return null
  const ehCpf = tipo === 'cpf'
  const Icone = ehCpf ? CircleAlert : Info
  return (
    <p
      role={ehCpf ? 'alert' : undefined}
      className={`flex items-start gap-2 rounded-2xl border-2 bg-superficie p-3 ${ehCpf ? 'border-perigo' : 'border-borda'}`}
    >
      <Icone className={`mt-0.5 size-5 shrink-0 ${ehCpf ? 'text-perigo' : 'text-principal'}`} aria-hidden="true" />
      <span className={ehCpf ? 'font-semibold' : ''}>{texto}</span>
    </p>
  )
}

function PagamentoPix() {
  const ehDono = papelLogado() === 'dono'
  const [dados, setDados] = useState(null)
  const [erroAoCarregar, setErroAoCarregar] = useState(null)
  const [tentativa, setTentativa] = useState(0)
  const [tentouSalvar, setTentouSalvar] = useState(false)
  const [errosDoServidor, setErrosDoServidor] = useState({})
  const [salvando, setSalvando] = useState(false)
  const [aviso, setAviso] = useState(null)
  const [testando, setTestando] = useState(false)

  useEffect(() => {
    if (!ehDono) return
    let ativo = true
    buscarPixDoSalao()
      .then((pix) => {
        if (ativo) setDados({ ...pix, sinal: textoDoSinal(pix.sinal) })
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
        <p>Só o dono altera o pagamento pelo Pix.</p>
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
        <Esqueleto classes="h-24 w-full" />
        <Esqueleto classes="h-64 w-full" />
      </>
    )
  }

  const erros = tentouSalvar ? { ...errosDoPix(dados), ...errosDoServidor } : errosDoServidor
  const tipo = tiposDeChave.find((item) => item.valor === dados.tipo)
  const sinal = numeroDoSinal(dados.sinal)
  const exemplo = dados.cobranca === 'inteiro' || sinal !== null ? exemploDaCobranca(dados.cobranca, sinal) : ''

  function mudar(campo, valor) {
    setDados({ ...dados, [campo]: valor })
    if (errosDoServidor[campo]) setErrosDoServidor({ ...errosDoServidor, [campo]: undefined })
  }

  async function salvar() {
    setTentouSalvar(true)
    if (Object.keys(errosDoPix(dados)).length > 0) {
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Confira os campos marcados.' })
      return
    }
    setSalvando(true)
    const resultado = await salvarPix({
      ativo: dados.ativo,
      tipo: dados.tipo,
      chave: dados.chave,
      nome: limparEspacos(dados.nome),
      cidade: limparEspacos(dados.cidade),
      cobranca: dados.cobranca,
      sinal,
    })
    setSalvando(false)
    if (resultado.erro) {
      const campo = errosDoBanco[resultado.erro]
      if (campo) setErrosDoServidor({ [campo]: 'O sistema recusou este campo. Confira e tente de novo.' })
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: campo ? 'Confira os campos marcados.' : mensagemDoErro(resultado.erro) })
      return
    }
    setDados({ ...dados, chave: normalizarChavePix(dados.tipo, dados.chave) || '', nome: limparEspacos(dados.nome), cidade: limparEspacos(dados.cidade) })
    setAviso({
      id: Date.now(),
      tipo: 'sucesso',
      mensagem: dados.ativo ? 'Pix salvo. Os clientes já podem escolher pagar pelo Pix.' : 'Salvo. O Pix está desligado.',
    })
  }

  function abrirTeste() {
    const problemas = errosDoPix({ ...dados, ativo: true })
    if (problemas.chave || problemas.nome || problemas.cidade) {
      setTentouSalvar(true)
      setAviso({ id: Date.now(), tipo: 'erro', mensagem: 'Preencha a chave, o nome e a cidade para ver o QR Code de teste.' })
      return
    }
    setTestando(true)
  }

  return (
    <>
      <Card>
        <OpcaoDeEscolha
          tipo="checkbox"
          nome="pix-ativo"
          valor="sim"
          marcado={dados.ativo}
          aoMarcar={() => mudar('ativo', !dados.ativo)}
          titulo="Aceitar Pix pelo app"
          explicacao="Pagar no salão continua sempre disponível."
        />
      </Card>

      <section className="flex flex-col gap-3">
        <fieldset className="flex flex-col">
          <legend className="mb-1 text-xl font-semibold">Tipo de chave</legend>
          {tiposDeChave.map((item) => (
            <OpcaoDeEscolha
              key={item.valor}
              nome="tipo-de-chave"
              valor={item.valor}
              marcado={dados.tipo === item.valor}
              aoMarcar={() => mudar('tipo', item.valor)}
              titulo={item.titulo}
              explicacao={item.detalhe}
            />
          ))}
        </fieldset>
        <AvisoDaChave tipo={dados.tipo} />
        <CampoTexto
          rotulo="Chave Pix"
          valor={dados.chave}
          aoMudar={(valor) => mudar('chave', valor)}
          placeholder={tipo.exemplo}
          modoDeEntrada={tipo.modoDeEntrada}
          autoCompletar="off"
          limite={77}
          erro={erros.chave}
        />
        <CampoTexto
          rotulo="Nome de quem recebe"
          valor={dados.nome}
          aoMudar={(valor) => mudar('nome', valor)}
          ajuda={'Aparece para o cliente no app do banco. Até ' + limiteDoNome + ' letras.'}
          limite={limiteDoNome}
          erro={erros.nome}
        />
        <CampoTexto
          rotulo="Cidade"
          valor={dados.cidade}
          aoMudar={(valor) => mudar('cidade', valor)}
          ajuda={'Até ' + limiteDaCidade + ' letras.'}
          limite={limiteDaCidade}
          erro={erros.cidade}
        />
      </section>

      <section className="flex flex-col gap-3">
        <fieldset className="flex flex-col">
          <legend className="mb-1 text-xl font-semibold">Quanto o cliente paga pelo Pix</legend>
          {formasDeCobranca.map((forma) => (
            <OpcaoDeEscolha
              key={forma.valor}
              nome="cobranca"
              valor={forma.valor}
              marcado={dados.cobranca === forma.valor}
              aoMarcar={() => setDados({ ...dados, cobranca: forma.valor, sinal: forma.valor === dados.cobranca ? dados.sinal : '' })}
              titulo={forma.titulo}
              explicacao={forma.explicacao}
            />
          ))}
        </fieldset>
        {dados.cobranca === 'fixo' && (
          <CampoTexto
            rotulo="Valor do sinal (R$)"
            valor={dados.sinal}
            aoMudar={(valor) => mudar('sinal', valor)}
            placeholder="20,00"
            modoDeEntrada="decimal"
            limite={9}
            erro={erros.sinal}
          />
        )}
        {dados.cobranca === 'porcentagem' && (
          <CampoTexto
            rotulo="Porcentagem do sinal (%)"
            valor={dados.sinal}
            aoMudar={(valor) => mudar('sinal', valor)}
            placeholder="30"
            modoDeEntrada="numeric"
            limite={3}
            erro={erros.sinal}
          />
        )}
        {exemplo && <p className="text-texto-suave">{exemplo}</p>}
        <p className="text-texto-suave">
          Serviço "sob consulta" só aceita Pix com sinal de valor fixo. O salão confere cada Pix no app do banco e marca como pago na
          Agenda.
        </p>
      </section>

      <section className="flex flex-col gap-3">
        <Botao larguraTotal grande aoClicar={salvar} carregando={salvando}>
          {!salvando && <Save className="size-5" aria-hidden="true" />}
          Salvar
        </Botao>
        <Botao variante="secundario" larguraTotal aoClicar={abrirTeste}>
          <QrCode className="size-5" aria-hidden="true" />
          Ver QR Code de teste
        </Botao>
      </section>

      <Dialogo aberto={testando} titulo="Pix de teste" aoFechar={() => setTestando(false)}>
        {testando && (
          <>
            <p>Leia com o app do banco e confira a chave, o nome e o valor. Depois, cancele: não precisa pagar.</p>
            <BlocoDoPix
              titulo={null}
              pix={{
                chave: normalizarChavePix(dados.tipo, dados.chave),
                nome: limparEspacos(dados.nome),
                cidade: limparEspacos(dados.cidade),
              }}
              valor={1}
              txid="MARCAAITESTE"
              rodape={null}
            />
            <Botao variante="secundario" larguraTotal aoClicar={() => setTestando(false)}>
              Fechar
            </Botao>
          </>
        )}
      </Dialogo>

      <Aviso aviso={aviso} definirAviso={setAviso} />
    </>
  )
}

export default PagamentoPix
