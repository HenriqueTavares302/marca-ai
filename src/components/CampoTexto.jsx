import { Info } from 'lucide-react'
import { useId } from 'react'
import MensagemErro from './MensagemErro.jsx'

function CampoTexto({
  id,
  rotulo,
  valor,
  aoMudar,
  aoSair,
  tipo = 'text',
  ajuda,
  aviso,
  erro,
  placeholder,
  obrigatorio = false,
  opcional = false,
  modoDeEntrada,
  autoCompletar,
  limite,
  multilinha = false,
  acao,
  idDoErroExterno,
  minimo,
  maximo,
}) {
  const idGerado = useId()
  const idDoCampo = id || idGerado
  const idAjuda = idDoCampo + '-ajuda'
  const idErro = idDoCampo + '-erro'
  const idAviso = idDoCampo + '-aviso'
  const descricoes = []
  if (ajuda) descricoes.push(idAjuda)
  if (aviso) descricoes.push(idAviso)
  if (erro) descricoes.push(idErro)
  if (idDoErroExterno) descricoes.push(idDoErroExterno)
  const invalido = Boolean(erro || idDoErroExterno)
  const corDaBorda = invalido ? 'border-perigo' : 'border-texto-suave'

  const propriedades = {
    id: idDoCampo,
    value: valor,
    onChange: (evento) => aoMudar(evento.target.value),
    onBlur: aoSair,
    placeholder,
    required: obrigatorio,
    maxLength: limite,
    min: minimo,
    max: maximo,
    inputMode: modoDeEntrada,
    autoComplete: autoCompletar,
    'aria-invalid': invalido ? true : undefined,
    'aria-describedby': descricoes.length > 0 ? descricoes.join(' ') : undefined,
    className: `w-full rounded-xl border-2 bg-superficie px-4 text-texto placeholder:text-texto-suave ${corDaBorda} ${
      multilinha ? 'min-h-24 py-3' : 'min-h-12'
    } ${acao ? 'pr-14' : ''}`,
  }

  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={idDoCampo} className="font-medium">
        {rotulo}
        {opcional && <span className="font-normal text-texto-suave"> (opcional)</span>}
      </label>
      <div className="relative">
        {multilinha ? <textarea rows={3} {...propriedades} /> : <input type={tipo} {...propriedades} />}
        {acao && <div className="absolute inset-y-0 right-0 flex items-center">{acao}</div>}
      </div>
      {ajuda && (
        <p id={idAjuda} className="text-texto-suave">
          {ajuda}
        </p>
      )}
      {aviso !== undefined && (
        <p id={idAviso} aria-live="polite" className={aviso ? 'flex items-center gap-2 font-medium text-texto' : 'sr-only'}>
          {aviso && <Info className="size-5 shrink-0 text-principal" aria-hidden="true" />}
          {aviso}
        </p>
      )}
      {erro && <MensagemErro id={idErro} texto={erro} />}
    </div>
  )
}

export default CampoTexto
