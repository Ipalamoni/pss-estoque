# Andamento do Projeto Artas (ler no início de toda conversa nova e atualizar no fim de cada entrega)

Nome: o sistema é o **Artas** (Artas Indústria, versão para indústria; em desenvolvimento = Projeto Artas); PSS (Pães São Sebastião) é a empresa do piloto; `pss-estoque` é só o nome
técnico do repositório (decisão do dono, 25/11/2026).

Arquivo público: sem nomes de pessoas, senhas, tokens ou dados da empresa.

## 🟡 30/12/2026 · PEDIDO DO DONO, AGUARDANDO OK DA PROPOSTA · Preço corrigido amarrado ao pagamento
- Regra pedida: valor de entrada corrigido tem que refletir no valor a pagar e aparecer para o financeiro conferir.
- Situação hoje: "Pedidos a pagar" só lê PEDIDOS de compra (valor do pedido); recebimento sem pedido não aparece lá e a
  correção de preço não avisa o financeiro.
- Proposta: a tela passa a mostrar também as NOTAS recebidas (valor da nota = recebimento), com "Conferido" pelo financeiro;
  correção de preço muda o valor, mostra antes → depois e derruba o "Conferido"/"Lançado" para conferir de novo.

## ✅ 30/12/2026 · v2.56.0 NO AR · Mais tela para o relatório + custo no Kardex (app + banco)
- Estoque por local: a tabela começa 104 px mais alto em 1903 px; ganho parecido nas outras telas de lista. 34 telas
  conferidas em 390/800/1280/1903 px, sem erros. Kardex: 690 de 690 lançamentos de produção com o custo médio provado.

## ✅ 30/12/2026 · v2.55.0 NO AR · Corrigir preço da entrada + aviso do recebimento com cores (app + banco)
- Quem corrige: administrador e comprador (decisão do dono). 32 testes de banco e telas em 390/800/1280 px, sem falhas; a
  conta foi conferida com os 122 produtos movimentados em produção (todos batem).
- ✅ EM003 · EP Pão forma trad PSS 400 gr corrigida em 30/12 a pedido do dono (lançamento 1539: R$ 23,50 → R$ 0,235).
- 🟡 COM O DONO: EM060 · Caixa forma do pão de alho (lançamento 1410, nota 007.123): falta o preço certo da nota.

## ✅ 30/12/2026 · v2.54.0 NO AR · Aviso de preço fora do normal no recebimento (app + banco)
- Limite de 10% (parâmetro `alerta_custo_pct`). 24 testes de banco e telas em 390/800/1280 px, sem falhas.

## ✅ 30/12/2026 · v2.53.0 NO AR · Estoque por local com "C. médio" e "Últ. custo" (só site)
- Pedido do dono. Usa a função `custos_produtos` que já existia. Produto sem custo mostra "–". Testado em 390/800/1280 px,
  nos dois temas, com os valores conferidos.

## ✅ 29/12/2026 · v2.52.0 NO AR · REQUISIÇÃO ATENDIDA EM PARTE VAI PARA ATENDIDA (banco + site)
- Pedido do dono: enviado menos (ou mais) do que o pedido = requisição ATENDIDA, junto com as outras (não fica pendente);
  para consultar, o Histórico mostra "Atendida (parcial)" e pedido · enviado · recebido de cada item.
- Banco v2.52 aplicado em produção (4 × OK; não havia requisição parcial). Arquivo `banco/atualizar-banco-v2.52.sql`
  (também no fim do `banco-demo.sql`).
- Testado: banco de demonstração (separar 8 de 10 = atendida; cancelar a separação = pendente; enviar 8 = atendida;
  2 itens com só 1 enviado = atendida; pediu 23, mandou 25 = atendida; sem envio = pendente e quem pediu cancela;
  atendida não cancela; sem login e logado não chamam a função interna) e na tela (Carlos atende 80 de 100 kg: sai de
  "A atender" e de "Pedidas em aberto" do Juliano, Histórico "Atendida (parcial)"; 390/800/1280 sem rolagem lateral).
- Atenção: item que o almoxarifado deixar de enviar também conta como atendido (fica no Histórico como enviado 0).

## ✅ 29/12/2026 · v2.51.0 NO AR · ESTOQUE DE TERCEIROS (banco + site)
- Pedido do dono: cliente manda a embalagem dele para produzirmos com a marca dele. Botão "Estoque de terceiros" no
  Recebimento sem pedido: cliente dono + produto + quantidade (nota opcional). Entra sem custo, sem ciência do comprador,
  fora das compras (painel do comprador, sugestão, pedidos, sininho) e do financeiro. Situação "De terceiros" (roxo).
- Banco (`atualizar-banco-v2.51.sql`, 4/4 OK): `de_terceiros` e `terceiro_nome` em `produtos` e `recebimentos`;
  `registrar_recebimento_terceiros` (recebimento) e `produto_de_terceiros` (admin/comprador, caixinha no cadastro).
  Travas: produto com custo ou em pedido aberto não vira de terceiros; produto de terceiros não entra em pedido, não
  recebe custo e não troca de cliente no recebimento.
- Primeiro lançamento feito: EM052 (já existia, para não duplicar), +444,5 kg da nota enviada pelo dono; saldo 529,5 kg.
- Testes: 28 no banco (inclusive sem login, conta sem perfil e papéis sem acesso) + telas 390/800/1280 nos dois temas.
- PERGUNTAR AO DONO: PRE-00412 e EM053 também são de terceiros? (o PRE-00412 entrou hoje como compra, a R$ 0,01/kg)

## ✅ 29/12/2026 · v2.50.0 NO AR · DECISÃO 008: CONSUMO MÉDIO A PARTIR DA ENTRADA DE CADA PRODUTO (banco + site)
- Banco: `banco/atualizar-banco-v2.50.sql` aplicado (4/4 OK): `estatisticas_estoque` conta cada produto do dia do 1º
  movimento dele até ontem (máx. a janela). Site: "histórico curto · N dias" na Posição de estoque e no detalhe,
  "faltam X dias" no mínimo calculado, dias de histórico também no PDF; `js/calc.js` com a mesma regra.
- Dono viu o "antes × depois" e autorizou. Em 29/12 o sistema tinha completado 30 dias e trocado o mínimo da planilha
  pelo calculado em 41 embalagens; com a v2.50 o da planilha volta a valer até cada produto ter 30 dias (as embalagens:
  por volta de 16/01).
- Testes: 11 dias, produto antigo (igual ao de antes), sem movimento, correção, 29 e 30 dias, entrou hoje; calc.js igual
  ao banco em todos os produtos; sem login e conta sem perfil barrados; 390/800/1280 px nos dois temas, sem erros.
- Para o comprador: PRE-00402 e MP078 sem mínimo definido; mínimo da EM033 parece alto para o consumo.

## 🧂 29/12/2026 · CONTAGEM DO GERGELIM, DO FUBÁ E DO SUNSET (PCP e Almoxarifado) · FEITO
- Contagem informada pelo dono, lançada em produção como Inventário: MP079, MP080 e MP081 conferidos no PCP e no
  Almoxarifado depois de gravar (quantidades só no banco).
- MP078 Sunset: lançado depois que o dono confirmou a quantidade do Almoxarifado; conferido nos dois locais.
- MP033 Gergelim (carga de teste): **APAGADO em 29/12**; nas fichas B019 e B020 entrou o MP079 Gergelim branco (1,2 kg,
  confirmado pelo dono). Saiu também do ponto de partida. Cópia: schema `backup_mp033_20261229`.
- 0000008 Fuba grosso italiano (antigo MP004): **APAGADO em 29/12** com o OK do dono, informado de que o usuário
  protegido tinha refeito o cadastro em 23/12. Saiu também do ponto de partida (`demo_base`). Cópia: schema
  `backup_fuba_20261229`. Fica só o MP081. Os demais produtos reais o dono vai cadastrando conforme contar.

## ✅ 28/12/2026 · PRODUTO DE TESTE MP066 APAGADO, FICHAS COM O MP078 · FEITO (banco de produção; app não muda)
- Pedido do dono: o MP066 (Sunset glaze - dourador, kg) era só teste; o real é o MP078 (Sunset, em litros).
- Feito: nas fichas B015, B016, B017 e B018 o MP066 (3,1 kg) virou MP078 (3,1 L, confirmado pelo dono: a medida é em
  litros), com registro no histórico da ficha. Apagados o MP066, o único lançamento dele (carga de teste) e o saldo, e
  retirado também do ponto de partida (`demo_base`), para a limpeza de testes não falhar.
- Conferido depois de gravar: nada do MP066 sobrou, as 4 fichas certas, saldo do MP078 igual. Auditoria registrada.
  Cópia para desfazer: schema `backup_mp066_20261228`.
- Atenção: o MP078 não baixa pela receita (o engenheiro dá a baixa à mão) e está com custo zero até a 1ª nota de compra;
  até lá o custo dessas 4 fichas aparece menor.
- Token do Supabase novo gravado no ambiente e funcionando (o formulário do chat não trocou o antigo; foi preciso
  adicionar o segredo nas configurações do ambiente).
- **EM060 e PRE-00402 (itens 9 e 10 do lembrete)**: decisão do dono em 28/12: vale o número do inventário de 18/12. Os
  ajustes de quantidade saíram da lista; não aplicar. Na EM060 fica só o preço do lançamento #1410 a conferir.

## 🧾 28/12/2026 · v2.49.2 · REQUISIÇÃO DE GERGELIM, FUBÁ E SUNSET · TEXTO PUBLICADO (pelo CHAT, a pedido do dono)
- Causa: parâmetro `requisicao_categorias` = `embalagem`. **Pendente do dono**: mudar para `embalagem, materia_prima` em
  Configurações e locais › Parâmetros (substitui a R20 "só embalagem por enquanto"). Testado na demonstração: o
  engenheiro acha e pede, o almoxarifado recebe o pedido; matéria-prima sem a marca de requisição não aparece.
- Atenção: os 4 produtos têm local padrão PCP e o saldo inicial foi lançado só no PCP. Para o almoxarifado atender, o
  saldo precisa estar no Almoxarifado (contar por inventário) e as próximas notas devem entrar lá.
- **PARA O CODE**: puxar a `main` antes do ajuste dos filtros (decisão 007); a próxima versão é a 2.49.3.

## ✅ 25/12/2026 · v2.49.1 NO AR · DECISÃO 007: FILTROS LEMBRADOS + "LIMPAR FILTROS" (só site)
- Decisão do chat de 25/12 (aprovada pelo dono), registrada em `docs/decisoes/2026-12-25_lembrar-filtros-e-limpar.md`
  (007, 🟢 IMPLEMENTADO v2.49.1). Hook `useFiltroSalvo` (js/ui.js) sobre `preferencias_usuario`; `limparSe` para as
  telas que só limpam; sinal `navSeq` (js/app.js) para a visita por atalho terminar quando a pessoa abre pelo menu.
- Testado no banco de demonstração com os dados de 23/12: Embalagem lembrada ao sair e voltar, recarregar, sair e
  entrar; limpo lembrado; dois relatórios com filtros e períodos diferentes; Central de Custos e Painel lembrados;
  atalho "Itens zerados ou críticos" vale só na visita; outro usuário não herda; Excel sai com o filtro da tela.
  390/800/1280 px nos dois temas, sem erros.
- Pendente com o dono/chat: conferir no ar ("PRONTO PARA O CHAT CONFERIR").

## ✅ 23/12/2026 · v2.48.2 · CONSUMO NO SETOR COM BUSCA E MATÉRIA-PRIMA NO TOPO · PUBLICADA (só site)
- Dono: o Juliano (engenheiro) não conseguia dar baixa no consumo de Sunset, gergelim branco, gergelim preto e fubá.
  Conferido no banco real: produtos, saldos no PCP e acesso dele certos. Na cópia dos dados reais (backup de 23/12),
  entrando como ele, os 4 apareciam em 62º a 65º de 65 itens (depois das 61 embalagens), sem busca. Corrigido: busca +
  grupos (Matéria-prima no topo). Testado na cópia, como ele: os 4 no topo, busca acha, baixa "Consumo baixado".

## 🧾 22/12/2026 · v2.48.1 · TOTAL DA NOTA NO RECEBIMENTO · PUBLICADA (feita pelo CHAT direto na `main`, a pedido do dono)
Só tela (`js/telas/receber.js`, `js/util.js`, `css/app.css`, versão); banco não mudou. Detalhes no CHANGELOG.
Testado na demonstração com o perfil do almoxarifado: com pedido e sem pedido (10 × R$ 10,00 = R$ 100,00), 390/800/1280 px.
(Junção com a v2.49 feita em 23/12; a v2.49 já está no ar.)

## 🧂 4 MATÉRIAS-PRIMAS NOVAS NO PCP · 22/12/2026 · FEITO (banco de produção)
- **Ajuste das quantidades (22/12, à noite, pedido do dono; o engenheiro já tinha consumido)**: conferido antes que o
  estoque estava gravado no PCP (implantação da manhã, sem nenhuma baixa). Ajuste feito com lançamentos de Inventário
  no PCP (2 produtos mudaram; 2 ficaram iguais) e conferido no banco depois de gravar. Quantidades só no banco.
  Onde o engenheiro vê: Estoque por local › PCP (buscar pelo nome ou código; se o app estava aberto desde antes,
  fechar e abrir de novo).
- **Limpeza protegida (dono: "não pode ser apagado junto com a carga de teste")**: o `zerar_demonstracao.sql` agora
  preserva os produtos da lista `demo_base.info` › `produtos_reais` (gravada no banco: os 4 códigos), igual às
  embalagens. Testado numa cópia da demonstração (9 OK, 0 falha). A limpeza NÃO foi rodada.
Pedido do dono: cadastrar e pôr no estoque do PCP HOJE, com custo zero. Cadastradas em produção (categoria
matéria-prima, grupo Ingrediente, local padrão PCP, controla estoque, sem baixa pela receita): **MP078 Sunset** (L),
**MP079 Gergelim branco** (kg), **MP080 Gergelim preto** (kg), **MP081 Fubá** (kg), cada uma com 1 lançamento de
Implantação no PCP (custo R$ 0; observação "Saldo inicial do PCP (22/12/2026), sem custo: o custo será o preço da 1ª
nota de compra"). Conferência: saldo = PCP, custo 0, auditoria registrada. Quantidades no banco (não no repositório).
- **Como o engenheiro dá a baixa diária**: Saídas › "Avulsa (matéria-prima)", Sai de = PCP, justificativa (ex.: "Consumo
  do dia"). A engenharia opera o PCP (conferido).
- **Custo**: a 1ª nota de compra com preço vira o custo médio (regra da v2.47: produto com custo zero pega o preço da
  1ª compra, sem média com o zero). No recebimento, "Guardar em" já vem PCP (local padrão).
- **Atenção 1 (cadastro)**: já existiam produtos de TESTE parecidos (MP004 Fuba italiano, MP033 Gergelim, MP066 Sunset
  glaze - dourador, em kg; o MP066 foi apagado em 28/12), com saldo da carga de teste e usados nas fichas B015–B020 (bases de hambúrguer). Não foram
  mexidos. Decidir com o dono: inativar os de teste ou trocar nas fichas quando a receita passar a baixar estes.
- Cadastro "enxuto" a pedido do dono: completar (fornecedor, unidade de compra, mínimo, prazo) na próxima compra.

## 📦 AJUSTE DE SALDO INICIAL DO PCP (embalagens) · 19/12/2026 · FEITO
Pedido do dono, conferido com o engenheiro: o PCP tinha um estoque "pulmão" de embalagens que não entrou na carga de
16/12 (essa carga foi só no Almoxarifado). Lançado em produção, só no local PCP: 56 lançamentos de Implantação (#1454 a
#1509), observação "Ajuste de saldo inicial do PCP…", custo pelo custo médio de cada produto (o custo médio não muda;
valor total só no banco). Saldo do PCP = saldo que já estava no sistema + planilha do engenheiro (53 códigos) + 3
códigos informados no chat (EM054, EM057, EM058). Conferência: os 59 produtos com saldo no PCP batem com a coluna Soma
da planilha entregue ao dono; Almoxarifado não foi tocado. Planilha e script ficam fora do repositório.

## ✅ 23/12/2026 · v2.48.3 NO AR · REQUISIÇÕES: "IMPRIMIR PARA SEPARAR"
- Pedido do dono: o Carlos (almoxarifado) imprime as requisições em aberto e entrega a quem separa, que anota à caneta a
  quantidade que pegou (pode ser um pouco mais ou menos, pelo arredondamento). Modelo aprovado pelo dono (versão 2:
  preto e branco, compacto, margens pequenas; coluna Observação do tamanho atual; "(continuação)" na quebra de página).
- Onde: Estoque › Requisições e consumo › aba "A atender" › botão "Imprimir para separar" (canto direito, acima dos
  cartões) › janela com as requisições marcadas › Imprimir (ou Baixar PDF).
- Pendente com o dono: pessoal usar e validar.

## ✅ 23/12/2026 · BACKUP COMPLETO v2.49.0 (dados de 23/12, depois da publicação; código `e90ad81`)
- Zip `backup_artas_v2.49.0_2026-12-23.zip` (9,9 MB), SHA-256 `b6a07add8e7f0043ee256bdb911fa302218ab084f1778e72066228cbc11597ca`,
  entregue ao dono para guardar no OneDrive (ARTAS\Artas Industria\BKP).
- Varredura desde o backup v2.48.1: v2.48.2 (busca no Consumo no setor), v2.48.3 (Imprimir para separar), v2.49 (banco +
  telas: paradas, massa de outra linha, fila por linha, novas cores), linha "Hot, bisnaga e alho" (dado, vai no
  restaurar-dados). Nada novo fora do repositório (sem função de servidor, integração, CSP ou config novas); modelos
  do pacote sem mudança; CLAUDE.md atualizado (52 tabelas, 171 funções).
- Testes: arquivos 189/189 idênticos · RESTAURAÇÃO OK (57/57; 46.101 registros; segurança IGUAL à de produção item por
  item: 171 funções, 52 tabelas, 51 regras, 87 gatilhos, 26 tempo real) · RECONSTRUÇÃO OK, sem erros (sem a comparação
  com o site oficial: a troca da senha do usuário `conferencia` foi bloqueada nesta sessão).

## ✅ 23/12/2026 · v2.49.0 NO AR (app + banco) · DECISÕES 005 E 006 · PUBLICADA COM O OK DO DONO
- Dono: "Pode publicar agora" (23/12). Feito às 16:58 (Brasília): antes, conferido no banco real 0 masseiras com 2
  linhas, 0 bateladas abertas, 0 programações de hoje; guardada a FOTO das definições (164 funções, 81 gatilhos, 49
  regras de acesso, 24 tabelas em tempo real). Banco v2.49 numa transação única (1,7 s) → CONFERÊNCIA 16/16 OK, versão
  2.49.0, turno 00:00. Site 2.49.0 publicado em seguida (ramo juntado na `main`); conferido no ar: abre na 2.49.0, tela
  de login, sem erros, 1280 e 390 px.
- DESFAZER gerado a partir das duas fotos e GUARDADO SÓ NO RASCUNHO DO CLAUDE (não rodado; não vai ao repositório). Se o
  rascunho se perder, a volta é pelo backup de 23/12 (v2.48.1, conferido) + site 2.48.3.
- Próximo: o pessoal usar (masseiras, pesagem, PCP) e o dono/chat validar. Backup completo v2.49.0 feito (acima).

### Histórico do ensaio (23/12/2026)
- Chat aprovou a v2.49 em 23/12 (código `cc9ec74`) + 2 acertos de aparência no ramo (`b024f47`: nomes das masseiras
  quebram linha no Painel; quadro "Massa de outra linha" neutro; testados em 390/800/1280/1920 px nos 2 temas, 10 OK).
- 1ª tentativa de ensaio PAROU (condição combinada): as masseiras Hot e bisnaguinha 1 e 2 tinham 2 linhas (Hot dog e
  Bisnaga). DONO (23/12): "hot dog, bisnaguinha e pão de alho são feitos nas mesmas masseiras" → uma linha só.
  FEITO no banco real (cadastro): linha 2 "Hot dog" passou a "Hot, bisnaga e alho"; as 3 receitas da linha Bisnaga
  foram para ela (agora 6); as 2 masseiras ficaram só nela; a linha Bisnaga ficou inativa. Pão de alho ainda não tem
  receita: ao criar, escolher a linha "Hot, bisnaga e alho". Nenhuma masseira com 2 linhas.
- ENSAIO OK numa cópia com os dados reais (backup de 23/12 + o cadastro acima): CONFERÊNCIA 16/16 OK; cadastros,
  pedidos (35 mil registros), saldos e estoque, programações e frota IGUAIS antes e depois; só mudou o esperado
  (+1 parâmetro: início do turno 00:00; +1 linha de auditoria; +1 versão do banco; 2 tabelas novas vazias: paradas e
  massa de outra linha). Programações sem linha: nenhuma (o banco real não tem programações). 2ª aplicação: 0 atenções.
- VOLTA RÁPIDA testada no ensaio: antes de aplicar, guarda-se a "foto" das definições do banco real; depois de aplicar,
  gera-se o DESFAZER (funções, gatilhos, regras de acesso, tempo real). Testado: tudo volta igual, item por item (ficam
  só as 2 tabelas novas, vazias e protegidas). Ferramentas e fotos só no rascunho do Claude (fora do repositório).
- Plano no OK do dono: foto → v2.49 numa transação única + CONFERÊNCIA → gerar o DESFAZER (guardado, sem rodar) →
  publicar o site 2.49.0 em seguida → conferir. Volta: DESFAZER (segundos) + site de volta para 2.48.2 (~3 min).

## ✅ 23/12/2026 · BACKUP COMPLETO v2.48.1 (`backup_artas_v2.48.1_2026-12-23.zip`, 9,8 MB; código `56ef87f`)
- Site v2.48.1 + banco v2.48.0, dados de 23/12. Arquivos: 186 idênticos (SHA-256). Restauração OK (55/55; segurança
  igual à de produção item por item). Reconstrução do zero OK, sem comparação com o site oficial (a senha nova do
  usuário `conferencia` não pôde ser gravada nesta sessão). Novidade no pacote: a lista de produtos reais protegidos
  na limpeza (`demo_base.info` › `produtos_reais`). Entregue ao dono para guardar no OneDrive (ARTAS\Artas Industria\BKP).

## 🎨 21/12/2026 · DECISÃO 006 · NOVAS CORES DAS MASSEIRAS (entra na v2.49) · AJUSTES DO CHAT DE 23/12 FEITOS · PRONTO PARA O CHAT CONFERIR (no ramo)
### Ajustes do chat antes de publicar (23/12/2026) · FEITOS no ramo · PRONTO PARA O CHAT CONFERIR
Pedido do chat ("DECISÃO DO CHAT: AJUSTES DA v2.49 ANTES DE PUBLICAR", conferido no commit `0289c9e`). Banco v2.49 NÃO
mudou (só telas); NADA publicado, banco real NÃO alterado.
1. **css/app.css (restos da junção com a v2.48.1)**: voltou a abertura do comentário "VERSÃO 2.49 — decisão 005" (o
   `:root` com `--lm-cinza-b`, `--lm-cinza-f` e `--sobre-azul` voltou a valer no tema claro: quadrados cinza com
   contorno, fundo e cor do ícone; bolinha "aguardando" na legenda); saiu o `=======` solto (a regra `.conf-total`,
   "Total do item" no recebimento, voltou a valer); saiu o `/* =====` aberto no fim. O CSS agora é exatamente o da v2.49
   + o bloco da v2.48.1 (conferido linha a linha). Nenhum outro resto de junção no repositório (busca em todos os
   arquivos); CHANGELOG conferido: nenhuma linha da `main` nem do ramo se perdeu.
2. **"Emprestada" saiu de todos os textos** (nomes internos do banco não mudam): quadrado "De outra linha · [massa]";
   fila no pop-up "De outra linha · [linha]"; batelada no pop-up, "Hoje nesta masseira", Painel e Histórico (tabela,
   Excel/PDF e etiqueta) "de outra linha".
3. **Parada é AMARELO em todo lugar**: Painel, cartão "Atrasos e paradas" vermelho só com batelada atrasada ou masseira
   inativa; só com paradas, amarelo. Histórico: etiqueta "Parou a masseira" e cartão "Paradas de masseira" amarelos;
   etiquetas "de outra linha" e "Massa de outra linha" neutras (cinza).
4. **Masseira parada com batelada aberta** (amarela no tablet): o Painel não gera mais o alerta vermelho de batelada
   atrasada nem conta como atraso; em "Tempo das bateladas" a linha mostra "Masseira parada" (amarelo).
5. **`semaforos()`**: cada base da fila (por linha × massa) vale para UMA masseira só, entre as que podem batê-la (as da
   própria linha e a que está fazendo aquela massa de outra linha, que continua podendo bater a fila da própria linha);
   as livres há mais tempo escolhem primeiro, com troca quando preciso (nenhuma base contada duas vezes). A masseira com
   massa de outra linha, sem base dessa massa, com base na própria fila, fica vermelha depois do limite.
   **Achado no teste (acrescentado, mesma família do item 5)**: a masseira que ACABOU de começar a fazer massa de outra
   linha nascia vermelha ("Inativa há 2h40"), porque a base já esperava na outra linha. Agora, sem base da própria linha,
   a contagem começa quando ela passou a fazer essa massa (como a regra "base que acabou de chegar não nasce vermelha");
   com base da própria linha esperando, começar massa de outra linha NÃO zera a contagem.
**Testes (23/12)**: regra das cores (direto na função, 13 casos): **13 OK** (caso 5, antes do limite, 1 base para 2
masseiras = 1 vermelha, 2 bases = 2, troca de base, base da outra massa não conta, 3 livres e 2 bases, 2 programações,
parada com batelada aberta, massa de outra linha recém-começada; na versão anterior os casos do item 5 falhavam) ·
telas novas **34 OK, 0 erro** (quadrados cinza e legenda no claro e no escuro, "De outra linha" no quadrado, pop-up,
Painel e Histórico, etiquetas e cartão amarelos, caso 4 no tablet e no Painel, cartão amarelo só com paradas, Receber
mercadoria com "Total do item" e "Total da nota" no computador e no celular) · telas anteriores **30 OK** · banco **101
OK** · `node --check` em todos os arquivos; ESLint sem erros.

Ramo `claude/pensive-edison-fo9lp8` (fora da `main`): NADA publicado, banco real NÃO alterado, ensaio NÃO feito.
Texto completo, tabela de estados e testes: `docs/decisoes/2026-12-21_novas-cores-das-masseiras.md`.
- **Regra**: VERMELHO = o padeiro precisa agir agora (batendo além do tempo + tolerância: "Batendo há muito tempo · 1h15 ·
  Finalize"; livre com base na fila além do tempo máximo de inatividade: "Inativa há muito tempo · 1h05 · Inicie") ·
  AMARELO = parada (manutenção / sem carrinho ou forma; não conta inatividade) · verde batendo (entre o tempo e a
  tolerância: "Pronta para finalizar?", selo verde, sem âmbar) · azul livre · cinza "Aguardando programação",
  "Aguardando pesagem", "Base chegando · receba". Sai o amarelo "tem base esperando" e a regra de 1,5 × T.
  Etiqueta "Emprestada" com contorno neutro. Legenda, "Tempos e semáforo" e Painel de Produção com a mesma regra.
- **Cadastro da masseira**: "Tempo máximo de inatividade (min)", padrão 10, de 1 a 240 (validado no banco).
- **Contagem**: só com base na fila; começa no mais tarde entre fim da última batelada, fim da última parada, início
  do turno e a chegada da base mais antiga ainda na fila (o banco passou a informar a hora de cada chegada). Menos bases
  do que masseiras livres na linha: só as N livres há mais tempo ficam vermelhas.
- **Banco v2.49** (mesmo arquivo, item 8): `maceiras.inatividade_max_min`, `salvar_maceira`, `fluxo_producao.recebimentos`,
  parâmetro "Início do turno" = 00:00 (gravado na 1ª aplicação); CONFERÊNCIA com 3 linhas novas.
- **Início do turno = MEIA-NOITE (00:00)** · DECISÃO DO DONO, 22/12/2026: "é meia-noite; não vamos ficar esse período
  ocioso". Antes (consulta de 21/12): o parâmetro NÃO EXISTE no banco real e a tela usa 04:00. Feito no ramo: a v2.49
  grava 00:00 na 1ª aplicação (reaplicar não mexe; CONFERÊNCIA confere 00:00) e a tela, sem o parâmetro, usa 00:00.
  O banco real só muda quando a v2.49 for aplicada (com o OK do dono). Testado: banco 101 OK, CONFERÊNCIA 16 × OK
  (2ª aplicação 0 atenções), telas 30 OK.
- **COMO VER CADA ESTADO NA DEMONSTRAÇÃO**: (1) abrir o ramo em modo demonstração (`MODO: 'demo'` no `config.js` da cópia
  local); se o navegador já tinha a demonstração, clicar "reiniciar dados" no topo; (2) entrar como Maceiras (padeiro) ou
  Ithalo (admin) › Produção Masseiras; (3) no fim da tela, **"Montar os 9 estados"** (só existe na demonstração). Fica:
  Pão de forma 1 = batendo no tempo · Pão de forma 2 = batendo há muito tempo · Hot e bisnaguinha 1 = inativa há muito
  tempo · Hot e bisnaguinha 2 = livre · Hambúrguer 1 = parada manutenção · Hambúrguer 2 = parada sem carrinho ·
  Hambúrguer 3 = base chegando · Hot dog 1 = aguardando pesagem · Pão de leite 1 = aguardando programação. Extras: a Pão
  de forma 1 mostra "Pronta para finalizar?" entre 31 e 40 min; receber a base da Hambúrguer 3 (etiqueta azul do topo)
  mostra azul "livre há 0 min" e vermelho depois de 10 min; a linha Hot e bisnaguinha tem 1 base e 2 livres (só 1
  vermelha). Painel de Produção e Cadastros › Masseiras e operadores (Masseiras; Tempos e semáforo) mostram o resto.
- **Testes**: banco 101 OK / 0 falha (com ataque: sem login, sem perfil, padeiro, pesagem); v2.49 aplicada 2× num banco
  no formato do real: CONFERÊNCIA 16 × OK, 0 atenções; telas: 30 conferências OK, 0 erro (9 estados, pop-ups, regras de
  contagem e de bases, painel, cadastro), imagens em 390/800/1280 px, claro e escuro; `node --check` e ESLint sem erros.
- **Falta (dono/chat)**: conferir no ramo → OK → (token já está valendo em 21/12) → ensaio numa cópia com os dados reais
  (PARAR se alguma masseira tiver 2 linhas) → aplicar banco v2.49 → levar o ramo para a `main` e publicar → 🟢 005 e 006.

## ✅ 21/12/2026 · BACKUP COMPLETO v2.48.0 (`backup_artas_v2.48.0_2026-12-21.zip`, 9,6 MB; código `5b111eb`)
- Feito ANTES da v2.49 (banco de produção em 2.48.0; 183 produtos, 297 lançamentos, 44.035 registros em 49 tabelas).
  SHA-256 a5fe4e6523adb09ea168cd16a0d422c7ffa145631bb163e98b8ad7330cd1d55d.
- Varredura desde `05f0e04` (backup v2.44.7): banco v2.47 (limpeza + embalagens reais) e v2.48 (Informar compras) entraram
  no banco completo (`banco/00-instalar-banco-completo.sql` atualizado e publicado, `5b111eb`); ajuste do
  `zerar_demonstracao.sql`; nenhuma tela nova, função de servidor, integração ou configuração fora do repositório nova.
- Testes: arquivos 185/185 idênticos; RESTAURAÇÃO OK (55/55 conferências; 50/50 tabelas, 164 funções, 49 regras de acesso,
  segurança igual à de produção item por item); RECONSTRUÇÃO DO ZERO OK (10 telas, sem erros). A comparação tela a tela
  com o site oficial NÃO foi feita: a senha do usuário `conferencia` se perdeu com o reinício do ambiente e a troca dela
  pelo banco foi bloqueada pela proteção do ambiente (fica para quando o dono liberar).
- Token do Supabase nos segredos de rede: VALENDO em 21/12 (consulta de leitura respondeu).

## 👉 LISTA PARA CONTINUAR (consolidada a pedido do dono em 17/12/2026, depois da v2.48.0) · 33 itens
A) Fazer JUNTO com o dono (lembrete ativo, no fim de cada resposta) · 8
 1. Roteiro de testes de compras, transferências e produção.
 2. Dividir o sistema em módulos.
 3. Dono testar o apontamento da temperatura da massa (v2.41).
 4. Automatizar a despesa de manutenção da frota.
 5. Checar os relatórios de manutenção da frota.
 6. Criar o módulo de manutenção.
 7. Criar o módulo de logística.
 8. Fazer estágio na logística.
B) Produção (masseiras e pesagem) · 3
 9. Decisão 005 (agora v2.49): 18/12 juntada com a v2.48 + ajustes do dono (etiquetas de pendência ao lado do título;
    Finalizar só pela masseira); 20/12 mais 3 ajustes do dono (selos em pílula, título do pop-up centralizado, vermelho
    forte nos botões de parar/perda), APROVADOS pelo chat em 21/12; 21/12 + decisão 006 (novas cores das masseiras) no
    mesmo ramo: PRONTO PARA O CHAT CONFERIR (ver topo); publicar só com o OK. Inclui o botão "parada de máquina por falta de insumos" e a cor mais forte na masseira que está batendo.
10. Conferir o defeito "masseira batendo não aparecia como falta finalizar" (depois da 005).
11. Bug na visualização das masseiras: o dono manda o print ao chat (vira decisão).
C) Para o dono conferir ou responder · 4
12. Assistir os vídeos e manuais da requisição e dizer se quer ajuste.
13. Confirmar se o código da planilha das embalagens é o código do ERP.
14. Testar a tela nova de Receber mercadoria (v2.48: "Informar compras", "Avisei o comprador", "+ Pré-cadastro").
15. Backup completo novo (o último é o v2.44.7; depois vieram os bancos v2.47 e v2.48): quando o dono pedir.
D) Dependem do dono (configuração e cadastros) · 10
16. Tablet: desligar o reinício automático, ligar "Permanecer ativo", Galaxy Store em "Nunca".
17. Cadastrar os operadores reais (padeiros e balança) e criar o usuário do tablet da balança.
18. Dar ao engenheiro os papéis engenharia + gestor da produção.
19. Cadastrar fichas por massa, produtos comerciais, tempos e tolerâncias; 2ª etapa do rendimento em pacotes.
20. Usuário `conferencia` (do Claude): tirar os papéis Integração e Padeiro.
21. Registro da marca Artas no INPI.
22. Segurança: revogar tokens antigos do Supabase; GitHub com 2º e-mail e verificação em 2 etapas.
23. Backups antigos (24/11 e 30/11) e backup do sistema de VENDAS (e onde roda o programa dele).
24. Conferir no `artas.log` do servidor as linhas "Enviado ao VENDAS".
25. Comprar os tablets.
E) Propostas esperando OK do dono · 6
26. Relatório de temperatura das massas para a Qualidade.
27. Faturar hoje: coluna "O que falta" sem rolagem lateral no tablet.
28. Padeiro criar a própria senha no 1º acesso.
29. Rendimento em pacotes (programação em pacotes; peso do pacote para outras gramaturas).
30. Subtítulo cortado embaixo do nome da masseira (o dono ia conferir).
31. Opcionais: esconder custos também no banco para pesagem/padeiro; levar os testes para o repositório.
F) Fim da fase de testes · 1
32. Limpeza final de tudo que foi teste, menos o que o usuário protegido fez (só com a conferência e o OK do dono).
G) Futuro já decidido · 1 (3 frentes)
33. Estoque de pão pronto no Faturamento; módulo de embalagem; frota lendo o Firebird direto.

## 👉 RETOMAR AQUI (05/12/2026): o dono vai abrir uma CONVERSA NOVA
- Documento de passagem atualizado: `CONTEXTO_PROJETO.md` (situação, combinados, pendências e a mensagem de abertura).
- Pedido em aberto: VARREDURA DE SEGURANÇA com o Claude Security. Não rodou nesta sessão (sem o modo Workflow). Para
  rodar: `enableWorkflows: true` no `.claude/settings.json` do repositório (ou /config › Dynamic workflows), sessão
  nova, pedir de novo.

## ✅ 17/12/2026 · v2.48.0 + BANCO v2.48 · RECEBER MERCADORIA: "INFORMAR COMPRAS" E "AVISEI O COMPRADOR" · APLICADO E PUBLICADO
- Pedido do dono (print da tela "Recebimento sem pedido"): botão "Informar compras" no lugar da caixinha de sem nota;
  aviso ao comprador "O almoxarifado não soube informar o número da nota. Cheque com o fornecedor." (também com pedido
  certinho); "Avisei o comprador" desmarcado e cobrado com pergunta; "+ Pré-cadastro" verde-claro com o nome escrito.
- Correção achada no caminho: sem pedido + sem nota era recusado pelo banco (regra da v2.11); agora entra com o motivo.
- Testes: banco de demonstração (7 casos, inclusive sem login e papel sem acesso); tela no modo demonstração
  (almoxarifado recebe sem pedido e sem nota → pergunta do aviso → entra → comprador vê o aviso compacto e o sininho);
  390/800/1280 px, claro e escuro, sem rolagem lateral; produção: CONFERÊNCIA 6 × OK.

## ✅ 17/12/2026 · v2.44.7 + BANCO v2.46 · DIFERENÇA NÃO RECEBIDA VOLTA PARA "A RECEBER" DA ORIGEM · APLICADO E PUBLICADO
- Diferença no recebimento (só material de estoque) vai para "A receber" de quem enviou ("Diferença não recebida" +
  motivo); "Receber" = ciência e volta ao estoque; requisição continua atendida (histórico: pedido · enviado · recebido).
- Banco v2.46 aplicado (conferência 6 × OK; ataque de teste recusado). Nº 73 do teste convertida (está em "A receber"
  do almoxarifado). A nº 62 (masseira → pesagem, produção) ficou como estava.
- ⚠ Ao aplicar a Decisão 005 (banco v2.45, ramo `claude/pensive-edison-fo9lp8`): ela NÃO redefine receber/cancelar
  transferência (conferido em 17/12), mas o arquivo dela vem DEPOIS no nome e ANTES no número; conferir de novo na hora
  e levar este arquivo v2.46 junto para o `banco-demo.sql` do ramo.

## ✅ 17/12/2026 · v2.44.6 AVISO SÓ ACIMA DO ESTOQUE · PUBLICADA (só site)
- Mais do que foi PEDIDO é normal (bobina não é padronizada: pede 20 kg, vai 21 ou 19 kg): não avisa. Só mais do que
  TEM no estoque pede "É isso mesmo? Você contou certo?".

## ✅ 17/12/2026 · v2.44.5 CONFIRMAR ENVIO ACIMA DO ESTOQUE/PEDIDO · PUBLICADA (só site)
- Decisão do dono: não trava; pede "É isso mesmo? Você contou certo?" e o negativo se acerta no inventário. Campo mostra
  como o número foi entendido ("6 kg e 200 g" × "6.200 kg").

## ✅ 17/12/2026 · v2.44.4 + BANCO v2.44 · REQUISIÇÃO: SÓ QUEM PEDIU CANCELA · APLICADO E PUBLICADO
- Achado do dono no teste: o almoxarifado (e qualquer pessoa do PCP) conseguia cancelar a requisição de outra pessoa.
  Agora só QUEM PEDIU (ou o administrador) cancela, e nunca com separação/envio em andamento; o almoxarifado só
  atende ou desfaz a própria separação/envio (Transferências; depois de recebida, nada muda). Tela + banco.
- Banco v2.44 aplicado em produção (conferência 4 × OK; ataque de teste como almoxarifado: recusado).

## ✅ 17/12/2026 · BACKUP COMPLETO v2.44.7 (`backup_artas_v2.44.7_2026-12-17.zip`, 9.2M; código `05f0e04`)
- Feito ANTES da limpeza e do banco v2.47 (banco de produção em 2.46.0; 177 produtos, 313 lançamentos).
  SHA-256 1b7b5fa913231af691b565be8b5a8578962de9664797eb467f1edd413e39dcee.
- Varredura desde `07cdc5a`: v2.44.5 a v2.44.7 (telas), banco v2.44 e v2.46 (entraram no banco completo), ferramenta
  de vídeos (`ferramentas/videos/`); nada novo fora do repositório.
- Testes: arquivos 183/183 idênticos; RESTAURAÇÃO OK (55/55; segurança igual: 164 funções, 50 tabelas, 81 gatilhos);
  RECONSTRUÇÃO OK.

## ✅ 17/12/2026 · BACKUP COMPLETO v2.44.4 entregue (`backup_artas_v2.44.4_2026-12-17.zip`, 9.2M; código `07cdc5a`)
- Feito ANTES do banco v2.44 (banco de produção em 2.43.0). SHA-256 762d255c3b013f476d953efe0cb8cb6f162e4f9aa7dce5f1e43bab00e4d2de9a.
- Varredura desde `6aded9e`: v2.44.0 a v2.44.4 (só telas), ferramenta dos manuais (`ferramentas/manuais/`), produtos
  fictícios de teste EM065-EM067 (dados); nada novo fora do repositório (token do Supabase renovado: "claude-artas-4").
- Testes: arquivos 176/176 idênticos; RESTAURAÇÃO OK (55 conferências, segurança igual à de produção item por item);
  RECONSTRUÇÃO OK (10 telas iguais ao site oficial). Senha nova do usuário `conferencia` gerada e guardada só no rascunho.

## ✅ 17/12/2026 · v2.44.3 SEM "CONSUMO NO SETOR" NO ALMOXARIFADO/DEPÓSITO · PUBLICADA (só site)
- A aba some para quem só trabalha em local de armazenagem; a lista de locais do consumo não tem mais Almoxarifado nem Depósito.

## ✅ 17/12/2026 · v2.44.2 REQUISIÇÕES: CARTÃO COM DESTAQUE VISUAL · PUBLICADA (só site)
- Nome do produto em verde + código; Pedido × Enviado em quadradinhos com número grande, centralizados; cor do
  Enviado pela situação (laranja/azul/verde, sempre com texto). Aprovado pelo dono pelos prints.

## ✅ 17/12/2026 · v2.44.1 REQUISIÇÕES: CARTÃO MAIS CLARO · PUBLICADA (só site; banco sem mudança)
- Cartão da requisição: "Pedido: 20,450 kg · Enviado: 0 kg (· faltam X)", situação com ícone e o estoque de quem
  atende ("Sem estoque no Almoxarifado" em laranja). Detalhes no CHANGELOG.

## ✅ 15/12/2026 · v2.44.0 DECISÃO 004 · ABAS EM FORMATO DE PASTA · PUBLICADA (só site; banco sem mudança)
- Abas em pasta com ícone + nome em todas as telas; ativa verde-escura com traço laranja (escuro: opção B); contagem
  sempre em selo (amarelo = há algo a fazer; cinza = informação; zero = cinza); abas nunca cortadas (2ª linha no
  computador/tablet; grade de 2 no celular até 6 abas; Pesagem 3 por linha); 56 px na Pesagem e no quiosque; no celular
  o caminho do topo não repete o nome da tela.
- Prints conferidos pelo dono com o chat em 2 rodadas (1ª revisão: 4 ajustes, todos aplicados); aprovado em 15/12.
- Testado no modo demonstração (6 telas × 390/800/1280 px × claro/escuro, teclado, contraste) e no site oficial.
- Componente: `Abas` em `js/ui.js` aceita `{ id, titulo, icone, conta, cor }`; CSS no bloco "VERSÃO 2.44" do fim do
  `css/app.css`.

## ✅ 14/12/2026 · BACKUP COMPLETO v2.43.0 entregue (`backup_artas_v2.43.0_2026-12-14.zip`; código `6aded9e`)
- Feito DEPOIS de aplicar a v2.42 e a v2.43 (site e banco v2.43.0): é o sistema como está agora. O de v2.41.0 (abaixo)
  continua valendo como o ponto de volta de antes da atualização.
- Varredura desde `586d328`: v2.42 e v2.43 (bases da pesagem, diário da produção, envio agendado, 3ª revisão) e a
  limpeza dos testes cobrindo as tabelas novas; nada novo fora do repositório.
- O 1º teste achou 1 diferença de segurança: a trava do inventário (`_inventario_item_protegido`, v2.42) estava
  fechada em produção também para "logado", mas o arquivo da v2.42 não dizia isso. Corrigido o arquivo (e o banco de
  demonstração) para reconstruir IGUAL; em produção nada mudou (já estava fechada).
- Guia do dono e prompt da IA passaram a pedir também a proteção contra senha vazada (Supabase › Authentication) e
  o 2FA na conta do Supabase.
- TESTES: 170 arquivos idênticos; restauração 55 × OK (30.355 registros) e SEGURANÇA IGUAL à de produção (164 funções,
  50 tabelas, 49 regras, 81 gatilhos, 24 tempo real, 1 área privada); reconstrução do zero × site oficial: 10 telas
  IGUAIS, versão 2.43.0. Sem segredos. SHA-256 `cc37308b…f780af81c5e` (9,0 MB).
- `6aded9e` é o ponto de partida da varredura do próximo backup. Dono: guardar os DOIS no OneDrive (`ARTAS\Artas Industria\BKP`).

## ✅ 14/12/2026 · BACKUP COMPLETO v2.41.0 entregue (`backup_artas_v2.41.0_2026-12-14.zip`; código `586d328`)
- Feito ANTES de aplicar a v2.42 e a v2.43: é o ponto de volta do sistema como estava (site v2.41.0, banco v2.41.0).
- Varredura desde `ad12ad2`: só a v2.41 (temperatura da massa: banco + telas de fichas, finalizar e masseira); nada
  novo fora do repositório; o banco completo (`00-instalar-banco-completo.sql`) foi regerado com a v2.41.
- TESTES: 167 arquivos idênticos; restauração 53 × OK (30.328 registros) e SEGURANÇA IGUAL à de produção (139 funções,
  48 tabelas, 47 regras, 75 gatilhos, 23 tempo real, 1 área privada); reconstrução do zero × site oficial: 10 telas
  IGUAIS, versão 2.41.0. Sem segredos. SHA-256 `13b90a25…a8386f2fefd` (8,9 MB).
- Senha do usuário de conferência renovada pelo banco (só no rascunho do Claude, como autorizado em 30/11).
- `586d328` é o ponto de partida da varredura do próximo backup. Dono: guardar no OneDrive (`ARTAS\Artas Industria\BKP`).

## ✅ 05/12/2026 · BACKUP COMPLETO v2.40.1 entregue (`backup_artas_v2.40.1_2026-12-05.zip`; código `ad12ad2`)
- Varredura desde o backup de 30/11 (`6c79cc3`): v2.39–v2.40.1, banco v2.40, limpeza repetível, CHANGELOG. FALTAVA no
  pacote o ponto de partida das demonstrações (`demo_base`): o backup passou a incluir (DADOS_PRIVADOS).
- NOVO: conferência de SEGURANÇA item por item (`ferramentas/conferir_seguranca.sql`: cada função com definer,
  search_path, quem executa e conteúdo; cada tabela com RLS e privilégios; cada regra de acesso; cada gatilho; tempo
  real; área privada). Referência de produção gravada no zip (`CONFERENCIA/seguranca-producao.json`).
- TESTES: 161 arquivos idênticos; restauração 53 × OK (20.503 registros); SEGURANÇA IGUAL à de produção (139 funções,
  48 tabelas, 47 regras, 75 gatilhos, 23 tempo real, 1 área privada); "zerar a base de testes" funciona no
  reconstruído (4 × OK); reconstrução do zero × site oficial: 10 telas IGUAIS, versão 2.40.1. Sem segredos.
- `ad12ad2` é o ponto de partida da varredura do próximo backup. GUARDADO pelo dono (07/12/2026) no OneDrive, pasta
  `ARTAS\Artas Industria\BKP`; conferido pelo código SHA-256 (A56D4540…62ECC4C): idêntico ao gerado e testado.

## ✅ 14/12/2026 · DECISÕES 003 (v2.42) E 001 (v2.43) PUBLICADAS (banco de produção v2.43.0; site v2.43.0)
- 14/12: 3ª revisão dos prints (5 acertos: abas no celular, mesma data no Usar e no card, Perda da massa abaixo do
  Finalizar, nome da receita no "Chegou base", situação das bases em números) feita; depois, a pedido do dono:
  BACKUP COMPLETO v2.41.0 → ensaio numa cópia restaurada com os dados reais (tudo OK) → banco de produção v2.42
  (CONFERÊNCIA 10 × OK) e v2.43 (10 × OK) → conferência extra (180 lançamentos iguais a antes, 9 pesagens viraram
  bases, tempo real ligado) → site publicado na `main` → LISTA: 003 e 001 🟢.
- Conferido no site oficial (usuário de conferência, só leitura): versão 2.43.0, Programação, Pesagem (bases),
  Produção Masseiras e Início sem erros. Aviso "294 bases de ontem na masseira sem devolver" = 4 programações de
  TESTE (02/12 e 11/12) com bases recebidas e nunca batidas: dado de teste, não defeito; some com a limpeza.
- "Zerar a base de testes" atualizado para as tabelas novas da v2.43 (testado numa cópia com os dados reais).
- Histórico da preparação (13/12):
- Pedido do dono (13/12): executar a 003 (homologação de 09/12 = v2.42) e depois terminar a 001 (= v2.43) com as
  correções da revisão dos prints, mostrando os prints das duas ANTES do backup e de aplicar em produção.
- Produção conferida: o banco de produção está na **v2.41.0** (a homologação nunca foi aplicada).
- FEITO na branch `claude/eloquent-brown-kzf55x` (NÃO publicado na `main`; banco de produção NÃO alterado):
  - Branch da homologação (`5bd32c1`) juntada por baixo; a 001 renumerada para v2.43 (`banco/atualizar-banco-v2.43.sql`),
    mantendo a regra R15 (motivo para pesar acima do programado) dentro do `registrar_producao` novo.
  - `js/demo/banco-demo.sql` = demonstração da `main` + v2.42 + v2.43.
  - Testes no banco de demonstração: homologação 53 × OK (R1, R2, R3, R5 com OK do comprador, R9, R10, R12, R15, R20,
    X1 e ataques: sem login, conta sem perfil, padeiro, pesagem, diretoria, almoxarifado; tabela do inventário
    protegida); pesagem/masseiras 52 × OK (inclui: balde com problema NUNCA é reaproveitado). CONFERÊNCIA das duas
    atualizações: tudo OK.
  - Correções da revisão dos prints (lista no CHANGELOG, v2.43). Prints novos: os que faltaram (sobra de hoje,
    remarcação diminuindo a programação antiga e "Cancelada por remarcação", "Usar" parcial, devolução com diferença)
    e os da homologação.
  - Achado nos prints: Simulação do faturamento só de consulta (diretoria) cortava o nome do cliente; corrigido.
  - Testado também: o banco recusa pesar para programação de dia que já passou (até para o administrador).
- 14/12: 2ª revisão dos prints (001) e pop-up "Acima do programado" (003) FEITOS na branch (lista no CHANGELOG,
  v2.43; notas nos arquivos das decisões). Testes 52 × OK + 53 × OK, CONFERÊNCIA OK, 40 prints (tablet/celular,
  claro/escuro) enviados ao dono. Aguardando o OK dele.

## ✅ 09/12/2026 · v2.42.0 DECISÕES DA HOMOLOGAÇÃO (questionário do dono) · PUBLICADA em 14/12 (ver acima)
- Branch `claude/decisoes-homologacao-v2.42`. Publicar (merge na `main`) e aplicar o banco v2.42 SÓ com o OK do dono,
  depois do backup. Itens: R1, R2, R3, R5, R9, R10, R11, R12, R13, R15, R20 e X1 (detalhes no CHANGELOG).
- Testado no banco de demonstração: 33 regras pelo banco (todas OK, 2ª aplicação também) e as telas pelo navegador
  (pedido, cópia, bonificação, recebimento sem nota, inventário com OK do comprador no computador e no celular,
  tablet da pesagem acima do programado, requisição só de embalagem, R$ escondidos do almoxarifado, Masseira).
- FALTA: R16 (estoque de bases prontas/PI na pesagem): desenho esperando a escolha do dono.
- Pendentes com o dono: R4 (saldo negativo, rever no uso), R8 (conferência cega), limite de data futura do R12
  (feito: data do pedido até hoje), R14 (tolerância de peso), R17 (sobra de bases do dia: decidir com o engenheiro).

## 📌 DECISÕES DO CHAT (registro com data; o chat do claude.ai lê CLAUDE.md, ANDAMENTO.md e CHANGELOG.md daqui)
- 23/12/2026 · AJUSTES DA v2.49 ANTES DE PUBLICAR (5 itens: restos da junção no CSS; "Emprestada" → "de outra linha";
  parada amarela no Painel e no Histórico; parada com batelada aberta sem alerta de atraso; `semaforos()` com a massa de
  outra linha). Feitos no ramo e testados (ver seção da DECISÃO 006); registrados em "Ajustes durante a execução" da 006.
  NÃO aplicar o banco e NÃO publicar sem o OK do dono.
- 21/12/2026 · DECISÃO 006 (NOVAS CORES DAS MASSEIRAS: vermelho = o padeiro precisa agir agora; amarelo = parada; tempo
  máximo de inatividade no cadastro; contagem só com base na fila). Entra na v2.49, antes do ensaio; aprova os 3 ajustes
  de 20/12 da 005. Gravada em `docs/decisoes/2026-12-21_novas-cores-das-masseiras.md`. 🔵 EM ANDAMENTO: feita no ramo,
  testada na demonstração; NÃO ensaiar, NÃO aplicar o banco e NÃO publicar sem o OK do dono.
- 16/12/2026 · DECISÃO 005 (ajustes da Pesagem + Produção Masseiras: Apontar perda, avisos da pesagem com o que fazer,
  mudar o dia só engenharia, base pesada nunca volta a matéria-prima, fila por LINHA, blocos por linha no tablet, paradas
  de masseira, massa de outra linha). Gravada em `docs/decisoes/2026-12-16_ajustes-pesagem-masseiras.md` com a PROPOSTA
  TÉCNICA (banco v2.45 + telas v2.45.0) e 7 perguntas ao dono. 16/12: OK do dono + respostas (no arquivo da decisão).
  🔵 EM ANDAMENTO no modo demonstração; NÃO publicar nem mexer no banco real antes do OK nos prints. Achado: brecha na correção de
  lançamento (a baixa dos pós da pesagem podia ser corrigida em até 1 h, devolvendo pós ao saldo): entra na v2.45.
  Token do Supabase dos segredos de rede recusado (401) em 16/12: renovar antes de aplicar o banco.
- 15/12/2026 · DECISÃO 004 (abas em formato de pasta, `docs/decisoes/`) + 1ª revisão dos prints: aplicada e publicada
  na v2.44.0 (🟢 IMPLEMENTADO).
- 13/12/2026 · VERSÃO FINAL 4 + PALETA (substitui as decisões anteriores do dia sobre pesagem/maceiras): data de
  produção na programação; Pesagem em abas (A pesar / Na pesagem / Feito hoje) com faixas coloridas por data; fim da
  transferência automática ao pesar; botão único Enviar (hoje = na hora; data futura = envio agendado, liberado às
  00:00 da data); cancelar/remarcar/antecipar; reaproveitar mistura "Sem programação" ("Usar X", sem baixar matéria-
  prima de novo); devolução das maceiras com motivo; descarte só na pesagem (perda com custo + aviso à engenharia);
  alertas; DIÁRIO DA PRODUÇÃO (tabela só de inclusão, gravada pelo banco) + linha do tempo no detalhe; paleta fixa
  (amarelo = olhe aqui, azul = toque aqui, vermelho = cuidado, verde = hoje/concluído, cinza = secundário). Fora:
  etiqueta impressa, "próximo dia útil", telas dos relatórios do Diário. O dono pediu a PROPOSTA TÉCNICA antes de
  mexer: entregue no chat em 13/12 (resumo abaixo, em "PROPOSTA v2.42"); AGUARDANDO OK.
- 02/12/2026 · alinhamento com o chat: (1) "recarregar sozinho quando o CSS não carregar" já existia (v2.27.1/v2.28.0,
  `conferirVisual` em js/app.js): TESTADO hoje (falha curta → busca de novo sem recarregar; falha longa → recarrega 1
  vez e abre com o visual) e retirado das pendências. (2) Artas = produto da Palamoni Consultoria Empresarial para
  comercializar; linhas Artas Indústria (este repositório) e Artas Gourmet (restaurantes); INPI a fazer. (3) Tablet:
  feitos atualização automática desligada e bateria 80%; faltam reinício automático e permanecer ativo. (4) Drive:
  backups de 24/11 e 30/11 AINDA NÃO guardados (dono). (5) Regra nova no CLAUDE.md: manter os 3 arquivos publicados
  a cada entrega; mensagens "DECISÃO DO CHAT" são registradas aqui e aplicadas.

## ✅ 02/12/2026 · DOCUMENTAÇÃO: VISÃO GERAL NO CLAUDE.md + CHANGELOG.md (pedido do dono)
- CLAUDE.md: as regras permanentes ficaram iguais; acrescentada a "VISÃO GERAL DO SISTEMA" (objetivo, tecnologias,
  pastas, papéis, telas, modelo de dados com as 48 tabelas, regras de negócio, parâmetros, decisões técnicas,
  pendências), levantada do código e do banco de produção.
- CHANGELOG.md (novo): histórico do mais recente ao mais antigo (git desde 24/11; antes, `versao_banco`, `banco/`,
  marcas de versão do CSS e CONTEXTO_PROJETO). Manter o CHANGELOG atualizado a cada entrega, junto com o ANDAMENTO.

## ✅ 02/12/2026 · LIMPEZA: VOLTOU AO PONTO DE PARTIDA DAS DEMONSTRAÇÕES (OK do dono)
- Ponto de partida = carga de 29/11 (46 implantações) + ajuste das farinhas de 30/11 (inventário): guardado no banco
  (schema `demo_base`; conferido de 2 jeitos: lançamentos que ficam × foto do backup de 30/11, iguais).
- Apagado dos testes do dono (nada do usuário protegido): 75 lançamentos, 13 programações, 5 pesagens, 5 bateladas,
  4 transferências, 1 recebimento, 27 avisos. Cópia em `backup_demo_20261201_2350`; auditoria "LIMPEZA DOS TESTES".
  Conferência 4 × OK; saldos: Coamo 400.000, Nordeste 350.000, Anniela 300.000, Maria Inês 260.000, Realta 220.000,
  integral 70.000 kg.
- Repetível: `ferramentas/zerar_demonstracao.sql` (CLAUDE.md › LIMPEZA). Testado no banco de demonstração (trava do
  protegido para sem apagar; limpeza volta saldos e custos exatamente; 2ª vez também).

## ✅ 02/12/2026 · v2.40 MARCAS COM MAIÚSCULA + FARINHAS COM NOMES REAIS + AVISO DE CIÊNCIA PARA O COMPRADOR
- Banco v2.40 APLICADO (4 × OK): `nome_padrao` mantém com maiúscula os NOMES PRÓPRIOS de marca (lista no banco:
  Nordeste, Coamo, Anniela, Realta, Maria, Inês; marca nova = atualização do banco). Decisão do dono.
- Farinhas renomeadas (salvar_produto, usuário conferencia): MP001 Farinha Nordeste (A), MPF2 Farinha Coamo (B),
  MPF3 Farinha Anniela (C), MPF4 Farinha Realta (D), MPF5 Farinha Maria Inês (E).
- App v2.40.1: `AvisoRecebimentos` (js/resumos.js) = aviso COMPACTO "N recebimentos para dar ciência (X com diferença
  do pedido · Y sem pedido) [Ver e dar ciência]" no Painel do comprador, Pedidos de compra (substitui a faixa grande),
  Posição de estoque e Kardex; só para quem dá a ciência (comprador/admin). Sininho e Início já mostravam.
  Testado na demonstração: recebimento com preço maior e sem pedido aparecem nos 4 avisos, no Início e no sininho do
  comprador; o botão abre a lista; depois da ciência tudo some.

## ✅ 30/11/2026 · v2.39.2 TABLET FIXADO: BOTÃO VOLTAR NÃO FECHA O ARTAS
- Com a tela fixada (Samsung "Fixar a tela"), o Voltar do Android na tela inicial fechava o app e o tablet ficava
  preso na abertura, piscando a mensagem de desafixar. Agora, para o usuário do tablet (só padeiro/pesagem), o app
  guarda um "degrau" extra no histórico (`artasTrava`, js/app.js): o Voltar não faz nada. Testado: 4× Voltar na tela
  das masseiras e ela continua aberta. Demais usuários: Voltar normal.
- v2.39.3: o dono ainda viu piscar (provável versão antiga no tablet e/ou o Chrome do Android ignorando degrau criado
  sem toque). O degrau agora também é criado no 1º toque na tela (`toque: 1`), e o topo do tablet mostra a VERSÃO
  ("Tablet da produção · versão X") para conferir se atualizou.

## ✅ 30/11/2026 · v2.39.1 FARINHAS: TOTAL E 2 BARRAS (pedido do dono; aguardando validação dele)
- Bloco Farinhas = grupo EXATAMENTE "Farinha" (Farinha 1–5). A integral foi para o grupo "Farinha integral" (pelo
  `salvar_produto`, usuário `conferencia`): continua farinha no sistema, só não entra no bloco.
- Linha TOTAL (saldo e consumo/dia). Duas barras menores: VERDE "Comparado às outras" (com o tracinho do mínimo) e AZUL
  "% do total" (com o % escrito). Títulos dessas colunas em 2 linhas para a tabela caber em 1280 px.

## ✅ 30/11/2026 · v2.39 PAINEL DO COMPRADOR › FARINHAS (pedido do dono; aguardando validação dele)
- Só farinhas no bloco: regra = GRUPO "Farinha" do cadastro (descrição só para produto sem grupo). Cadastro (pelo
  `salvar_produto`, usuário `conferencia`, auditado): "Farinha de soja" e "Fuba italiano" passaram para o grupo
  "Ingrediente"; Farinha 1–5 ganharam a classificação A–E (integral sem classificação).
- Saldos de TESTE diferenciados por INVENTÁRIO (Depósito produção, motivo "outros", obs. "TESTE do Claude… pedido do
  dono"): Farinha 1 350.000 kg, 2 400.000, 3 300.000, 4 220.000, 5 260.000 (integral 70.000).
- Tela: ordem do maior saldo para o menor; coluna nova "Comparado às outras" com barra VERDE (saldo ÷ maior saldo
  entre as farinhas) e tracinho tracejado do ESTOQUE MÍNIMO (quando cadastrado; abaixo dele aparece "⚠ abaixo do
  mínimo"); rótulos nas células (cartões no celular). Nenhuma farinha tem mínimo cadastrado ainda.
- Observação: a troca de farinha na masseira (`ehFarinha` de `js/telas/maceiras.js`) ainda aceita produto pelo nome
  ("Farinha de soja" apareceria como opção): alinhar com a regra do grupo se o dono quiser.

## ✅ 30/11/2026 · BACKUP COMPLETO v2.38.0 entregue (`backup_artas_v2.38.0_2026-11-30.zip`, ~7 MB; versão final da tarde, código `6c79cc3`)
- Gerado por `ferramentas/gerar_backup.py` com os dados de produção. Modelos do pacote completados
  (`ferramentas/modelos_backup/`): passo 8C (religar a integração do ERP: senha do usuário `integracao`,
  `C:\Artas\config.ini`, endereço novo do Supabase) e 8D (tablets), Parte E2 no guia do dono.
- TESTES: arquivos 155/155 idênticos (SHA-256) e 154/155 iguais ao site no ar (só o ANDAMENTO, mudado depois);
  restauração num PostgreSQL de teste: 48 conferências OK, banco 5 × OK, rodar de novo recusado, usuários com
  "trocar senha". RECONSTRUÇÃO DO ZERO só com o zip (site + banco + dados no navegador) × site oficial: 8 telas
  com os mesmos números (Pedidos pendentes, Painel, Produtos, Fichas, Fornecedores, Frota, Estoque, Cadastros) e
  mesma aparência. Nenhuma chave secreta. Dono guarda no Drive "Backups sistema estoque".
- Último backup gerado de novo com o código `6c79cc3` (regra do backup no CLAUDE.md + testes): arquivos idênticos,
  restauração OK e reconstrução do zero com as 10 telas IGUAIS ao site oficial. `6c79cc3` é o ponto de partida da
  varredura do próximo backup. Testes guardados no
  projeto: `ferramentas/testar_restauracao.mjs` e `ferramentas/reconstruir_e_comparar.cjs` (CLAUDE.md › BACKUP).
- Não dá para ler daqui as configurações de login do Supabase nem a lista de funções (o token é só do banco); o
  prompt traz os valores que o sistema exige.

## ⏳ 13/12/2026 · PESAGEM/MASSEIRAS (decisão 001, renumerada para **v2.43** em 13/12; os nomes v2.42 abaixo são de antes)
- O dono deu o OK final da decisão 001 e pediu: "me mostre os prints dos testes antes de aplicar em produção".
- FEITO (na branch `claude/eloquent-brown-kzf55x`, NÃO publicado na `main`, banco de produção NÃO alterado):
  - Banco `banco/atualizar-banco-v2.42.sql` (+ fim do `js/demo/banco-demo.sql`): lotes de baldes, Diário da produção
    (só inclusão), envio agendado (00:00 de Brasília), usar/remarcar/antecipar/cancelar envio/devolver/receber
    devolução/descartar/perder a massa, sobras da masseira, alertas da engenharia. Testes: 50 × OK (fluxos + ataques
    sem login, conta sem perfil, comprador e padeiro tentando ações da pesagem; rodar 2 vezes = idempotente).
  - Telas: Pesagem em 3 abas (A pesar / Na pesagem / Feito hoje), pop-ups grandes, Programação "para Hoje / Amanhã /
    Escolher data" + aba "Pesagem (baldes)" + linha do tempo no detalhe; masseira com "Sobra de ontem", Devolver e
    "Perdi esta massa"; avisos compactos da engenharia no Início e na Programação; paleta amarelo/azul/vermelho.
  - Prints no modo demonstração: tablet 800, celular 390, computador 1280, temas claro e escuro; sem erro no console.
- FALTA (depende do dono): OK nos prints → aplicar o banco v2.42 em produção (Management API, CONFERÊNCIA) → só então
  publicar o site na `main` (a tela nova precisa do banco novo). Depois: decisão 001 vira 🟢 e começa a 002.

### Registro da proposta (13/12/2026)
- Banco v2.42: tabela `misturas_lotes` (cada grupo de baldes: receita, quantidade, programação ou "Sem programação",
  data de produção, pesado em, origem pesada/do estoque/devolvida, com problema, troca de ingrediente, custo, situação
  na pesagem/agendado/enviado/recebido/devolvendo/descartado); `transferencias.liberar_em` (envio agendado sem rotina:
  o tablet e o `receber_transferencia` filtram pela data); tabela `producao_diario` (só inclusão; gatilho recusa
  alterar/apagar; escrita só pelas funções). Funções novas: `enviar_mistura`, `usar_mistura`, `remarcar_mistura`,
  `devolver_mistura`, `receber_devolucao`, `descartar_mistura`; trocadas: `registrar_producao` (sem envio automático,
  cria lote, data de produção na avulsa), `cancelar_programacao` (lotes → "Sem programação"), `salvar_programacao`,
  `iniciar_batelada`, `finalizar_dia` (sobras). Alertas calculados na leitura (sem rotina agendada).
- Telas: Pesagem em 3 abas com faixas coloridas; pop-ups grandes Usar / Devolver / Descartar; Programação com
  "Programar produção para: Hoje / Amanhã / Escolher data"; masseira com Recebido / Produzido / Sobrando e "Devolver";
  linha do tempo pelo Diário no detalhe da programação. Cores novas `--amarelo`/`--amarelo-f` nos 2 temas.
- RESPOSTAS DO DONO (13/12): (1) "Atrasados" = só informativo, sem Pesar ("para recuperar, aumente a programação de
  hoje"); v2.38 mantida. (2) Remarcar/antecipar: o balde SAI da programação antiga (senão produz 2 vezes) e entra na
  da mesma receita na nova data. (3) DUAS perdas diferentes: BALDE (mistura não batida) = descarte só na PESAGEM;
  MASSA (balde já batido com farinha/fermento/água/gelo, virou o próximo PI) = perda na MASSEIRA. O "Registrar perda"
  atual da masseira (que dá baixa no balde) sai; entra "Perda da massa" na batelada (proposta enviada ao dono).
  (4) Envio parcial: opção A aprovada (vem com todos, com − / +). Motivos da perda da massa APROVADOS. FALTA
  só o OK final (dono vê com o chat). [OK final dado depois; ver acima.] Resumo: docs/decisoes/2026-12-13_001_resumo-da-conversa-com-o-code.md

## ⏰ LEMBRETE ATIVO (dono, 08/12/2026) · LEMBRAR NO FIM DE CADA RESPOSTA, EM TODA CONVERSA DO PROJETO, ATÉ CONCLUIR
1. **Roteiro de testes** (fazer JUNTO com o dono): roteiro passo a passo para testar COMPRAS (pedido → recebimento →
   divergência/ciência), TRANSFERÊNCIAS (separar → enviar → receber/cancelar) e PRODUÇÃO (programar → pesar → enviar
   base → masseira iniciar/finalizar → finalizar o dia), com o que conferir em cada passo.
2. **Dividir o sistema em módulos** (definir JUNTO com o dono): como separar o Artas em módulos (ex.: estoque/compras,
   produção, faturamento, frota) para organizar, contratar e vender por partes.
3. **Testar o apontamento da temperatura** (v2.41, teste do dono): ligar "Controlar temperatura" numa ficha, finalizar
   uma batelada no tablet digitando a temperatura e conferir no Histórico da produção e em Finalizar bateladas.

Acrescentados pelo dono em 15/12/2026 (pedido no chat; escopo de cada um a detalhar com ele):
4. **Automatizar a despesa de manutenção da frota.**
5. **Checar os relatórios de manutenção da frota.**
6. **Criar o módulo de manutenção.**
7. **Criar o módulo de logística.**
8. **Fazer estágio na logística.**

Acrescentado pelo dono em 17/12/2026 (quantidades encerradas em 28/12/2026: vale o inventário de 18/12):
9. **Conferir o PREÇO da EM060 (Caixa forma do pão de alho), lançamento #1410**: R$ 106,50 por unidade (5.000 un =
   R$ 532.500,00) parece preço de caixa/milheiro lançado como unidade; as compras seguintes saíram a R$ 1,02 e R$ 0,61.
   Em 28/12 o custo médio estava em R$ 7,26. Falta o dono ou o comprador informar o preço certo da nota.
Quando um item terminar: tirar daqui e do CLAUDE.md (lembrete ativo).

## ✅ 08/12/2026 · v2.41.0 TEMPERATURA DA MASSA · banco APLICADO em produção (6 × OK) e site publicado
- Decisão do dono (07/12, confirmada com o engenheiro de produção): o controle fica no CADASTRO DO PI (ficha técnica),
  não preso ao nível massa (ex.: panetone = esponja + massa final → 2 medições, uma em cada PI).
- Fichas técnicas: "Controlar temperatura" (sim/não) + temperatura MÍNIMA e MÁXIMA (°C), uma faixa por PI; coluna
  "Temperatura" na lista; alteração vai para o histórico da ficha. Banco valida (0 a 60 °C, mín. ≤ máx., faixa
  obrigatória com o controle ligado; tela antiga sem o campo não apaga o que está gravado).
- Tablet da masseira: PI com o controle → depois do "SIM, TERMINOU", teclado GRANDE para a temperatura (até 2 dígitos
  e 1 casa depois da vírgula; botão só libera com número válido); várias bateladas = uma temperatura por batelada.
  Gravada em `bateladas.temperatura_final` (quem, quando e tablet já registrados; auditoria pelo gatilho).
  FORA DA FAIXA SÓ REGISTRA: nenhum aviso, nenhuma trava (decisão do dono). PI sem o controle: como antes.
- Finalizar bateladas (engenheiro): coluna "Temp. (°C)" opcional nas esquecidas; temperatura nas finalizadas e no
  Excel. Histórico da produção: "temperatura da massa X °C" na finalização.
- Testes: PGlite (18 casos: faixa recusada sem valor/mín.>máx./99 °C/texto; padeiro sem temperatura → pede; 250 →
  recusa; senha errada; 31,5 fora da faixa → grava; PI sem controle; engenheiro sem temperatura; sem login, padeiro
  na ficha e função interna recusados); demonstração no navegador (engenheiro salva a faixa; tablet 800 e celular 390,
  claro e escuro: 2 bateladas finalizadas com 31,5 e 22 °C gravadas; sem erros). Produção: as 4 funções trocadas
  conferidas idênticas antes de aplicar.
- FUTURO (dono): RELATÓRIO de temperaturas para a Qualidade; como fazer será decidido na hora.
- Token do Supabase renovado em 08/12 ("claude-artas-3", 30 dias; segredo de rede do ambiente pss-estoque). O
  formulário seguro do chat fechou sozinho de novo; funcionou pelo "Adicionar segredo" do ambiente.

## 📋 PENDÊNCIAS EM ABERTO (lista consolidada em 30/11/2026; detalhes nas seções abaixo)
✅ LIMPEZA DOS TESTES + EMBALAGENS REAIS · FEITA EM 17/12/2026 (OK do dono) · banco v2.47
- Antes: backup completo v2.44.7 (abaixo). Conferência e ensaio em produção (transação desfeita) antes de aplicar.
- SAÍRAM (dados de teste): 263 lançamentos fora da carga, 25 programações, 18 pesagens, 6 bateladas, 22 bases,
  25 transferências, 5 requisições, 52 avisos da produção, 39 linhas do diário, as embalagens fictícias (EM001-EM064
  antigas com saldo zero e as de teste EM065-EM067; a EM015 estava com −3). Nada do usuário protegido, nenhuma em
  ficha ou pedido. Cópias para desfazer: `backup_demo_20261217_0153` e `backup_embalagens_20261217_0153`.
- MATÉRIA-PRIMA, escritório, limpeza e outros: de volta ao ponto de partida (0 diferenças; saldo = soma dos locais).
- EMBALAGENS REAIS: 69 da planilha do dono (16/12), códigos EM001-EM069 na ordem da planilha, grupos Bobina/Caixa/
  Forma/Embalagem; 24.862,5 kg (bobinas) + 2.188.811 un; tudo no Almoxarifado; baixa só por requisição; custo 0
  (pega o preço da 1ª compra); fornecedor em branco; mínimo da planilha. 69 de 69 conferem (planilha de conferência
  entregue ao dono; fica fora do repositório). Nenhuma embalagem dentro de ficha técnica.
- Ficaram intactos: usuários (11), fichas (54) e itens (433), masseiras (6), operadores (8), fornecedores (46), frota.
- Banco v2.47 (aplicado; conferência 6 × OK no demo e em produção): sigla "EP" (e "EP " + letra maiúscula) e marcas
  novas no nome_padrao; produto com custo 0 pega o custo da 1ª entrada com preço (sem média com zero);
  usar_minimo = calculado.
- `zerar_demonstracao.sql` NÃO mexe mais nas embalagens (viraram dado real): nem saldos, nem lançamentos, nem as
  transferências/requisições/recebimentos que movimentaram embalagem. Ensaio em produção OK.
- PENDENTE DO DONO: confirmar se o código da planilha (2, 3, 4...) é o código do ERP (para preencher "Código no ERP").
- ✅ VÍDEO DE TREINAMENTO + MANUAIS DA REQUISIÇÃO (17/12/2026, entregues ao dono): 4 vídeos MP4 com legenda + voz
  sintética (completo 5,6 min; PCP/Juliano 2,5; Almoxarifado/Carlos 2,2; Comprador/Ivan 1,3) + legenda .srt + 3 manuais
  PDF (Juliano, Carlos, Ivan) com as telas novas. Roteiro: bobina 20 kg → 20; bobina 20 kg → bobina inteira de 21 kg
  (separa e envia de uma vez); 200 caixas → 198 recebidas pelo CELULAR com motivo; 2 caixas voltam ao almoxarifado
  ("Diferença não recebida" → Receber); comprador vê 1.000 → 802 caixas (Estoque por local + Kardex). Gerador único em
  `ferramentas/manuais/` (roteiro = prints e vídeo) + `ferramentas/videos/` (voz piper pt_BR-faber, montagem). Ver os
  LEIA-ME. Entregues pela pasta `manuais-requisicao/` (fora do git). Conferidos: fotos uma a uma, quadros do vídeo a
  cada 10 s, sincronia voz × tela, transcrição da voz. PENDENTE DO DONO: assistir e dizer se quer ajuste.

⏸ EM ESPERA (pedido do dono em 16/12/2026: "deixa em stand-by, depois eu volto aqui"; RETOMADA em 18/12):
- 18/12/2026 (dono retomou): a 005 virou **v2.49** (o site já estava na v2.48; banco `atualizar-banco-v2.49.sql`, aplicado
  depois da v2.48). Ajustes do dono aplicados: (1) premissa de 17/12: avisos da Pesagem e "Chegando da pesagem" viram
  ETIQUETAS DE PENDÊNCIA ao lado do título (componente `EtiquetaPendencia` + `Cabecalho pendencias=`; nada de faixa);
  (2) mudança na resposta 2: sem a faixa "Masseiras em produção" no topo; FINALIZAR só pelo pop-up da masseira (1º
  botão, verde, no topo); quadrado "Batendo · N min" + quem iniciou + "Pronta para finalizar?" depois do tempo médio.
  Correção da revisão: "Na fila" = bases recebidas esperando bater (antes mostrava o que falta). Testes do banco
  refeitos: 83 OK, 0 falha; CONFERÊNCIA OK. Prints novos entregues ao dono em 18/12. Detalhes no arquivo da decisão.
- 20/12/2026: 3 ajustes do dono nos pop-ups (selos "Atrasada/No prazo" em pílula numa linha; título do pop-up da
  masseira centralizado; "Sim, parar a masseira", "Sim, parar" (sem carrinho) e "Sim, apontar perda" em vermelho forte
  nos dois temas, nada de salmão). Prints novos (61) entregues em 20/12. Banco não mudou.
  Falta: OK do dono/chat nos prints → token → backup → ensaio → banco v2.49 → main.
- 21/12/2026: chat APROVOU os ajustes de 20/12 e mandou a decisão 006 (novas cores das masseiras), feita no mesmo ramo
  (ver topo do arquivo). Backup completo v2.48.0 feito e testado; token valendo. Falta: OK do dono/chat no ramo →
  ensaio → banco v2.49 → main.
- DECISÃO 005 · v2.45 (Pesagem + Produção Masseiras por linha, paradas, massa de outra linha). PRONTA e testada SÓ no
  modo demonstração, no ramo `claude/pensive-edison-fo9lp8` (fora da `main`; nada publicado, banco real intocado).
  Prints (47) e o texto de revisão já entregues ao dono. PRÓXIMO PASSO DO DONO: mandar os prints + o texto ao chat e
  trazer a resposta ("OK nos prints da Decisão 005, pode seguir para o banco real" ou os ajustes).
  Depois do OK: passo a passo do token novo do Supabase (o atual venceu) → backup completo → ensaio numa cópia com os
  dados reais (PARAR se alguma masseira tiver 2 linhas) → aplicar banco v2.49 → levar o ramo para a `main` e publicar
  → CHANGELOG, ANDAMENTO e lista de decisões (🟢 IMPLEMENTADO 2.49.0).
  Os itens 1 (parada por falta de insumos) e 3 (cor da masseira batendo) da lista de 15/12 abaixo entram nesta v2.45;
  o item 2 (masseira batendo sem aparecer) conferir depois dela.

🔜 PARA FAZER AMANHÃ, 15/12/2026 (pedido do dono em 14/12; fazer JUNTO com ele):
1. Masseiras: botão PARADA DE MÁQUINA por FALTA DE INSUMOS: quando o padeiro não consegue finalizar a massa por
   falta de forma, de carrinho para os pães e coisas assim. Registrar quem, quando, motivo e quanto tempo ficou parada.
2. CONFERIR um defeito: o dono pôs massas para bater e a masseira NÃO aparecia direito na tela como "batendo, falta
   finalizar". Achar a causa (o que a tela mostrou × a situação da batelada no banco) e corrigir.
3. Masseira que está BATENDO com COR mais forte, que se veja de longe (sempre com ícone + texto, não só cor; nos dois temas).

Depende do dono:
- Tablet da produção: FEITOS pelo dono: tela fixada (30/11), atualização automática desligada e bateria protegida em
  80% (02/12). FALTA: desligar o reinício automático (Assistência do aparelho e bateria › Otimização automática) e
  ligar "Permanecer ativo" (Opções do desenvolvedor); Galaxy Store em "Nunca" (passo a passo dado em 30/11).
- Cadastrar os operadores reais (padeiros e balança, senha de 6 números digitada pela pessoa); criar o usuário do
  tablet da BALANÇA (papel só Pesagem); dar ao engenheiro os papéis engenharia + gestor da produção.
- Cadastrar fichas por massa (rendimento) e produtos comerciais; preencher tempos e tolerâncias; 2ª etapa do
  rendimento em pacotes com o engenheiro; embalagens em bobina (compra em kg + fator).
- Usuário `conferencia` (do Claude): tirar os papéis Integração e Padeiro.
- Registro da marca Artas no INPI (produto da Palamoni para comercializar; linhas Artas Indústria e Artas Gourmet).
- Segurança: revogar tokens antigos do Supabase; GitHub com 2º e-mail e verificação em 2 etapas.
- Backups: o de 05/12 está GUARDADO no OneDrive do dono (pasta ARTAS\Artas Industria\BKP, conferido em 07/12);
  faltam os de 24/11 e 30/11 (se ainda existirem); backup do VENDAS pendente (e dizer onde roda o programa que gera os dados do vendas).
- Conferir no `artas.log` do servidor as linhas "Enviado ao VENDAS". Comprar os tablets.
Propostas esperando OK do dono:
- ⏰ Com o dono (lembrete ativo acima): roteiro de testes; dividir o sistema em módulos; dono testar a temperatura.
- Relatório de TEMPERATURA DAS MASSAS para a Qualidade (futuro; registro já funcionando desde v2.41.0).
- Faturar hoje: redesenhar a coluna "O que falta" (no tablet pede rolagem lateral).
- Padeiro criar a própria senha no 1º acesso.
- Rendimento em pacotes: estimativa da programação em pacotes; campo "peso do pacote" para outras gramaturas.
- Subtítulo cortado embaixo do nome da masseira (o dono ia conferir na tela).
- Opcionais: esconder custos também no banco para pesagem/padeiro; levar os testes para o repositório.
Futuro já decidido: estoque de pão pronto no Faturamento; módulo de embalagem; frota consultando o Firebird.

## ✅ 30/11/2026 · v2.38 DIA QUE PASSOU, PASSOU (decisão do dono)
- Pesagem e masseiras trabalham SEMPRE no dia de hoje: não pesam nem iniciam batelada em programação de dia que já
  passou, mesmo sem o engenheiro ter finalizado o dia (vale para todos, inclusive admin). O dia de hoje nunca trava.
  A pendência de ontem é só do engenheiro ("Finalizar o dia", v2.37, com registro de quem e quando).
- Batelada que JÁ estava batendo continua podendo ser finalizada; base fora da programação (com motivo) segue igual.
- Banco v2.38 APLICADO em produção (4 × OK): trava em `registrar_producao` e `iniciar_batelada` (`v_prog.data <
  _hoje()`). App v2.38.0: tablet da pesagem só "Hoje" e "Amanhã" (saiu "Ontem"); Programação e pesagem num dia que
  passou = só consulta (sem fila de pesagem nem botão Pesar, com nota).
- Testado: PGlite (2 × OK; pesar/iniciar ontem recusados, inclusive admin; hoje funciona; batelada batendo de ontem
  finaliza; depois o dia finaliza) e navegador (fila some e nota aparece ao voltar para ontem; sem erros).

## ✅ 30/11/2026 · v2.37 FINALIZAR O DIA DA PRODUÇÃO (decisão do dono)
- Regra do dono: cada dia é uma programação individual. No dia seguinte o engenheiro (admin, engenharia, gestor da
  produção) "finaliza o dia": um OK de ciente de como ficou (ex.: programado 100, feito 90). A pendência some e o
  histórico fica (as quantidades programadas NÃO mudam). Para recuperar o que faltou, AUMENTA a programação de hoje.
- Banco v2.37 APLICADO em produção (4 × OK): `programacao_dia_resumo(data)` e `finalizar_dia(data, obs)` (só dia que
  já passou; batelada batendo impede; observação opcional; grava "Dia finalizado: feitas X de Y receitas"; auditoria).
- App v2.37.0: `AvisoFinalizar` (js/resumos.js) virou aviso compacto "Produção de DD/MM para finalizar (N
  programações) [Finalizar o dia]" no Início e na Programação e pesagem; janela com massa × programado × feito ×
  situação, total e % cumprido, observação opcional. Finalizar uma programação por vez continua existindo.
- Testado: PGlite (2 × OK idempotente; 90 de 100; cancelada intocada; hoje, batelada batendo, repetir, pesar em dia
  finalizado recusados; anon, sem perfil, padeiro, comprador e update direto recusados; auditoria com quem) e
  navegador (1280 claro, 390 escuro: aviso, janela, finalizar, aviso some).

## ✅ 30/11/2026 · v2.36 REVISÃO GERAL (UX/UI, acessibilidade e desempenho; pedido do dono)
- Usuário de conferência do Claude: login `conferencia` (criado pelo dono, todos os perfis menos admin; senha
  trocada pelo banco e guardada só no ambiente do Claude, nunca no repositório). Testes no site oficial e com o
  banco real usam esse usuário (só leitura nas varreduras).
- CARTÕES: valor nunca quebra (`.cartao-valor`, `.kpi b`, `.valor-cabe`): fica numa linha e diminui sozinho até
  caber (`iniciarAjustesTela` em `js/ui.js`, que também faz o ajuste de altura das tabelas da v2.35).
- DESEMPENHO: (1) `sw.js` guarda na instalação SÓ O NÚCLEO (antes ~700 KB por versão em cada aparelho, com PDF/Excel
  até no tablet do padeiro); o resto é guardado ao usar (busca com `no-cache`, nunca mistura versão velha).
  (2) `demo.js` só é baixado no modo demonstração (`import()` dinâmico no `api.js`). (3) Adiantar telas no tempo
  ocioso respeita "economia de dados"/2G. (4) Auditoria abre com os 500 mais recentes (antes 3.000 registros,
  5,5 s → 1,2 s), botão "Buscar mais (até 3.000)". Carga ao entrar já era por perfil (v2.26.1): mantida.
- TOQUE (WCAG 44 px): trilha "Início", seta voltar, botões de ícone (▲ ▼ ⤒), `.btn-peq` (‹ ›), `button.link` e
  `.btn-link` ganham área de toque invisível de 44 px em tela de toque (sem mudar o desenho).
- CELULAR: faixas `.chips`/`.abas` não alargam mais a página (Painel de Estoque e Painel do comprador rolavam para o
  lado).
- RÓTULOS (leitor de tela): unidade do `QtdUnidade`, filtros de Financeiro, Finalizar bateladas, Pedidos e o dia da
  Programação.
- Varredura: 42 telas × 390 claro / 800 escuro / 1280 claro com o banco real (admin-only na demonstração):
  mediana 0,4 s por tela, nenhum erro, nenhuma rolagem lateral, nenhum valor quebrado, axe (WCAG A/AA) sem
  pendências nos dois temas (contraste OK).
- Ideias para depois: no tablet (800) a "Faturar hoje" ainda pede rolagem lateral na tabela (coluna "O que falta").

## ✅ 30/11/2026 · v2.35 RELATÓRIOS USAM A TELA TODA NO COMPUTADOR (pedido do dono, vale para TODAS as tabelas)
- Largura: tela com tabela não tem mais o limite de 1600 px (`.conteudo-miolo:has(.tabela-rolagem)`): monitor
  grande = mais espaço para as colunas.
- Altura: `iniciarAjusteTabelas()` (`js/ui.js`, chamado no `app.js`) mede cada `.tabela-rolagem` e limita a altura
  até o fim da janela (refaz ao mudar a janela ou o que está acima). Cabeçalho travado no alto e total sempre à
  vista. `overscroll-behavior: contain`: no fim da rolagem da tabela a página não desce junto. Sobra < 240 px
  (lista mais abaixo na página) = regra antiga do CSS. Celular (cartões) e janelas (Modal) não mudam.
- Testado no navegador (Faturamento com os pedidos reais + Posição de estoque e Kardex da demonstração) em
  1920×1080, 1366×768, 1280×800, 800 e 390: cabeçalho e total visíveis após rolar até o fim, página parada, sem
  rolagem lateral. Em 1366×768 a "Faturar hoje" (sem linha de total) cai na regra antiga por falta de altura.
- Pendente (já existia): o cartão "Valor a faturar" (Pedidos pendentes) quebra o valor em duas linhas.

## ✅ 30/11/2026 · BANCOS v2.31 E v2.33 APLICADOS EM PRODUÇÃO (Management API, token dos segredos de rede)
- `checar_sql.py` OK nos dois. v2.31: 4 × OK. v2.33: 5 × OK. Banco de produção agora na 2.33.0.
- Conferido: `faturamento_dados()` como admin devolve os pedidos reais, e as 3 telas do Faturamento (código da
  `main`, v2.34) abriram com eles sem erro (cartões batem: faturam + parciais + não faturam = total de pedidos).
- Observação para depois: em 1280 px, com os nomes longos reais, a coluna "O que falta" (Faturar hoje) fica
  estreita no canto direito e a tabela pede rolagem lateral.

## ✅ 30/11/2026 · v2.33 MÓDULO FATURAMENTO (decisões do dono)
- App v2.33.0 PUBLICADO (menu "Faturamento": admin, diretoria, gestor da produção, engenharia e o perfil
  Faturamento, que agora vê SÓ estas 3 telas). Código: `js/telas/faturamento.js` (telas) + `js/faturamento-calc.js`
  (a conta, sem tela). Dados por UMA função do banco `faturamento_dados()` (o perfil Faturamento não lê as tabelas
  da produção). Banco v2.33 APLICADO em 30/11 (`banco/atualizar-banco-v2.33.sql`).
  1. Pedidos pendentes: cards valor a faturar, pedidos (+pacotes), CLIENTES (um cliente pode ter vários pedidos),
     "há 2 dias ou mais"; filtros período, clientes, produtos, "sem faturar há"; abas por pedido / por cliente;
     coluna "Sem faturar" (dias desde a data do pedido); clique abre os itens.
  2. Faturar hoje: pedidos em aberto × produção programada para HOJE (sempre de hoje para frente: pedido atrasado
     conta como produção de hoje). Oferta = já produzido + bateladas que faltam × rendimento (PACOTES). Massa com
     destino = só daquela marca; massa "a definir" cobre qualquer marca dela (a tela explica: "X de massas de …
     ainda sem marca"). Ordem de chegada = data, depois nº do pedido menor. Pedido só "Fatura hoje" se TODOS os
     itens completos; senão "Parcial" (e não segura o pão). Abas: por pedido, por massa (pedido × produção, com
     cada marca) e não parametrizados (produto do ERP sem massa ligada: etiqueta "não parametrizado").
     Estoque de pão pronto: fica para depois (decisão do dono).
  3. Simulação: ▲ ▼ ⤒ mudam a ordem e a conta refaz na hora ("nesta ordem faturam N pedidos a mais"); "Salvar
     ordem" vale para todos (tabela `faturamento_ordens`, histórico + auditoria: "Ordem salva por X em …",
     "ver alterações"); "Voltar à ordem de chegada"; pedidos novos entram no fim, na ordem de chegada.
- App v2.34.0: na SIMULAÇÃO a lista virou cartões ARRASTÁVEIS (pedido do dono): alça ⠿ arrasta na hora (mouse ou
  dedo); cartão: mouse = clicar e arrastar, dedo = segurar ~0,35 s e arrastar (passar o dedo rápido só rola a
  tela); os outros abrem espaço; rola a página perto da borda; teclado: alça + setas ↑/↓; ▲ ▼ ⤒ continuam.
  `ListaOrdem` em `js/telas/faturamento.js` (Pointer Events). Testado: mouse, alça, teclado, toque segurando e alça
  no toque (CDP), passada rápida não mexe; celular 390 sem sobreposição.
- Testado: PGlite (5 × OK, idempotente; Faturamento/admin leem e salvam; comprador, padeiro, sem perfil e anon
  recusados; insert direto recusado), conta (exemplo do dono: São Sebastião marcado não vira Guarani; Guarani
  coberto pelas massas sem marca até onde dá) e navegador (1280 claro, 390 celular perfil Faturamento, 800 escuro).

## ✅ 30/11/2026 · v2.31 AVISOS SÓ DO DIA E NA ORDEM DA PRODUÇÃO (decisão do dono)
- Regra: aviso de mudança só quando a produção muda NO DECORRER DO DIA (programação de hoje). Mudança para outro
  dia não avisa ninguém. Ordem: primeiro a PESAGEM; a MASSEIRA (próxima célula) só recebe o aviso quando a pesagem
  ENVIA a base daquela produção. Cancelada/trocada de masseira antes do envio: a masseira nem fica sabendo.
- App v2.31.0 PUBLICADO: telas só mostram avisos de hoje e já liberados (`avisosPendentes`/`avisosGuardados` em
  `js/aviso-producao.js`); quadro das masseiras mostra "N aviso(s) esperando a base sair da pesagem". Funciona com o
  banco antigo (sem a coluna = liberado, comportamento de antes).
- Banco v2.31 (`banco/atualizar-banco-v2.31.sql`): APLICADO em produção em 30/11 (4 × OK). Coluna `avisos_producao.liberado_em` (vazio = guardado), `_base_enviada`, gatilho
  `liberar_avisos_envio` em `transferencias` (ao virar 'enviada'). Testado no PGlite (4 × OK, idempotente, casos:
  hoje/amanhã, envio, ordem, quantidade, troca de masseira, cancelada, urgente) e no navegador (tablet da masseira
  vazio antes do envio; aviso aparece com "Chegou base da pesagem").
- App v2.32.0 PUBLICADO: **Painel do comprador** (Compras › Painel do comprador; admin, comprador, diretoria;
  `js/telas/painel-comprador.js`). Sinais clicáveis (zerados com/sem pedido, vai faltar antes de chegar, abaixo do
  mínimo com/sem pedido, pedidos atrasados, entregas em 7 dias); bloco das FARINHAS (grupo "Farinha" ou descrição
  "Farinha…": kg, sacos, consumo/dia, "dá para X dias", barra de cobertura × prazo do fornecedor, pedido a caminho);
  resumo matéria-prima × embalagem; lista "Precisa de ação" (do mais urgente; sinalizador do pedido: a tempo / chega
  tarde e quantos dias sem estoque / atrasado / sem previsão / sem pedido; sugestão na unidade de compra; clique abre
  o pedido ou um novo); principais (curva A do consumo); próximas entregas; sobrando (>90 dias ou parado 60 dias).
  Sem mudar o banco. Testado na demonstração (1280 claro, 800 escuro, 390 celular; sem rolagem lateral).
  Aguardando a avaliação do dono para ajustes.

## ⚠ RETOMAR AQUI (27/11/2026: o dono saiu para uma reunião)
- **PENDENTE, PRIMEIRA COISA:** aplicar `banco/atualizar-banco-v2.27.sql` (Produtos comerciais) em produção. O app
  v2.27.0 JÁ está publicado; até aplicar, só a tela "Produtos comerciais" dá erro ao abrir. Dois caminhos:
  (a) o dono cola o arquivo no SQL Editor (https://supabase.com/dashboard/project/kuttfnmjvzgzebjpjvvy/sql/new),
  Run, e as 6 linhas da conferência devem dizer OK; ou (b) token novo da Management API (o desta conversa deu
  "Invalid access token" em 27/11) e o Claude aplica. Depois de aplicado: abrir a tela como admin e conferir
  (lista vazia, aviso "N produtos vieram do ERP sem cadastro").
- **TABLET DA PRODUÇÃO (Galaxy Tab A11+), configuração em 29/11/2026:** FEITO: configurado sem conta Samsung e sem
  conta Google; Artas instalado pelo Chrome (1ª abertura veio sem o CSS, resolveu recarregando); login com o usuário
  da produção (papel padeiro); PIN numérico de bloqueio (só com o dono); "Permitir fixação de aplicativos" + "Bloquear
  tablet após desafixar" ligados. FALTA: desligar o download automático de atualizações (o dono não achou a opção;
  estava atualizando o sistema manualmente: retomar depois), e conferir se fez "Permanecer ativo" (opções do
  desenvolvedor), "Proteção da bateria" (80%) e "Reinício automático" desligado; fixar o Artas e testar.
  Recarregar sozinho quando o CSS não carregar: JÁ FEITO (v2.27.1/v2.28.0) e testado em 02/12/2026.
- Feito em 27/11: v2.26.0 (consumo médio só na janela, aplicado), v2.26.1 (carga e tempo real sob medida por
  papel), v2.27.0 (nome da produção × produto comercial), integração ERP 1.1.0 (2º destino vendas, rodando no
  servidor desde 26/11 21:42, valores em R$ chegando). Pacote de instruções do VENDAS entregue ao dono.

## ✅ FEITO em 29/11/2026 (dono autorizou tudo e saiu; token novo "claude-artas-2" funcionando)
- Banco v2.27 (Produtos comerciais) APLICADO em produção (6 × OK).
- Banco v2.28 APLICADO (5 × OK): `operadores.areas` (masseira/pesagem), `producoes.operador_id`,
  `_operador_ok_area`, `entrar_operador_area`, `salvar_operador` com áreas, `registrar_producao` com operadora
  (opcional) e MOTIVO obrigatório na base fora da programação.
- App v2.28.0: melhorias 5, 1, 2 e 4 (lista abaixo). QUIOSQUE = quem tem só papéis padeiro/pesagem (`ehQuiosque`):
  sem menu/sininho/barra; só a tela de trabalho (masseiras e/ou `#pesagem` = `js/telas/pesagem-tablet.js`); não sai
  por falta de uso; "Sair do tablet" pede a senha do usuário do tablet. Masseiras e balança: cada ação pede nome +
  senha (`js/entrar-operador.js`, filtrado por área) e a pessoa sai depois da ação. Cadastro "Masseiras e operadores"
  (aba Operadores): onde trabalha + "Redefinir senha" (a pessoa digita 2×; ninguém vê a senha). Atualização: confere
  versão nova a cada 30 min e aplica sozinha em momento seguro (quiosque 20 s parado; demais 10 min); recarrega se o
  CSS não carregar. Testado na demonstração (13 perfis, quiosque masseira e balança, base avulsa com operadora).
- Banco v2.29 APLICADO (5 × OK) + app v2.29.0 (melhoria nº 3): `programacoes.produto_comercial_id` (DESTINO; vazio = a
  definir) + `definir_destino_programacao` (admin/engenharia/gestor; recusa PA de outra massa); `fichas_tecnicas.nome_base`
  (nome da BASE; `_mistura_da_ficha` usa ele e acompanha ao salvar a ficha); `confirmar_avisos_pesagem` com a operadora.
  Tela: programar escolhendo a MASSA (PI, "a definir") ou o PRODUTO COMERCIAL (PA) na mesma busca; coluna "Destino
  (marca)"; "Definir/Trocar destino"; aviso "N lançamentos sem marca definida [Definir]"; estimativa de pacotes
  (rendimento em kg × 1000 ÷ peso do pacote). Ficha: campo "Nome da base". Balança vê o nome da base.
- App v2.29.1 (fim da nº 3): SOMADO na balança (tablet: `OrdemPesagem somar`, uma linha por massa com o total;
  `ModalBaixaGrupo` distribui as N bases pelos lançamentos na ordem da pesagem, um registro por lançamento com a
  operadora; troca de ingrediente abre a pesagem do 1º lançamento) e na fila de cada masseira (`agruparFila`/
  `somarFila`: números somados; iniciar/receber/devolver usam o 1º lançamento com base pronta/a caminho).
  Lançamentos com receita alterada ficam separados. Testado na demonstração (pesar 9 de 11 distribuído; iniciar).

## ✅ v2.30 (29/11/2026): CÉLULAS PRODUTIVAS + ESTRUTURA DO PRODUTO (cascata de PIs) · banco APLICADO (6 × OK)
- `celulas` (Pesagem → área pesagem/local Pesagem; Prod_Massas → área masseira/local Produção maceiras;
  Prod_Pão de Alho → entra depois) + `salvar_celula` (admin/engenharia/gestor). Aba "Células produtivas" em
  Masseiras e operadores. `fichas_tecnicas.celula_id` ("Feito na célula").
- PI dentro de PI: item da ficha pode ser produto INTERMEDIÁRIO (o PI de outra ficha), sem laço (`_fichas_abaixo`).
  `_mistura_da_ficha(massa)` = o PI que está dentro dela (a BASE); ficha com célula gera PI com o próprio nome.
  `registrar_producao` pesa a ficha da BASE; masseira (`iniciar_batelada`, sem mudança) consome 1 base + os itens que o
  tablet manda = as matérias-primas da ficha da MASSA (`js/estrutura.js`: itensDaPesagem/itensDaMasseira). Fichas sem
  PI dentro (modelo antigo, `usado_na`) continuam funcionando.
- Telas: Fichas técnicas (célula, PI como ingrediente, "+ Novo PI" = cadastro de cima para baixo, botão "Ficha
  completa"); janela "Ficha completa | Estrutura do produto" com custo nível a nível (custo médio do estoque; "sem
  preço"); Produtos comerciais → "Estrutura do produto" com o PA no topo. Programação só oferece massas (bases ficam de
  fora); base avulsa da balança lista as bases. Testado: PGlite (pesagem baixa só os pós, masseira 1 base + farinha +
  fermento, laço recusado, modelo antigo) e demonstração (telas e fluxo balança → masseira).

## ✅ CARGA DE DADOS PARA TESTE (29/11/2026, banco oficial; dados da empresa FORA do repositório)
- 77 matérias-primas (MP001…) e 64 embalagens (EM001…) da planilha de fichas técnicas; custo médio inicial = preço da
  planilha (a 1ª compra real substitui). Água e gelo sem controle de estoque. Locais padrão: farinha/fermento/água/gelo
  = Depósito produção; pós = Pesagem; embalagens = Almoxarifado.
- 27 receitas em cascata: BASE (B001…B027, célula Pesagem, rende 1 base) + MASSA (M001…M027, célula Prod_Massas,
  1 base + farinha/fermento/água/gelo, rendimento = unidades por batelada da planilha). Pão de alho, panetone e
  chocotone NÃO carregados (mais níveis: o dono monta).
- 63 produtos comerciais (PA) ligados às massas (os "encontrados" do cruzamento, sem alho/panetone/chocotone).
- FARINHAS 1–5 (teste de troca na masseira): MP001 virou "Farinha 1" (pão de forma/milho) + MPF2 bisnaguinha,
  MPF3 hambúrguer/brioche, MPF4 hot dog, MPF5 pão de leite/caseirinho. ESTOQUE DE TESTE (implantação, 29/11 à noite):
  maior quantidade por receita × 2.000 para cada matéria-prima (farinhas 300 t cada; ≈ R$ 7,3 mi em estoque FICTÍCIO);
  pós no local Pesagem, farinhas/fermento no Depósito produção. Antes de usar de verdade: LIMPEZA dos dados de teste.
- TESTE 30/11 (banco oficial, desfeito no fim): as 27 massas passaram no fluxo completo (programar → pesar base →
  enviar → receber → iniciar trocando a farinha → finalizar); baixas certas, nenhuma base sobrando. Demonstração:
  Kardex, Estoque por local e Posição de estoque se atualizam sozinhos após lançamento. NÃO testado daqui: tempo
  real entre dois aparelhos (dono testa na demonstração). (Masseiras e operadores cadastrados em 30/11 para a demonstração.)
- PARA O DONO CONFERIR: glúten sem quantidade na planilha (Hot Dog 275g, Hot Dog 580g, Pão de Leite 400g: ficou de
  fora); "Leite em pó" estava como embalagem 1 un na planilha e entrou como matéria-prima 1 kg na base do pão de leite;
  itens que ficaram na base pela regra (gergelim, dourador, uva passa); os 22 produtos "Apontar ficha técnica".

## ✔ MELHORIAS 1 a 5 FEITAS em 29/11/2026 (v2.28.0 a v2.29.1; detalhes acima). Registro das decisões do dono:
1. **Tablet da produção direto na tela das masseiras:** quem entra só com o papel padeiro cai direto em "Produção
   Masseiras", SEM menu lateral nem barra de baixo; só aquela tela, com as ações do operador: iniciar batelada,
   finalizar batelada, receber transferência e saída avulsa. Nada mais. DENTRO da tela pode consultar à vontade, SEM
   senha: tocar numa masseira e ver o que está nela, o que foi iniciado e finalizado, quais masseiras estão
   trabalhando. Só não pode sair daquela tela.
2. **Padeiro sai sozinho a cada ação:** hoje "Quem está trabalhando?" mantém o padeiro identificado depois da ação.
   Novo: a tela fica sempre visível (masseiras, em produção, prontas, chegando), cada AÇÃO pede padeiro + senha de 6
   números e, ao confirmar (ex.: "Iniciar batelada"), o padeiro é desconectado na hora; a próxima ação (mesmo
   padeiro ou outro) pede a senha de novo. Continua registrando quem, quando e em qual tablet. Ninguém fica
   identificado parado na tela: olhar não pede senha, só AGIR pede.
3. **Programação por PA ou por PI** (depende da v2.27 aplicada): PI = produto intermediário = a MASSA = ficha técnica
   (nome da produção); PA = produto acabado = produto comercial (marca/embalagem). Vários PAs saem do mesmo PI (ex.:
   pão de forma tradicional de várias marcas). Programa-se no dia anterior e muitas vezes ainda não se sabe a marca:
   o programador escolhe OU o PA (quando tem certeza: o PI vem dele) OU só o PI (destino a decidir). Matéria-prima,
   pesagem, masseira e finalização mostram SEMPRE o PI (a massa); o registro guarda o PA escolhido (destino). Esta
   etapa termina na finalização da masseira (kg de massa pronta, baixa da matéria-prima). FUTURO (não fazer): módulo
   de EMBALAGEM = fila do que foi finalizado por PI, separando o que já tem PA definido e o que está livre, onde se
   escolhe quantos pães de cada PA (estimativa de pães por massa pelo peso do pacote).
   ESTRUTURA EM CASCATA (dono, 29/11): PA = embalagem(ns) da marca + PI pão ASSADO (qtd por pacote); PI assado vem
   da MASSA (batelada da masseira = ficha técnica = matérias-primas). PAs da mesma massa (tradicional de várias
   marcas) = mesma matéria-prima, só muda a embalagem; massa diferente (ex.: integral) = outro PI, outra ficha. Cada
   PA aponta para UMA massa. Na programação, escolher PA ou PI muda só o destino; a baixa é a da massa do PA.
   Futuro: o PA ganha a lista de embalagens (itens do estoque) e a qtd de pão assado por pacote, para baixar ao embalar.
   NÍVEIS (dono, 29/11; proposta aguardando respostas): 1 BASE (os pós pesados na BALANÇA) → 2 MASSA (1 base +
   farinha + fermento, batida na MASSEIRA, ~150 kg) → 3 PÃO ASSADO (futuro, forno) → 4 PA (futuro, assado + embalagens).
   Proposta: fichas técnicas com TIPO (base/massa); a ficha da massa usa a base como ingrediente (fim da adivinhação
   farinha/fermento pelo nome do produto, `produtos.usado_na`); balança vê a base, masseira vê a massa; base pronta
   fica em estoque no local Produção Masseiras (hoje = "mistura"); custo em cascata. Perguntas em aberto: sempre 1
   base por massa? água entra? base pesada sem programação? nomes "Base …"/"Massa …"?
   DECIDIDO pelo dono (29/11): (a) uma marca (ou "a definir") por LANÇAMENTO de programação; para dividir, mais de um
   lançamento da mesma massa; (b) balança vê SOMADO "Base do pão de forma tradicional: 150 bases" e padeiro "Massa do
   pão de forma tradicional: 150" (receitas diferentes aparecem separadas); programador/gestor veem os lançamentos;
   (c) nomes de cada nível cadastrados ("Base do …", "Massa do …"), cada PA aponta para a massa; (d) destino das
   massas "a definir" é definido depois por gestor da produção e engenharia (+ admin), com aviso "N bateladas sem
   destino". (e) SEMPRE 1 base por batelada de massa (+ farinha e fermento da ficha); (f) ÁGUA entra na ficha da
   massa; (g) botão "Base fora da programação" (avulsa) na balança, com MOTIVO obrigatório (quem/por quê registrado);
   (h) rendimento da massa em kg na ficha (ex.: 150 kg); pães de cada marca = kg ÷ peso do pacote do PA (futuro:
   descontar perda do forno).
4. **Pesagem igual às masseiras:** quem entra com o papel pesagem só vê a tela da PESAGEM (sem menu; tira estoque,
   transferências e o resto). Olhar é livre; cada ação (pesar base, baixa, base avulsa) pede a senha da operadora e
   ela sai na hora, voltando ao início da pesagem. PROPOSTO (aguardando OK): cadastro "Masseiras e padeiros" vira
   "Operadores da produção" (nome, senha de 6 números, onde trabalha: masseira, balança ou ambos).

## Anotações anteriores (25/11/2026)
- **Backup do ESTOQUE (sistema inteiro) v2.23.0: FEITO**, restauração testada (43 conferências OK, 6170 registros,
  frota incluída) e entregue ao dono (`backup_artas_v2.23.0_2026-11-25.zip`). Ele guarda no Drive.
- **Backup do VENDAS: PENDENTE.** Repositório `Ipalamoni/pss-vendas` (site estático de 9 arquivos: index.html,
  grupos.js, config.js, sw.js, manifest.json, ícones; SEM arquivos do banco no repositório). Projeto Supabase
  `puxrntuvawwvaqtbtxle`. O banco (estrutura + funções + RLS + dados) precisa ser extraído pela Management API.
  Fazer pacote no MESMO padrão do estoque (prompt de reconstrução, guia do dono, especificação, conferência SHA-256,
  dados privados só no zip) e gravar a regra de backup num CLAUDE.md do pss-vendas.
- **TOKEN DO SUPABASE INVÁLIDO:** o segredo de rede "Supabase token claude-pss-v29" (api.supabase.com) foi trocado
  por um token novo que o Supabase recusa ("Invalid access token") nos dois projetos. Enquanto não houver token
  válido, nada de banco (nem estoque nem vendas). Token novo: supabase.com/dashboard/account/tokens › Generate new
  token › permissões: só **Database = Read-write** (resto None) › copiar o código `sbp_...` › colar SÓ o código no
  formulário seguro (sem "Bearer", sem espaço). Testar com `select 1` nos dois projetos antes de seguir.
- **25/11/2026 (2ª conversa):** repositório pss-vendas adicionado à sessão. O dono salvou um token novo, mas o Supabase
  continuou respondendo "Invalid access token" nos dois projetos; o dono adiou o backup do vendas ("depois damos
  continuidade"). Descobertas para o backup do vendas: login pelo Supabase Auth (`usuario@pss-vendas.app`, perfil
  `dir`/`ger`/`vend` + `arquivo`/`colab`/`regiao` nos metadados do usuário); os DADOS ficam no Storage, bucket
  `dados` (`dir/dados.json.gz`, `ger/<arquivo>.json.gz`, `vend/<arquivo>.json.gz`): o backup tem que baixar esses
  arquivos. O PROGRAMA QUE GERA E ENVIA esses arquivos NÃO está no repositório: perguntar ao dono onde roda
  (computador dele?) e incluí-lo no zip. Ainda falta gravar o CLAUDE.md do pss-vendas com a regra de backup.
- RESOLVIDO (26/11/2026): criar usuário só com o papel "frota" dava "Marque pelo menos um papel"; a função
  admin-usuarios foi republicada (versão 3).
- Documento de passagem para o projeto novo "Artas" no Claude Code: `CONTEXTO_PROJETO.md` (25/11/2026).
- Pergunta aberta ao dono: padeiro criar a própria senha no 1º acesso do tablet (proposta feita, aguardando "pode fazer").

## Situação atual (24/11/2026)
- Sistema publicado: https://ipalamoni.github.io/pss-estoque/ (versão do app 2.30.0).
- Banco de produção (Supabase `kuttfnmjvzgzebjpjvvy`, "estoque-pss"): versão **2.24.0**, todas as
  conferências OK. Não mexer no projeto Supabase `pss-vendas`.
- Robô do ERP (26/11/2026): 1º teste no servidor trouxe TODOS os pedidos não cancelados (13.115 em 90 dias).
  O técnico mandou a regra de "em aberto" (análise 846): `DTLIBFATURAMENTO IS NULL`. Já está no
  `consulta-pedidos.sql`. A pedido do dono, o período passou para hoje −30 a +30 dias (robô 1.0.1).
  Falta o dono rodar o teste de novo e conferir a quantidade de pedidos.
  1.0.2 (pedido do dono: nada de "robô" no servidor, para não chamar atenção): pasta `C:\Artas`, `artas.ps1`,
  `artas.log`, tarefa do Windows "Artas", login sugerido `integracao`. Pasta no repositório: `integracao/artas-erp/`.
  App 2.24.2: papel exibido como "Integração (ERP: só entrega pedidos)".
  ✅ 26/11/2026 16:18: LIGADO. Servidor SERVIDORS7 (usuário Windows do dono, pasta "Arquivos Ithalo nao apague\Artas\Artas";
  NÃO mover). Teste: 3,97 s, 394 pedidos em aberto, 64 produtos, 167.803 pacotes. Usuário `integracao` criado
  (senha temporária no config.ini do servidor). Tarefa do Windows "Artas" a cada 30 min. Próximo: dono conferir os
  pedidos mais antigos (fim de outubro) e desenhar a comparação com a produção (cadastro do produto acabado).
- v2.27.0 (27/11/2026, banco + app). ⚠ BANCO AINDA NÃO APLICADO EM PRODUÇÃO: o token da Management API desta
  conversa deixou de valer ("Invalid access token"); o dono cola `banco/atualizar-banco-v2.27.sql` no SQL Editor.
  Até lá, só a tela nova dá erro ao abrir (as demais não dependem dela).
  NOME DA PRODUÇÃO × PRODUTO COMERCIAL (decisão do dono): vários pães comerciais (marcas próprias e terceirizadas)
  saem da MESMA massa. A ficha técnica = NOME DA PRODUÇÃO (uma por massa, não por marca; rótulo trocado em Fichas
  técnicas); é o que aparece da programação até finalizar na masseira (o fluxo já usava a ficha, nada mudou nele).
  Cadastro novo "Produtos comerciais" (Cadastros, `js/telas/produtos-comerciais.js`, tabela `produtos_comerciais`):
  código e nome do ERP (nome fica COMO NO ERP, sem padronizar: tem marcas), nome da produção (ficha) e peso do pacote
  (g). Cadastro MANUAL (lançamento, produto que voltou a vender) ou pela sugestão "N produtos vieram do ERP sem
  cadastro [Cadastrar]" (`produtos_comerciais_do_erp`). Aviso "N produtos comerciais sem nome da produção
  [Resolver]". Editar: admin e engenharia (`produto_comercial`); ver: + gestor da produção (`produto_comercial_ver`).
  PRÓXIMAS FASES (contexto do dono, não fazer ainda): pedidos × produção (cobre até qual cliente, pelo de-para e peso)
  e programação da EMBALAGEM (o que foi finalizado na masseira vira quais pães comerciais). Esta etapa vai até
  finalizar na masseira. Testado: PGlite com ataques (sem login, sem perfil, padeiro, comprador, diretoria, gestor
  sem editar) e tela na demonstração (ERP → cadastro, manual, 1280/800/390, dois temas).
- v2.26.1 (27/11/2026, só app): DESEMPENHO, itens 1, 2 e 4 aprovados pelo dono (o 3, conferência espaçada,
  NÃO foi feito por decisão do dono: a conferência de 30 s/90 s é a rede de segurança do tempo real).
  1) CARGA SOB MEDIDA (`blocosDoUsuario` em app.js, pelos papéis de quem ENTROU; no "ver como" o admin segue com
  tudo): blocos compras (pedidos/itens/recebimentos), consumo (estatisticas_estoque), requisições, frota e
  fornecedores só para quem tem tela que usa. Padeiro e faturamento não buscam compras, consumo nem requisições;
  financeiro não busca o consumo. 2) TEMPO REAL só das tabelas desses blocos (`tabelasDoUsuario`: 18 em vez de 23
  para padeiro/faturamento); entrada de mercadoria só força carga completa para quem acompanha pedidos.
  4) Início não carrega mais o código das telas de pedidos/financeiro/produção (`js/resumos.js` com resumoPedido,
  entregaFin, linhasFinanceiro, AvisoFinalizar; re-exportados nos arquivos antigos); o resumo da previsão é
  baixado só por quem tem o cartão. Testado: 13 perfis da demonstração (todas as telas de cada um abrem, sem erro),
  Início em 1280/800/390 nos dois temas. Ao criar tela nova que use pedidos/consumo/requisições: incluir o id dela
  em `BLOCOS` (app.js).
- v2.26.0 (27/11/2026, banco + app; APLICADA EM PRODUÇÃO, conferências OK): DESEMPENHO. O consumo médio
  (`estatisticas_estoque`) lê só a janela do cálculo (90 dias) em vez de todo o histórico de movimentos; resultado
  idêntico (testado no PGlite com movimentos antigos, recentes e correções). A tela "Pedidos em aberto" entrou na
  lista do que fica guardado no aparelho (sw.js).
- Integração ERP programa 1.1.0 (26/11/2026, só o programa do servidor; site sem mudança): 2º destino OPCIONAL
  `config-vendas.ini` (sistema de VENDAS, Supabase puxrntuvawwvaqtbtxle): o ERP é lido uma vez e o mesmo pacote vai
  para a RPC `erp_receber_pedidos` do vendas DEPOIS do Artas; falha no vendas só vai para o log. Sem o arquivo, nada
  muda. Pacote de instruções entregue ao dono para a conversa do vendas (lá: criar tabelas/RPC, usuário de integração,
  e devolver ao dono o zip da pasta com `config-vendas.ini` + `consulta-pedidos.sql` com valores, SEM o config.ini).
  Esta conversa não tem acesso ao banco do vendas (o token só abre o projeto do Artas). Programa não testado em
  PowerShell aqui (sem PowerShell no ambiente): conferir no 1º `rodar-envio.bat` as linhas "Enviado ao Artas/VENDAS".
- v2.25.1 (26/11/2026, só tela): grupos do menu no tema CLARO em grafite claro (fundo #e8e8e4, texto grafite;
  escolha do dono entre 5 opções). Tema escuro sem mudança.
- v2.25.0 (26/11/2026, banco + tela; APLICADA EM PRODUÇÃO): módulo PREVISÃO (grupo novo no menu, por enquanto
  só admin), 1ª tela "Pedidos em aberto" (`js/telas/pedidos-erp.js`, rota `#pedidos-erp`): tabelão dos itens dos
  pedidos do ERP com busca (pedido/cliente/produto), período da venda, situação (em aberto / saiu do ERP), produto,
  grupo, vendedor e cidade; totais de pacotes e valor; Excel/PDF; selo da última atualização do ERP (laranja se
  passar de 70 min, vermelho se deu erro). Banco: `valor_unitario`/`valor_total` em `erp_pedidos_itens`;
  `pode('pedidos_erp')` = só admin. Consulta do ERP com VALOR_UNITARIO/VALOR_TOTAL: dono precisa trocar o
  `consulta-pedidos.sql` no servidor (até lá os valores ficam vazios). Próximo: abrir para outros papéis quando o
  dono mandar e montar a comparação pedidos × produção.
- v2.24.1 (26/11/2026, só tela): nomes dos grupos do menu lateral em destaque (faixa grafite da marca, texto
  branco; escolha do dono entre 4 alternativas). Menu recolhido: linha grafite entre os grupos. Sem mudança no banco.
- v2.24.0 (26/11/2026, banco + tela): INTEGRAÇÃO COM O ERP, etapa 1 (trazer os pedidos de venda em aberto).
  Banco `banco/atualizar-banco-v2.24.sql`: papel `integracao` (robô; NÃO conta como usuário ativo, só executa
  `erp_receber_pedidos`), tabelas `erp_pedidos_itens` (espelho: 1 linha por pedido × produto; saiu do ERP = removido_em)
  e `erp_sincronizacoes` (cada envio, tempo e erros); leitura `pode('pedidos_erp')` = admin, engenharia, diretoria,
  financeiro, faturamento, gestor da produção. Lista vazia não apaga nada (proteção). **APLICADO EM PRODUÇÃO em
  26/11/2026** (7 conferências OK) e função admin-usuarios republicada (versão 3: aceita frota e integracao). Testado: 32/32 (espelho,
  validações e ataques). Integração em `integracao/artas-erp/` (PowerShell + ODBC `ITHALO_PSS_CONSULTOR`, só leitura,
  a cada 30 min, modos teste/enviar, LEIA-ME com o passo a passo). O robô NÃO pôde ser executado na sessão (sem
  PowerShell aqui): o 1º teste é o `rodar-teste.bat` no servidor. Próxima etapa: cadastro de PRODUTO ACABADO
  (código do ERP + receita + pacotes por receita) e a coluna Pedidos em "Programado × produzido" (desenhar com o dono).
- v2.23.1 (25/11/2026, só tela): frota: notas ANTES da data de início (01/11/2026) podem ser apontadas e ter a placa
  resolvida se o responsável quiser (aba "Antes de 01/11 (opcional)" em Apontar despesas; seção opcional em Placas a
  resolver), SEM gerar aviso amarelo. Celular: avisos compactos lado a lado (2 por linha, sem ícone abaixo de 440 px).
  Início: corrigido estouro de largura no computador (duas colunas com minmax(0, 1fr)).
- v2.23.0 (24/11/2026, banco + tela): frota com data de início do apontamento 01/11/2026 (notas e placas anteriores
  não pedem ação; placa antiga desconhecida = despesa geral) e dados da frota protegidos contra a limpeza de testes.
- v2.22.0 (24/11/2026, só tela): Painel da frota com "Caminhões por tipo" (média por veículo, por mês e por conta de
  cada tipo: Daily/"Caminhão", 3/4, toco, truck, bitruck, cavalo, carreta) e filtro de tipos de caminhão nos gráficos.
  Categoria nova "Caminhão toco" no cadastro.
- v2.21.3 (24/11/2026, só tela): placa nunca encolhe (estava cortada ao lado de fornecedor de nome comprido);
  ficha aberta pelo Painel volta para o Painel.
- v2.21.2 (24/11/2026, só tela): histórico do veículo com valor em vermelho, conta e dados da nota em azul e placa
  em negrito maior dentro do texto da nota.
- v2.21.1 (24/11/2026, só tela): módulo da frota sem centavos (valores arredondados na tela e no PDF; Excel exato).
- v2.21.0 (24/11/2026): corrigida a importação da frota ("UPDATE requires a WHERE clause": o Supabase recusa UPDATE
  sem WHERE); importar despesas só para o administrador (menu e banco); verificador ferramentas/checar_sql.py.
- v2.20.0 (24/11/2026, banco + tela, PUBLICADO): módulo MANUTENÇÃO DE VEÍCULOS (Painel da frota com caminhões,
  utilitários e carros separados; Apontar despesas com divisão de nota entre veículos; Veículos com ficha/raio-x;
  Placas a resolver; Importar despesas; Tipos de manutenção). Banco v2.20 aplicado em produção; carga inicial feita
  (58 veículos + 43 correções de placa; arquivo privado, fora do repositório). Próximo: o dono importa o CSV do ano
  pela tela "Importar despesas". Pendente: republicar a função admin-usuarios para CRIAR usuário já com o papel
  "frota" (editar um usuário e marcar o papel já funciona). Fase seguinte: consulta automática ao Firebird.
- v2.19.0 (24/11/2026, banco + tela): consumo (no setor e pela receita) só pode ser corrigido até 1 hora depois;
  transferência não se corrige (mensagem explica: cancelar antes de recebida; depois, inventário). Aplicado em produção.
- v2.18.0 (24/11/2026, banco + tela): prazo para corrigir lançamento. Só o administrador corrige a qualquer momento;
  almoxarifado e quem lançou, só no mesmo dia. Fora do prazo aparece o aviso "Prazo para correção encerrado" com o
  botão "Ir para o Inventário". Aplicado em produção.
- v2.17.0 (24/11/2026, banco): cidades, bairros, endereços, nomes de pessoas e nome fantasia do fornecedor com cada
  palavra maiúscula ("Ribeirão Preto", "Maria da Silva"); produtos/funções/locais/fichas seguem só com a 1ª letra.
  Aplicado em produção.
- v2.16.0 (24/11/2026, banco + tela): padrão dos nomes. Todo cadastro com 1ª letra maiúscula e o resto minúsculo;
  razão social e UF todas maiúsculas; siglas conhecidas (PCP, PSS, PVC, UHT, BOPP, LTDA...) ficam maiúsculas. Feito no
  banco (gatilhos), vale para tela, planilha e pré-cadastro. Aplicado em produção: 78 nomes arrumados (na auditoria).
- v2.15.0 (24/11/2026, só tela): no computador, botão "Abrir em nova janela" no topo e Ctrl+clique (ou botão do
  meio) no menu abre a tela em outra janela do app. O tempo sem uso é contado junto por todas as janelas e sair
  numa janela tira todas.
- v2.14.0 (24/11/2026, só tela; banco continua 2.13.0): relatórios com filtros + contagem + Excel/PDF/Imprimir/
  WhatsApp/Colunas numa faixa só, e filtros de vários itens com caixinhas (locais, tipos, categorias, situações,
  grupos, usuários, padeiros...) em Estoque por local, Posição de estoque, Kardex, Produtos, Fornecedores, Pedidos,
  Pedidos a pagar, Auditoria, Histórico da produção, Fichas, Relatórios, Central de Custos, Programado × produzido,
  Saídas da produção, Inventário, Requisições, Transferências e Finalizar bateladas.
- Backup completo (24/11/2026): código + banco + dados do dia + usuários sem senhas + guia do dono + prompt.
- Entregas anteriores: fila inteligente das masseiras e da pesagem, avisos amarelos, tempo/tolerância por
  receita, sininho por responsabilidade, pré-cadastro no recebimento sem pedido, relatórios em modo
  planilha (cabeçalho e 1ª coluna travados, colunas separadas, botão "Colunas" salvo no perfil).

## Como publicar o site
- Ao terminar cada alteração: commit + push direto na `main` (o GitHub Pages publica da `main`).
  Manter também a branch da sessão atualizada.

## Supabase: plano e infraestrutura (25/11/2026)
- Organização "Ithalo" no plano **Pro** (US$ 25/mês + ~US$ 10 do 2º projeto ≈ US$ 35/mês; cartão final 9420;
  limite de gastos LIGADO). Projetos: estoque-pss e pss-vendas. Backup diário automático (7 dias), sem pausa.
- estoque-pss e pss-vendas trocados de Nano para **Micro** (1 GB; mesmo preço no Pro), os dois CONCLUÍDOS em
  25/11/2026. Caminho: Project Settings › Infrastructure › Scaling — link que funciona:
  supabase.com/dashboard/project/_/settings/infrastructure
- Uso medido: banco 18 MB, CPU ~2%, memória ~14%. Folga para anos; atenção só se anexos (fotos) ficarem no banco
  (mover para o Storage do Supabase quando crescerem).
- Postgres tem atualização disponível (17.12): NÃO fazer sem preparar (backup, horário sem uso).

## Como aplicar banco em produção
- Token do Supabase fica nos **Segredos de rede** do ambiente `pss-estoque` (host api.supabase.com,
  cabeçalho Authorization, prefixo Bearer). Para trocar: setinha ↻ "Substituir segredo".
- Antes de pedir o token, mandar o passo a passo linha a linha (regra do CLAUDE.md).
- ⚠ CAUSA dos tokens "inválidos" (resolvido 26/11/2026): no segredo de rede o campo **Prefixo** ficava VAZIO.
  Ao substituir o segredo: Nome do cabeçalho `Authorization`, Prefixo `Bearer`, Valor = `sbp_...`.
  O formulário seguro do chat fechava sozinho; o caminho que funcionou: ambiente pss-estoque › Editar ›
  Segredos de rede › Substituir segredo. Token atual "claude-artas" (30 dias, Database + Edge Functions
  Read-write) vale só para o projeto estoque-pss (no pss-vendas: sem permissão).
- Aplicar via Management API (`POST /v1/projects/{ref}/database/query`), mostrar a CONFERÊNCIA e,
  no fim, lembrar o dono de revogar o token em supabase.com/dashboard/account/tokens.

## Pendências do sistema
- [x] **Limpeza dos dados de teste: FEITA em 26/11/2026** (a pedido do dono, script rodado por ele no SQL Editor).
      Apagados: fichas técnicas (23), masseiras (4), padeiros (8), produtos de teste (86: códigos T-/MIS-T e
      2 avulsos), movimentos (364), recebimentos, estoque por local, programações/produções/bateladas,
      requisições e transferências. Ficaram: usuários (8), fornecedores (8), os 2 produtos cadastrados pelo
      comprador, frota inteira (58 veículos, 1549 despesas), locais. Saldo de todos os produtos = 0.
      Cópia de tudo que foi apagado no esquema `backup_zerar_base` (só no banco; pode ser removido depois que
      o sistema estiver rodando com dados reais). Próximo passo do dono: cadastrar masseiras e padeiros reais
      e fazer o inventário inicial.
      ⚠ NÃO APAGAR NADA DA MANUTENÇÃO DE VEÍCULOS (tabelas frota_*): veículos, despesas importadas, apontamentos,
      divisões, correções de placa e tipos são REAIS e ficam (decisão do dono, 24/11/2026; o banco também bloqueia).
- [ ] Subtítulo embaixo do nome da masseira: item 4 de um pedido ficou cortado. O dono vai conferir na tela e responder.
- [ ] (Opcional, fase 2) Esconder custos também no banco para pesagem/padeiro (hoje só a tela esconde).
- [ ] (Opcional) Refatoração: levar os testes para o repositório e consolidar o CSS; só se o dono aprovar.

## Pendências que dependem do dono
- [ ] Cadastrar em Masseiras e operadores › Operadores cada padeiro e cada pessoa da balança (nome, onde trabalha, senha de 6 números digitada pela própria pessoa). Hoje não há nenhum no banco oficial.
- [x] (30/11) Cadastrados pelo Claude para a demonstração: 6 masseiras (Pão de forma 1–2, Hambúrguer 1–2, Hot e bisnaguinha 1–2, com as linhas) e operadores de exemplo (6 padeiros em duplas por par de masseiras; Nayara e Auxiliar de Pesagem na balança) com senhas TEMPORÁRIAS passadas ao dono no chat (redefinir depois). Linha ligada às 27 massas.
- [ ] Criar o usuário do tablet da BALANÇA (papel só "Pesagem"); o da masseira já existe (papel só "Padeiro").
- [ ] **RENDIMENTO EM PACOTES (decisão do dono, 30/11/2026):** o "Rende por receita" das fichas de massa é em PACOTES
      (unidade comercial: pão de forma 400 g, bisnaguinha 250 g, hot dog na gramatura dele). Na fase de testes fica
      como está. 2ª ETAPA: conferir marcas com gramatura diferente da mesma massa; o ENGENHEIRO preenche o rendimento
      por receita. Proposto (aguardando): estimativa da programação = receitas × pacotes (hoje só aparece se a unidade
      for kg, `estimativaPacotes` em `js/telas/producao.js`); campo "peso do pacote da ficha (g)" para converter outras
      gramaturas; pedidos do ERP → bateladas (pacotes ÷ rendimento).
- [ ] Cadastrar as fichas por MASSA (nome da produção + nome da base + rendimento em kg) e os Produtos comerciais (marca → massa, peso do pacote).
- [x] Banco v2.27 (Produtos comerciais) aplicado em 29/11/2026.
- [ ] Conferir no `artas.log` do servidor se aparecem as linhas "Enviado ao VENDAS".
- [ ] Tablet da produção: falta desligar o reinício automático e ligar "permanecer ativo" (atualização automática desligada, bateria 80% e tela fixada: feitos).
- [ ] Dar ao engenheiro da produção os papéis "engenharia" + "Gestor da produção".
- [ ] Preencher tempos e tolerâncias nas Fichas técnicas.
- [ ] Criar o usuário do tablet da produção.
- [ ] Embalagens em BOBINA: unidade de compra em kg + fator de conversão no cadastro.
- [ ] Revogar tokens antigos do Supabase; GitHub: segundo e-mail e verificação em 2 etapas.
- [ ] Comprar os tablets.
- [ ] Guardar no Drive ("Backups sistema estoque") o backup completo entregue em 24/11/2026.
