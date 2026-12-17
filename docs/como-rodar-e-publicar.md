# Como rodar e publicar

Para quem vai montar o Marca Aí do zero: um projeto novo no Supabase, o app no computador e a publicação na Vercel.

Regra de ouro: **chave secreta, senha do banco e senha de e-mail nunca vão para o código, para o repositório ou para mensagens.** Elas ficam só nos painéis (Supabase, Vercel, GitHub). No app só entram valores públicos.

## 1. O que você precisa

- Node.js 20.19 ou mais novo (ou 22.12 em diante).
- Uma conta no [Supabase](https://supabase.com) (o plano grátis serve).
- Uma conta na [Cloudflare](https://dash.cloudflare.com) para o Turnstile (grátis).
- Uma conta na [Vercel](https://vercel.com) para publicar (grátis).
- A [CLI do Supabase](https://supabase.com/docs/guides/cli) (`npx supabase`), só para publicar as funções.
- Uma conta do Gmail com senha de app, para os e-mails (convites, nova senha e código do cliente).

Recomendado: **dois projetos no Supabase**, um de teste e um de produção. Tudo é rodado e conferido primeiro no de teste.

## 2. Banco de dados

No painel do Supabase, abra o **SQL Editor** e rode os scripts da pasta `supabase/` na ordem dos números, um de cada vez. Cada script confere o que precisa antes e para sem mudar nada se faltar algo.

| Script | Rodar? |
|---|---|
| `01_tabelas.sql` | Sempre. Cria as tabelas. |
| `02_dados_iniciais.sql` | **Só no projeto de teste.** Dados de exemplo (telefones com DDD 00, e-mails @exemplo.com), usados pelos testes `teste_03`, `05`, `07`, `08`, `09` e `10`. |
| `03` a `05`, `07`, `08` | Sempre. |
| `06_usuario_backup.sql` | Só se for usar a rotina de backup (ver o item 8). Logo depois dele, o `50_usuario_backup_restrito.sql` e o `50b_usuario_backup_sem_leitura_total.sql`. |
| `09_tempo_real.sql` | Sempre. Antes, em **Realtime → Settings**, desligue "Allow public access". |
| `10` e `11` | **Não rodar num projeto novo.** Foram a troca única dos dados de exemplo pelos dados reais do primeiro salão. |
| `12` a `16` | Sempre. |
| `17_agendar_lembretes.sql` | Depois de publicar a função `lembretes` (item 4), ligar as extensões `pg_cron` e `pg_net` (**Database → Extensions**) e criar no **Vault** os segredos `lembretes_url` (endereço da função) e `lembretes_chave` (o mesmo valor do secret `LEMBRETES_CHAVE`; gere com `node scripts/gerar-chave-dos-lembretes.mjs producao` ou `teste`, uma chave diferente em cada projeto, e cole só nos dois painéis). O cron chama uma função do `52`: a rodada de 10 minutos só sai depois dele. |
| `18` | Sempre. |
| `19_galeria.sql` | Antes, crie em **Storage** o bucket `galeria`: público, até 1 MB por arquivo, só `image/webp` e `image/jpeg`. |
| `52_assinatura_dos_lembretes.sql` | Sempre, depois do `51`. Assina os pedidos para a função `lembretes` com a `lembretes_chave`, sem segredo na fila do `pg_net`. |
| `53_termos_e_link.sql` | Sempre, depois do `52`. Regra do link do salão novo e o registro do aceite dos termos (a chave do aviso começa desligada). |
| `20` a `29` | Sempre. Os avisos para a equipe do `29` usam a função `lembretes` e os segredos do `17` (assinados desde o `52`); sem eles, os agendamentos funcionam e os avisos não saem. |

Os arquivos `teste_*.sql` conferem cada script. Eles rodam numa transação e terminam em `rollback`, sem deixar nada no banco. Rode no projeto de teste depois do script de mesmo número; o resultado mostra uma linha `OK` ou `FALHOU` por conferência. Antes do `teste_09`, abra a Agenda logado uma vez (o Realtime só cria as partições depois da primeira conexão).

## 3. Login e e-mails (Authentication)

1. **Sign In / Providers:** só o provedor Email, com "Confirm email" ligado e "Allow new users to sign up" ligado (é o login opcional do cliente, por código).
2. **Attack Protection:** ligue o captcha com o **Turnstile** e cole a secret key do Turnstile ali (só no painel).
3. **Emails → SMTP Settings:** `smtp.gmail.com`, porta 465, Username e Sender email iguais (a mesma conta do Gmail) e a senha de app do Gmail. Sender name "Marca Aí".
4. **Emails → Templates:** cole os seis modelos de `supabase/modelos_de_email/` com os assuntos de `assuntos.txt`.
5. **URL Configuration:** Site URL com o endereço publicado (no projeto de teste, `http://localhost:5173`).
6. **Rate Limits:** os e-mails dividem o limite de 30 por hora.

## 4. Funções (Edge Functions)

São quatro, em `supabase/functions/`:

| Função | Para quê |
|---|---|
| `agendar` | Agendamento e lista de espera da vitrine, com a verificação contra robôs. |
| `convidar` | Convite da equipe pelo app. |
| `conta` | Apagar a conta do cliente. |
| `lembretes` | Notificações de lembrete e de vaga na lista de espera, avisos para a equipe e limpeza de fotos soltas. Chamada a cada 10 minutos pelo `pg_cron` e, desde o script 29, pelo banco logo depois que um cliente agenda, remarca ou cancela (com o `lembretes_url` do Vault e, desde o script 52, pedidos assinados com a `lembretes_chave`, que valem 5 minutos e uma vez só). Desde o script 37, também avisa a equipe quando alguém entra na lista de espera e avisa o cliente com lembrete ligado quando a equipe remarca ou cancela; publique a função de novo depois de rodar o 37. |

Publique cada uma com:

```bash
npx supabase functions deploy agendar --project-ref <ref do projeto>
```

As quatro rodam com **Verify JWT desligado** (`supabase/config.toml`): cada uma confere quem chama por conta própria. Confira no painel depois de publicar.

Secrets (em **Edge Functions → Secrets**, nunca no repositório):

| Secret | Usado por |
|---|---|
| `TURNSTILE_SEGREDO` | `agendar` (secret key do Turnstile) |
| `LEMBRETES_CHAVE` | `lembretes` (o mesmo valor da `lembretes_chave` do Vault; desde o script 52, no lugar do antigo `LEMBRETES_SEGREDO`) |
| `VAPID_CHAVE_PUBLICA` e `VAPID_CHAVE_PRIVADA` | `lembretes` (par de chaves das notificações; a pública também vai no `VITE_VAPID_PUBLIC_KEY`) |
| `TURNSTILE_MODO_TESTE=sim` | **Só no projeto de teste**, para aceitar as chaves de teste da Cloudflare. Nunca na produção. |

A chave secreta do próprio Supabase as funções já recebem sozinhas.

## 5. App no computador

```bash
npm install
npm run dev
```

Com o arquivo `.env.development.local` na raiz, apontando para o projeto de **teste** (as variáveis estão no [README](../README.md#como-rodar-o-projeto)). Esse arquivo não vai para o Git.

O servidor de desenvolvimento fica só neste computador. Para abrir no celular, na mesma rede de casa, rode `npx vite --host` e feche quando terminar (nunca numa rede pública).

Antes de publicar, confira:

```bash
npm run lint
npm run build
```

## 6. Publicar na Vercel

1. Importe o repositório na Vercel (framework Vite; comando `npm run build`; pasta `dist`).
2. Em **Settings → Environment Variables → Production**, cadastre as variáveis `VITE_*` com os valores do projeto de **produção**.
3. O `vercel.json` já manda toda rota para o `index.html` e tira o cache do `sw.js` e dos manifests.
4. Cada push na branch `main` publica de novo.

### App de cada salão (`VITE_APPS_DOS_SALOES`)

Cada salão da lista ganha o próprio app instalado, com o nome dele, abrindo sempre no link dele; salão fora da lista usa o app antigo do Marca Aí. A lista fica só na Vercel (**Settings → Environment Variables → Production**), porque tem os nomes reais, numa linha só, neste formato:

```json
[{"slug":"barbearia-exemplo","nome":"Barbearia Exemplo","nomeCurto":"Barbearia"},{"slug":"studio-exemplo","nome":"Studio Exemplo","nomeCurto":"Studio"}]
```

- `slug`: o link do salão, igual ao do banco. Não pode começar com `salao` nem com o link de outro salão da lista (por exemplo, `studio` e `studio-centro` juntos não valem).
- `nome`: o nome do app, de 2 a 80 letras.
- `nomeCurto`: o que aparece embaixo do ícone, de 1 a 15 letras.
- `icones` (opcional): `true` quando o salão tem ícone próprio em `public/icones/saloes/<slug>-192.png`, `-512.png`, `-maskable-512.png` e `-iphone-180.png`.

Se a lista estiver errada, o build para com a mensagem do problema e a versão anterior continua no ar. Depois de mudar a lista, publique de novo (**Deployments → ⋯ → Redeploy**). Quem já instalou o app de um salão continua com ele; no Android, o Chrome confere o app uma vez por dia e troca o nome sozinho quando o celular está carregando no Wi-Fi; no iPhone, o nome novo só aparece reinstalando.

Ordem quando uma mudança tem script novo: **primeiro o script no banco, depois as funções, por último o app** (o app novo pode depender da coluna nova).

## 7. Salão novo

O cadastro de salão não é aberto: quem administra o Marca Aí cria cada salão.

1. **Authentication → Users → Invite user**, com o e-mail do dono do salão novo. Ele recebe o convite para criar a senha.
2. No **SQL Editor**:

   ```sql
   select privado.criar_salao('Nome do Salão', 'link-do-salao', 'Nome do Dono', 'dono@exemplo.com');
   ```

   O link do salão fica `https://<endereço do app>/link-do-salao`. Use de 3 a 60 letras minúsculas, números e hífen, sem começar com `salao` e sem ser começo nem continuação de outro link (`maria` e `maria-centro` não convivem); o banco recusa com `link_invalido`, `link_em_uso` ou `link_em_conflito`.
3. O dono entra pelo link do convite, cria a senha e vê os **Primeiros passos** na Agenda: dados do salão, serviços e horários de trabalho. A equipe ele convida pelo app.

Para desfazer um salão criado por engano (só se ainda estiver vazio): `select privado.apagar_salao_novo('link-do-salao');` e apague os logins que ela mostrar em Authentication → Users.

## 8. Backup

O plano grátis do Supabase não tem backup automático e pausa o projeto depois de 7 dias sem uso. A rotina fica num repositório **privado** à parte (GitHub Actions, todo dia de madrugada): faz o `pg_dump` com um usuário só de leitura (`06_usuario_backup.sql`, restrito pelo `50_usuario_backup_restrito.sql` e pelo `50b_usuario_backup_sem_leitura_total.sql` aos esquemas do app e aos logins, que saem por uma função do banco), com SSL conferido pelo certificado do Supabase, tranca o arquivo com `age` e guarda por 30 dias (o do dia 1º, por 6 meses). A mesma rotina chama a vitrine, o que impede a pausa. As fotos da galeria ficam fora do backup.

## 9. Conferência rápida depois de publicar

- A vitrine do salão abre pelo link e mostra os serviços.
- Um agendamento de teste feito pelo celular aparece ao vivo na Agenda do dono e depois é cancelado.
- O dono entra, sai e entra de novo; "Esqueci minha senha" manda o e-mail.
- No celular, "Instalar o app" coloca o ícone na tela inicial.
