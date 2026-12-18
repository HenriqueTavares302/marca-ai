import { useId, useState } from 'react'
import { Compass, Copy, Download, Ellipsis, EllipsisVertical, Info, Menu, Share, SquarePlus, TriangleAlert } from 'lucide-react'
import Botao from './Botao.jsx'
import PainelInferior from './PainelInferior.jsx'
import { useInstalacao } from '../hooks/useInstalacao.js'
import { appAtual } from '../utils/appDoSalao.js'
import { appDoNavegador, copiarLink, linkParaCopiar, pedirInstalacao } from '../utils/instalar.js'
import { nomeDaMarca } from '../utils/marca.js'

function passosDoAndroid(nome) {
  return [
    { icone: EllipsisVertical, texto: 'No navegador, toque nos três pontinhos, no canto de cima.' },
    { icone: Download, texto: 'Toque em Instalar app ou em Adicionar à tela inicial.' },
    { icone: null, texto: 'Confirme. O ícone ' + nome + ' aparece na tela inicial.' },
  ]
}

const botoesDoSafari = [
  { icone: Share, texto: 'o quadrado com a seta para cima' },
  { icone: Ellipsis, texto: 'os três pontinhos' },
  { icone: Menu, texto: 'os três risquinhos' },
]

function Icone({ icone: Desenho }) {
  return (
    <span className="inline-flex size-8 shrink-0 items-center justify-center rounded-lg border border-borda bg-fundo">
      <Desenho className="size-5 text-principal" aria-hidden="true" />
    </span>
  )
}

function Numero({ children }) {
  return (
    <span className="flex size-8 shrink-0 items-center justify-center rounded-full bg-principal font-semibold text-sobre-principal">
      {children}
    </span>
  )
}

function Passos({ lista }) {
  return (
    <ol className="flex flex-col gap-3">
      {lista.map((passo, indice) => (
        <li key={indice} className="flex items-start gap-3">
          <Numero>{indice + 1}</Numero>
          <div className="flex min-w-0 flex-1 flex-col gap-2 pt-0.5">
            <span>
              {passo.texto}
              {passo.icone && <passo.icone className="ml-1 inline size-5 align-text-bottom text-principal" aria-hidden="true" />}
            </span>
            {passo.extra}
          </div>
        </li>
      ))}
    </ol>
  )
}

function passosDoIphone(nome) {
  return [
    {
      texto: 'Toque no botão do Safari, na barra de endereço ou na barra de baixo. Conforme o iPhone, ele é:',
      extra: (
        <ul className="flex flex-col gap-2">
          {botoesDoSafari.map((botao) => (
            <li key={botao.texto} className="flex items-center gap-2">
              <Icone icone={botao.icone} />
              <span>{botao.texto}</span>
            </li>
          ))}
        </ul>
      ),
    },
    { texto: 'Se abrir um menu, toque em Compartilhar.', icone: Share },
    {
      texto: 'Arraste a lista para cima até o fim e toque em Adicionar à Tela de Início.',
      icone: SquarePlus,
      extra: <span className="text-texto-suave">Fica abaixo de Adicionar à Lista de Leitura e Adicionar Favorito.</span>,
    },
    { texto: 'Toque em Adicionar. O ícone ' + nome + ' aparece na tela de início.' },
  ]
}

const passosParaAbrirNoSafari = [
  { texto: 'Abra o Safari (a bússola azul).', icone: Compass },
  { texto: 'Toque na barra de endereço.' },
  { texto: 'Toque em Colar e Ir.' },
]

function Observacao({ children }) {
  return (
    <p className="flex items-start gap-2 rounded-xl bg-fundo p-3">
      <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
      <span>{children}</span>
    </p>
  )
}

function CopiarLink({ variante = 'principal', aoCopiar }) {
  const [resultado, setResultado] = useState('')
  const link = linkParaCopiar()

  async function copiar() {
    const novo = await copiarLink(link)
    setResultado(novo)
    if (aoCopiar) aoCopiar()
  }

  return (
    <div className="flex flex-col gap-2">
      <Botao variante={variante} larguraTotal aoClicar={copiar}>
        <Copy className="size-5" aria-hidden="true" />
        Copiar link
      </Botao>
      <p role="status" className={resultado ? '' : 'sr-only'}>
        {resultado === 'copiado' && 'Link copiado.'}
        {resultado === 'falhou' && (
          <>
            Não deu para copiar. Toque e segure no link para copiar:{' '}
            <span className="font-semibold break-all select-all">{link}</span>
          </>
        )}
      </p>
    </div>
  )
}

function DentroDeApp({ app }) {
  const idDoTitulo = useId()

  return (
    <section className="flex flex-col gap-3 rounded-2xl border-2 border-principal p-4" aria-labelledby={idDoTitulo}>
      <h3 id={idDoTitulo} className="flex items-start gap-2 font-sans text-lg font-semibold">
        <TriangleAlert className="mt-1 size-5 shrink-0 text-principal" aria-hidden="true" />
        Abra no Safari primeiro
      </h3>
      <p>Você abriu o link dentro do {app}. Aqui dentro não dá para instalar.</p>
      <CopiarLink />
      <Passos lista={passosParaAbrirNoSafari} />
    </section>
  )
}

function AvisoDoWhatsapp() {
  const [aberto, setAberto] = useState(false)

  return (
    <div className="flex flex-col gap-3 rounded-xl bg-fundo p-3">
      <p className="flex items-start gap-2">
        <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
        <span>Abriu pelo WhatsApp ou pelo Instagram? Lá dentro a opção não existe.</span>
      </p>
      <CopiarLink variante="secundario" aoCopiar={() => setAberto(true)} />
      {aberto && (
        <>
          <Passos lista={passosParaAbrirNoSafari} />
          <p className="font-semibold">Depois, no Safari, siga os passos abaixo.</p>
        </>
      )}
    </div>
  )
}

function PainelParaInstalar({ aberto, aoFechar, area = 'cliente' }) {
  const situacao = useInstalacao()
  const [instalando, setInstalando] = useState(false)
  const navegador = situacao === 'iphone' ? appDoNavegador() : null

  async function instalar() {
    setInstalando(true)
    const resultado = await pedirInstalacao()
    setInstalando(false)
    if (resultado === 'aceito') aoFechar()
  }

  const app = appAtual()
  const nome = app.nomeCurto || 'do salão'
  const doSalao = app.tipo === 'salao'

  const observacaoDoIphone =
    area === 'salao'
      ? 'No app instalado, você entra de novo com seu e-mail e senha.'
      : 'Os horários marcados pelo Safari continuam no Safari. Marque os próximos pelo app.'

  return (
    <PainelInferior aberto={aberto} titulo="Instalar o app" aoFechar={aoFechar}>
      {situacao === 'instalado' && <p>Você já está no app instalado.</p>}

      {situacao === 'botao' && (
        <>
          <p>O ícone {nome} fica na tela inicial e o app abre direto, sem a barra do navegador.</p>
          <Botao larguraTotal grande carregando={instalando} aoClicar={instalar}>
            <Download className="size-6" aria-hidden="true" />
            Instalar o app
          </Botao>
        </>
      )}

      {situacao === 'iphone' && (
        <>
          {navegador ? <DentroDeApp app={navegador} /> : <AvisoDoWhatsapp />}
          {navegador && <p className="font-semibold">Depois, no Safari:</p>}
          <Passos lista={passosDoIphone(nome)} />
          <Observacao>No iPhone mais novo, deixe ligada a opção de abrir como app antes de tocar em Adicionar.</Observacao>
          <Observacao>
            Não achou Adicionar à Tela de Início? No fim da lista, toque em Editar Ações… e inclua a opção.
          </Observacao>
          <Observacao>{observacaoDoIphone}</Observacao>
        </>
      )}

      {situacao === 'android' && (
        <>
          <Passos lista={passosDoAndroid(nome)} />
          <p className="text-texto-suave">Se a opção não aparecer, abra este site no Chrome.</p>
        </>
      )}

      {situacao === 'computador' && (
        <p>
          Abra este site no celular e toque em Instalar o app. No computador, use o ícone de instalar na barra de endereço
          do navegador, quando ele aparecer.
        </p>
      )}

      {doSalao && situacao !== 'instalado' && situacao !== 'computador' && (
        <Observacao>Já tem o app de outro salão? Pode instalar este também: os dois ficam na tela.</Observacao>
      )}

      {area === 'salao' && situacao !== 'instalado' && situacao !== 'computador' && (
        <Observacao>
          Ligou os avisos no app antigo do {nomeDaMarca}? Desligue lá antes de ligar neste, para não receber cada aviso duas vezes.
        </Observacao>
      )}

      <Botao variante="secundario" larguraTotal aoClicar={aoFechar}>
        Fechar
      </Botao>
    </PainelInferior>
  )
}

export default PainelParaInstalar
