import { randomInt } from 'node:crypto'
import { mkdirSync, writeFileSync } from 'node:fs'

const letras = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'
const tamanho = 48
const projetos = { producao: 'producao', teste: 'teste' }
const tipos = { lembretes: 'lembretes', cobrancas: 'cobrancas', 'webhook-asaas': 'webhook-asaas' }

const projeto = Object.hasOwn(projetos, process.argv[2] || '') ? projetos[process.argv[2]] : null
const tipo = Object.hasOwn(tipos, process.argv[3] || 'lembretes') ? tipos[process.argv[3] || 'lembretes'] : null
if (!projeto || !tipo) {
  process.stderr.write('Use: node scripts/gerar-chave-dos-lembretes.mjs producao (ou teste) [lembretes, cobrancas ou webhook-asaas]\n')
  process.exit(1)
}

let chave = ''
for (let i = 0; i < tamanho; i++) chave += letras[randomInt(letras.length)]

const pasta = 'C:\\Chaves'
const arquivo = pasta + '\\marca-ai-' + tipo + '-chave-' + projeto + '.txt'

try {
  mkdirSync(pasta, { recursive: true })
  writeFileSync(arquivo, chave, { flag: 'wx', mode: 0o600 })
} catch (erro) {
  if (erro && erro.code === 'EEXIST') {
    process.stderr.write('O arquivo ' + arquivo + ' já existe. Nada foi sobrescrito.\n')
  } else {
    process.stderr.write('Não deu para gravar a chave em ' + arquivo + '.\n')
  }
  process.exit(1)
}

process.stdout.write('Chave de ' + tamanho + ' letras e números gravada em ' + arquivo + ' (sem quebra de linha no fim).\n')
