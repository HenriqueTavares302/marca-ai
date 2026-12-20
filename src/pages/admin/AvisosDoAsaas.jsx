import { useEffect, useState } from 'react'
import { BellRing, Check } from 'lucide-react'
import Botao from '../../components/Botao.jsx'
import Esqueleto from '../../components/Esqueleto.jsx'
import MensagemErro from '../../components/MensagemErro.jsx'
import { listarAvisosDoAsaas, resolverAvisoDoAsaas } from '../../data/supabase/admin.js'
import { errosDoAcesso, mensagemDoAdmin } from '../../utils/admin.js'
import { avisosAbertos, textoDoAviso, textoDoInterruptor } from '../../utils/asaasNoAdmin.js'
import { formatarDataDoBanco } from '../../utils/assinatura.js'
import { partesEmSaoPaulo } from '../../utils/fuso.js'

function quando(instante) {
  if (!instante) return ''
  const partes = partesEmSaoPaulo(instante)
  return formatarDataDoBanco(partes.data) + ' às ' + partes.hora
}

function AvisosDoAsaas({ ligada, ambiente, quantos, aoMudar }) {
  const [avisos, setAvisos] = useState(null)
  const [erro, setErro] = useState('')
  const [resolvendo, setResolvendo] = useState(null)

  useEffect(() => {
    if (quantos === 0) return
    let ativo = true
    listarAvisosDoAsaas().then((resultado) => {
      if (!ativo) return
      if (resultado.erro) {
        if (!errosDoAcesso.includes(resultado.erro)) setErro(mensagemDoAdmin(resultado.erro))
        return
      }
      setErro('')
      setAvisos(avisosAbertos(resultado.dados))
    })
    return () => {
      ativo = false
    }
  }, [quantos])

  async function resolver(aviso) {
    if (resolvendo) return
    setResolvendo(aviso.id)
    setErro('')
    const resultado = await resolverAvisoDoAsaas(aviso.id)
    setResolvendo(null)
    if (resultado.erro && !errosDoAcesso.includes(resultado.erro)) setErro(mensagemDoAdmin(resultado.erro))
    if (!resultado.erro || resultado.erro === 'ja_resolvido') {
      setAvisos((lista) => (lista || []).filter((item) => item.id !== aviso.id))
      aoMudar()
    }
  }

  const abertos = quantos > 0 ? avisos : []

  return (
    <section
      aria-labelledby="titulo-avisos-do-asaas"
      className={`flex flex-col gap-3 rounded-2xl border-2 bg-superficie p-4 ${quantos > 0 ? 'border-perigo' : 'border-borda'}`}
    >
      <h2 id="titulo-avisos-do-asaas" className="flex items-center gap-2 text-xl font-semibold">
        <BellRing className={`size-5 shrink-0 ${quantos > 0 ? 'text-perigo' : 'text-texto-suave'}`} aria-hidden="true" />
        {quantos > 0 ? 'Avisos do Asaas (' + quantos + ')' : 'Avisos do Asaas'}
      </h2>
      <p className="text-texto-suave">{textoDoInterruptor(ligada, ambiente)}</p>

      {erro && (
        <div role="alert">
          <MensagemErro texto={erro} />
        </div>
      )}

      {quantos === 0 && <p>Nenhum aviso aberto.</p>}

      {quantos > 0 && !abertos && !erro && (
        <div aria-busy="true">
          <span className="sr-only">Carregando os avisos...</span>
          <Esqueleto classes="h-20 w-full" />
        </div>
      )}

      {abertos && abertos.length > 0 && (
        <ul className="flex flex-col gap-3">
          {abertos.map((aviso) => (
            <li key={aviso.id} className="flex flex-col gap-2 rounded-xl border-2 border-borda p-3">
              <p className="font-semibold">{aviso.salao_slug ? 'Salão /' + aviso.salao_slug : 'Conta do Asaas'}</p>
              <p>{textoDoAviso(aviso)}</p>
              <p className="text-texto-suave">{quando(aviso.criado_em)}</p>
              <Botao variante="secundario" carregando={resolvendo === aviso.id} aoClicar={() => resolver(aviso)}>
                {resolvendo !== aviso.id && <Check className="size-5" aria-hidden="true" />}
                Resolvido
              </Botao>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

export default AvisosDoAsaas
