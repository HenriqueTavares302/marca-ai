import { useEffect, useRef, useState } from 'react'
import {
  carregarVerificacao,
  chaveDoSiteDaVerificacao,
  esperaPorTentativa,
  tamanhoDaCaixinha,
  temaDaCaixinha,
  tempoAteAvisarQueEstaConferindo,
  tokenAindaVale,
  verificacaoConfigurada,
} from '../utils/verificacaoHumana.js'

export function useVerificacaoHumana(acao) {
  const [elemento, setElemento] = useState(null)
  const [estado, setEstado] = useState(verificacaoConfigurada() ? 'carregando' : 'sem_configuracao')
  const [versao, setVersao] = useState(0)
  const [conferindo, setConferindo] = useState(false)
  const widget = useRef(null)
  const token = useRef(null)
  const horaDoToken = useRef(null)
  const situacao = useRef(estado)
  const esperando = useRef([])

  function mudarEstado(novo) {
    situacao.current = novo
    setEstado(novo)
  }

  function entregar(valor) {
    token.current = valor
    horaDoToken.current = valor ? Date.now() : null
    const lista = esperando.current
    esperando.current = []
    lista.forEach((avisar) => avisar(valor))
  }

  useEffect(() => {
    if (!verificacaoConfigurada() || !elemento) return
    let ativo = true
    carregarVerificacao()
      .then((turnstile) => {
        if (!ativo) return
        widget.current = turnstile.render(elemento, {
          sitekey: chaveDoSiteDaVerificacao(),
          action: acao,
          language: 'pt-br',
          appearance: 'interaction-only',
          theme: temaDaCaixinha(),
          size: tamanhoDaCaixinha(elemento.clientWidth),
          'refresh-expired': 'auto',
          callback: (valor) => {
            mudarEstado('pronto')
            entregar(valor)
          },
          'expired-callback': () => {
            token.current = null
            horaDoToken.current = null
          },
          'error-callback': () => {
            mudarEstado('erro')
            entregar(null)
            return true
          },
          'timeout-callback': () => {
            mudarEstado('erro')
            entregar(null)
          },
          'before-interactive-callback': () => {
            mudarEstado('interacao')
            entregar(null)
          },
          'after-interactive-callback': () => mudarEstado('carregando'),
        })
      })
      .catch(() => {
        if (!ativo) return
        mudarEstado('erro')
        entregar(null)
      })
    return () => {
      ativo = false
      tirarWidget()
    }
  }, [acao, versao, elemento])

  useEffect(() => {
    if (!verificacaoConfigurada()) return
    function aoVoltarParaAPagina() {
      if (document.visibilityState !== 'visible') return
      if (situacao.current === 'erro' || (token.current && !tokenAindaVale(horaDoToken.current))) renovar()
    }
    document.addEventListener('visibilitychange', aoVoltarParaAPagina)
    return () => document.removeEventListener('visibilitychange', aoVoltarParaAPagina)
  })

  function tirarWidget() {
    if (widget.current !== null && window.turnstile) {
      try {
        window.turnstile.remove(widget.current)
      } catch {
        widget.current = null
      }
    }
    widget.current = null
  }

  function esperarToken(limite) {
    return new Promise((resolver) => {
      const relogio = setTimeout(() => {
        esperando.current = esperando.current.filter((avisar) => avisar !== responder)
        resolver(null)
      }, limite)
      function responder(valor) {
        clearTimeout(relogio)
        resolver(valor)
      }
      esperando.current.push(responder)
    })
  }

  async function obterToken(limite = esperaPorTentativa) {
    if (!verificacaoConfigurada()) return null
    if (token.current && tokenAindaVale(horaDoToken.current)) return token.current
    if (situacao.current === 'interacao') return null
    if (token.current) renovar()
    else if (situacao.current === 'erro') recriar()
    const aviso = setTimeout(() => setConferindo(true), tempoAteAvisarQueEstaConferindo)
    try {
      const primeiro = await esperarToken(limite)
      if (primeiro || situacao.current === 'interacao') return primeiro
      recriar()
      const segundo = await esperarToken(limite)
      return segundo
    } finally {
      clearTimeout(aviso)
      setConferindo(false)
    }
  }

  function precisaDeToque() {
    return situacao.current === 'interacao'
  }

  function renovar() {
    token.current = null
    horaDoToken.current = null
    mudarEstado('carregando')
    if (widget.current !== null && window.turnstile) {
      window.turnstile.reset(widget.current)
      return
    }
    setVersao((atual) => atual + 1)
  }

  function recriar() {
    token.current = null
    horaDoToken.current = null
    mudarEstado('carregando')
    tirarWidget()
    setVersao((atual) => atual + 1)
  }

  return { caixa: setElemento, estado, conferindo, obterToken, precisaDeToque, renovar }
}
