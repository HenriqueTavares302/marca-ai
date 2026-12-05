# Decisões do projeto

Para quem programa ou vai cuidar do Marca Aí depois. Cada decisão tem o motivo e a issue onde foi tomada.

## Origem

O app nasceu para um salão de verdade, que usava um app pago de agenda com cores sem padrão, pouco contraste, botões minúsculos e serviços escondidos em listas. O objetivo foi fazer algo mais bonito, mais fácil e mais completo, **sem custo** no começo, e pronto para atender outros salões depois.

## Sem servidor próprio

O app React fala direto com o Supabase. A segurança fica no banco (RLS, permissões por coluna e funções que conferem tudo), e não numa API escrita à mão. Edge Functions só onde o navegador não pode ter a palavra final: agendamento da vitrine (verificação contra robôs, #44), convites da equipe (#47), apagar a conta do cliente (#45) e lembretes automáticos (#32).

**Por quê:** menos código para manter, sem servidor para pagar e uma regra só, no banco, valendo para todas as telas.

## Tudo de graça, por enquanto

- Supabase grátis, com backup próprio num repositório privado (#25), porque o plano grátis não tem backup e pausa o projeto parado.
- E-mails pelo SMTP do Gmail (#52).
- Endereço da Vercel, sem domínio próprio (#48).
- Pix sem empresa de pagamento (#31).
- Lembrete por notificação, não por WhatsApp automático, que é pago (#32, #63).

## Cliente sem login

O cliente agenda sem criar conta. Cada agendamento gera um **código secreto** que fica no aparelho, e o banco guarda só o hash. Com ele o cliente vê, cancela, remarca e avalia. "Meus agendamentos" **nunca** busca por celular digitado, porque qualquer pessoa veria os horários de outra.

A conta por e-mail (código de 6 números, sem link mágico, que abriria fora do app instalado) é opcional e só guarda os códigos para outro aparelho (#45). Ela nunca é ligada ao cadastro pelo celular, porque qualquer um agenda com qualquer celular.

## Proteção contra agendamentos falsos

Agendar e entrar na lista de espera passam pela função `agendar`, que confere o Cloudflare Turnstile e limita os pedidos por conexão e por hora no salão (#44). A caixinha só aparece quando a Cloudflare desconfia. O balcão e a remarcação (com código) não passam por ela.

## Pix direto para o salão

O código Pix (BR Code estático, padrão do Banco Central) é montado no navegador com a chave do salão. Não há taxa nem empresa no meio. O dono confere o pagamento no app do banco e marca como pago (#31). Pagar no salão é sempre permitido e é o padrão; o sinal só existe se o dono ligar.

## Vários salões num app só

Desde o começo todas as tabelas têm `salao_id`. Cada salão tem o próprio link (`/<link-do-salao>`). O cliente pega o salão pelo endereço, e a equipe, pelo login (#48). Salão novo não tem cadastro aberto: quem administra convida o dono e cria o salão pelo SQL Editor, o que evita salões falsos e contas criadas antes por outra pessoa. Os endereços antigos, mandados pelo WhatsApp antes dos links próprios, levam ao primeiro salão (`VITE_SALAO_SLUG`).

## Agenda pensada para o balcão

Pedidos do dono do salão depois de usar o app (#55 a #62):

- A agenda é uma **lista de horários** (não uma linha do tempo): todos os horários do dia aparecem, e o livre se agenda com um toque.
- Agendar pelo balcão **só com o nome**; celular e serviço são opcionais.
- Cancelados podem sair da Agenda sem sumir do histórico.
- Mensagens prontas no WhatsApp para confirmar, lembrar e chamar de volta. O app abre o WhatsApp com o texto; quem envia é a pessoa.

## Acessibilidade e celular primeiro

Botões de 48 px ou mais, texto do corpo com 16 px ou mais, contraste de 4,5:1, modo escuro e tudo funcionando com a letra do celular em 150% e a 320 px de largura, sem rolar para o lado (#39). Tablet e computador ganham menu lateral e duas colunas, sem mudar nada no celular (#64).

## App instalável, sem loja

PWA com ícone, tela cheia e funcionamento sem internet para abrir (#38). Um app só para clientes e equipe, de todos os salões. Loja de apps fica para o futuro (#53).

## Privacidade (LGPD)

- Observações do cliente e a ficha do atendimento podem ter dado de saúde: só a equipe vê.
- "Remover dados do cliente" apaga nome, celular, observações e fotos; os atendimentos ficam como "Cliente removido", porque são histórico do salão.
- Notificações não mostram nome nem celular, porque aparecem na tela bloqueada.
- Backups guardados por no máximo 6 meses.
- Fotos da galeria só com a autorização do cliente marcada, e reprocessadas no aparelho, o que tira a localização e os outros dados da câmera.

## Código simples

JavaScript sem TypeScript, componentes funcionais com `useState` e `useEffect`, nomes em português e poucas bibliotecas. A ideia é que um iniciante consiga ler qualquer arquivo. Regras de negócio ficam em funções puras em `src/utils/`, fáceis de testar.
