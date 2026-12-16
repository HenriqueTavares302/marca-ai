# Marca Aí

**Agenda de salão no celular, simples para quem marca e para quem atende.**

O cliente abre o link do salão, vê os serviços com preço e marca o horário em poucos toques, sem baixar nada e sem criar conta. O salão organiza o dia numa agenda que atualiza sozinha, agenda pelo balcão, avisa os clientes pelo WhatsApp e acompanha o movimento. Um mesmo app atende vários salões, cada um com o seu link.

## Diferenciais

- **Preço à vista:** cardápio com preço fixo, "a partir de" ou "sob consulta", tamanhos de cabelo (curto, médio, longo) e preço próprio de cada profissional.
- **Agendar em 4 passos:** serviços, profissional (ou "Sem preferência"), dia e horário, confirmação. Sem login; a conta por e-mail é opcional.
- **Agenda em lista de horários:** todos os horários do dia, tocar no livre para agendar, calendário do mês e atualização ao vivo quando alguém marca ou cancela.
- **Balcão rápido:** agendar só com o nome do cliente, com encaixe fora do horário quando o salão quiser.
- **Pix sem taxa:** QR Code e "copia e cola" direto para a chave do salão, com sinal opcional e confirmação pelo dono.
- **WhatsApp pronto:** mensagens de confirmação, lembrete de amanhã, hora de voltar e pedido de avaliação, prontas para enviar.
- **Lembrete automático:** notificação no celular do cliente 1 dia e 2 horas antes.
- **Para fidelizar:** ficha do atendimento (como foi feito e a fórmula da cor), galeria de trabalhos na vitrine, lista de espera para dia lotado, lembrete de retorno e avaliação depois do atendimento.
- **Feito para todo mundo:** botões grandes, letra que cresce sem quebrar a tela, modo escuro, contraste conferido (WCAG 2.2 AA) e app instalável na tela inicial, sem loja.
- **Seguro por padrão:** cada salão só enxerga os próprios dados (RLS no banco), proteção contra agendamentos falsos e nenhuma chave secreta no navegador.

## Telas

### Para o cliente

<p>
  <img src="docs/imagens/01-vitrine.png" alt="Vitrine do salão com Aberto agora, o botão Agendar horário e os mais pedidos com preço" width="200">
  <img src="docs/imagens/02-servicos.png" alt="Cardápio de serviços por categoria, com preço, duração e o botão Adicionar" width="200">
  <img src="docs/imagens/03-meus-agendamentos.png" alt="Meus agendamentos com o próximo horário e o histórico" width="200">
  <img src="docs/imagens/04-onde-estamos-escuro.png" alt="Endereço, WhatsApp e horários do salão no modo escuro" width="200">
</p>

### Para o salão

<p>
  <img src="docs/imagens/05-agenda.png" alt="Agenda do dia em lista de horários, com o atendimento de agora e os horários livres" width="200">
  <img src="docs/imagens/06-agenda-escuro.png" alt="A mesma Agenda no modo escuro" width="200">
  <img src="docs/imagens/07-servicos-do-salao.png" alt="Cardápio do salão para editar, com a ordem e o botão Novo serviço" width="200">
  <img src="docs/imagens/08-clientes.png" alt="Lista de clientes com o celular e o último atendimento" width="200">
  <img src="docs/imagens/09-configuracoes.png" alt="Menu de Ajustes do salão" width="200">
  <img src="docs/imagens/10-despesas.png" alt="Despesas do mês com o total, a lista e as despesas que se repetem" width="200">
  <img src="docs/imagens/11-caixa.png" alt="Resumo da semana com o Caixa do salão: entradas, saídas e saldo" width="200">
  <img src="docs/imagens/12-comissoes.png" alt="Comissões do mês por profissional, com atendimentos, total cobrado e comissão" width="200">
  <img src="docs/imagens/13-editar.png" alt="Editar atendimento com o valor, Preço da tabela, Cortesia e A combinar, e os serviços" width="200">
  <img src="docs/imagens/14-qrcode.png" alt="QR Code do salão com o nome, o link e o botão para baixar a imagem" width="200">
  <img src="docs/imagens/15-regras.png" alt="Regras do agendamento: intervalo dos horários, antecedência, até quando o cliente marca e prazo para cancelar" width="200">
</p>

## Tecnologias

| Parte | Ferramenta |
|---|---|
| Telas | React 19, React Router 7, Vite 8 |
| Visual | Tailwind CSS 4, ícones Lucide, fontes Inter e Fraunces (dentro do projeto) |
| Banco, login e fotos | Supabase: Postgres com RLS, Auth, Storage e Realtime |
| Servidor | Edge Functions do Supabase, só onde é preciso (agendamento protegido, convites, conta do cliente e lembretes) |
| Proteção contra robôs | Cloudflare Turnstile |
| Publicação | Vercel, como app instalável (PWA) |
| Qualidade | oxlint |

Não há servidor próprio: o app fala direto com o Supabase, e quem decide o que cada pessoa pode ver e alterar é o banco.

## Como rodar o projeto

Precisa do **Node.js 20.19 ou mais novo** (ou 22.12 em diante) e de um projeto no [Supabase](https://supabase.com) com os scripts da pasta `supabase/` rodados (passo a passo em [Como rodar e publicar](docs/como-rodar-e-publicar.md)).

```bash
npm install
npm run dev
```

Antes, crie na raiz o arquivo `.env.development.local` com as variáveis abaixo. Todas são públicas por natureza (vão para o navegador); chave secreta nunca entra nesse arquivo.

| Variável | O que é |
|---|---|
| `VITE_SUPABASE_URL` | Endereço do projeto no Supabase |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | Chave publicável do projeto (nunca a secreta) |
| `VITE_TURNSTILE_SITE_KEY` | Site key do Cloudflare Turnstile |
| `VITE_VAPID_PUBLIC_KEY` | Chave pública das notificações (opcional: sem ela, o lembrete por notificação não aparece) |
| `VITE_SALAO_SLUG` | Link do salão para onde vão os endereços antigos, sem link de salão (opcional) |
| `VITE_APPS_DOS_SALOES` | Salões que têm app próprio, só na Vercel (opcional; formato em [como rodar e publicar](docs/como-rodar-e-publicar.md#app-de-cada-salão-vite_apps_dos_saloes)) |

O terminal mostra dois endereços: `Local`, para abrir no computador, e `Network`, para abrir no celular conectado ao mesmo Wi-Fi.

Outros comandos:

```bash
npm run build     # gera a versão de publicação na pasta dist
npm run preview   # abre a versão de publicação no computador
npm run lint      # confere o código
```

## Pastas

```
src/
  pages/        telas (cliente/ e salao/)
  components/   peças reaproveitadas (botões, cartões, painéis)
  layouts/      moldura de cada área, com cabeçalho e barra
  data/         consultas ao Supabase
  utils/        regras puras (horários, preços, Pix, mensagens)
  hooks/        comportamentos reaproveitados das telas
  lib/          cliente do Supabase e link do salão
public/         ícones, fontes, manifest e service worker
supabase/       scripts do banco (01 a 26), testes, funções e modelos de e-mail
docs/           documentação
```

## Documentação

- [Como rodar e publicar](docs/como-rodar-e-publicar.md): projeto do zero no Supabase, funções, e-mails, Vercel e salão novo.
- [Banco de dados](docs/banco.md): tabelas, quem pode ver e alterar, e o que cada script faz.
- [Decisões do projeto](docs/decisoes.md): por que o app é assim.
- [Manual do salão](docs/manual-do-salao.md): como usar o app no dia a dia, para o dono e a equipe.
- [Segurança](SECURITY.md): como relatar uma falha.

---

<p align="center">Desenvolvido por Henrique Tavares Andrade, 2026</p>
