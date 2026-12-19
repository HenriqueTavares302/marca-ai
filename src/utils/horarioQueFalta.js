export const tituloDoHorarioQueFalta = 'Não achou seu horário?'

export const perguntaDoHorarioQueFalta = 'Falta algum horário?'

export const conviteDepoisDeAgendar = 'Para ver este horário em outro celular ou no app, entre com seu e-mail.'

export function motivosDoHorarioQueFalta(comConta) {
  return [
    'Horário marcado pelo salão aparece aqui depois que você abre o link do horário que o salão manda no WhatsApp. Se não recebeu, peça ao salão.',
    'Só aparecem os horários marcados neste aparelho e neste navegador. No iPhone, o app instalado e o Safari são separados.',
    comConta
      ? 'Entre com este e-mail também no aparelho onde você agendou.'
      : 'Entre com seu e-mail no aparelho onde você agendou. Depois, entre com o mesmo e-mail aqui.',
  ]
}

export function avisoAntesDeInstalar(situacao, semConta, onde) {
  if (situacao !== 'iphone' || semConta !== true) return ''
  if (onde === 'sucesso') return 'Antes de instalar, entre com seu e-mail para ver este horário no app.'
  return 'Antes de instalar, entre com seu e-mail para ver seus horários no app.'
}
