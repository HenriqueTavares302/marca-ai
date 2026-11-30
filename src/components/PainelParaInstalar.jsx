import { useState } from 'react'
import { Download, EllipsisVertical, Info, Share, SquarePlus } from 'lucide-react'
import Botao from './Botao.jsx'
import PainelInferior from './PainelInferior.jsx'
import { useInstalacao } from '../hooks/useInstalacao.js'
import { pedirInstalacao } from '../utils/instalar.js'

const passosDoIphone = [
  { icone: Share, texto: 'Na barra do Safari, toque em Compartilhar (o quadrado com a seta para cima).' },
  { icone: SquarePlus, texto: 'Role a lista e toque em Adicionar à Tela de Início.' },
  { icone: null, texto: 'Toque em Adicionar. O ícone do Marca Aí aparece na tela de início.' },
]

const passosDoAndroid = [
  { icone: EllipsisVertical, texto: 'No navegador, toque nos três pontinhos, no canto de cima.' },
  { icone: Download, texto: 'Toque em Instalar app ou em Adicionar à tela inicial.' },
  { icone: null, texto: 'Confirme. O ícone do Marca Aí aparece na tela inicial.' },
]

function Passos({ lista }) {
  return (
    <ol className="flex flex-col gap-3">
      {lista.map((passo, indice) => (
        <li key={passo.texto} className="flex items-start gap-3">
          <span className="flex size-8 shrink-0 items-center justify-center rounded-full bg-principal font-semibold text-sobre-principal">
            {indice + 1}
          </span>
          <span className="flex-1 pt-0.5">
            {passo.texto}
            {passo.icone && <passo.icone className="ml-1 inline size-5 align-text-bottom text-principal" aria-hidden="true" />}
          </span>
        </li>
      ))}
    </ol>
  )
}

function Observacao({ children }) {
  return (
    <p className="flex items-start gap-2 rounded-xl bg-fundo p-3">
      <Info className="mt-0.5 size-5 shrink-0 text-principal" aria-hidden="true" />
      <span>{children}</span>
    </p>
  )
}

function PainelParaInstalar({ aberto, aoFechar, area = 'cliente' }) {
  const situacao = useInstalacao()
  const [instalando, setInstalando] = useState(false)

  async function instalar() {
    setInstalando(true)
    const resultado = await pedirInstalacao()
    setInstalando(false)
    if (resultado === 'aceito') aoFechar()
  }

  const observacaoDoIphone =
    area === 'salao'
      ? 'No app instalado, você entra de novo com seu e-mail e senha.'
      : 'Os horários marcados pelo Safari continuam no Safari. Marque os próximos pelo app.'

  return (
    <PainelInferior aberto={aberto} titulo="Instalar o app" aoFechar={aoFechar}>
      {situacao === 'instalado' && <p>O Marca Aí já está instalado neste aparelho.</p>}

      {situacao === 'botao' && (
        <>
          <p>O ícone do Marca Aí fica na tela inicial e o app abre direto, sem a barra do navegador.</p>
          <Botao larguraTotal grande carregando={instalando} aoClicar={instalar}>
            <Download className="size-6" aria-hidden="true" />
            Instalar o app
          </Botao>
        </>
      )}

      {situacao === 'iphone' && (
        <>
          <Passos lista={passosDoIphone} />
          <Observacao>{observacaoDoIphone}</Observacao>
          <p className="text-texto-suave">Se a opção não aparecer, abra este site no Safari.</p>
        </>
      )}

      {situacao === 'android' && (
        <>
          <Passos lista={passosDoAndroid} />
          <p className="text-texto-suave">Se a opção não aparecer, abra este site no Chrome.</p>
        </>
      )}

      {situacao === 'computador' && (
        <p>
          Abra este site no celular e toque em Instalar o app. No computador, use o ícone de instalar na barra de endereço
          do navegador, quando ele aparecer.
        </p>
      )}

      <Botao variante="secundario" larguraTotal aoClicar={aoFechar}>
        Fechar
      </Botao>
    </PainelInferior>
  )
}

export default PainelParaInstalar
