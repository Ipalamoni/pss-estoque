# Decisão 005 · Ajustes da Pesagem + Produção Masseiras (fila por linha e paradas) (16/12/2026)

Situação: ver `LISTA_DE_DECISOES.md`. Vinda do chat em 16/12/2026 ("DECISÃO DO CHAT — AJUSTES PESAGEM + PRODUÇÃO
MASSEIRAS"). Complementa a "VERSÃO FINAL 4 + PALETA" de 13/12 (decisão 001); onde conflitar, vale ESTA.
O dono pediu a PROPOSTA TÉCNICA (banco e telas) ANTES de mexer e espera o OK.

## Texto da decisão (como veio do chat)

ANTES DE MEXER: me mostre a proposta técnica (banco e telas) e espere meu OK. Não apagar cadastros nem movimentações
reais. Testar em modo demonstração com prints (tablet em pé e deitado, celular e PC) antes de publicar; atualizar
CHANGELOG e ANDAMENTO. Use todo o seu potencial de UI/UX e design (skills de design disponíveis). Público: operários
com pouca familiaridade com informática.

**A) PESAGEM — aba "Na pesagem" (card da base)**
1. Para o perfil pesagem, tirar "Mais informações/Mais ações". "Mudar o dia" (remarcar/antecipar) agora é SÓ da
   engenharia (muda o item 5 de 13/12). Para engenharia, manter.
2. No lugar, botão direto "Apontar perda" (ícone lixeira), ao lado de "Enviar agora". Abre o pop-up de descarte que já
   existe (motivos iguais). Trocar o texto "Descartar" por "Apontar perda".
3. No pop-up, a quantidade COMEÇA EM 1 (hoje começa no total).
4. Quantidade digitável: manter − / + e deixar o número num campo editável. Validar de 1 até o disponível.

**B) AVISOS EM VERMELHO NA PESAGEM**
5. Hoje não dizem o que fazer nem onde. Cada aviso: frase simples do que aconteceu + o que fazer + botão que leva
   direto para resolver ("Receber", "Enviar de novo", "Ver").
   - Vermelho na pesagem SÓ para o que ela resolve (ex.: "N bases com diferença no recebimento" → achar os baldes:
     enviar de novo ou apontar perda; "Devolução da masseira para receber").
   - "Aviso da produção (descarte, perda, remarcação)" é informativo → sai da pesagem, vai para a engenharia.
   - "Envios liberados e não recebidos" → quem resolve é a masseira; na pesagem no máximo informativo (cinza), com a lista.

**C) REGRA: BASE PESADA NUNCA VOLTA A SER MATÉRIA-PRIMA**
6. Os pós estão misturados, não se separam. Base pesada só tem 2 destinos: ser batida na masseira ou virar perda.
   Conferir que NENHUM cancelamento/diferença/devolução devolve pós ao saldo (só o balde da mistura fica parado na
   Pesagem). Trocar textos "volta para o estoque" por "fica parada na pesagem". O reaproveitamento do balde parado em
   outra programação da mesma receita continua valendo.

**D) FILA COMPARTILHADA POR LINHA**
7. Programar para a LINHA, não para a masseira. Hoje tudo cai na 1ª masseira da linha (Pão de forma 1, Hambúrguer 1,
   Hot e bisnaguinha 1) e a 2 fica sem nada se ninguém clicar em "Dividir".
8. "Dividir" SAI de vez.
9. Quadro das masseiras (PCP): uma coluna por linha (mostrando as masseiras dela), cards em ordem de prioridade,
   arrastar entre linhas continua possível.
10. As masseiras da mesma linha puxam a MESMA fila. Ao iniciar batelada numa, a outra já vê descontado (ao vivo).
    Cada batelada grava a masseira em que foi feita (semáforo, relatórios, custo).
11. Cadastro (conferir se já tem tudo): linhas (Pão de forma · Hambúrguer · Hot e bisnaguinha); cada receita com a sua
    linha (pão de alho → Hot e bisnaguinha); cada masseira com a sua linha. Receita sem linha → aparece em "Sem
    masseira" (avisar o PCP).

**E) TELA "PRODUÇÃO MASSEIRAS"** (tablet compartilhado; cada ação pede nome + senha, como hoje)
12. Agrupar as masseiras da mesma linha num bloco/moldura. Cabeçalho do bloco, tudo CENTRALIZADO: ícone + nome da
    linha grande na cor de destaque (verde do app); "Programado N" em destaque; barra de progresso "X% já batido";
    2 números grandes lado a lado: "Já batido" (bateladas iniciadas) e "Na fila" (bases já recebidas esperando
    bater). NÃO mostrar o que está na pesagem nem "falta" (não é responsabilidade do padeiro) nem "finalizado"
    (etapa da engenharia). Números aparecem UMA vez no bloco (não repetir nos quadrados).
13. Dentro do bloco, um quadrado por masseira, com o ícone de masseira que já existe no app, colorido pelo estado,
    + padeiros + contador ao vivo:
    - Batendo (verde): "Batendo · 12 min".
    - Livre (azul): "Livre · pode iniciar · livre há N min". Vira AMARELO quando passa de 1,5×T livre COM base na
      fila. Livre sem base não conta atraso. No tablet o vermelho é só para paradas (atraso vermelho continua no
      Painel de Produção).
    - Aguardando pesagem / Aguardando programação: contorno e ícone cinza CLARO (quase branco, ~#D1D1D1).
    - Parada (VERMELHO, borda e fundo): "Parada · manutenção · desde 06:00" (ícone próprio: masseira rachada + chave
      inglesa) ou "Parada · sem carrinho · há 15 min" (ícone próprio: carrinho de prateleiras para formas, com
      rodinhas). Desenhar os 2 ícones.
14. Tocar em qualquer masseira do bloco abre o pop-up dela com a FILA DA LINHA (a mesma nas duas): título centralizado
    ("Pão de forma · Masseira 1" + estado); por massa: posição (1º, 2º), nome grande, Programado · Já batido (M1 x ·
    M2 y) · Na fila; botão azul "Iniciar" só quando há base na fila; sem base: "Aguardando a pesagem" (sem números da
    pesagem). Abaixo, "Hoje nesta masseira" em linha do tempo: início–fim de cada batelada e das paradas.
15. Rodapé do pop-up: 3 botões DISCRETOS (contorno fino, texto cinza, ícone — têm que parecer botão, nunca texto
    sublinhado; padronizar isso no app): "Fazer massa de outra linha" · "Parada: sem carrinho ou forma" · "Parada:
    manutenção".
16. "Fazer massa de outra linha" (situação atípica, autonomia do padeiro, sem aprovação): (1) motivo — "Outra
    masseira quebrou" · "Aumentar a produção" · "Outro motivo (escrever)"; (2) escolhe a massa de outra linha que
    tem base na fila; (3) confirmação em amarelo: "Você vai bater PÃO DE FORMA na masseira HAMBÚRGUER 1". A massa
    emprestada fica no topo da fila dessa masseira com etiqueta amarela "Emprestada — Pão de forma" até acabar ou
    ele tocar "Parar de fazer esta massa". Registra no Diário + aviso informativo à engenharia. Substitui "Outras
    produções".

**F) PARADAS DE MASSEIRA**
17. "Parada: manutenção" (vermelho): "Parar a Masseira N para manutenção?" · "A parada começa agora, às HH:MM.
    Ninguém inicia batelada nesta masseira até ela voltar." · "Você sabe o que aconteceu?" → "Sim, vou escrever"
    (campo; exemplo: não liga, barulho forte, correia soltou) | "Não sei, a máquina parou" (sem texto). Botões "Não,
    voltar" (cinza) / "Sim, parar a masseira" (vermelho).
18. "Parada: sem carrinho ou forma" (vermelho): "Parar por falta de carrinho ou forma?" · "Use quando a massa não tem
    para onde ir. Não precisa chamar ninguém: é só esperar liberar." · "Quais masseiras vão parar?" (as da linha já
    marcadas; pode desmarcar). Botões "Não, voltar" / "Sim, parar".
19. Durante a parada: "Iniciar" some nessa masseira (a outra da linha segue puxando a fila); semáforo não conta
    atraso. Encerrar com botão grande verde: "A máquina voltou a funcionar" (manutenção) / "Voltar a produzir" (sem
    carrinho). Por enquanto quem libera é o próprio padeiro (nome + senha).
20. Registro: tabela própria paradas_masseira (só inclusão + fechamento, nunca apagar): masseira, tipo (manutencao |
    falta_carrinho_forma; extensível), sabe o motivo (s/n) + texto, início, fim, duração, quem abriu, quem fechou.
    Gravar no Diário da produção ("parou"/"voltou"). Aviso informativo à engenharia ao abrir parada de manutenção.
    Aparece na linha do tempo da masseira e no relatório do dia.
21. Preparar (não fazer agora) o futuro Módulo de Manutenção: campos reservados chamado_id (nulo), status_manutencao,
    liberado_por, observacao_manutencao; depois a parada vai abrir chamado e a liberação passa para a manutenção.

**G) PADRÃO VISUAL** (vale para tudo acima)
- Tela viva e colorida, cor com um só significado: verde = batendo/já batido · azul = toque/pode iniciar · amarelo =
  atenção · vermelho = parada · cinza claro = aguardando.
- Nada pode vazar ou cortar: no máximo 2 números lado a lado no card; textos longos quebram em 2 linhas; testar com
  números de 3–4 dígitos e nomes longos de receita.
- Fontes e botões no padrão de 13/12 (títulos 16px+, botões 44px, pop-up 52px).

**H) EXTRA**
22. Tela Produção Masseiras: REMOVER a faixa amarela inteira "Como usar — Toque no que vai fazer" (não precisa).

## Proposta técnica do Code (16/12/2026) · APROVADA pelo dono em 16/12 (respostas em "Ajustes durante a execução")
Versão: site **v2.45.0** e banco **v2.45** (`banco/atualizar-banco-v2.45.sql`, idempotente, com CONFERÊNCIA; mesmo
conteúdo no fim de `js/demo/banco-demo.sql`). Nada de cadastro ou movimentação real é apagado.

### O que o levantamento achou
- A fila hoje é POR MASSEIRA (`programacoes.maceira_id`); ao programar, o banco põe sempre a 1ª masseira da linha
  (`salvar_programacao`). As bases já ficam num local só (Produção Masseiras), então as duas masseiras já podem bater
  a mesma base: a mudança é na fila e nas telas, não no estoque.
- Cada batelada já grava a masseira em que foi feita (`bateladas.maceira_id`): relatórios e custo continuam iguais.
- Masseira hoje aceita VÁRIAS linhas (`maceiras.linhas`); a decisão pede uma só.
- "Outras produções" não existe no código atual; o "Fazer massa de outra linha" entra como novidade.
- Regra C (base nunca volta a ser matéria-prima): cancelar envio, diferença no recebimento, devolução da masseira e
  cancelar programação JÁ deixam o balde parado na pesagem (ou como sobra na masseira). **Brecha achada:** a correção
  de lançamento (Kardex) deixa corrigir a baixa dos pós de uma pesagem em até 1 hora; isso devolveria os pós ao saldo
  com o balde ainda existindo. Vai ser fechada.
- Os avisos vermelhos (`AlertasProducao`) hoje só aparecem para a engenharia (aba Pesagem da Programação e Início);
  o tablet da balança não tem avisos de pendência, só as faixas de mudança.

### Banco (v2.45)
1. **Fila por linha**: coluna nova `programacoes.linha_id`. As programações abertas recebem a linha da masseira onde
   estão hoje (ou, sem masseira, a linha da receita). Programar passa a gravar a linha da receita (o PCP pode trocar);
   `maceira_id` fica só como histórico. `reordenar_programacao` passa a ordenar dentro da linha; `fluxo_producao`
   devolve a linha. A regra "fora da ordem" passa a olhar a fila da linha.
2. **Masseira com uma linha só**: o cadastro passa a escolher uma linha (o banco aceita no máximo 1). Se em produção
   houver masseira com 2 linhas, a atualização PARA e mostra qual é, para o dono escolher antes.
3. **"Dividir" sai**: a função `dividir_programacao` é retirada.
4. **Avisos de mudança por linha**: o aviso que hoje vai para uma masseira vai para a LINHA (as duas masseiras veem; o
   "Entendi" + senha continua igual).
5. **Paradas**: tabela nova `paradas_masseira` (masseira, tipo `manutencao`/`falta_carrinho_forma` (lista que pode
   crescer), sabe o motivo s/n, texto, início, fim, duração calculada, quem abriu (padeiro + tablet), quem fechou,
   e os campos reservados `chamado_id`, `status_manutencao`, `liberado_por`, `observacao_manutencao`, todos vazios).
   Segurança: RLS ligado, leitura para a operação, gravação só pelas funções; gatilho impede apagar e só deixa
   preencher o fechamento uma vez. Uma parada aberta por masseira. Funções `abrir_parada_masseira` (uma ou várias
   masseiras da linha, no caso "sem carrinho") e `encerrar_parada_masseira`, com nome + senha do padeiro; gravam no
   Diário ("parou"/"voltou"); manutenção gera aviso informativo para a engenharia. `iniciar_batelada` RECUSA iniciar
   em masseira parada.
6. **Massa de outra linha**: tabela nova `masseira_emprestimos` (masseira, massa, motivo, início, fim, quem abriu e
   quem parou; mesma segurança, só inclusão + fechamento). Funções `emprestar_massa` e `parar_emprestimo`;
   `iniciar_batelada` só aceita massa de outra linha se houver empréstimo aberto naquela masseira, e a batelada
   guarda o empréstimo (`bateladas.emprestimo_id`). Diário + aviso informativo à engenharia. Termina sozinho quando
   a massa não tem mais base na fila.
7. **Diferença no recebimento resolvida pela pesagem**: função `resolver_diferenca_mistura` com 2 saídas: "Enviar de
   novo" (achou os baldes: o envio sai de novo; se a data de produção já passou, volta para "Na pesagem" esperando a
   engenharia remarcar) ou "Apontar perda" (mesmos motivos do descarte, perda com custo, aviso à engenharia).
   Diferença de DEVOLUÇÃO (masseira → pesagem) continua com a engenharia.
8. **Mudar o dia só para a engenharia**: `remarcar_mistura` passa a exigir o papel da engenharia (programação).
9. **Brecha da regra C fechada**: `corrigir_movimento` recusa corrigir a baixa dos pós de uma pesagem (para qualquer
   papel): erro de pesagem se acerta apontando perda da base. Textos "volta para o estoque" trocados por "fica
   parada na pesagem" onde se tratar de base.
10. Limpeza da fase de testes (`ferramentas/zerar_demonstracao.sql`) passa a incluir paradas e empréstimos; backup e
    conferência de segurança cobrem as tabelas novas.

### Telas
**Pesagem (tablet e aba Pesagem da Programação)**
- Card "Na pesagem", perfil pesagem: sem "Mais ações". Dois botões lado a lado: azul "Enviar agora" e contorno
  vermelho "Apontar perda" (lixeira). Engenharia: mantém "Mais ações" com "Mudar o dia".
- Base de dia que passou (perfil pesagem): faixa cinza "Esperando a engenharia remarcar" + "Apontar perda".
- "Sem programação" com problema: botão "Apontar perda" (em vez de "Descartar").
- Pop-up "Apontar perda?" (o mesmo do descarte, motivos iguais): quantidade começa em 1; − e + continuam e o número
  vira um campo digitável (só números, de 1 até o que há; fora disso o campo fica vermelho e o botão não salva).
  Todos os textos "Descartar" viram "Apontar perda".
- Agendados (aba Transferências): pesagem continua com "Cancelar agendamento" (botão direto); "Mudar o dia" só
  engenharia.
- **Avisos da pesagem** (linha de avisos compactos, padrão do sistema, no topo do tablet):
  - Vermelho: "N bases não chegaram na masseira. Ache os baldes [Resolver]" → lista com "Enviar de novo" / "Apontar
    perda" por envio. "N devoluções da masseira para receber [Receber]" → abre a aba Transferências no card.
  - Cinza (só para saber): "N envios ainda não recebidos pela masseira [Ver]" (lista) e "N bases de dia que passou
    esperando a engenharia [Ver]".
  - "Avisos da produção (descarte, perda, remarcação)" saem da pesagem: ficam só para a engenharia.
- Engenharia: os avisos dela ganham o "o que fazer" + botão (ex.: "Remarcar", "Ver diferenças").

**Programação e Quadro das masseiras (PCP)**
- Programar escolhe a LINHA (já vem a da receita). Receita sem linha → coluna "Sem linha" no quadro e aviso ao PCP
  "N receitas sem linha [Corrigir]" (leva ao cadastro da ficha).
- Quadro: uma coluna por linha; no topo da coluna, as masseiras da linha (nome, estado, padeiros) e o "Recado para
  o padeiro" (vai para a linha); cartões em ordem de prioridade; arrastar entre linhas e setas ▲▼ continuam;
  "Dividir" sai. O seletor "mudar de masseira" vira "mudar de linha".
- Cartão da pesagem: mostra a linha em vez da masseira.

**Produção Masseiras (tablet)**
- Sai a faixa "Como usar". Saem os contadores soltos "Prontas para iniciar" e "Em produção" (os números passam a
  ficar no bloco de cada linha). Ficam numa linha compacta: "Chegando da pesagem [Receber]" e "Saída avulsa".
- Continuam no topo, como hoje: "Sobra de ontem", faixa de mudança ("Entendi" + senha), "CHEGOU BASE DA PESAGEM" e
  "Masseiras em produção" com o FINALIZAR BATELADA grande.
- **Um bloco por linha** (moldura), tudo centralizado: ícone + nome da linha grande em verde; "Programado N";
  barra "X% já batido"; dois números grandes: "Já batido" e "Na fila". Dentro, um quadrado por masseira (ícone de
  masseira colorido, nome, padeiros, estado + contador ao vivo):
  - verde "Batendo · 12 min" (batelada aberta nesta masseira);
  - azul "Livre · pode iniciar · livre há N min" (há base na fila); AMARELO "Livre há N min" quando passa de 1,5×T
    com base na fila (T = tempo médio da massa na masseira);
  - cinza claro (#D1D1D1, contorno e ícone) "Aguardando a pesagem" / "Aguardando programação" / "Tudo batido";
  - VERMELHO (borda e fundo) "Parada · manutenção · desde 06:00" (ícone masseira rachada + chave inglesa) ou
    "Parada · sem carrinho · há 15 min" (ícone carrinho de prateleiras com rodinhas), com o botão verde grande
    "A máquina voltou a funcionar" / "Voltar a produzir".
  - Legenda das cores embaixo, com ícone + texto.
- **Pop-up da masseira**: título centralizado "Pão de forma · Masseira 1" + selo do estado. Fila da LINHA (a mesma
  nas duas masseiras): posição, nome grande da massa, "Programado · Já batido (M1 x · M2 y) · Na fila"; botão azul
  "Iniciar" só com base na fila (some com a masseira parada); sem base: "Aguardando a pesagem"; base a caminho:
  "Receber e iniciar" (como hoje). Massa emprestada no topo com etiqueta amarela "Emprestada — Pão de forma" e
  "Parar de fazer esta massa". Mantêm-se: "N a finalizar", "Devolver" (sobra) e a confirmação "fora da ordem".
  Abaixo, "Hoje nesta masseira": linha do tempo com cada batelada (início–fim, padeiro, semáforo) e cada parada.
  Rodapé com 3 botões discretos: "Fazer massa de outra linha" · "Parada: sem carrinho ou forma" · "Parada:
  manutenção".
- Pop-ups novos (padrão da decisão 001: título 16px+, botões de 52 px, "Não, voltar" cinza à esquerda): "Parar a
  Masseira N para manutenção?", "Parar por falta de carrinho ou forma?" (masseiras da linha marcadas) e os 3 passos
  do "Fazer massa de outra linha" (motivo → massa com base na fila → confirmação amarela). Todos pedem nome + senha.
- Painel de Produção (TV): passa a ler a fila da linha; continua com o vermelho de atraso; mostra as paradas.

**Padrão do app: botão discreto**
- Classe nova `btn-discreto` (contorno fino, texto cinza, ícone, altura mínima de 44 px, foco visível). Troca os
  botões que hoje parecem texto sublinhado (`btn-link`/`link`, cerca de 18 lugares em 14 telas) e o "Perda da massa"
  da masseira.

### Testes antes de publicar
- Banco de demonstração: as regras novas pelo banco (fila da linha nas 2 masseiras, parada barrando iniciar,
  empréstimo, diferença resolvida, remarcar só engenharia, correção de pós recusada) + ataque de teste (sem login,
  conta sem perfil, padeiro, pesagem, diretoria) + CONFERÊNCIA.
- Prints: tablet em pé e deitado, celular e computador, claro e escuro; números de 3–4 dígitos e nomes longos.
- Antes de aplicar em produção: BACKUP COMPLETO (como na v2.43) e o ensaio numa cópia com os dados reais.

### Perguntas ao dono (antes de começar)
1. Masseira com UMA linha só, mesmo (nenhuma atende duas linhas)?
2. FINALIZAR BATELADA: manter a faixa "Masseiras em produção" com o botão grande no topo (como hoje)?
3. Base "a caminho" no pop-up: manter "Receber e iniciar"?
4. Base de dia que passou parada na pesagem: como só a engenharia remarca, a pesagem vê "Esperando a engenharia" +
   "Apontar perda", e a engenharia recebe o aviso vermelho com o botão "Remarcar". Pode ser?
5. Correção da baixa dos pós da pesagem: bloquear para todos, inclusive o administrador?

## Ajustes durante a execução

### Respostas do dono às dúvidas (16/12/2026, com o OK na proposta)
O Code mandou 7 dúvidas (as 5 da proposta + 2: em que bloco conta a massa emprestada e o texto do cancelar batelada).
1. Cada masseira atende UMA linha só: Pão de forma 1 e 2, Hambúrguer 1 e 2, Hot e bisnaguinha 1 e 2. Pão de alho é
   receita da linha Hot e bisnaguinha (não é linha nova). Se no banco real alguma masseira tiver 2 linhas: PARAR e
   mostrar ao dono.
2. Manter o FINALIZAR no topo do tablet (como hoje) e também no pop-up da masseira. Ele marca o fim da batida e
   alimenta o contador "livre há N min".
3. Manter "Receber e iniciar" no pop-up.
4. Base de dia que passou: pesagem vê "Esperando a engenharia remarcar" + "Apontar perda"; engenharia recebe aviso
   vermelho com "Remarcar".
5. Bloquear a correção da baixa dos pós da pesagem para TODOS, inclusive administrador. Erro de digitação na
   quantidade do pó (pesou certo, lançou errado) se corrige com AJUSTE DE ESTOQUE do pó, com motivo obrigatório.
   Confirmar que esse caminho existe e é fácil de achar.
6. Batelada de massa emprestada conta no "Já batido" do bloco da linha DONA da massa, mostrando a masseira que bateu
   (ex.: bloco Hambúrguer → "Hambúrguer 2: 30 · Pão de forma 1: 5"). O bloco da masseira que emprestou não muda.
7. Texto do cancelar batelada: "Use só se a batelada foi iniciada por engano: a base volta para a fila da masseira".

### Complemento do dono (16/12/2026)
8. Batelada emprestada aparece no HISTÓRICO DA MASSA/PROGRAMAÇÃO dona, com a masseira que bateu e a marca
   "emprestada" (ex.: programação de hambúrguer → "Batelada 12 · 03:10–03:50 · Pão de forma 1 · emprestada · João").
   Também no "Hoje nesta masseira" de quem bateu, no relatório do dia e no Diário da produção.

### Antes de publicar (pedido do dono)
- Testes das regras pelo banco + ataque de teste (sem login, sem perfil, padeiro, pesagem, diretoria) no modo
  demonstração.
- Prints: tablet em pé e deitado, celular e PC, claro e escuro, números de 3–4 dígitos e nomes longos. Incluir:
  Produção Masseiras com uma masseira de cada estado (batendo, livre azul, livre amarelo, aguardando, parada
  manutenção, parada sem carrinho), o pop-up da fila nas duas masseiras da mesma linha, os pop-ups das duas paradas e
  do empréstimo, o card "Na pesagem" com "Apontar perda", os avisos da pesagem e o quadro das masseiras do PCP.
- NÃO publicar nem mexer no banco real antes do OK nos prints. Antes do banco real: token novo do Supabase (o Code
  avisa e diz exatamente o que gerar), BACKUP COMPLETO + ensaio numa cópia com os dados reais; CHANGELOG e ANDAMENTO.

### Ajustes do dono em 18/12/2026 (antes de levar os prints ao chat)
- **Premissa de 17/12 aplicada**: os avisos da Pesagem e o "Chegando da pesagem" do tablet das masseiras NÃO são faixas:
  viram **etiquetas de pendência** compactas AO LADO DO TÍTULO da tela (pílula com ícone + número + texto curto + ação:
  "1 base com diferença no recebimento · Resolver", "2 bases chegando da pesagem · Receber"). Só aparecem quando há
  pendência. Saem a faixa grande "CHEGOU BASE DA PESAGEM" e o botão "Chegando da pesagem: 0". "Pesagem avulsa" e
  "Saída avulsa" ficam à direita do título. O aviso de MUDANÇA da programação ("Entendi" + senha) continua faixa
  (regra 2.1 do CLAUDE.md: precisa de assinatura).
- **Mudança na resposta 2** (FINALIZAR BATELADA): sai do topo da tela a faixa "Masseiras em produção" com os botões
  grandes (com 6 masseiras batendo viravam 6 botões e empurravam as masseiras para baixo). Finaliza-se SÓ pela
  masseira: o quadrado mostra, em tamanho normal, "Batendo · 12 min" + a massa + quem iniciou (ex.: João); ao tocar, o
  pop-up abre com **"Finalizar batelada" como PRIMEIRO botão, grande e verde, no topo** (pede nome + senha, como hoje);
  fila e "Hoje nesta masseira" ficam abaixo. Passou do tempo médio da batelada: o quadrado mostra a linha discreta
  "Pronta para finalizar?" (sem botão). Incluído nos prints (quadrado batendo + pop-up com Finalizar no topo).
- **Correção achada na revisão** (o Code, 18/12): o número "Na fila" mostrava programado − já batido (= "falta", que a
  decisão proíbe no tablet). Agora é o que o item 12 diz: bases JÁ RECEBIDAS na masseira esperando bater (no bloco e
  no pop-up). O pop-up também deixou de mostrar "N na pesagem" (item 14: sem números da pesagem).
- **Numeração**: enquanto a 005 esperava, o site foi até a v2.48 (bancos v2.46 a v2.48). A 005 passa a ser **v2.49**
  (site 2.49.0, `banco/atualizar-banco-v2.49.sql`, aplicado DEPOIS da v2.48; nenhuma função em comum com as v2.46-v2.48,
  conferido). Testes refeitos no banco juntado: 83 OK, 0 falha (regras + ataque); CONFERÊNCIA toda OK, 2 vezes.

### Ajustes do dono em 20/12/2026 (prints de 18/12 conferidos; ainda NÃO publicar e NÃO mexer no banco real)
1. **Selos de tempo no pop-up da masseira** ("Atrasada · 1h12", "No prazo · 12 min") ficavam espremidos e viravam
   bola. Agora: uma linha só, em pílula. (Causa: uma regra de estilo do bloco "batendo" punha em coluna todo `span`
   do item, inclusive o selo.)
2. **Título do pop-up da masseira centralizado** (item 14), mesmo com os botões Voltar/Fechar nas pontas; a faixa do
   estado logo abaixo também fica centralizada.
3. **"Sim, parar a masseira" em vermelho forte** (não salmão), conferido também no "Parar por falta de carrinho ou
   forma". Vale para todos os botões de confirmar ação séria (mesmo padrão): "Sim, apontar perda", "Cancelar
   batelada", "Sair do tablet". No tema escuro eles eram salmão; agora são vermelho forte com letra branca nos dois
   temas.
Prints novos (modo demonstração, 20/12): masseiras com os 6 estados (tablet em pé/deitado, celular, claro/escuro),
pop-up da masseira (no prazo e atrasada), as duas paradas, "Fazer massa de outra linha" (3 passos), Pesagem (etiquetas
e "Apontar perda") e quadro das masseiras do PCP. Aguardando o OK do dono.

### 21/12/2026 · ajustes de 20/12 APROVADOS pelo chat + decisão 006 (novas cores)
- O chat aprovou os 3 ajustes de 20/12. A decisão 006 (`2026-12-21_novas-cores-das-masseiras.md`) muda os itens 13, 17
  e 18 desta decisão (cores das masseiras): vermelho = o padeiro precisa agir; amarelo = parada. Feita no mesmo ramo,
  dentro da v2.49 (banco e telas). Ainda NÃO publicar e NÃO mexer no banco real sem o OK do dono.
- **23/12/2026 · cadastro real antes do ensaio** (dono: "hot dog, bisnaguinha e pão de alho são feitos nas mesmas
  masseiras"): as masseiras Hot e bisnaguinha 1 e 2 tinham 2 linhas (Hot dog e Bisnaga), o que a v2.49 não aceita.
  Feito no banco real: uma linha só, "Hot, bisnaga e alho" (as 6 receitas das duas linhas; Bisnaga inativa). Depois
  disso, o ensaio com os dados reais deu tudo OK (ver ANDAMENTO).
- **23/12/2026 · PUBLICADA**: dono deu o OK ("Pode publicar agora"); banco v2.49 aplicado numa transação única
  (CONFERÊNCIA 16/16 OK) e site 2.49.0 publicado em seguida. Status: 🟢 IMPLEMENTADO (v2.49.0).
