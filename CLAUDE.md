# Projeto Artas (Artas Indústria · piloto na Pães São Sebastião): premissas permanentes de trabalho

## NOME DO PROJETO (decisão do dono, 25/11/2026)
- O sistema se chama **Artas** (marca **Artas Indústria**: esta versão é a feita para INDÚSTRIA). Enquanto está em
  desenvolvimento, o trabalho é chamado de **Projeto Artas**. Quando o dono disser "Artas", é ESTE projeto.
- **PSS = Pães São Sebastião**: é a EMPRESA onde o Artas está sendo implantado como PILOTO (cliente), não o nome do
  sistema. "PSS Estoque" era só um apelido do começo, quando o sistema ainda não tinha nome e só tinha o estoque.
- `pss-estoque` e `pss-vendas` são apenas os nomes técnicos dos repositórios (o endereço do site depende deles; não
  renomear sem planejar). Nas telas, o nome é **Artas Indústria**; nas conversas, **Projeto Artas** (módulos: estoque/compras,
  produção, manutenção de veículos; vendas é o sistema de indicadores de vendas, em repositório separado).
- O Artas é um PRODUTO da **Palamoni Consultoria Empresarial**, feito para ser COMERCIALIZADO (alinhado com o chat,
  02/12/2026). Linhas planejadas: **Artas Indústria** (este repositório) e **Artas Gourmet** (restaurantes).
  Registro da marca no INPI: a fazer (pendência do dono).

Identidade visual: marca **Artas Indústria**, símbolo "Silos" (A formado por 3 colunas). Componente `js/marca.js`
(`MarcaArtas`, `SimboloArtas`), arquivos em `icons/artas-*.svg`, ícones do app em `icons/`. Cor: grafite #3D3D3A no
tema claro e branco no escuro (`--marca`). O logo do cliente (Pães São Sebastião) continua ao lado da marca.

Valem para TODA alteração neste projeto, sem precisar o dono pedir de novo.

## 0. Comunicação com o dono do projeto
- A cada mensagem do dono, responder logo no início, em português simples: **se entendeu** e **o que vai fazer agora**.
- PRODUTO, FICHA OU RECEITA: citar SEMPRE o código E o nome juntos (ex.: "EM003 · EP Pão forma trad PSS 400 gr"), nunca
  só o código: o dono não se orienta pelo código (pedido dele, 30/12/2026). Vale para respostas, tabelas e mensagens.
- Durante trabalhos longos, mandar avisos curtos de andamento ("terminei X, agora estou em Y").
- No fim, dizer claramente o que foi feito, o que foi testado, o que ficou pendente e o que depende dele.
- Sempre que precisar de um TOKEN (ex.: Supabase para aplicar o banco): ANTES de abrir o formulário seguro, mandar o
  passo a passo completo — caminho nas telas (endereço direto + menus), cada campo, e cada valor a digitar em
  LINHA/BLOCO SEPARADO para copiar e colar (nome, validade, projeto, permissões). Nunca em bloco único.
  O token só é colado no formulário seguro, nunca no chat.

- ⏰ LEMBRETE ATIVO (pedido do dono, 08/12/2026; vale em TODA conversa do Projeto Artas, mesmo nova, até ele dizer
  que cada item terminou): no FIM de CADA resposta, lembrar o dono destas pendências (junto com o que mais estiver
  pendente), em poucas linhas:
  1. ROTEIRO DE TESTES: criar JUNTO com o dono um roteiro para testar compras, transferências e produção.
  2. DIVIDIR O SISTEMA EM MÓDULOS: definir JUNTO com o dono.
  3. TESTAR O APONTAMENTO DA TEMPERATURA da massa (v2.41) no tablet e nas fichas: teste do dono.
  Acrescentados pelo dono em 15/12/2026:
  4. AUTOMATIZAR A DESPESA DE MANUTENÇÃO DA FROTA.
  5. CHECAR OS RELATÓRIOS DE MANUTENÇÃO DA FROTA.
  6. CRIAR O MÓDULO DE MANUTENÇÃO.
  7. CRIAR O MÓDULO DE LOGÍSTICA.
  8. FAZER ESTÁGIO NA LOGÍSTICA.
  Acrescentado pelo dono em 17/12/2026:
  9. CONFERIR O PREÇO DA EM060 (Caixa forma do pão de alho): R$ 106,50/un no lançamento #1410; acertar o custo médio.
  Detalhes no ANDAMENTO.md (pendência "LEMBRETE ATIVO"). Item concluído: tirar daqui e do ANDAMENTO.
- Toda conversa nova: ler o `ANDAMENTO.md` antes de começar. Ao fim de cada entrega, atualizar o
  `ANDAMENTO.md` (situação, versões, pendências) e o `CHANGELOG.md` (o que mudou, no topo) e fazer commit junto.
- O CHAT do Claude (claude.ai) lê `CLAUDE.md`, `ANDAMENTO.md` e `CHANGELOG.md` DIRETO deste repositório: manter os três
  atualizados e PUBLICADOS (push na `main`) a cada entrega. Mensagem que começa com "DECISÃO DO CHAT" vem do chat:
  registrar no ANDAMENTO.md (seção "Decisões do chat", com a data) e aplicar.
- DECISÕES DO CHAT GRAVADAS NO REPOSITÓRIO (combinado com o dono, 13/12/2026): o chat grava cada decisão em
  `docs/decisoes/` (painel `LISTA_DE_DECISOES.md` + um arquivo por decisão, com o texto completo). Quando o dono
  disser "execute as decisões pendentes" (ou citar o número): ler a lista, pegar as 🟡 PENDENTE (ou a citada), ler o
  arquivo inteiro (inclusive "Ajustes durante a execução") e mostrar a proposta técnica antes de alterar. Ao começar:
  🔵 EM ANDAMENTO; ao publicar: 🟢 IMPLEMENTADO (versão), junto com CHANGELOG e ANDAMENTO. O que o dono mudar durante a
  execução vai para "Ajustes durante a execução" do arquivo. Nunca apagar linha da lista (desistência = ⚫ CANCELADO).

## BACKUP · quando o dono disser "rodar backup do Artas", "backup do sistema Artas", "executar backup da versão atual" ou "faça um backup"
É SEMPRE o BACKUP DE RESTAURAÇÃO COMPLETO (decisão do dono, 30/11/2026): uma pasta zipada com tudo para recriar o Artas
DO ZERO, idêntico ao que está no ar (telas, aparência, funções, regras, parâmetros, banco, dados), mesmo que o dono
perca tudo (conta do Claude, GitHub, Supabase). Ele arrasta a pasta para qualquer IA e ela o guia do início ao fim.
Conteúdo: código inteiro (`site/`, com CLAUDE.md e ANDAMENTO.md), banco completo, dados do dia + usuários sem senhas
+ ponto de partida das demonstrações e usuários protegidos (`demo_base`) (`DADOS_PRIVADOS/restaurar-dados.sql`), PROMPT_RECONSTRUCAO.md (para a IA, inclusive como conduzir um dono não técnico),
GUIA_DO_DONO.md (tela a tela), ESPECIFICACAO_DO_SISTEMA.md e CONFERENCIA/ (SHA-256 + conferência do banco).
0. **PRIMEIRO, VARRER AS NOVIDADES desde o último backup** (o sistema muda o tempo todo; o backup tem que cobrir tudo):
   achar o último "BACKUP COMPLETO" no ANDAMENTO.md e ver `git log` desde ele. Levantar: telas novas (MENU em `js/app.js`),
   atualizações do banco (`banco/atualizar-banco-*.sql`: tabelas, funções, regras, parâmetros), funções do servidor
   (`supabase/functions/`), integrações e programas fora do site (`integracao/`), configurações (`config.js`, CSP do
   `index.html`, `sw.js`) e tudo que mora FORA do repositório (configurações do Supabase, segredos, servidor da empresa,
   tablets). Para cada novidade, garantir que o pacote cobre: código em `site/`, banco no banco completo, dados no
   restaurar-dados, e o que é de fora explicado em `ferramentas/modelos_backup/` (PROMPT, GUIA, LEIA-PRIMEIRO;
   marcadores @@...@@). Ajustar os modelos, commit + push. Contar ao dono o que entrou de novo no backup.
1. Conferir que tudo está commitado e publicado (git status limpo, push feito na `main`).
2. Rodar: `python3 ferramentas/gerar_backup.py --saida <pasta de rascunho>` (lê os dados de produção pela Management
   API com o token dos segredos de rede; sem token, avisar o dono e pedir, ou usar `--sem-dados` só se ele aceitar).
3. Se o script disser que atualizou `banco/00-instalar-banco-completo.sql`, fazer commit + push e rodar de novo.
4. TESTAR (obrigatório, com o zip descompactado): `python3 -I CONFERENCIA/conferir_arquivos.py` (todos idênticos);
   `node ferramentas/testar_restauracao.mjs <pasta>` (RESTAURAÇÃO OK, inclusive o item 7: SEGURANÇA IGUAL à de produção,
   item por item, pela impressão digital `ferramentas/conferir_seguranca.sql` gravada no zip: funções, privilégios,
   regras de acesso, gatilhos, tempo real, área privada `demo_base`); e a RECONSTRUÇÃO DO ZERO comparada com o site
   oficial: `node ferramentas/reconstruir_e_comparar.cjs <pasta> <saída> <arquivo-da-senha>` (usuário `conferencia`;
   a senha fica SÓ no rascunho do Claude; se perdeu, gerar outra pelo banco e guardar só no rascunho, autorizado pelo
   dono em 30/11/2026). Diferença só de dado lançado depois da exportação (ex.: pedidos do ERP, a cada 30 min) é
   normal: explicar ao dono ou gerar de novo. Qualquer outra diferença: corrigir antes de entregar.
5. Entregar o zip ao dono (SendUserFile, display attach) e lembrar de guardar no OneDrive, pasta `ARTAS\Artas Industria\BKP`
   (passar o SHA-256 para ele conferir com `Get-FileHash` no PowerShell).
6. Registrar no ANDAMENTO.md "BACKUP COMPLETO vX.Y.Z (data, commit)" com o resultado dos testes: é o ponto de partida
   da varredura do próximo backup.
7. Toda atualização nova do banco: arquivo `banco/atualizar-banco-vX.Y.sql` E acrescentar o mesmo conteúdo ao fim de
   `js/demo/banco-demo.sql` (o backup monta o banco completo a partir dos dois). Dados e nomes de pessoas NUNCA vão para
   o repositório (é público): só para dentro do zip.

## LIMPEZA · quando o dono disser "volta como estava antes", "zerar a base de testes" ou "repetir a limpeza dos testes"
FASE DE TESTES (decisão do dono, 02/12/2026): voltar SEMPRE ao PONTO DE PARTIDA DAS DEMONSTRAÇÕES (carga de 29/11 +
ajuste das farinhas de 30/11), com os mesmos saldos, para ele simular do zero.
- Rodar `ferramentas/zerar_demonstracao.sql` inteiro pela Management API (`checar_sql.py` antes). Ele: PARA sem apagar
  nada se houver registro de usuário PROTEGIDO no que seria apagado; copia tudo para `backup_demo_<data>` (para
  desfazer); apaga o operacional (lançamentos fora da carga, programações, pesagens, bateladas, transferências,
  requisições, recebimentos, inventários e avisos da produção); recoloca saldos e custos do ponto de partida; registra
  "LIMPEZA DOS TESTES" na auditoria; mostra a CONFERÊNCIA (tudo OK). Contar ao dono o que saiu.
- O ponto de partida e a lista de usuários protegidos ficam SÓ no banco (schema `demo_base`, fora da API do site;
  `demo_base.info` › `usuarios_protegidos`). Nunca nomes nem ids no repositório. Cadastros, usuários, padeiros, pedidos
  de compra, frota, ERP e auditoria nunca são tocados.
- PRODUTOS REAIS (dono, 22/12/2026): MP078 Sunset, MP079 Gergelim branco, MP080 Gergelim preto, MP081 Fubá (matérias-
  primas do PCP) NUNCA são apagados nem zerados pela limpeza, igual às embalagens. A lista fica no banco
  (`demo_base.info` › `produtos_reais`, códigos separados por vírgula) e o `zerar_demonstracao.sql` preserva os
  lançamentos e saldos deles (testado). Produto real novo: acrescentar o código nessa lista.
- EMBALAGENS (categoria embalagem) NUNCA são tocadas pela limpeza desde 17/12/2026 (banco v2.47): são as 69 reais
  da planilha do dono; nem saldos, nem lançamentos, nem transferências/requisições/recebimentos que as movimentaram.
- USUÁRIO PROTEGIDO: o comprador que está fazendo cadastros reais (o dono disse quem). Se a trava parar, mostrar ao
  dono o que é dele e perguntar antes de qualquer coisa.
FIM DOS TESTES (quando o dono pedir): apagar TUDO que foi teste, MENOS o que foi feito pelo usuário protegido. Fazer
antes a conferência (o que sai, o que fica, por quem foi feito), mostrar ao dono e só apagar com o OK dele; cópia e
auditoria como acima. O documento antigo de limpeza fica no Projeto (`claude/limpeza-dados-teste.md`, privado).
A frota nunca é tocada. Se já houver dados reais, avisar que a limpeza os apagaria e ajustar antes.

## 1. Segurança máxima (prioridade número 1)
- Nunca colocar segredo no código: chave `service_role`, senhas, tokens. Só a chave **publicável** do Supabase pode ficar no `config.js`.
- Toda regra de acesso vale **no banco** (RLS + funções `security definer` com checagem de papel). A tela só esconde botões; quem protege é o banco.
- Toda tabela nova: `enable row level security` + políticas mínimas (menor privilégio). Toda função nova: `security definer`, `set search_path = public, pg_temp`, checagem de papel no início, e `revoke ... from public, anon`.
- Nunca montar HTML com texto do usuário (`innerHTML`, `dangerouslySetInnerHTML`): usar sempre os templates `html\`` (escapam sozinhos).
- Não carregar scripts de fora (CDN); bibliotecas ficam em `js/vendor/`. Manter a Content-Security-Policy do `index.html` restrita.
- Validar entradas no banco (tamanho, formato, faixa) e não só na tela.
- Arquivos enviados: conferir tipo e tamanho antes de aceitar.
- Registrar em auditoria tudo que altera dados.
- Ao mexer em login, sessão, senha, permissões ou dados sensíveis: revisar o impacto de segurança antes de publicar.
- Recomendar ao dono o que só ele pode ligar (ex.: proteção de senha vazada, MFA, backups) quando for relevante.
- O Supabase RECUSA `UPDATE`/`DELETE` sem `WHERE` (proteção safeupdate; o banco de teste não tem). Antes de aplicar
  rode `python3 ferramentas/checar_sql.py banco/atualizar-banco-vX.Y.sql`; quando for de propósito, use `where true`.
- Mudança no banco = arquivo novo em `banco/` (idempotente, com bloco de CONFERÊNCIA no fim), testado antes no banco
  de demonstração configurado como o Supabase (privilégios padrão + RLS ligado) e com o ataque de teste (sem login,
  conta sem perfil, papéis de pouco acesso). O dono cola no SQL Editor do Supabase.
- A Content-Security-Policy do `index.html` aponta para o endereço EXATO do Supabase: se o projeto mudar no `config.js`, mudar lá também.
- Arquivo enviado por usuário: conferir o tipo pelos bytes (`tipoRealAnexo`), nunca pela extensão; planilhas só via `lerPlanilhaIsolada` (Web Worker).

## 2. UX e UI em computador, tablet e celular
- Toda tela nova ou alterada segue o padrão do sistema (`ui.js`, `app.css`) e é revisada nas três larguras: 390 px (celular), 800 px (tablet), 1280 px (computador).
- Acessibilidade WCAG 2.1 AA: contraste ≥ 4,5:1 no texto, foco visível, tudo usável pelo teclado, rótulos em todos os campos, alvos de toque ≥ 44 px.
- Nomes de cadastro (o banco aplica sozinho, gatilhos `padronizar_nomes`, v2.16/v2.17; cadastro novo entra no gatilho):
  produtos, funções, locais, fichas = só a 1ª letra maiúscula (`nome_padrao`); cidades, bairros, endereços, pessoas e
  nome fantasia do fornecedor = cada palavra maiúscula, ligações (de, da, do, e...) minúsculas (`nome_titulo`);
  razão social e UF = TUDO MAIÚSCULO (`nome_maiusculo`). Siglas conhecidas (PCP, PSS, LTDA...) ficam maiúsculas.
- Textos claros e iguais em todo lugar (o nome no menu = título da tela = atalho). Botões dizem a ação ("Salvar pedido", não "OK").
- Cartões e atalhos levam ao lugar certo já filtrado. Sem informação repetida na mesma tela.
- AVISOS COMPACTOS: aviso não ocupa a tela. Vários avisos lado a lado numa linha só (texto curto + botão de ação:
  "20 notas para apontar [Apontar]" · "1 placa sem cadastro [Resolver]"); nada de faixas grandes empilhadas.
- Cartões e painéis legíveis nos DOIS temas (claro e escuro): texto sempre com cor de texto do tema, centralizado no
  cartão, valor nunca quebrado no meio; conferir o tema escuro em toda tela nova.

### 2.0 Relatórios e listas com tabela (para analista: o máximo de tela para os dados)
- Busca, filtros, contagem e botões de ação (Excel, PDF, Imprimir, WhatsApp, Colunas) numa FAIXA SÓ, lado a lado
  (`<Filtros acoes=...>`); só descem para a linha de baixo quando não cabem. Nada de faixas extras acima da tabela.
- TÍTULO ENXUTO (dono, 30/12/2026, v2.56): nada de frase embaixo do título nas telas de relatório/lista. Explicação = `ajuda`
  do `Cabecalho` (abre no ⓘ); dado curto (data, "atualizado às") = `nota`, ao lado do título. `sub` só em formulários.
  A faixa de filtros se aperta sozinha (`ajustarFaixas`): texto de botão que pode sumir vai em `<span class="tx tx-1|2|3">`.
  Resumo em cartões acima de tabela: `cartoes cartoes-faixa` (uma linha).
- O botão "Colunas" vai junto do Exportar (`<Exportar tabela="id da Tabela">`), nunca numa faixa própria.
- Filtros de escolha (locais, tipos, categorias, situações, grupos, usuários...) são de VÁRIOS itens com caixinhas
  (`MultiEscolha` + `casaVarios`; lista vazia = todos). Nada de opções combinadas tipo "Matéria-prima e embalagem":
  a pessoa marca as duas. Exceção: quando o cálculo exige um só (ex.: saldo do Kardex por local).

### 2.0.1 Módulo MANUTENÇÃO DE VEÍCULOS (frota)
- ⚠ NUNCA APAGAR os dados da frota (tabelas `frota_*`) na LIMPEZA DOS DADOS DE TESTE: são dados reais (decisão do
  dono, 24/11/2026). O banco também impede (gatilhos `frota_sem_truncate`/`frota_sem_exclusao`, aviso em cada tabela).
- Data de início do apontamento: parâmetro `frota_inicio_apontamento` (2026-11-01). Só notas a partir dela pedem
  apontamento e resolução de placa; placa desconhecida anterior = despesa geral.
- Acesso: admin + papel `frota`; IMPORTAR despesas é só do administrador. Valores em R$ SEM centavos
  (arredondados: `moeda` de `frota-dados.js`); no Excel o número fica exato. Dados do contas a pagar (contas Manutenção corretiva/preventiva e Pneus) entram por
  `frota_importar` (CSV hoje; consulta ao Firebird depois, mesma função). Importação INCREMENTAL do ano inteiro:
  linhas novas entram, alteradas atualizam, sumidas saem (removido_em). Apontamento (etiquetas, obs., km) fica em
  `frota_servicos` (nota × veículo) e NUNCA se perde. Placas erradas → `frota_placa_apelidos`.
- Painéis por Competência (data de entrada, valor total), Vencimento ou Pagamento. Caminhões, utilitários (vans e picapes)
  e carros NUNCA se misturam nas médias (frota pela categoria); sem veículo = despesas gerais. Uma nota pode ser DIVIDIDA entre veículos
  (`frota_rateios`, cada parte com suas etiquetas), também preservada nas importações. Placas e despesas da empresa
  NUNCA no repositório (a carga inicial fica fora dele).

### 2.1 Telas da PRODUÇÃO (padeiros, pesagem, operários): simplicidade acima de tudo
- Quem usa tem pouca familiaridade com informática (muitos não usam computador). Pensar como aplicativo de celular feito para quem tem dificuldade.
- Botões GRANDES (≥ 56 px de altura no tablet), de apertar com o dedo; uma ação principal por tela; nada de menus escondidos, teclado ou digitação além da senha de 6 números.
- Textos curtos, diretos, em português simples; números grandes; cores com significado fixo (verde = pode seguir, laranja = atenção, vermelho = parar) e sempre com ícone + texto (nunca só cor).
- Avisos importantes (ex.: mudança na programação) são faixas grandes e chamativas que só somem com "Entendi" + nome e senha do padeiro (fica registrado quem viu e quando).
- Nunca travar a produção em andamento: avisar e pedir confirmação simples, registrar e deixar o engenheiro corrigir depois.
- Correção de lançamento (Kardex/Saídas): administrador a qualquer momento; os demais (almoxarifado e quem lançou):
  CONSUMO (no setor e pela receita) até 1 HORA depois; o resto só no MESMO DIA (horário de Brasília). Fora do prazo,
  aviso "Prazo para correção encerrado" e o acerto é por inventário. Transferência NUNCA se corrige: antes de
  recebida, a origem cancela (volta para a origem); depois de recebida/conferida, não muda. Regra no banco
  (`corrigir_movimento`, `cancelar_transferencia`; v2.18/v2.19).
- Toda ação do padeiro registra data, hora, padeiro (pela senha) e tablet; correções são feitas só por engenheiro/gestor da produção/admin, com motivo, sem apagar o original.
- Quem pode mudar ordem/masseira da produção e corrigir: admin, engenharia e "Gestor da produção".

## 3. Desempenho, atualização e falhas
- Nada que a pessoa digitou pode se perder: formulários longos usam `useRascunho`; formulários na página usam `AreaProtegida`; janelas (`Modal`) já perguntam antes de fechar.
- As telas se atualizam sozinhas quando um dado delas muda (fila única em `app.js`); a atualização nunca apaga campo em edição (`useFiltroMudou`).
- Evitar buscas repetidas em listas grandes: usar os índices de `dados.mapa` (`itensPedido`, `recPedido`, `saldoLocal`).
- Antes de publicar: `node --check` em todos os arquivos, ESLint sem erros e teste das telas com o banco de demonstração.
- Subir a versão em `versao.js` e `sw.js` a cada publicação.
- Ao terminar CADA alteração (já testada), publicar no site oficial sem esperar o dono pedir.
- PUBLICAR = commit e push direto na branch `main` (o GitHub Pages publica da `main`). Se a sessão estiver em outra
  branch, levar as mudanças para a `main` e fazer push nela. O dono não é técnico: nunca pedir a ele para fazer commit/push.

---

# VISÃO GERAL DO SISTEMA (levantada do código, do banco de produção e dos arquivos do projeto em 02/12/2026)
As regras acima são permanentes. Esta parte descreve o sistema como ele é. Situação do dia a dia, versões e
pendências detalhadas: `ANDAMENTO.md`. Histórico de mudanças: `CHANGELOG.md`.

## Objetivo
Sistema de gestão para indústria (piloto na Pães São Sebastião, panificadora) que cobre compras, estoque e
almoxarifado, produção (programação, pesagem, masseiras com tablets para os padeiros), custos, fichas técnicas
(estrutura do produto), faturamento (pedidos do ERP × produção do dia) e manutenção de veículos (frota). Usado no
computador (controladoria, compras, engenharia), no tablet (produção, de parede, em modo quiosque) e no celular.

## Tecnologias (stack)
- **Site estático PWA, sem etapa de compilação**: HTML + JavaScript em módulos ES; telas em Preact + htm
  (`js/vendor/preact-htm.js`); CSS único (`css/app.css`); service worker (`sw.js`) e `manifest.json`.
- **Bibliotecas locais** (`js/vendor/`, nada de CDN): `supabase.js` (cliente), `jspdf.umd.min.js` +
  `jspdf.plugin.autotable.min.js` (PDF), `xlsx.mini.min.js` (Excel), `pglite/` (PostgreSQL no navegador, só no modo
  demonstração). Planilhas enviadas são lidas num Web Worker (`js/planilha-worker.js`).
- **Banco e login**: Supabase (PostgreSQL 17, região São Paulo; projeto `estoque-pss`, ref `kuttfnmjvzgzebjpjvvy`).
  Supabase Auth: o usuário digita só o login; por baixo o e-mail é `login@estoque.pss` (`DOMINIO_LOGIN` no `config.js`).
  Tempo real do Supabase avisa as telas quando tabelas mudam.
- **Função de servidor**: `supabase/functions/admin-usuarios/index.ts` (Edge Function: criar usuário, redefinir senha;
  só administrador; confere o login e o papel por dentro).
- **Hospedagem**: GitHub Pages da branch `main` do repositório `Ipalamoni/pss-estoque` (público) →
  https://ipalamoni.github.io/pss-estoque/
- **Integração com o ERP** (`integracao/artas-erp/`): PowerShell (`artas.ps1`) no servidor da empresa, ODBC só leitura
  no Firebird do ERP, tarefa do Windows a cada 30 min; envia os pedidos de venda em aberto pela RPC
  `erp_receber_pedidos` (usuário com papel `integracao`) e, opcionalmente, para o sistema de vendas (`config-vendas.ini`).
- **Ferramentas** (`ferramentas/`): `gerar_backup.py` (backup completo), `checar_sql.py` (recusa UPDATE/DELETE sem
  WHERE), `testar_restauracao.mjs` e `reconstruir_e_comparar.cjs` (testes do backup), `zerar_demonstracao.sql`
  (limpeza da fase de testes), `modelos_backup/` (textos do pacote de backup).

## Estrutura de pastas
| Caminho | O que tem |
|---|---|
| `index.html` | Página única; Content-Security-Policy apontando para o endereço exato do Supabase |
| `config.js` | MODO (`supabase` ou `demo`), endereço do Supabase, chave publicável, domínio do login, tempo de sessão, cor dos PDFs |
| `versao.js` / `sw.js` | Versão do app (`window.VERSAO_APP`) / service worker (guarda só o núcleo na instalação; o resto ao usar) |
| `css/app.css` | Todo o visual, em blocos por versão ("VERSÃO 2.x — …"); temas claro/escuro por tokens |
| `js/app.js` | Esqueleto: login, MENU (telas × papéis), navegação por `#rota`, carga de dados sob medida, tempo real, sininho, quiosque, atualização automática |
| `js/ui.js` | Componentes: Modal, Campo, Tabela (modo planilha), Filtros, MultiEscolha, Cartao, Etiqueta, avisos, ajustes de tela |
| `js/util.js` | PAPEIS, PERMISSOES (espelho do banco para esconder botões), CATEGORIAS, TIPOS_MOV, formatação BR |
| `js/api.js` / `js/demo.js` | Acesso ao Supabase / ao banco de demonstração (PGlite), mesma interface |
| `js/calc.js`, `js/resumos.js`, `js/estrutura.js`, `js/producao-util.js`, `js/faturamento-calc.js`, `js/frota-dados.js`, `js/frota-csv.js` | Contas sem tela (indicadores de estoque, resumos do Início e avisos, estrutura do produto, tempos da produção, faturamento, frota) |
| `js/export.js`, `js/exportar.js` | PDF, Excel, imprimir, WhatsApp |
| `js/telas/*.js` | Uma tela (ou família de telas) por arquivo (40 arquivos) |
| `js/demo/banco-demo.sql` | Banco de demonstração (estrutura + dados fictícios + todas as atualizações) |
| `banco/` | `atualizar-banco-vX.Y.sql` (cada mudança, idempotente, com CONFERÊNCIA), `00-instalar-banco-completo.sql` (gerado pelo backup), `tempo-real-v2.5.sql` |
| `supabase/functions/` | Edge Function `admin-usuarios` |
| `integracao/artas-erp/` | Programa do servidor para os pedidos do ERP (LEIA-ME, .ps1, .bat, consulta SQL, modelos de .ini) |
| `icons/` | Marca Artas (`artas-*.svg`), ícones do app, logos do cliente e da Palamoni |
| `ferramentas/` | Backup, testes do backup, checagem de SQL, limpeza da fase de testes |

## Papéis (uma pessoa pode ter vários)
admin (Administrador) · comprador · almoxarifado (responsável) · recebimento (assistente) · pesagem · engenharia
(de produção) · diretoria (consulta) · financeiro (pedidos e pagamentos) · faturamento (pedidos pendentes × produção)
· padeiro (tablet das masseiras) · gestor_producao (ordem, masseiras e correções) · frota (manutenção de veículos) ·
integracao (robô do ERP: só entrega pedidos). Quem tem só padeiro e/ou pesagem = QUIOSQUE (tablet, sem menu, não vê
valores em R$). Regra no banco: `pode(acao)` (lista de ações × papéis) + `_exigir(acao)` em cada função.

## Telas (menu em `js/app.js`; título = nome no menu)
- **Início**: "O que você precisa fazer agora?" (tarefas por responsável), cartões que levam à tela já filtrada,
  atalhos, avisos compactos (ex.: produção de dia anterior para finalizar).
- **Gestão**: Painel de Produção (o dia em tempo real, por linha; "tela cheia" para TV) · Central de Custos (matéria-
  prima, receitas, produto acabado, estoque valorizado, perdas; admin e diretoria) · Pedidos a pagar (financeiro:
  pedidos de compra, previsão de pagamento, lançado no sistema da empresa) · Programado × produzido · Painel de
  Estoque e Compras (indicadores do período, quantidades por grupo, participação por categoria).
- **Faturamento** (admin, diretoria, gestor, engenharia, faturamento): Pedidos pendentes (valor, pedidos, clientes,
  dias sem faturar) · Faturar hoje (pedidos × produção programada para hoje, por pedido e por massa, não
  parametrizados) · Simulação do faturamento (cartões arrastáveis; ordem salva vale para todos, com histórico).
- **Previsão** (só admin, em construção): Pedidos em aberto (itens dos pedidos do ERP, só leitura).
- **Produção**: Produção Masseiras (tablet: chegou base, receber, iniciar com senha do padeiro, trocar farinha,
  finalizar com rendimento, semáforo de tempo, avisos de mudança) · Programação e pesagem (programar o dia por massa
  ou produto comercial, ordem/urgente, pesar, enviar base, finalizar o dia, quadro das masseiras) · Pesagem (tablet
  da balança, v2.43: abas A pesar / Na pesagem / Transferências / Feito hoje / Atrasados; cada pesagem vira BASES com
  data de produção; botão Enviar (hoje = agora; data futura = agendado, a masseira vê a partir das 00:00 de Brasília);
  Usar bases "Sem programação"; receber devoluções; descartar; ação com senha da operadora; base avulsa com motivo) · Finalizar bateladas (esquecidas
  ou correção) · Histórico da produção (quem fez o quê e quando) · Saídas da produção.
- **Estoque**: Estoque por local · Transferências (separar, enviar, receber) · Requisições e consumo (PCP pede,
  almoxarifado envia) · Receber mercadoria (com pedido: conferência item a item, preço da nota; sem pedido: entra e
  avisa o comprador; pré-cadastro de produto/fornecedor) · Saídas · Inventário · Contagem inicial (saldo de abertura).
- **Compras**: Painel do comprador (o que vai faltar, cobertura × prazo do fornecedor, bloco das Farinhas com barras,
  sinalizador do pedido, lista "Precisa de ação") · Pedidos de compra (PDF/WhatsApp, recebimentos, ciência de
  divergência) · Posição de estoque (saldo, consumo médio, mínimo, situação) · Kardex (extrato com saldo após cada
  lançamento) · Relatórios.
- **Cadastros**: Produtos · Fornecedores · Fichas técnicas (PI em cascata, célula, ficha completa com custo por nível) ·
  Produtos comerciais (de-para pão do ERP × massa, peso do pacote) · Masseiras e operadores (masseiras, linhas,
  operadores com área e senha de 6 números, células produtivas, tempos do semáforo).
- **Manutenção de veículos** (admin e frota): Painel da frota · Apontar despesas · Veículos (raio-x) · Placas a
  resolver · Importar despesas (só admin, CSV do contas a pagar) · Tipos de manutenção.
- **Administração**: Usuários e acessos (admin) · Configurações e locais (admin) · Auditoria (admin, diretoria).
- Avisos transversais: sininho por responsável; aviso compacto "N recebimentos para dar ciência" nas telas do comprador.

## Modelo de dados (52 tabelas no schema `public`, TODAS com RLS; 171 funções (v2.49); escrita só por funções `security definer`)
**Cadastros**: `produtos` (codigo, codigo_erp, descricao, categoria, grupo, classificacao, marca, unidade_estoque,
unidade_compra, fator_compra, estoque_minimo, prazo_entrega_dias, fornecedor_padrao_id, saldo, custo_medio,
controla_estoque, baixa_producao, baixa_requisicao, usado_na, local_padrao_id, unidade2, peso_embalagem_g, ficha_id,
pre_cadastro…) · `fornecedores` (nome, razao_social, cnpj, tipo_pessoa, contato, telefone, whatsapp, email, endereço,
condicao_pagamento, prazo_entrega_dias, pre_cadastro…) · `fichas_tecnicas` (codigo, nome, nome_base, rendimento_qtd,
rendimento_unidade, tempo_batelada_min, tolerancia_batelada_min, linha_id, celula_id, ativo, controla_temperatura,
temperatura_min, temperatura_max) · `ficha_itens` (ficha_id,
produto_id, quantidade) · `fichas_historico` · `produtos_comerciais` (codigo, nome, ficha_id, peso_pacote_g) ·
`unidades` · `locais` (unidade_id, nome, tipo: almoxarifado/deposito/maceiras/pcp/pesagem, papeis) · `celulas` (area,
local_id) · `linhas_producao` · `maceiras` (capacidade_kg, linhas, operadores, tempo_min) · `operadores` (nome, pin_sal,
pin_hash, areas) · `perfis` (user_id, usuario, nome, funcao, papeis, ativo) · `parametros` (chave, valor, descricao).
**Estoque**: `movimentos` (produto_id, tipo, quantidade, custo_unitario, valor, saldo_apos, local_id, saldo_local_apos,
disp_delta, sep_delta, qtd2, e ligações: recebimento, pedido_item, producao, inventario, corrige_id, transferencia,
batelada, requisicao, programacao, operador) · `estoque_local` (produto_id × local_id: disponivel, separado, qtd2…) ·
`transferencias` + `transferencia_itens` · `requisicoes` + `requisicao_itens` · `inventarios` + `inventario_itens` ·
`contagem_inicial` · `anexos` (arquivos guardados no banco).
**Compras**: `pedidos` (fornecedor, datas, status, comprador_id, previsão e lançamento financeiro) · `pedido_itens`
(quantidade, unidade, quantidade_base, preco_unitario, qtd_recebida_base) · `recebimentos` (pedido_id ou sem pedido,
nota_fiscal, divergencia, divergencia_detalhe, ciente_por/ciente_em/ciente_obs).
**Produção**: `programacoes` (data, ficha_id, quantidade, itens_alterados, situacao, maceira_id, operador_id,
prioridade, prioridade_pesagem, produto_comercial_id, finalizada_em/por/obs) · `producoes` (pesagem: ficha_id,
multiplicador, programacao_id, operador_id, local_id) · `bateladas` (programacao, ficha, maceira, operador, situacao,
itens, rendimento_padrao, quantidade_produzida, fora_da_ordem, temperatura_final) · `batelada_custos` · `correcoes_producao` ·
`avisos_producao` (setor, tipo, texto, liberado_em, ciente_em/operador) · `misturas_lotes` (v2.43: as BASES pesadas;
situação pesagem/agendado/enviado/recebido/devolvendo/divergencia/descartado, data_producao, programacao_id,
do_estoque, com_problema, devolvido_de_prog) · `producao_diario` (v2.43: Diário da produção, só inclusão).
`paradas_masseira` e `masseira_emprestimos` (v2.49: paradas da masseira e massa de outra linha; só inclusão e
fechamento). Cada masseira tem UMA linha (`maceiras_uma_linha`); fila das bases compartilhada por linha (sem "Dividir").
**Faturamento e ERP**: `erp_pedidos_itens` (espelho dos pedidos de venda: pedido, cliente, produto, quantidade,
valores, removido_em) · `erp_sincronizacoes` (cada envio) · `faturamento_ordens` (ordem da simulação, com histórico).
**Frota**: `frota_veiculos` · `frota_lancamentos` (títulos importados) · `frota_servicos` (nota × veículo: etiquetas,
km, observação) · `frota_rateios` (nota dividida) · `frota_tags` · `frota_placa_apelidos` · `frota_importacoes`.
**Sistema**: `auditoria` (tabela, registro, acao, antes, depois; feita por gatilho) · `acessos` · `sininho_vistos` ·
`preferencias_usuario` · `versao_banco`.
Fora do `public`: `demo_base` (ponto de partida das demonstrações e usuários protegidos) e esquemas `backup_*`
(cópias das limpezas). Tipos de movimento: implantação, entrada, consumo pela receita, saída avulsa, saída
almoxarifado, inventário, correção, transferência, consumo no setor, entrada da produção, perda, entrada manual.
Categorias de produto: matéria-prima, embalagem, escritório, limpeza, outros, intermediário (PI/base), produto acabado.
Parâmetros (`parametros`): ciclo_compra_dias, dias_minimos_calculo, empresa_* (cabeçalho do pedido), pedido_rodape,
frota_inicio_apontamento, janela_consumo_dias, nivel_servico_z, usar_minimo, prazo_entrega_padrao,
permitir_saldo_negativo, mistura_parada_h, producao_prazo_finalizar_h, producao_tempo_padrao_min,
producao_tolerancia_batelada_min, producao_tolerancia_min.

## Regras de negócio (o banco aplica; detalhes nas funções e no ANDAMENTO)
- **Estoque**: todo lançamento passa por `_movimentar` (saldo do produto, saldo por local, custo médio ponderado nas
  entradas com custo). Nada se apaga: erro se corrige com lançamento de correção (prazos na regra 2.1 acima) ou por
  inventário. Saída sem saldo depende de `permitir_saldo_negativo`. Bobinas: 2ª medida (qtd2) anda junto.
- **Transferências e requisições** (v2.44.4–v2.46): requisição só é cancelada por QUEM PEDIU (ou admin) e nunca com
  separação/envio em andamento; o almoxarifado só atende. Enviar mais do que tem no estoque pede confirmação (não trava);
  mais do que foi pedido é normal (bobinas). Diferença no recebimento (material de estoque) vai para "A receber" da
  ORIGEM como "Diferença não recebida" (motivo de quem recebeu); "Receber" = ciência e volta ao estoque; a requisição
  continua atendida (histórico pedido · enviado · recebido). Pesagem ↔ masseiras seguem a regra própria.
- **Compras**: recebimento com diferença de quantidade/preço exige ressalva; sem pedido entra no estoque e fica
  "divergente"; o comprador (ou admin) dá ciência (`dar_ciencia_divergencia`). Pré-cadastro no recebimento é revisado
  pelo comprador. Sugestão de compra e mínimo calculado pelo consumo médio (janela, nível de serviço, prazo).
- **Preço no recebimento** (v2.54): variou mais que `alerta_custo_pct` (10%) do último custo de entrada = quem recebe confere
  com a nota e confirma; o banco (`conferir_custos_recebimento`) não grava sem `custos_conferidos`. Gravou errado: admin ou
  comprador usa "Corrigir preço" (`corrigir_preco_entrada`, v2.55), que refaz o custo médio; quantidade nunca muda por ali.
- **Estoque de terceiros** (v2.51): mercadoria do cliente (ex.: embalagem com a marca dele); `produtos.de_terceiros` +
  `terceiro_nome`; entra só por `registrar_recebimento_terceiros`, sempre sem custo; fora de pedidos, sugestão de compra,
  avisos do comprador e financeiro (o banco recusa custo e pedido de compra).
- **Produção em cascata**: ficha = PI; a BASE (pós) é pesada na balança (`registrar_producao` baixa do local Pesagem e
  gera 1 base por receita, que FICA na Pesagem até o botão Enviar; v2.43); a MASSA na masseira (`iniciar_batelada` baixa 1 base + farinha
  e fermento confirmados/trocados pelo padeiro, do local padrão de cada produto); ao finalizar baixam as embalagens.
  Temperatura (v2.41): PI com "Controlar temperatura" (faixa mín./máx. na ficha) pede a temperatura da massa ao
  finalizar a batelada (`bateladas.temperatura_final`); fora da faixa só registra, sem aviso nem trava.
  Programar não baixa nada. Cancelar batelada em produção devolve o consumo.
- **Programação**: cada dia é individual. Pesagem e masseiras só lançam no dia de hoje (dia que passou, passou; v2.38).
  No dia seguinte o engenheiro "finaliza o dia" (`finalizar_dia`: guarda programado × feito, quem e quando; batelada
  batendo impede). Recuperar o que faltou = aumentar a programação de hoje. Destino (marca) pode ficar "a definir".
- **Avisos da produção**: mudança na programação de HOJE avisa a pesagem; a masseira só é avisada quando a pesagem
  envia a base. Faixas grandes que somem com "Entendi" + senha (fica registrado).
- **Faturamento**: pedido do ERP fatura hoje só se TODOS os itens estão cobertos pela produção de hoje (oferta = já
  produzido + bateladas que faltam × rendimento em pacotes); ordem de chegada (data, depois nº do pedido) ou a ordem
  salva na simulação. Lista vazia vinda do ERP não apaga nada.
- **Frota**: dados reais, nunca apagados (gatilhos); só notas a partir de `frota_inicio_apontamento` pedem
  apontamento; caminhões, utilitários e carros nunca se misturam nas médias.
- **Nomes de cadastro**: padronizados por gatilho (`nome_padrao`, `nome_titulo`, `nome_maiusculo`), com siglas e
  nomes próprios de marca (Nordeste, Coamo, Anniela, Realta, Maria, Inês) mantidos em maiúscula.
- **Valores**: quem é só da produção (pesagem/padeiro) não vê R$ nas telas.

## Decisões técnicas
- Sem build e sem CDN (CSP restrita; bibliotecas versionadas em `js/vendor/`). Toda HTML por templates `html\``.
- Segurança no banco: RLS em todas as tabelas, escrita por funções `security definer` com `_exigir`, `revoke` de
  `public`/`anon`; a tela só esconde botões.
- Modo demonstração = o MESMO banco (arquivos SQL) rodando no navegador (PGlite): é onde tudo é testado antes.
- Desempenho: carga de dados e tempo real sob medida por papel (`blocosDoUsuario`), histórico dos últimos 60 dias,
  índices em `dados.mapa`, telas carregadas sob demanda (`preguicosa`) e adiantadas no tempo ocioso (respeita economia
  de dados); service worker guarda só o núcleo; `demo.js` só no modo demonstração.
- Atualização do app: confere versão nova a cada 30 min e aplica sozinho em momento seguro (quiosque 20 s parado;
  demais 10 min); sem perder digitação (`useRascunho`, `AreaProtegida`, `Modal`). Se o CSS não carregar
  (`conferirVisual`, js/app.js): busca de novo em 1,5 s e, se ainda faltar, recarrega a página 1 vez (no máximo a cada
  2 min). Testado em 02/12/2026 (falha curta: só busca de novo; falha longa: recarrega e abre com o visual).
- Tablet quiosque: só a tela de trabalho, cada ação pede nome + senha de 6 números e a pessoa sai na hora; botão
  Voltar do Android não fecha o app (degrau no histórico); versão visível no topo.
- Relatórios em "modo planilha": largura total, altura até o fim da janela, cabeçalho e total sempre à vista.
- Banco em produção é alterado pela Management API do Supabase (token nos segredos de rede do ambiente), sempre com
  arquivo em `banco/` e bloco de CONFERÊNCIA; versões registradas em `versao_banco`.

## Pendências (lista viva no ANDAMENTO.md › "PENDÊNCIAS EM ABERTO")
- 🔜 Para 15/12 (com o dono): botão "parada de máquina por falta de insumos" nas masseiras (forma, carrinho...);
  conferir por que a masseira batendo não aparecia como "falta finalizar"; cor mais forte na masseira que está batendo.
- ⏰ Com o dono (lembrete ativo acima): roteiro de testes (compras, transferências, produção); dividir o sistema em
  módulos; dono testar o apontamento da temperatura; automatizar a despesa de manutenção da frota; checar os
  relatórios de manutenção da frota; criar o módulo de manutenção; criar o módulo de logística; fazer estágio na
  logística (os 5 últimos acrescentados em 15/12/2026).
- Relatório de temperatura das massas para a Qualidade (futuro; o registro funciona desde v2.41).
- Tablet: desligar o reinício automático e ligar "permanecer ativo" (atualização automática e bateria 80% já
  feitos); cadastrar operadores reais; usuário do tablet da balança; papéis do engenheiro; fichas por massa e produtos comerciais completos; rendimento em pacotes (2ª etapa).
- Propostas aguardando OK: coluna "O que falta" no tablet (Faturar hoje), padeiro criar a própria senha, programação em pacotes, troca de farinha da masseira pela regra do grupo.
- Fim da fase de testes: limpeza final preservando o usuário protegido. Backup do sistema de vendas pendente.
- Backups: o dono guarda no OneDrive (pasta ARTAS\Artas Industria\BKP); o de 05/12 está lá, conferido. Registro da marca no INPI.
- Futuro decidido: estoque de pão pronto no Faturamento, módulo de embalagem, frota lendo o Firebird direto.
