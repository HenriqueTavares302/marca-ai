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
| `54_assinaturas_e_admin.sql` | Sempre, depois do `53`, com o `pg_cron` ligado (sem ele, o script avisa e o plano da próxima cobrança não é definido sozinho). Assinaturas dos salões (todos começam em teste por 30 dias) e as funções do painel `/admin` (ver o item 7). |
| `55_app_de_cada_salao.sql` | Sempre, depois do `54`, antes de publicar o app. Nome curto que aparece embaixo do ícone do app de cada salão. |
| `56_bloqueio_e_cancelamento.sql` | Sempre, depois do `55`, com o `pg_cron` ligado (sem ele, o script avisa e a exclusão dos salões não roda sozinha). Bloqueio, cancelamento e exclusão do salão e a marca num lugar só; publique a função `agendar` logo depois e só então o app (ver "Bloqueio, cancelamento e exclusão" no item 7). |
| `57_foto_da_capa.sql` | Sempre, depois do `56`. Foto da capa pela tela Dados do salão; publique a função `lembretes` logo depois (a limpeza passa a apagar as capas antigas) e só então o app. |
| `58_informar_forma_recebida.sql` | Sempre, depois do `57`, antes de publicar o app. Informar ou corrigir a forma recebida de um atendimento concluído. |
| `59_link_do_horario.sql` | Sempre, depois do `58`. Link do horário na mensagem de confirmação do salão; publique a função `agendar` logo depois e só então o app. |
| `60_cobranca_pelo_asaas.sql` | Sempre, depois do `59`, com o `pg_cron` e o `pg_net` ligados e, antes, no **Vault**, o `cobrancas_url` (endereço da função `cobrancas`) e o `cobrancas_chave` (gere com `node scripts/gerar-chave-dos-lembretes.mjs producao cobrancas` ou `teste cobrancas`; diferente da `lembretes_chave`). Sem eles, o script avisa e o cron das cobranças não é criado. A cobrança começa **desligada**: ver "Cobrança pelo Asaas" no item 7. |
| `60b_ids_do_asaas.sql` | Só no `marca-ai-teste`, que rodou o `60` antes dos ids novos do Asaas. Na produção e em banco novo não precisa: o `60` já vem com eles, e o `60b` recusa sem mudar nada. |
| `60c_conferencia_de_hora_em_hora.sql` | Só no `marca-ai-teste`, depois do `60b`: a conferência passa a pegar toda cobrança aberta de hora em hora. Na produção e em banco novo não precisa: o `60` já vem com ela, e o `60c` recusa sem mudar nada. |
| `61_registrar_no_fechado.sql` | Sempre, depois do `60`, antes de publicar o app. Abrir de novo e registrar atendimento num fechamento da Agenda que já passou, até 30 dias. |
| `62_foto_da_equipe.sql` | Sempre, depois do `61`, antes de publicar o app. Foto de cada profissional, que aparece na vitrine e na Equipe; publique a função `lembretes` logo depois (a limpeza passa a apagar as fotos antigas da equipe). |
| `63_foto_do_corte.sql` | Sempre, depois do `62`, antes de publicar o app. Antes, crie em **Storage** o bucket `cortes`: **privado**, até 300 KB por arquivo, só `image/webp` e `image/jpeg`. Fotos do corte no atendimento; publique as funções `fotos` (nova) e `lembretes` logo depois e só então o app. |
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

São sete, em `supabase/functions/`:

| Função | Para quê |
|---|---|
| `agendar` | Agendamento, lista de espera e link do horário da vitrine, com a verificação contra robôs. |
| `convidar` | Convite da equipe pelo app. |
| `conta` | Apagar a conta do cliente. |
| `fotos` | Fotos do corte para o cliente: recebe só POST de até 8 KB com até 100 códigos secretos e devolve links de 5 minutos das fotos daqueles atendimentos, sem nenhum dado do atendimento. Sem secret próprio. |
| `cobrancas` | Cobrança da assinatura pelo Asaas (script 60): cria o cliente e a cobrança 7 dias antes do vencimento, confere de hora em hora as cobranças abertas e cancela no Asaas as que o banco mandou cancelar. Chamada pelo `pg_cron` aos 15 minutos de cada hora e pelo banco quando o dono salva os dados de cobrança, sempre com pedidos assinados com a `cobrancas_chave`. |
| `asaas` | Webhook do Asaas: confere o token, consulta de novo a cobrança no Asaas e só então manda o resultado para o banco. |
| `lembretes` | Notificações de lembrete e de vaga na lista de espera, avisos para a equipe e limpeza de fotos soltas (da galeria e, desde o script 63, das fotos do corte, que saem sozinhas depois de 1 ano). Chamada a cada 10 minutos pelo `pg_cron` e, desde o script 29, pelo banco logo depois que um cliente agenda, remarca ou cancela (com o `lembretes_url` do Vault e, desde o script 52, pedidos assinados com a `lembretes_chave`, que valem 5 minutos e uma vez só). Desde o script 37, também avisa a equipe quando alguém entra na lista de espera e avisa o cliente com lembrete ligado quando a equipe remarca ou cancela; publique a função de novo depois de rodar o 37. |

Publique cada uma com:

```bash
npx supabase functions deploy agendar --project-ref <ref do projeto>
```

As sete rodam com **Verify JWT desligado** (`supabase/config.toml`): cada uma confere quem chama por conta própria. Confira no painel depois de publicar. A `cobrancas` e a `asaas` respondem 503 a todo pedido enquanto faltar qualquer um dos secrets delas ou a chave do Asaas não for do `ASAAS_AMBIENTE`.

Secrets (em **Edge Functions → Secrets**, nunca no repositório):

| Secret | Usado por |
|---|---|
| `TURNSTILE_SEGREDO` | `agendar` (secret key do Turnstile) |
| `LEMBRETES_CHAVE` | `lembretes` (o mesmo valor da `lembretes_chave` do Vault; desde o script 52, no lugar do antigo `LEMBRETES_SEGREDO`) |
| `VAPID_CHAVE_PUBLICA` e `VAPID_CHAVE_PRIVADA` | `lembretes` (par de chaves das notificações; a pública também vai no `VITE_VAPID_PUBLIC_KEY`) |
| `ASAAS_API_KEY` | `cobrancas` e `asaas` (chave de API do Asaas: `$aact_hmlg_` no sandbox, `$aact_prod_` na produção) |
| `ASAAS_AMBIENTE` | `cobrancas` e `asaas` (`sandbox` ou `producao`; a chave tem de ser do mesmo ambiente, senão as funções recusam) |
| `COBRANCAS_CHAVE` | `cobrancas` (o mesmo valor do `cobrancas_chave` do Vault) |
| `ASAAS_WEBHOOK_TOKEN` | `asaas` (o mesmo token cadastrado no webhook do painel do Asaas; gere com `node scripts/gerar-chave-dos-lembretes.mjs producao webhook-asaas` ou `teste webhook-asaas`) |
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
3. O `vercel.json` já manda toda rota para o `index.html`, o manifest de cada salão para a função `api/manifest-do-salao.js` e tira o cache do `sw.js` e dos manifests fixos.
4. Cada push na branch `main` publica de novo.

### App de cada salão

Cada salão tem o próprio app instalado, com o nome dele, abrindo sempre no link dele. O manifest (`/manifest-<link>.webmanifest`) é montado na hora pela função `api/manifest-do-salao.js` da Vercel (região `gru1`), que lê o nome e o nome curto no banco pela `app_do_salao` (script 55), com a mesma `VITE_SUPABASE_URL` e a mesma chave publicável do app, sem chave secreta. Salão novo ganha o app sozinho, sem publicar de novo. O nome que aparece embaixo do ícone (de 1 a 15 letras) o dono muda em **Ajustes → Dados do salão**.

- A Vercel guarda o manifest por 5 minutos; com o banco fora do ar, continua servindo o último por até 7 dias. Link que não existe dá 404 (guardado 1 minuto), e banco fora do ar sem nada guardado dá 503.
- A função usa as duas variáveis `VITE_SUPABASE_*` de **Production**, as mesmas do app; nenhuma variável fica no ambiente **Preview**.
- Em **Firewall → Rules**, uma regra de limite: caminho começando com `/manifest-` ou igual a `/api/manifest-do-salao`, 60 pedidos por minuto por IP, ação Deny.
- Quem já instalou o app de um salão continua com ele. No Android, o Chrome confere o app de tempos em tempos e troca o nome sozinho; no iPhone, o nome novo só aparece reinstalando.
- Para conferir uma publicação: `node scripts/comparar-manifests.mjs guardar <pasta fora do repositório> <endereço> <link> [<link> ...]` antes, e `node scripts/comparar-manifests.mjs comparar <pasta> <endereço>` depois; diferença em qualquer arquivo, volte a versão anterior em **Deployments → ⋯ → Instant Rollback**.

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

### Assinaturas e o painel do admin

Cada salão novo começa com 30 dias de teste. Não há cobrança automática: o admin registra cada pagamento à mão em `https://<endereço do app>/admin`, que não tem link em lugar nenhum. Lá ficam o cartão **Bloqueio por atraso** (ligar e desligar o interruptor), a lista dos salões (os atrasados primeiro), registrar e cancelar pagamento, mudar o preço combinado e o período, isentar e estender o teste. O registro completo de tudo fica em `privado.registro_do_admin`, só no SQL Editor.

**Criar a conta do admin** (uma vez em cada projeto):

1. **Authentication → Users → Add user → Create new user**, com um e-mail que você lê e que não seja de nenhum salão, uma senha forte e "Auto Confirm User" marcado. Essa conta nunca entra num salão nem no login do cliente (`/<link>/entrar`): conta com vínculo é recusada.
2. Abra `/admin`, entre com o e-mail e a senha e toque em **Mostrar o QR Code**. Leia o QR Code num app autenticador do celular e digite os 6 números.
3. O painel responde **Acesso negado.**: a conta ainda não está registrada.
4. No **SQL Editor**, troque só o e-mail:

   ```sql
   insert into privado.administradores (conta, factor_id)
   select u.id, f.id from auth.users u
   join auth.mfa_factors f on f.user_id = u.id and f.factor_type = 'totp' and f.status = 'verified'
   where u.email = 'E-MAIL-DA-CONTA-ADMIN'
     and (select count(*) from auth.mfa_factors x where x.user_id = u.id and x.status = 'verified') = 1
     and not exists (select 1 from public.profissionais p where p.user_id = u.id)
     and not exists (select 1 from public.clientes c where c.user_id = u.id)
     and not exists (select 1 from privado.codigos_da_conta k where k.conta = u.id)
   returning conta, factor_id;
   ```

   Sem nenhuma linha na resposta, nada foi registrado: confira o e-mail e se a conta tem exatamente um autenticador.
5. Entre de novo em `/admin`: senha, código e a lista de salões.

O painel encerra a sessão depois de 30 minutos sem uso e pede o código de novo depois de 8 horas. A sessão fica só na aba: fechar a aba também sai.

**Trocar a senha** (o celular com o autenticador continua com você): em `/admin`, depois do código, **Trocar a senha**, com a senha atual, a nova (pelo menos 12 caracteres) e a verificação contra robôs. A senha atual é conferida num login à parte, encerrado logo em seguida, e a troca só vale na sessão com o código (`aal2`).

**Recuperar o acesso** (celular perdido, autenticador trocado ou suspeita de que alguém sabe a senha ou entrou na conta), tudo em seguida:

1. No **SQL Editor**, apague o autenticador e as sessões da conta admin (o id está em Authentication → Users):

   ```sql
   delete from auth.mfa_factors where user_id = 'ID-DA-CONTA-ADMIN';
   delete from auth.sessions where user_id = 'ID-DA-CONTA-ADMIN';
   ```

   A partir daqui as funções do admin recusam, porque o autenticador registrado deixou de existir.
2. Troque a senha, sempre: **Authentication → Users → conta admin → Send password recovery**. O link abre `/salao/nova-senha`: crie a senha nova. A tela termina com "Sua conta ainda não está ligada a um salão", o esperado para a conta admin; a senha já foi trocada. O Auth não troca a senha de uma conta com autenticador sem o código, por isso o autenticador sai antes.
3. Em `/admin`, entre com a senha nova e cadastre o autenticador novo (passo 2 da criação).

   **Pare** se, em vez de **Mostrar o QR Code**, a tela pedir o código, ou se aparecer um erro de que a conta já tem autenticador ou de que o sistema pediu o código: alguém cadastrou um autenticador antes de você. Nesse caso, apague de novo os autenticadores e as sessões (passo 1), troque a senha de novo (passo 2) e só depois cadastre.
4. Só depois de você mesmo cadastrar e confirmar o código do autenticador novo, no **SQL Editor**, aponte o registro para ele. O `update` só aceita se houver exatamente um autenticador e se ele foi criado nos últimos 15 minutos; sem nenhuma linha na resposta, nada mudou: confira antes de tentar de novo.

   ```sql
   update privado.administradores a set factor_id = f.id from auth.mfa_factors f
   where f.user_id = a.conta and f.factor_type = 'totp' and f.status = 'verified'
     and f.created_at > now() - interval '15 minutes'
     and a.conta = 'ID-DA-CONTA-ADMIN'
     and (select count(*) from auth.mfa_factors x where x.user_id = a.conta and x.status = 'verified') = 1
   returning a.conta, a.factor_id, f.created_at;
   ```

Para tirar o acesso de vez: `delete from privado.administradores where conta = 'ID-DA-CONTA-ADMIN';`.

### Bloqueio, cancelamento e exclusão (script 56)

**Contato do suporte.** O aviso de vencimento, a página Assinatura e a tela de painel bloqueado mostram o WhatsApp e o e-mail do suporte quando eles existem. Preencha uma vez no **SQL Editor**, trocando só os dois valores (WhatsApp com 55 e DDD, só números), e não salve o SQL preenchido:

```sql
update privado.marca set whatsapp_do_suporte = 'WHATSAPP-DO-SUPORTE', email_do_suporte = 'E-MAIL-DO-SUPORTE', mudado_em = now()
returning whatsapp_do_suporte is not null as tem_whatsapp, email_do_suporte is not null as tem_email;
```

Sem eles, as telas dizem "fale com quem te convidou".

**Interruptor do bloqueio por atraso.** Começa desligado: com ele desligado, atraso nenhum trava nada (o aviso de vencimento aparece do mesmo jeito). Ligar ou desligar em `/admin`, no cartão **Bloqueio por atraso**: antes de confirmar, a janela explica o que acontece e mostra, só pelo nome, os salões não isentos em atraso hoje (os que fecham painel e vitrine, os que fecham só o painel e os que ainda estão na tolerância). Também dá pelo **SQL Editor**. Dos dois jeitos fica no registro do admin:

```sql
update privado.bloqueio_das_assinaturas set bloqueio_ligado = true returning bloqueio_ligado;
```

Ligado, o painel fecha no 8º dia de atraso e a vitrine no 31º. O cancelamento e a exclusão não dependem do interruptor. Salão isento nunca trava.

**Exclusão.** O dono pede em Ajustes → Assinatura → Quero excluir o salão, com o link e a senha. Painel e vitrine fecham na hora, e ele tem 30 dias para desistir. Todo dia às 00:20 de Brasília, o job `excluir-saloes` apaga os salões com o prazo vencido e grava no registro do admin os logins e a foto da capa de cada um. Depois de cada exclusão:

```sql
select feito_em, salao_slug, depois -> 'logins_para_apagar_no_painel' as logins, depois ->> 'foto_da_capa_para_apagar_no_storage' as foto_da_capa
from privado.registro_do_admin where acao = 'excluir_salao' order by feito_em desc limit 10;
```

Apague os logins em **Authentication → Users**. A foto da capa não precisa ser apagada à mão: desde o script 57, a função `lembretes` apaga sozinha a foto da capa e as fotos da galeria do salão excluído (o SQL nunca apaga nada do Storage); o registro fica só para conferência. O mínimo de cada salão excluído (nome, link, e-mail do dono, pagamentos e aceites) fica em `privado.saloes_excluidos` por 5 anos e sai sozinho depois.

### Cobrança pelo Asaas (script 60)

O dono paga a assinatura pelo app, com Pix ou boleto, sem o admin registrar nada: a cobrança avulsa é criada 7 dias antes do vencimento (no mínimo com o vencimento de hoje), e o pagamento confirmado pelo Asaas registra o pagamento e avança o vencimento como o **Registrar pagamento** do admin, com a etiqueta **Asaas** no histórico. O registro à mão continua valendo; ao registrar, o admin é avisado se há uma cobrança aberta no Asaas.

**Ligar.** Na ordem: o script 60, os secrets das duas funções, publicar `cobrancas` e `asaas`, cadastrar o webhook e só então, no **SQL Editor** (o ambiente tem de ser o mesmo do `ASAAS_AMBIENTE`):

```sql
update privado.cobranca_pelo_asaas set ligada = true, ambiente = 'sandbox' returning ligada, ambiente;
```

Desligar é o mesmo `update` com `ligada = false`: o app volta a mostrar o **Como pagar** de antes, e as cobranças abertas continuam valendo no Asaas até vencer. Trocar o ambiente é recusado (`cobrancas_abertas`) enquanto houver cobrança aberta. Toda mudança fica no `registro_do_admin`.

**Testar sem esperar o vencimento** (só no projeto de teste). A cobrança só é criada quando o `definir_planos` já definiu o plano da próxima cobrança, e ele só conta o salão quando `contado_para` é diferente do vencimento. Para trazer o vencimento para perto, mude o vencimento, deixe o `contado_para` vazio e rode o `definir_planos` na mesma hora (nunca grave o `contado_para` à mão):

```sql
update privado.assinaturas a set status = 'ativa', vencimento = current_date + 5, dia_do_vencimento = extract(day from current_date + 5)::int, contado_para = null
from public.salao s where s.id = a.salao_id and s.slug = 'salao-exemplo' returning a.vencimento;
select privado.definir_planos(now());
select a.plano_da_proxima_cobranca, a.contado_para = a.vencimento as pronto_para_a_reserva
from privado.assinaturas a join public.salao s on s.id = a.salao_id where s.slug = 'salao-exemplo';
```

A cobrança sai na rodada seguinte do cron `cobrancas` (aos 15 minutos de cada hora), ou na hora com `select privado.chamar_cobrancas(s.id) from public.salao s where s.slug = 'salao-exemplo';`.

**Webhook no painel do Asaas** (Integrações → Webhooks): endereço da função `asaas`, o token do `ASAAS_WEBHOOK_TOKEN`, API v3, envio **não sequencial** (cada evento é conferido de novo no Asaas, então a ordem não importa, e um evento com problema não segura os outros) e os eventos de cobrança (`PAYMENT_*`) e de chave de API. O Asaas só aceita resposta 200: depois de 15 falhas seguidas a fila para e o `/admin` mostra o aviso. Para voltar, corrija a causa e reative a fila no mesmo lugar; a conferência de hora em hora já aplica os pagamentos que ficaram para trás.

**Só cobranças do app.** O webhook e a conferência de hora em hora só aplicam pagamento de cobrança criada pelo app: o id precisa existir em `privado.cobrancas_do_asaas` e o `externalReference` precisa ser o nosso id da cobrança, do mesmo salão e do mesmo cliente do Asaas. Cobrança criada à mão no painel do Asaas, ou de outro salão, só gera aviso no `/admin` e nunca muda assinatura.

**Faixa de avisos no `/admin`.** Pagamento que não confere, estorno, contestação, baixa manual no painel do Asaas, falha ao gerar a cobrança e os avisos da chave aparecem no topo do painel até alguém tocar em **Resolvido**. Estorno e contestação nunca desfazem o pagamento sozinhos: o admin decide.

**Chave de API.** O Asaas desativa a chave depois de 3 meses sem uso e a apaga depois de 6; a função `cobrancas` faz uma consulta por dia para mantê-la ativa. Quando o Asaas avisa que a chave vai vencer ou foi desativada, ou quando ela é recusada, o aviso aparece no `/admin`. Para trocar: gere a chave nova no painel do Asaas, troque o secret `ASAAS_API_KEY`, publique as duas funções de novo e confira a próxima rodada; só então apague a chave antiga no Asaas.

**Dados de cobrança.** O CPF ou CNPJ e o nome que o dono informa ficam em `privado.dados_de_cobranca`, fora da API, e só voltam mascarados para a tela. Saem com o salão na exclusão, e a função pede ao Asaas para apagar o cliente lá.

**Nome da marca.** O app lê o nome só de `src/utils/marca.js`; o banco, de `privado.marca`. Para trocar o nome, mude os dois e também `index.html`, `public/manifest.webmanifest` e `public/equipe.webmanifest`, que têm o nome escrito.

## 8. Backup

O plano grátis do Supabase não tem backup automático e pausa o projeto depois de 7 dias sem uso. A rotina fica num repositório **privado** à parte (GitHub Actions, todo dia de madrugada): faz o `pg_dump` com um usuário só de leitura (`06_usuario_backup.sql`, restrito pelo `50_usuario_backup_restrito.sql` e pelo `50b_usuario_backup_sem_leitura_total.sql` aos esquemas do app e aos logins, que saem por uma função do banco), com SSL conferido pelo certificado do Supabase, tranca o arquivo com `age` e guarda por 30 dias (o do dia 1º, por 6 meses). A mesma rotina chama a vitrine, o que impede a pausa. As fotos da galeria ficam fora do backup.

## 9. Conferência rápida depois de publicar

- A vitrine do salão abre pelo link e mostra os serviços.
- Um agendamento de teste feito pelo celular aparece ao vivo na Agenda do dono e depois é cancelado.
- O dono entra, sai e entra de novo; "Esqueci minha senha" manda o e-mail.
- No celular, "Instalar o app" coloca o ícone na tela inicial.
