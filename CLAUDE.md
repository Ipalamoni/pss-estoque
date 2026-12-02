# Projeto Artas (Artas Indústria · piloto na Pães São Sebastião): premissas permanentes de trabalho

## NOME DO PROJETO (decisão do dono, 25/11/2026)
- O sistema se chama **Artas** (marca **Artas Indústria**: esta versão é a feita para INDÚSTRIA). Enquanto está em
  desenvolvimento, o trabalho é chamado de **Projeto Artas**. Quando o dono disser "Artas", é ESTE projeto.
- **PSS = Pães São Sebastião**: é a EMPRESA onde o Artas está sendo implantado como PILOTO (cliente), não o nome do
  sistema. "PSS Estoque" era só um apelido do começo, quando o sistema ainda não tinha nome e só tinha o estoque.
- `pss-estoque` e `pss-vendas` são apenas os nomes técnicos dos repositórios (o endereço do site depende deles; não
  renomear sem planejar). Nas telas, o nome é **Artas Indústria**; nas conversas, **Projeto Artas** (módulos: estoque/compras,
  produção, manutenção de veículos; vendas é o sistema de indicadores de vendas, em repositório separado).

Identidade visual: marca **Artas Indústria**, símbolo "Silos" (A formado por 3 colunas). Componente `js/marca.js`
(`MarcaArtas`, `SimboloArtas`), arquivos em `icons/artas-*.svg`, ícones do app em `icons/`. Cor: grafite #3D3D3A no
tema claro e branco no escuro (`--marca`). O logo do cliente (Pães São Sebastião) continua ao lado da marca.

Valem para TODA alteração neste projeto, sem precisar o dono pedir de novo.

## 0. Comunicação com o dono do projeto
- A cada mensagem do dono, responder logo no início, em português simples: **se entendeu** e **o que vai fazer agora**.
- Durante trabalhos longos, mandar avisos curtos de andamento ("terminei X, agora estou em Y").
- No fim, dizer claramente o que foi feito, o que foi testado, o que ficou pendente e o que depende dele.
- Sempre que precisar de um TOKEN (ex.: Supabase para aplicar o banco): ANTES de abrir o formulário seguro, mandar o
  passo a passo completo — caminho nas telas (endereço direto + menus), cada campo, e cada valor a digitar em
  LINHA/BLOCO SEPARADO para copiar e colar (nome, validade, projeto, permissões). Nunca em bloco único.
  O token só é colado no formulário seguro, nunca no chat.

- ⏰ LEMBRETE ATIVO (pedido do dono, 02/12/2026; vale até ele dizer que resolveu): a CADA tarefa do projeto, lembrar
  o dono em uma linha: "Lembrete: falta resolver a marcação da TEMPERATURA da massa na finalização da batelada
  (aguardando a Qualidade)". Detalhes e perguntas para a Qualidade no ANDAMENTO.md (pendência "TEMPERATURA DA MASSA").
  Quando resolvido, tirar este item daqui.
- Toda conversa nova: ler o `ANDAMENTO.md` antes de começar. Ao fim de cada entrega, atualizar o
  `ANDAMENTO.md` (situação, versões, pendências) e fazer commit junto.

## BACKUP · quando o dono disser "rodar backup do Artas", "backup do sistema Artas", "executar backup da versão atual" ou "faça um backup"
É SEMPRE o BACKUP DE RESTAURAÇÃO COMPLETO (decisão do dono, 30/11/2026): uma pasta zipada com tudo para recriar o Artas
DO ZERO, idêntico ao que está no ar (telas, aparência, funções, regras, parâmetros, banco, dados), mesmo que o dono
perca tudo (conta do Claude, GitHub, Supabase). Ele arrasta a pasta para qualquer IA e ela o guia do início ao fim.
Conteúdo: código inteiro (`site/`, com CLAUDE.md e ANDAMENTO.md), banco completo, dados do dia + usuários sem senhas
(`DADOS_PRIVADOS/restaurar-dados.sql`), PROMPT_RECONSTRUCAO.md (para a IA, inclusive como conduzir um dono não técnico),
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
   `node ferramentas/testar_restauracao.mjs <pasta>` (RESTAURAÇÃO OK); e a RECONSTRUÇÃO DO ZERO comparada com o site
   oficial: `node ferramentas/reconstruir_e_comparar.cjs <pasta> <saída> <arquivo-da-senha>` (usuário `conferencia`;
   a senha fica SÓ no rascunho do Claude; se perdeu, gerar outra pelo banco e guardar só no rascunho, autorizado pelo
   dono em 30/11/2026). Diferença só de dado lançado depois da exportação (ex.: pedidos do ERP, a cada 30 min) é
   normal: explicar ao dono ou gerar de novo. Qualquer outra diferença: corrigir antes de entregar.
5. Entregar o zip ao dono (SendUserFile, display attach) e lembrar de guardar no Drive em "Backups sistema estoque".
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
