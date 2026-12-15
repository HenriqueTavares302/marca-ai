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
| Dono | Tudo do próprio salão: agenda de todos, catálogo e preços, horários, equipe, configurações, Pix, remoção de dados de cliente, despesas e o caixa. |

Regras gerais:

- **Vários salões:** todas as tabelas têm `salao_id`, e as chaves estrangeiras compostas `(salao_id, id)` impedem que um dado aponte para outro salão. Um login é profissional de um salão só.
- **Código secreto:** ao agendar, o cliente recebe um código aleatório uma vez; o banco guarda só o hash SHA-256. Sem o código, ninguém vê nem mexe no agendamento pela vitrine.
- **Funções `security definer`** sempre com `search_path = ''` e nomes completos; nenhuma função é liberada sem `grant` explícito.
- **Tempo real:** um gatilho manda um aviso sem dados (`{"tipo": "agendamentos"}`, por exemplo) no canal privado do salão; a tela recarrega pelas consultas de sempre. Nenhuma tabela entra na publicação do Realtime.
- **Avisos no celular da equipe (script 29):** o gatilho `avisar_equipe`, que roda no fim da transação, põe na fila `privado.avisos_da_equipe` um aviso quando o **cliente** agenda, remarca ou cancela (agendamento com código secreto, sem ninguém da equipe logado; o balcão não gera aviso). Recebem o profissional do atendimento, o anterior quando o cliente troca de profissional e o dono com `avisar_dono_de_todos`, só nos aparelhos de profissionais ativos do mesmo salão e da mesma conta. Depois que a gravação termina, o `pg_net` chama a função `lembretes` com `{"avisos": true}`, sem dado nenhum no corpo; ela pega a fila (`avisos_da_equipe_para_enviar`, só a chave secreta), envia e apaga os enviados e os aparelhos que o serviço de push recusar (410/404). Se a chamada falhar, o agendamento continua valendo e a rodada de 10 minutos da `lembretes` manda o que ficou. A equipe liga e desliga pelo próprio aparelho (`ligar_avisos_da_equipe`, `desligar_avisos_da_equipe`, `avisos_da_equipe_do_aparelho`); desativar o profissional ou trocar o login dele apaga os aparelhos. No máximo 300 avisos por salão por hora.
- **Avisos da lista de espera e do cliente (script 37):** o gatilho `avisar_equipe_da_espera` põe na mesma fila da equipe o aviso "Lista de espera" (dia, serviço e profissional, nunca o nome nem o celular) quando alguém entra na lista pela vitrine; recebem o profissional escolhido, ou quem faz os serviços quando é sem preferência, e o dono com `avisar_dono_de_todos`, com o link `/salao?data=...&espera=1`. Atualizar ou sair da lista não avisa. O gatilho `avisar_cliente_da_mudanca` (roda antes do `zerar_lembretes`, que apaga os lembretes do cancelado) copia para `privado.avisos_do_cliente` os aparelhos com lembrete ligado quando alguém da equipe logado remarca (o início muda) ou cancela um agendamento futuro; uma linha por aparelho e tipo em cada operação, por isso "Este e os próximos" dá um aviso só, com a quantidade. A função `lembretes` envia pela `avisos_do_cliente_para_enviar` (texto montado no envio, com o horário atual) e marca pela `marcar_avisos_do_cliente`, que no 404/410 apaga também os lembretes do aparelho. O próprio cliente, o SQL Editor e a troca só de profissional não avisam. No máximo 300 por salão por hora.
- **Concluir sozinho (script 38):** o `pg_cron` (`concluir-sozinho`, a cada 10 minutos) chama `privado.concluir_atendimentos_sozinho`, que conclui os agendados do salão com a opção ligada que terminaram depois de `concluir_sozinho_desde` e cujo prazo (`prazo_para_concluir`: 1 ou 3 horas depois do fim, ou 23:59 do dia no fuso do salão) passou, com o valor combinado ou a soma dos preços guardados (`valor_para_concluir`; a combinar, sob consulta e sem serviço ficam), sem forma recebida e com `concluido_sozinho_em`. É um `update` de status como o da equipe, então a comissão é registrada pelo gatilho de sempre; o Pix não é marcado como pago. Sair de concluído apaga a marca (`limpar_concluido_sozinho`). `mudar_status_agendamento` aceita também concluído → faltou (sem forma, com o valor de agendado). `atendimentos_para_concluir()` (só `authenticated`) devolve o total e até 100 dos últimos 30 dias que já terminaram e continuam agendados, sem os que o app ainda vai concluir; o dono vê todos e o profissional só os próprios.
- **Lista da Agenda e atendimento que já passou (script 40):** `agenda_em_lista(filtro, busca, profissional, depois_de_inicio, depois_de_id, limite)` (só `authenticated`) devolve os agendamentos do salão de quem está logado (o salão nunca vem por parâmetro), sem os removidos da Agenda: `proximos` (de agora em diante, do mais perto ao mais longe), `recentes` (dos últimos 30 dias, contados pelo dia no fuso do salão, até agora) e `todos` (os dois do mais novo ao mais antigo). Cada item traz data, hora, cliente, serviços, profissional, status e valor. A busca pelo nome ignora acentos e maiúsculas (`privado.texto_para_busca`, sem extensão) e o celular precisa de 2 números ou mais; `%`, `_` e barra valem como letra comum. Páginas de até 50 por chamada, seguindo do último item recebido (início e id), sem repetir nem pular, inclusive com dois atendimentos no mesmo horário; `tem_mais` diz se há mais. O dono vê todos ou filtra por profissional; o profissional só os próprios. Registrar o que já passou: `salao_registrar_atendimento` (só `authenticated`) cria pelo mesmo caminho do balcão, só para um início que já passou e de até 30 dias atrás no fuso do salão (`nao_passou`, `muito_antigo`), e na mesma transação chama `mudar_status_agendamento` para concluído (com valor e forma, `recebimento_invalido`) ou faltou (`status_invalido`): a comissão sai pelo gatilho de sempre, com o percentual do dia do registro, e se algo falhar nada fica gravado. Horário ocupado continua recusado; sem código secreto, não gera lembrete, aviso para a equipe ou para o cliente, nem aviso da lista de espera (o gatilho `sair_da_espera_ao_agendar` só vale para agendado futuro). `salao_horarios_passados(itens, profissional, data)` dá os horários livres que já começaram, de até 30 dias atrás; `conferir_encaixe` aceita o passado (até 30 dias, `muito_antigo`) e avisa com `passou`. O balcão comum recusa `ja_passou` só quando o atendimento já terminou, então o encaixe de agora continua valendo. A profissional registra e vê só a própria agenda; o dono, de qualquer um. A vitrine continua recusando o passado.
- **Lista de espera opcional (script 39):** com `salao.oferecer_lista_de_espera` desligado, o gatilho `conferir_lista_de_espera_ligada` (antes de gravar em `privado.lista_de_espera`) recusa com `lista_de_espera_desligada` qualquer entrada nova, também a repetida pelo upsert; quem já estava continua até o dia passar.
- **Despesas e caixa (script 30):** só o dono lê `despesas` e `despesas_fixas` (o profissional recebe a lista vazia) e só grava pelas funções `salvar_despesa`, `apagar_despesa` e `parar_despesa_fixa`, que recusam o profissional com `sem_permissao` e ids de outro salão com `nao_encontrado`. O banco confere tudo de novo, também quando a API é chamada direto: descrição de 2 a 80 letras, valor maior que zero e até R$ 100.000,00 com no máximo 2 casas, data de até 5 anos atrás a 1 ano à frente, forma (dinheiro, Pix, débito, crédito, boleto) e categoria (produtos, aluguel, contas, impostos, salários, outros) da lista; as próprias tabelas também recusam valor fora da faixa. Despesa que se repete: só para uma data de até 31 dias antes ou depois de hoje; a despesa salva é o primeiro lançamento, e o `pg_cron` roda `privado.lancar_despesas_fixas()` todo dia às 00:05 de Brasília (`despesas-fixas`, `5 3 * * *`), lançando os meses que chegaram no mesmo dia (29, 30 e 31 caem no último dia dos meses mais curtos; até 24 meses atrasados de uma vez). `lancada_ate` guarda o último mês lançado, então rodar de novo não duplica e uma despesa lançada que o dono apaga não volta. Parar (`parada_em`) não apaga o que já foi lançado; para mudar o valor, para e cria outra. `resumo_do_caixa(de, ate)` (só o dono, até 366 dias) devolve entradas (soma do valor final dos atendimentos concluídos do salão, inclusive de profissionais desativados, no fuso do salão), saídas, saldo e saídas por categoria. Despesas não geram aviso de tempo real.
- **Agendamento que repete (script 31):** uma série é uma linha em `series` (só o salão e a frequência: `semanal`, `2_semanas`, `3_semanas`, `4_semanas` ou `mensal`), e cada data é um agendamento normal com `serie_id`; a chave composta `(salao_id, serie_id)` impede ligar um agendamento à série de outro salão. A equipe só lê `series`; quem grava são as funções, que valem só para a equipe (nada para o cliente), com o profissional só na própria agenda e o dono em qualquer uma:
- **Aniversário do cliente (script 32):** `clientes.aniversario_dia` e `aniversario_mes`, só dia e mês, sem o ano. Os dois vazios ou os dois preenchidos; a restrição `aniversario_valido` recusa data que não existe (31/02, 31/04) e aceita 29/02. A equipe grava direto na tabela, como o nome e o celular (`grant insert, update` só nessas colunas), e a política de `clientes` vale igual: o dono vê e altera todos; o profissional, só os que atendeu ou cadastrou. A lista de aniversariantes é uma leitura comum de `clientes` (sem função nova), e o app calcula hoje e os próximos 7 dias no fuso de São Paulo; em ano que não é bissexto, 29/02 conta como 28/02. `remover_dados_do_cliente` também apaga o aniversário.
  - `previa_da_repeticao` devolve as datas e a situação de cada uma (`livre`, `ocupado`, `bloqueado`, `folga`, `fora_do_expediente`, `ja_passou`, `muito_distante`);
  - `repetir_agendamento` copia cliente, profissional, serviços, preços, observação e duração para cada data livre;
  - `salao_criar_agendamento_repetido` cria o primeiro e as repetições na mesma transação.
  
  O pedido de repetição é `{"frequencia", "vezes"}` (2 a 52, contando com o primeiro) ou `{"frequencia", "ate"}`, e vale no máximo até 1 ano a partir de hoje (`repeticao_muito_longa`). `mensal` cai no mesmo dia do mês; 29, 30 e 31 vão para o último dia dos meses mais curtos.

  Horário ocupado e bloqueio sempre ficam de fora; folga e fora do expediente só entram com `p_marcar_fora`. O banco recalcula tudo e não confia na prévia: uma data ocupada no meio do caminho volta em `pulados`, e se nenhuma der certo nada é gravado (`nenhuma_data_livre`). Repetir um agendamento que ainda tem próximos agendados na série é recusado (`ja_repete`); repetir o último começa uma série nova.

  `cancelar_este_e_os_proximos`, `previa_da_remarcacao` e `salao_remarcar_agendamento` mexem no agendamento e, com `p_proximos`, nos seguintes da mesma série que ainda estão agendados e não passaram. "Este e os próximos" move todos pela mesma diferença no horário local; o que não cabe fica onde estava e volta em `pulados`. Os que já passaram nunca mudam. `salao_remarcar_agendamento` também troca o profissional (recalcula os preços pelos dele e o valor do Pix ainda não pago) e vale para qualquer agendamento da equipe, com ou sem série.

  Os lembretes no celular do cliente seguem o gatilho `zerar_lembretes` do script 16: remarcar zera os envios e o lembrete passa a valer para o horário novo; cancelar apaga o lembrete. As cópias da série não têm código secreto, então não aparecem no app do cliente nem têm lembrete; só o agendamento original da vitrine continua lá, e cancelar por lá cancela só ele. O limite de agendamentos futuros por celular da vitrine (`criar_agendamento`, quando o salão escolhe um, script 44) não conta os agendamentos de série.

## Tabelas

### `public`

| Tabela | O que guarda |
|---|---|
| `salao` | Um por salão: link (`slug`), nome, descrição, endereço, WhatsApp, foto da capa (caminho no Storage), intervalo da agenda, antecedência mínima, até quando o cliente pode marcar (`prazo_para_agendar_dias`, 90 dias por padrão), prazo para cancelar, se a vitrine mostra a média das avaliações, se o dono recebe os avisos de todos os profissionais (`avisar_dono_de_todos`), as horas que a Agenda da equipe mostra (`agenda_desde` e `agenda_ate`, vazias = só o expediente), se conclui sozinho os atendimentos (`concluir_sozinho`: `1h`, `3h` ou `fim_do_dia`, vazio = desligado, e `concluir_sozinho_desde`, gravado pelo banco ao ligar), se oferece a lista de espera aos clientes (`oferecer_lista_de_espera`, ligada por padrão) e os dados do Pix. |
| `profissionais` | Equipe: nome, celular, foto, papel (`dono` ou `profissional`), ativo e o login ligado (`user_id`). |
| `categorias` | Grupos do cardápio. |
| `servicos` | Serviços: preço, tipo de preço (fixo, "a partir de", "sob consulta"), duração, ativo, ordem e prazo de retorno. |
| `servico_variacoes` | Tamanhos (curto, médio, longo), com preço e duração. |
| `profissional_servicos` e `profissional_variacoes` | Quem faz cada serviço e o preço próprio de cada profissional. |
| `horarios_trabalho` | Uma linha por intervalo de trabalho em cada dia da semana (o almoço é o espaço entre dois intervalos). |
| `horarios_especiais` | Intervalos de um dia específico, no lugar do horário da semana. |
| `horarios_abertos` | Períodos abertos para os clientes num dia só (**Abrir horário**, script 49), somados ao expediente daquele dia: profissional, data, início, fim e quem abriu. A equipe só lê (o dono todos, o profissional os próprios); grava só pelas funções. |
| `bloqueios` | Folgas, férias e compromissos. O `motivo` é o texto da equipe; o `motivo_para_cliente` (folga, férias, feriado, compromisso, curso ou outro) é o único que a vitrine usa. |
| `clientes` | Nome, celular (único por salão, pode ficar vazio), observações (só a equipe vê), aniversário (dia e mês, opcional) e marcas de remoção. |
| `agendamentos` | Horário, profissional, cliente, status (agendado, concluído, faltou, cancelado), valores, o valor combinado à mão (`valor_combinado`) ou "a combinar" (`valor_a_combinar`), forma de pagamento, Pix, o hash do código secreto, a série (`serie_id`), quando repete, quando o app concluiu sozinho (`concluido_sozinho_em`), quando foi feito (`criado_em`), de onde veio (`origem`: `app` ou `balcao`; vazio nos antigos sem código) e quando o horário foi trocado (`remarcado_em`, desde o script 48). |
| `series` | Agendamentos que repetem: o salão e a frequência. As datas são os agendamentos com o mesmo `serie_id`. |
| `agendamento_servicos` | Os serviços de cada agendamento, com o preço da época. |
| `fichas_do_atendimento` | Como foi feito, coloração e observações de cada atendimento. |
| `fotos_da_galeria` | Fotos dos trabalhos (só os caminhos; os arquivos ficam no bucket `galeria`). |
| `avaliacoes` | Nota de 1 a 5 e comentário de cada atendimento. |
| `despesas` | O que o salão pagou: descrição, valor, data, forma de pagamento, categoria e, quando veio de uma despesa que se repete, qual. |
| `despesas_fixas` | Despesas que se repetem todo mês: valor, dia do mês, último mês lançado e quando o dono parou. |
| `regras_de_comissao` | Percentual de comissão de cada profissional: o padrão (sem serviço) e o de cada serviço que tem outro percentual. |
| `comissoes` | A comissão de cada atendimento concluído, calculada no dia da conclusão e guardada (percentual, base e valor de cada serviço); não muda quando a regra muda. |
| `pagamentos_de_comissao` | Comissões marcadas como pagas: profissional, período, valor, quantidade de atendimentos e a despesa lançada, se houver. |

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
| `avisos_do_cliente` | Fila dos avisos para o cliente com lembrete ligado quando a equipe remarca ou cancela: aparelho, tipo, agendamentos e horário, sem nome nem celular; sai depois de enviado, de 3 tentativas ou de 1 dia. |

## Restrições importantes

- `sem_conflito_de_horario`: dois agendamentos não cancelados do mesmo profissional não se sobrepõem.
- `intervalos_sem_sobreposicao`: horários de trabalho do mesmo dia não se cruzam.
- Preço vazio só em "sob consulta"; forma recebida só em atendimento concluído; `concluido_sozinho_em` também só em concluído (`concluido_sozinho_so_se_concluido`).
- `concluir_sozinho_com_data`: `concluir_sozinho` e `concluir_sozinho_desde` vazios ou preenchidos juntos.
- O salão nunca fica sem dono ativo.
- Link do salão de 3 a 60 letras, fora da lista de links reservados; WhatsApp `55` + DDD + número; foto da capa só do Storage do próprio salão.
- Comissão: percentual de 0 a 100 com até 2 casas; uma regra por profissional e serviço (o padrão é a regra sem serviço). Só atendimento concluído gera comissão, sobre o valor cobrado, dividido entre os serviços pelo preço guardado. Atendimento de comissão já paga não muda de status, valor ou profissional pela equipe até o dono desfazer o pagamento. O profissional só lê as próprias comissões.
- Valor combinado: de R$ 0,00 (cortesia) a R$ 100.000, com até 2 casas; nunca junto com "a combinar". Enquanto o atendimento está agendado, um gatilho mantém o `valor_total` igual ao combinado (vazio quando é "a combinar"), também ao remarcar, voltar para agendado e repetir. Editar um concluído muda o `valor_total` (Faturamento e Caixa) e recalcula a comissão com os percentuais do dia em que foi concluído.
- Prazo para cancelar ou remarcar pelo app (`cancelamento_minimo_minutos`): qualquer número de minutos a partir de 0, conferido por `cancelar_agendamento`, `remarcar_agendamento` e pelo `pode_alterar` de Meus agendamentos. A tela oferece até a hora do horário, 30 minutos, 1, 2, 4 e 12 horas, 1 e 2 dias antes.
- `salao_prazo_para_agendar`: o cliente marca até 7, 15, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330 ou 365 dias à frente. O banco confere esse prazo em todo pedido do cliente (dias e horários livres, agendar, remarcar e lista de espera), também chamando a API direto; o balcão vai até 1 ano.

## Scripts

Cada script tem o teste de mesmo número (`teste_NN_*.sql`), quando ele existe. A issue de origem fica entre parênteses. O `teste_45_prazo_de_30_minutos.sql` não tem script: confere o prazo de 30 minutos para cancelar e remarcar, que o banco já aceitava. Por isso o script seguinte é o 46.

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
| `17_agendar_lembretes` | Chama a função `lembretes` a cada 10 minutos (#32), desde a v1.26.0 pelo `privado.pedir_lembretes` do 52. |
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
| `30_despesas` | Despesas do salão, despesas que se repetem todo mês (lançadas pelo `pg_cron`) e o caixa do Resumo. |
| `31_repetir_agendamento` | Agendamento que repete (toda semana, a cada 2, 3 ou 4 semanas ou todo mês), remarcar pela equipe e "só este ou este e os próximos". |
| `32_aniversario_do_cliente` | Aniversário do cliente (dia e mês), lista de aniversariantes pela leitura comum de `clientes` e remoção do aniversário junto com os dados do cliente. |
| `33_comissoes` | Comissões por profissional: percentual padrão e por serviço, cálculo ao concluir o atendimento, relatório por período e "Marcar como paga" com despesa em Salários (pode desfazer). |
| `34_editar_agendamento` | Editar o agendamento depois de marcado: valor (desconto, cortesia ou a combinar), serviços, cliente e observação, com a comissão do concluído recalculada. |
| `35_resumos_no_banco` | Atendimentos e último atendimento de cada cliente e serviços já usados, calculados no banco, para a lista de Clientes e o cardápio do salão não pararem nas 1000 linhas que a API devolve por vez. |
| `36_agenda_fora_do_expediente` | Horas que a Agenda da equipe mostra (`agenda_desde` e `agenda_ate`, de meia em meia hora, as duas vazias ou as duas preenchidas), gravadas só pelo dono. A vitrine e as regras do cliente não mudam. |
| `37_avisos_da_espera_e_do_cliente` | Aviso no celular da equipe quando um cliente entra na lista de espera pela vitrine, e aviso no celular do cliente (só com lembrete ligado) quando a equipe remarca ou cancela o horário, com um aviso só para "Este e os próximos". Fila `privado.avisos_do_cliente`, fora da API. |
| `38_concluir_sozinho` | Concluir sozinho os atendimentos agendados que terminaram (1 hora, 3 horas ou no fim do dia), ligado pelo dono, pelo `pg_cron` a cada 10 minutos; lista dos que faltam concluir na Agenda; Faltou direto de um concluído. |
| `40_lista_e_atendimento_passado` | Agenda em lista (Próximos, Recentes e Todos, com busca e páginas) e registro de um atendimento que já passou, até 30 dias atrás, como concluído ou falta. |
| `39_lista_de_espera_opcional` | Opção do dono para oferecer ou não a lista de espera; desligada, o banco recusa entrar na lista e a vitrine mostra o convite para pedir encaixe pelo WhatsApp. |
| `41_motivo_do_dia_fechado` | Motivo para o cliente em cada bloqueio (os que já existem ganham a categoria pelo texto da equipe) e o motivo do dia fechado no `dias_abertos`: o dia em que nenhum profissional possível atende (sem expediente, bloqueio do dia inteiro ou expediente todo bloqueado) vem fechado com `motivo`, e com o profissional escolhido também `outros_atendem`. Nunca manda o texto da equipe, horários do bloqueio ou quantos agendamentos há. |
| `42_avisos_dos_horarios` | O `horarios_livres` da vitrine passa a mandar `pausas` (no máximo 3 pedaços de bloqueio de 1 hora ou mais, já cortados no horário de trabalho, com a categoria e se começam no início ou vão até o fim do expediente; em "Sem preferência", só onde nenhum candidato atende), `candidatos` (só o número de profissionais que fazem os serviços) e `antecedencia` (só hoje, quando a antecedência esconde algum horário: o primeiro horário possível e os minutos). Nunca o texto da equipe, o horário real do bloqueio ou dados de agendamentos. A agenda da equipe não muda. |
| `43_fechar_horarios` | Categoria `ocupado` no motivo para o cliente, usada pelo atalho **Fechar horários** da Agenda (até 20 horas): para a vitrine é só horário ocupado, sem pausa nem motivo, e as funções do 41 e do 42 a ignoram, então o dia nunca fica fechado por ela, só lotado. O gatilho `conferir_bloqueio` recusa bloqueio novo feito pela equipe (ou com início, fim ou profissional mudados) por cima de agendamento marcado (`tem_agendamento_no_periodo`), pegando antes a mesma trava da linha do salão do agendar da vitrine, e recusa bloqueio de mais de 365 dias e atalho de mais de 20 horas (`bloqueio_longo_demais`). |
| `44_limite_de_agendamentos` | Agendamentos futuros por cliente pela vitrine: `salao.limite_de_agendamentos_futuros` (vazio = sem limite, o padrão de todos os salões; ou 1, 2, 3, 5 ou 10), escolhido só pelo dono e nunca enviado pela vitrine. `criar_agendamento` só conta os agendamentos futuros do celular quando há limite e recusa com `limite_de_agendamentos_N`. A verificação contra robôs, os limites por conexão e do salão, a remarcação e o balcão não mudam. |
| `46_fusivel_de_100_por_hora` | O fusível do salão (`privado.conferir_limites_da_vitrine`, script 24) passa de 30 para 100 agendamentos pelo app por hora, contando os últimos 60 minutos (`agenda_movimentada`). A função é recriada igual, com as mesmas permissões (ninguém da API executa; só o `agendar_pela_vitrine` chama). Continuam iguais os 10 por hora por conexão, os limites da lista de espera, a verificação contra robôs, o limite de agendamentos futuros do 44 e o balcão, que não conta. |
| `47_limite_por_conexao` | O limite por conexão da vitrine (`privado.conferir_limites_da_vitrine`) passa de 10 para 50 agendamentos por hora, contando os últimos 60 minutos (`muitos_pedidos`); a lista de espera continua com 10 entradas por conexão por hora. A função é recriada igual, com as mesmas permissões (ninguém da API executa; só o `agendar_pela_vitrine` e o `esperar_pela_vitrine` chamam). Continuam iguais o fusível de 100 por hora no salão, os limites da lista de espera, a verificação contra robôs, o limite de agendamentos futuros do 44 e o balcão, que não conta. Decisão do salão: uma pessoa sozinha consegue marcar mais agendamentos falsos antes de ser barrada. |
| `48_marcado_em` | Colunas `agendamentos.origem` (`app` ou `balcao`) e `remarcado_em`, que a equipe só lê. O gatilho `marcar_origem` (antes de criar) grava `app` quando o agendamento nasce com código secreto (vitrine) e `balcao` sem código (balcão, registro do que já passou, repetição), e nunca aceita origem ou remarcação vindas de fora. O gatilho `marcar_remarcacao` (antes de alterar) grava `remarcado_em` sempre que o início muda (cliente, equipe, "Este e os próximos") e mantém a origem e a remarcação anterior nas outras mudanças. Os antigos com código ficaram `app`; os sem código ficaram sem origem, porque a troca de cliente na edição apaga o código. `agendamento_para_o_cliente` passa a mandar só `criado_em` a mais (nunca a origem nem a remarcação). Nada é ordenado pelo `criado_em`. |
| `49_abrir_horario` | Tabela `horarios_abertos` e o atalho **Abrir horário** da Agenda: um período fechado (fora do expediente, no almoço ou num dia sem expediente) fica aberto para os clientes só naquele dia, somado ao expediente (o horário da semana ou o especial, que não muda). `privado.turnos_do_dia` passa a juntar os abertos aos turnos de sempre, por isso vitrine, balcão, encaixe, pausas e motivos usam a mesma regra; sem abertos, o resultado é igual ao de antes. `motivo_do_dia_fechado` só diz `sem_expediente` ou `profissional_sem_expediente` quando não há horário aberto no dia. `abrir_horario(profissional, data, início, duração)` (dono qualquer um, profissional só a própria agenda; de 5 min a 12 h, de 5 em 5 min, terminando até 23:55; de hoje até 1 ano; no máximo 6 por profissional e dia; recusa `ja_esta_aberto` quando o período já é todo expediente) devolve os bloqueios que continuam no período. `fechar_horario_aberto(id)` (dono ou o próprio) recusa `tem_agendamento_no_periodo` só quando há cliente marcado no pedaço que deixa de ser expediente ao fechar. As permissões de `turnos_do_dia` e `motivo_do_dia_fechado` ficam iguais (o script confere e para se mudarem). |
| `50_usuario_backup_restrito` | Parte 1 da restrição do `backup_leitura` do 06: `select` em `public` e `privado`, com as tabelas e sequências novas desses dois esquemas liberadas sozinhas (privilégios padrão do `postgres`), e a função `privado.logins_para_o_backup()` (security definer, só o `backup_leitura` executa), que devolve `auth.users` e `auth.identities` em JSON, com os códigos pendentes (confirmação, nova senha, troca de e-mail ou celular, reautenticação) vazios. O Supabase não deixa repassar a entrada no esquema `auth`, por isso os logins saem pela função. Mantém o `pg_read_all_data`, para o backup não quebrar enquanto a rotina nova não está no ar. Para antes de mudar qualquer coisa se o usuário não existir ou se a função não devolver todos os logins. |
| `50b_usuario_backup_sem_leitura_total` | Parte 2: tira o `pg_read_all_data` do `backup_leitura` e limita a 2 conexões. Rodar só depois de a rotina de backup que usa a função do 50 dar certo; para sem mudar nada se o 50 não rodou. Depois dele, sessões, tokens, Vault, `cron`, `storage`, `realtime` e o próprio esquema `auth` ficam sem acesso. Volta atrás: `grant pg_read_all_data to backup_leitura;`. |
| `51_revisao_de_seguranca` | Revisão de segurança, num bloco só (não roda de novo). A média da vitrine conta só avaliações de atendimentos concluídos pela equipe. Fusível: o 100º agendamento da hora avisa os donos no celular, no máximo a cada 6 horas (`privado.avisos_do_fusivel`), e `aviso_do_fusivel()` mostra o aviso ao dono por 24 horas. A lista de espera ganha o limite de 50 entradas por hora no salão (`lista_movimentada`). `esperar_pela_vitrine` recebe os códigos do aparelho e recusa com `ja_na_lista` o celular que já está na lista do dia por outro aparelho. Balcão: o profissional que agenda um cliente que não via gera um aviso para os donos, uma vez por cliente e profissional (`privado.clientes_avisados_do_balcao`). `remover_dados_do_cliente` apaga também as observações dos agendamentos. `ligar_avisos_da_equipe` não deixa tomar o aparelho de outra pessoa com chaves diferentes. `convite_preparar` aceita o e-mail de uma conta que nunca foi usada (`conta_sem_uso`). |
| `52_assinatura_dos_lembretes` | Os pedidos do banco para a função `lembretes` (cron e avisos) vão assinados com a `lembretes_chave` do Vault: horário, nonce e HMAC-SHA256 do corpo, que valem 5 minutos e uma vez só (`usar_nonce_dos_lembretes`, só `service_role`; nonces em `privado.nonces_dos_lembretes`, apagados depois de 1 hora). Nenhum segredo passa mais pela fila do `pg_net`. |

## Fuso e datas

Tudo é calculado no fuso do salão (`salao.fuso_horario`, `America/Sao_Paulo` por padrão). No app, datas e horas passam sempre pelas funções de `src/utils/fuso.js`.
