# Banco de dados

Para quem programa no Marca Aí. O banco é o Postgres do Supabase, e **é ele que decide quem vê e quem altera cada dado** (RLS e permissões). O app só mostra o que o banco devolve.

## Esquemas

- **`public`**: as tabelas e as funções que o app chama pela API do Supabase.
- **`privado`**: funções de apoio e tabelas que ninguém lê pela API (lembretes, convites, lista de espera, controles contra abuso). Só o próprio banco e as Edge Functions, com a chave secreta, passam por ele.
- **`extensions`**: `btree_gist` e `pgcrypto`.

## Quem é quem

| Papel | O que pode |
|---|---|
| Visitante e cliente | Nenhuma tabela. Só funções: a vitrine do salão, horários livres, agendar (pela função `agendar`, com a verificação contra robôs), ver, cancelar e remarcar **com o código secreto** do agendamento, lista de espera, lembretes e avaliação. |
| Profissional | Os próprios agendamentos, horários e bloqueios; os clientes que atendeu ou cadastrou, com a ficha inteira; catálogo e dados do salão só para ler. |
| Dono | Tudo do próprio salão: agenda de todos, catálogo e preços, horários, equipe, configurações, Pix, remoção de dados de cliente. |

Regras gerais:

- **Vários salões:** todas as tabelas têm `salao_id`, e as chaves estrangeiras compostas `(salao_id, id)` impedem que um dado aponte para outro salão. Um login é profissional de um salão só.
- **Código secreto:** ao agendar, o cliente recebe um código aleatório uma vez; o banco guarda só o hash SHA-256. Sem o código, ninguém vê nem mexe no agendamento pela vitrine.
- **Funções `security definer`** sempre com `search_path = ''` e nomes completos; nenhuma função é liberada sem `grant` explícito.
- **Tempo real:** um gatilho manda um aviso sem dados (`{"tipo": "agendamentos"}`, por exemplo) no canal privado do salão; a tela recarrega pelas consultas de sempre. Nenhuma tabela entra na publicação do Realtime.
- **Avisos no celular da equipe (script 29):** o gatilho `avisar_equipe`, que roda no fim da transação, põe na fila `privado.avisos_da_equipe` um aviso quando o **cliente** agenda, remarca ou cancela (agendamento com código secreto, sem ninguém da equipe logado; o balcão não gera aviso). Recebem o profissional do atendimento, o anterior quando o cliente troca de profissional e o dono com `avisar_dono_de_todos`, só nos aparelhos de profissionais ativos do mesmo salão e da mesma conta. Depois que a gravação termina, o `pg_net` chama a função `lembretes` com `{"avisos": true}`, sem dado nenhum no corpo; ela pega a fila (`avisos_da_equipe_para_enviar`, só a chave secreta), envia e apaga os enviados e os aparelhos que o serviço de push recusar (410/404). Se a chamada falhar, o agendamento continua valendo e a rodada de 10 minutos da `lembretes` manda o que ficou. A equipe liga e desliga pelo próprio aparelho (`ligar_avisos_da_equipe`, `desligar_avisos_da_equipe`, `avisos_da_equipe_do_aparelho`); desativar o profissional ou trocar o login dele apaga os aparelhos. No máximo 300 avisos por salão por hora.

## Tabelas

### `public`

| Tabela | O que guarda |
|---|---|
| `salao` | Um por salão: link (`slug`), nome, descrição, endereço, WhatsApp, foto da capa (caminho no Storage), intervalo da agenda, antecedência mínima, até quando o cliente pode marcar (`prazo_para_agendar_dias`, 90 dias por padrão), prazo para cancelar, se a vitrine mostra a média das avaliações, se o dono recebe os avisos de todos os profissionais (`avisar_dono_de_todos`) e os dados do Pix. |
| `profissionais` | Equipe: nome, celular, foto, papel (`dono` ou `profissional`), ativo e o login ligado (`user_id`). |
| `categorias` | Grupos do cardápio. |
| `servicos` | Serviços: preço, tipo de preço (fixo, "a partir de", "sob consulta"), duração, ativo, ordem e prazo de retorno. |
| `servico_variacoes` | Tamanhos (curto, médio, longo), com preço e duração. |
| `profissional_servicos` e `profissional_variacoes` | Quem faz cada serviço e o preço próprio de cada profissional. |
| `horarios_trabalho` | Uma linha por intervalo de trabalho em cada dia da semana (o almoço é o espaço entre dois intervalos). |
| `horarios_especiais` | Intervalos de um dia específico, no lugar do horário da semana. |
| `bloqueios` | Folgas, férias e compromissos. |
| `clientes` | Nome, celular (único por salão, pode ficar vazio), observações (só a equipe vê) e marcas de remoção. |
| `agendamentos` | Horário, profissional, cliente, status (agendado, concluído, faltou, cancelado), valores, forma de pagamento, Pix e o hash do código secreto. |
| `agendamento_servicos` | Os serviços de cada agendamento, com o preço da época. |
| `fichas_do_atendimento` | Como foi feito, coloração e observações de cada atendimento. |
| `fotos_da_galeria` | Fotos dos trabalhos (só os caminhos; os arquivos ficam no bucket `galeria`). |
| `avaliacoes` | Nota de 1 a 5 e comentário de cada atendimento. |

### `privado` (fora da API)

| Tabela | O que guarda |
|---|---|
| `lembretes` | Inscrições de notificação de cada agendamento. |
| `lista_de_espera` | Quem espera vaga num dia lotado. |
| `retornos_avisados` | Quem já foi lembrado de voltar. |
| `pedidos_de_avaliacao` | Hash dos links de avaliação mandados pelo WhatsApp. |
| `convites` | Convites da equipe. |
| `envios_da_vitrine` | Controle contra agendamentos falsos (resumo da conexão, apagado depois de 1 dia). |
| `codigos_da_conta` | Códigos dos agendamentos guardados na conta opcional do cliente. |
| `aparelhos_da_equipe` | Celulares da equipe que recebem avisos (até 5 por pessoa), ligados ao profissional e à conta. |
| `avisos_da_equipe` | Fila dos avisos para a equipe: título, texto e link da Agenda, sem nome nem celular do cliente; sai depois de enviado, de 3 tentativas ou de 1 dia. |

## Restrições importantes

- `sem_conflito_de_horario`: dois agendamentos não cancelados do mesmo profissional não se sobrepõem.
- `intervalos_sem_sobreposicao`: horários de trabalho do mesmo dia não se cruzam.
- Preço vazio só em "sob consulta"; forma recebida só em atendimento concluído.
- O salão nunca fica sem dono ativo.
- Link do salão de 3 a 60 letras, fora da lista de links reservados; WhatsApp `55` + DDD + número; foto da capa só do Storage do próprio salão.
- `salao_prazo_para_agendar`: o cliente marca até 7, 15, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330 ou 365 dias à frente. O banco confere esse prazo em todo pedido do cliente (dias e horários livres, agendar, remarcar e lista de espera), também chamando a API direto; o balcão vai até 1 ano.

## Scripts

Cada script tem o teste de mesmo número (`teste_NN_*.sql`), quando ele existe. A issue de origem fica entre parênteses.

| Script | O que faz |
|---|---|
| `01_tabelas` | Cria as tabelas, as restrições e as chaves. |
| `02_dados_iniciais` | Dados de exemplo, só para os projetos de teste. |
| `03_seguranca` | RLS de todas as tabelas, papéis e as funções do cliente (vitrine, agendar, cancelar, remarcar). |
| `04_ajustes_seguranca` | A equipe lê agendamentos sem o hash do código. |
| `05_horarios_livres` | Horários e dias livres, para o cliente e para o balcão; a mesma regra vale para listar e para agendar. |
| `06_usuario_backup` | Usuário só de leitura para o backup. |
| `07_mais_pedidos` | "Mais pedidos" da vitrine. |
| `08_funcoes_do_salao` | Salvar serviço, ordem do cardápio e horários de trabalho de uma vez. |
| `09_tempo_real` | Avisos ao vivo para a Agenda (#30). |
| `10_limpar_dados_de_exemplo` | Limpeza única do primeiro salão (#46). |
| `11_dados_do_salao` | Modelo para preencher o primeiro salão, sem salvar os dados (#46). |
| `12_horario_especial` | Horário especial num dia (#50). |
| `13_remover_da_agenda` | Tirar cancelados da Agenda (#54). |
| `14_balcao_so_com_nome` | Agendar pelo balcão só com o nome (#57). |
| `15_pix` | Pix direto para a chave do salão (#31). |
| `16_lembretes` | Lembretes por notificação (#32). |
| `17_agendar_lembretes` | Chama a função `lembretes` a cada 10 minutos (#32). |
| `18_ficha_do_atendimento` | Ficha do atendimento (#33). |
| `19_galeria` | Galeria de trabalhos e regras do Storage (#34). |
| `20_lista_de_espera` | Lista de espera (#35). |
| `21_lembrete_de_retorno` | Hora de voltar (#36). |
| `22_avaliacoes` | Avaliação pós-atendimento (#37). |
| `23_equipe` | Equipe e convites pelo app (#47). |
| `24_protecao_da_vitrine` | Agendar só pela função com verificação contra robôs e limites por conexão (#44). |
| `25_login_do_cliente` | Conta opcional do cliente, por código no e-mail (#45). |
| `26_varios_saloes` | Vários salões: criar salão, link próprio e regras do salão (#48). |
| `27_avaliacoes_na_vitrine` | Média das avaliações na vitrine, ligada pelo dono (#65). |
| `28_prazo_para_agendar` | Até quando o cliente pode marcar, de 1 semana a 1 ano, escolhido pelo dono. |
| `29_avisos_para_a_equipe` | Avisos no celular da equipe quando o cliente agenda, remarca ou cancela pelo app. |

## Fuso e datas

Tudo é calculado no fuso do salão (`salao.fuso_horario`, `America/Sao_Paulo` por padrão). No app, datas e horas passam sempre pelas funções de `src/utils/fuso.js`.
