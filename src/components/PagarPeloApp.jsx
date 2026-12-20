import { Suspense, lazy, useEffect, useRef, useState } from 'react'
import { Check, Copy, FileText, QrCode, RotateCw } from 'lucide-react'
import Botao from './Botao.jsx'
import CampoTexto from './CampoTexto.jsx'
import Esqueleto from './Esqueleto.jsx'
import MensagemErro from './MensagemErro.jsx'
import { buscarMinhaCobranca, salvarDadosDeCobranca } from '../data/consultas.js'
import { avisarMudancaNoPainel } from '../data/supabase/assinatura.js'
import { mensagemDoErro } from '../data/supabase/erros.js'
import {
  errosDosDadosDeCobranca,
  limparDocumento,
  limparNome,
  mensagemDaCobranca,
  tamanhoMaximoDoNome,
  textoDoDocumento,
  textosDaCobranca,
} from '../utils/cobranca.js'

const DesenhoDoQrCode = lazy(() => import('./QrCode.jsx'))

const esperaEntreConsultas = 4000
const consultasEnquantoGera = 8

function BotaoDeCopiar({ texto, rotulo, rotuloCopiado, rotuloDoCampo, variante = 'principal' }) {
  const [copiado, setCopiado] = useState(false)
  const [mostrar, setMostrar] = useState(false)

  useEffect(() => {
    if (!copiado) return
    const temporizador = setTimeout(() => setCopiado(false), 5000)
    return () => clearTimeout(temporizador)
  }, [copiado])

  async function copiar() {
    try {
      await navigator.clipboard.writeText(texto)
      setCopiado(true)
    } catch {
      setMostrar(true)
    }
  }

  return (
    <div className="flex flex-col gap-2">
      <Botao variante={variante} larguraTotal grande={variante === 'principal'} aoClicar={copiar}>
        {copiado ? <Check className="size-5" aria-hidden="true" /> : <Copy className="size-5" aria-hidden="true" />}
        {copiado ? rotuloCopiado : rotulo}
      </Botao>
      <p className="sr-only" role="status">
        {copiado ? rotuloCopiado : ''}
      </p>
      {mostrar && (
        <label className="flex flex-col gap-1">
          <span className="font-medium">{rotuloDoCampo}</span>
          <textarea
            readOnly
            rows={3}
            value={texto}
            onFocus={(evento) => evento.target.select()}
            className="w-full rounded-xl border-2 border-texto-suave bg-superficie p-3 font-mono text-base break-all text-texto"
          />
        </label>
      )}
    </div>
  )
}

function FormularioDeCobranca({ inicial, aoSalvar, aoCancelar }) {
  const [documento, setDocumento] = useState('')
  const [nome, setNome] = useState(inicial || '')
  const [erros, setErros] = useState({})
  const [erro, setErro] = useState('')
  const [enviando, setEnviando] = useState(false)

  async function enviar(evento) {
    evento.preventDefault()
    if (enviando) return
    const encontrados = errosDosDadosDeCobranca({ documento, nome })
    setErros(encontrados)
    setErro('')
    if (Object.keys(encontrados).length > 0) return
    setEnviando(true)
    const resultado = await salvarDadosDeCobranca(limparDocumento(documento), limparNome(nome))
    setEnviando(false)
    if (resultado.erro) {
      setErro(mensagemDaCobranca(resultado.erro, mensagemDoErro(resultado.erro)))
      return
    }
    aoSalvar(resultado.dados)
  }

  return (
    <form onSubmit={enviar} noValidate className="flex flex-col gap-4">
      <CampoTexto
        rotulo="CPF ou CNPJ de quem paga"
        valor={documento}
        aoMudar={setDocumento}
        erro={erros.documento}
        autoCompletar="off"
        limite={20}
        ajuda="Pode digitar com ou sem pontos. O CNPJ pode ter letras."
      />
      <CampoTexto
        rotulo="Nome de quem paga"
        valor={nome}
        aoMudar={setNome}
        erro={erros.nome}
        autoCompletar="name"
        limite={tamanhoMaximoDoNome}
        ajuda="Nome completo ou razão social, como no documento."
      />
      <p className="text-texto-suave">
        Usamos esses dados só para gerar a cobrança no Asaas, a empresa que recebe os pagamentos.{' '}
        <a href="/privacidade" target="_blank" rel="noopener noreferrer" className="underline underline-offset-4">
          Política de privacidade
          <span className="sr-only"> (abre em outra janela)</span>
        </a>
      </p>
      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}
      <div className="flex flex-col gap-2">
        <Botao tipo="submit" larguraTotal carregando={enviando}>
          Salvar e gerar a cobrança
        </Botao>
        {aoCancelar && (
          <Botao variante="secundario" larguraTotal aoClicar={aoCancelar}>
            Voltar
          </Botao>
        )}
      </div>
    </form>
  )
}

function PagarPeloApp({ seDesligada = null, aoCarregar = null }) {
  const [dados, setDados] = useState(null)
  const [carregando, setCarregando] = useState(true)
  const [trocando, setTrocando] = useState(false)
  const [consultas, setConsultas] = useState(0)
  const [atualizando, setAtualizando] = useState(false)
  const [aviso, setAviso] = useState('')
  const avisarAoCarregar = useRef(aoCarregar)

  useEffect(() => {
    let ativo = true
    buscarMinhaCobranca().then((resposta) => {
      if (!ativo) return
      setDados(resposta)
      setCarregando(false)
      if (avisarAoCarregar.current) avisarAoCarregar.current(textosDaCobranca(resposta).etapa)
    })
    return () => {
      ativo = false
    }
  }, [])

  const textos = textosDaCobranca(dados)

  useEffect(() => {
    if (textos.etapa !== 'gerando' || consultas >= consultasEnquantoGera) return
    const temporizador = setTimeout(async () => {
      const resposta = await buscarMinhaCobranca()
      if (resposta) setDados(resposta)
      setConsultas((atual) => atual + 1)
    }, esperaEntreConsultas)
    return () => clearTimeout(temporizador)
  }, [textos.etapa, consultas])

  async function atualizar() {
    setAtualizando(true)
    setAviso('')
    const resposta = await buscarMinhaCobranca()
    setAtualizando(false)
    if (!resposta) {
      setAviso('Não conseguimos atualizar agora. Tente de novo em alguns minutos.')
      return
    }
    const antes = textos.etapa
    setDados(resposta)
    setConsultas(0)
    const depois = textosDaCobranca(resposta).etapa
    if (depois === 'paga') avisarMudancaNoPainel()
    else if (antes === 'aberta' && depois === 'aberta') setAviso('O pagamento ainda não chegou. O Pix costuma entrar em minutos; o boleto, em até 3 dias úteis.')
  }

  function aoSalvar(resposta) {
    setDados(resposta)
    setTrocando(false)
    setConsultas(0)
    setAviso('Dados de cobrança salvos.')
  }

  if (carregando) {
    return (
      <div role="status" aria-label="Carregando a cobrança">
        <Esqueleto classes="h-40 w-full" />
      </div>
    )
  }

  if (textos.etapa === 'desligada') return seDesligada

  const documento = textoDoDocumento(dados)

  return (
    <section aria-labelledby="titulo-pagar-pelo-app" className="flex flex-col gap-4 rounded-2xl border-2 border-destaque bg-superficie p-4">
      <h2 id="titulo-pagar-pelo-app" className="flex items-center gap-2 text-xl font-semibold">
        <QrCode className="size-6 shrink-0 text-principal" aria-hidden="true" />
        Pagar pelo app
      </h2>

      {(textos.etapa === 'sem_dados' || trocando) && (
        <>
          {trocando ? (
            <p>Trocar os dados cancela a cobrança aberta e gera outra com os dados novos.</p>
          ) : (
            <p>Para gerar o Pix e o boleto da mensalidade, informe o CPF ou o CNPJ de quem paga. Você só faz isso uma vez.</p>
          )}
          <FormularioDeCobranca
            inicial={trocando && dados.dados ? dados.dados.nome : ''}
            aoSalvar={aoSalvar}
            aoCancelar={trocando ? () => setTrocando(false) : null}
          />
        </>
      )}

      {!trocando && textos.etapa === 'aguardando' && (
        <p>A cobrança aparece aqui 7 dias antes do vencimento, com Pix e boleto.</p>
      )}

      {!trocando && textos.etapa === 'gerando' && (
        <p role="status">
          {consultas >= consultasEnquantoGera
            ? 'A cobrança está demorando mais que o normal. Toque em Atualizar daqui a pouco.'
            : 'Estamos gerando a cobrança. Isso leva alguns segundos.'}
        </p>
      )}

      {!trocando && textos.etapa === 'aberta' && (
        <div className="flex flex-col gap-4">
          <p>
            <span className="block text-3xl font-semibold">{textos.valor}</span>
            <span className="block text-texto-suave">{textos.vencimento}</span>
          </p>

          {textos.pix && (
            <div className="flex flex-col gap-3">
              <h3 className="text-lg font-semibold">Pix</h3>
              <BotaoDeCopiar
                texto={textos.pix}
                rotulo="Copiar código Pix"
                rotuloCopiado="Código copiado"
                rotuloDoCampo="Não deu para copiar sozinho. Toque no código e copie:"
              />
              <ol className="flex list-decimal flex-col gap-1 pl-6">
                <li>Abra o app do seu banco e entre em Pix.</li>
                <li>Escolha "Pix copia e cola" e cole o código.</li>
                <li>Confira o valor e confirme.</li>
              </ol>
              <div className="flex flex-col items-center gap-2">
                <p className="text-texto-suave">Ou leia o QR Code com outro aparelho:</p>
                <Suspense fallback={<Esqueleto classes="size-56" />}>
                  <DesenhoDoQrCode texto={textos.pix} rotulo="QR Code do Pix da mensalidade" />
                </Suspense>
              </div>
            </div>
          )}

          {(textos.boleto || textos.linha) && (
            <div className="flex flex-col gap-3">
              <h3 className="text-lg font-semibold">Boleto</h3>
              {textos.boleto && (
                <Botao variante="secundario" larguraTotal linkExterno={textos.boleto}>
                  <FileText className="size-5" aria-hidden="true" />
                  Abrir boleto
                </Botao>
              )}
              {textos.linha && (
                <BotaoDeCopiar
                  texto={textos.linha}
                  rotulo="Copiar linha digitável"
                  rotuloCopiado="Linha copiada"
                  rotuloDoCampo="Não deu para copiar sozinho. Toque na linha e copie:"
                  variante="secundario"
                />
              )}
            </div>
          )}

          <p className="text-texto-suave">O pagamento entra sozinho: o Pix em minutos e o boleto em até 3 dias úteis.</p>
        </div>
      )}

      {!trocando && textos.etapa === 'paga' && <p className="font-semibold">{textos.linha}</p>}

      {aviso && (
        <p role="status" className="rounded-xl bg-fundo p-3">
          {aviso}
        </p>
      )}

      {!trocando && (textos.etapa === 'gerando' || textos.etapa === 'aberta') && (
        <Botao variante="secundario" larguraTotal carregando={atualizando} aoClicar={atualizar}>
          {!atualizando && <RotateCw className="size-5" aria-hidden="true" />}
          {textos.etapa === 'aberta' ? 'Já paguei, atualizar' : 'Atualizar'}
        </Botao>
      )}

      {!trocando && documento && (
        <div className="flex flex-wrap items-center justify-between gap-2 border-t-2 border-borda pt-3">
          <p className="text-texto-suave">Dados de cobrança: {documento}</p>
          <button
            type="button"
            onClick={() => {
              setAviso('')
              setTrocando(true)
            }}
            className="min-h-12 px-2 font-semibold text-principal underline underline-offset-4"
          >
            Trocar
          </button>
        </div>
      )}
    </section>
  )
}

export default PagarPeloApp
