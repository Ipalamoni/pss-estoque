# Decisões 001 e 002 · 13/12/2026 · Pesagem, masseiras e Diário da produção

> **001: 🔵 EM ANDAMENTO.** O dono colou o Bloco 1 no Code em 13/12; a proposta técnica v2.42 foi entregue
> (ver ANDAMENTO.md › "PROPOSTA v2.42") e está aguardando revisão no chat e OK do dono.
> **002: ⚪ AGUARDANDO.** Bloco 2 só depois de a 001 estar publicada (esforço médio, só proposta).

## Contexto (por que foi decidido)
- A operadora da pesagem não via o que tinha feito no dia (pesagens avulsas e da programação): faltava histórico.
- Ao pesar, a mistura ia automaticamente para as masseiras. Problema: algumas massas são pesadas na véspera (em geral
  pão de forma e hambúrguer, mas não é regra fixa) e outras no mesmo dia (bisnaguinha, hot dog, pão de alho). A fábrica
  roda 24 h e um turno de padeiros começa à meia-noite: o que é para amanhã não pode aparecer hoje para o padeiro.
- A programação muda muito: massa já pesada pode ser cancelada, remarcada ou antecipada, e precisa continuar no
  estoque da pesagem para ser reaproveitada.
- Na masseira pode sobrar base (máquina quebrou, faltou tempo): o padeiro devolve e presta contas.
- O público das telas da produção tem pouca familiaridade com informática: destaque visual forte e padronizado.
- Diário da produção: base para relatórios que mostrem o que foi programado, alterado, cancelado, pesado, devolvido e
  descartado, por quem e quando (inclusive alterações da programação depois que a pesagem começou).

## Decisões de detalhe tomadas com o dono
- Layout: abas no topo (A pesar / Na pesagem / Feito hoje); botões de pesagem avulsa sempre no topo.
- Data de produção escolhida na programação: Hoje / Amanhã / Escolher data (sábado sem trabalho e feriados).
- "Usar do estoque" exige o clique da operadora (ela confere os baldes); escolhe quantos estão bons.
- Mistura com troca de ingrediente pode ser reaproveitada em qualquer programação da mesma receita, com aviso.
- Devolução volta como "Sem programação" (não fica presa à programação de origem).
- Descarte só na pesagem, sem aprovação prévia, com aviso à engenharia.
- Paleta de destaque: cada cor com um só significado.

## Ajustes durante a execução
(o Code anota aqui o que o dono mudar ao aprovar a proposta)
- 13/12 · Atrasados (aba A pesar): só informativo, sem botão Pesar ("para recuperar, aumente a programação de
  hoje"). Mantida a regra v2.38 "dia que passou, passou".
- 13/12 · Remarcar/antecipar: o balde SAI da programação antiga (senão produz 2 vezes) e entra na programação da mesma
  receita na nova data; sem programação nessa data, o sistema pede para programar antes.
- 13/12 · Duas perdas diferentes: BALDE (mistura ainda não batida) = descarte só na PESAGEM (item 8). MASSA (balde já
  batido na masseira com farinha, fermento, água e gelo, virou o próximo PI) = perda NA MASSEIRA, sobre a batelada.
  O "Registrar perda" atual do tablet da masseira (que baixa o balde) sai: balde com problema volta por "Devolver".
- 13/12 · Envio parcial: opção A aprovada (pop-up de Enviar vem com todos os baldes do card, com − / +; o que não
  foi enviado fica no card para outro Enviar).
- 13/12 · Motivos da perda da massa APROVADOS: "Passou do ponto / fermentou demais" · "Temperatura errada" ·
  "Máquina deu problema" · "Caiu ou contaminou" · "Outro motivo (escrever)". Falta só o OK final (dono vê com o chat). Resumo da conversa:
  [2026-12-13_001_resumo-da-conversa-com-o-code.md](2026-12-13_001_resumo-da-conversa-com-o-code.md).
- 13/12 (chat, aprovado pelo dono) · AJUSTE A · Remarcar/antecipar sem produzir 2 vezes: ao tirar baldes de uma
  programação, a quantidade dessa programação antiga DIMINUI automaticamente na mesma quantidade (senão ela volta a
  mostrar "falta pesar" e a pesagem pesa de novo). Chegou a zero: situação "Cancelada por remarcação". Registrar no
  Diário (alterou qtd por remarcação, de → para). O AVISO É SÓ PARA A ENGENHARIA: o operador (pesagem/padeiro) não é
  incomodado com pergunta nem aviso; só vê o card já atualizado.
- 13/12 (chat, aprovado pelo dono) · SOBRA NA MASSEIRA = SEMPRE DEVOLVER. O engenheiro programa na véspera e não tem
  como saber o que vai sobrar; por isso NÃO haverá "usar a sobra na programação de hoje" na masseira. Regra:
  - O dia termina às 00:00 (horário de Brasília); a turma da meia-noite já trabalha no dia seguinte.
  - O que a masseira recebeu e não bateu até o fim do dia VOLTA para a pesagem pelo "Devolver" (item 7).
  - Tablet da masseira: grupo "Sobra de ontem: devolver para a pesagem" (faixa amarela, botão Devolver à vista),
    para o turno da meia-noite devolver se o turno anterior não devolveu. Devolver sobra de dia anterior é PERMITIDO
    (a trava v2.38 vale só para pesar e iniciar batelada; conferido no banco pelo chat).
  - A pesagem recebe como "Sem programação" e o reaproveitamento (item 6) oferece "Usar X" na próxima programação
    daquela receita, não importa quando ela foi programada (inclusive a que o engenheiro já tinha feito na véspera).
  - Sobra não devolvida continua gerando o ALERTA IMPORTANTE para a engenharia (item 9).
- 13/12 (chat, visual APROVADO pelo dono) · AVISO DA SOBRA DE ONTEM:
  - Tablet da masseira: caixa no TOPO, antes da "Produção de hoje", fundo amarelo claro com borda amarela grossa
    (2px), ícone de alerta (triângulo) em círculo amarelo, título em amarelo ~19px "Sobra de ontem: devolva para a
    pesagem" e a frase "Estes baldes eram de ontem e não podem ser batidos hoje."
  - Dentro, um card por receita: nome + quantidade em destaque amarelo ("Pão de forma · 5 baldes") e "Recebido ontem,
    domingo 13/12, às 21:40"; à direita botão "Devolver" AMARELO, 56px, ícone de devolver, que abre o pop-up de
    devolução do item 7.
  - Não trava a produção de hoje; a caixa só some quando todos os baldes forem devolvidos.
  - Engenheiro (Início e Programação): aviso COMPACTO vermelho na linha dos outros avisos: "N baldes de ontem na
    masseira sem devolver [Ver]"; "Ver" abre a lista das sobras.
- 13/12 (chat, revisão dos 35 prints, aprovada pelo dono) · CORREÇÕES ANTES DE PRODUÇÃO:
  - VERSÃO: esta decisão passa a ser **v2.43**, montada em cima da v2.42 da homologação (decisão 003, executar antes).
  - SEGURANÇA ALIMENTAR: lote "com problema" (devolvido com "Massa com problema") NUNCA aparece no "Usar X" nem conta
    como disponível para reaproveitar; o banco também recusa `usar_mistura` em lote com problema. No pop-up "Receber a
    devolução" de balde com problema, trocar o texto "podem ser usados na próxima programação" por "Volta marcado com
    problema: depois de receber, descarte." (e, após receber, o card mostra Descartar à vista).
  - ATRASADOS (aba A pesar): CINZA (secundário) e no FIM da lista, depois das datas futuras; só informativo.
  - Etiqueta "Devolvido" (Feito hoje) com cor própria, diferente de "Na pesagem" (sugestão: amarelo).
  - Grafia "Masseira" em todos os cards/nomes (vem da decisão 003, item X1; inclui os dados da demonstração).
  - Confirmar que o banco recusa pesar para programação de dia que já passou (no Feito hoje da demonstração aparece
    "pesado hoje 16:51 · produção de ontem"): se for só dado fictício da demonstração, ajustar a semente.
  - PRINTS QUE FALTARAM (mostrar ao dono): sobra de HOJE na masseira (Recebido / Produzido / Sobrando + Devolver);
    resultado do ajuste A (programação antiga diminuindo ao antecipar/remarcar, e "Cancelada por remarcação");
    "Usar" parcial com a pergunta "E os outros N baldes?"; recebimento de devolução com diferença (divergência).
- 13/12 (Code, execução das correções acima) · Feito e testado na branch (52 regras do banco OK):
  - Banco v2.43: `usar_mistura` recusa balde com problema ("Balde devolvido com problema não pode ser usado:
    descarte."), também quando o pedido vem sem dizer quais baldes; nova linha na CONFERÊNCIA.
  - Pop-up "Receber a devolução" de balde com problema: faixa vermelha "Volta marcado com problema: depois de
    receber, descarte."; depois de receber, aviso "Agora descarte" e o card mostra Descartar à vista.
  - Atrasados em CINZA no fim da aba A pesar; "Devolvido" (Feito hoje) em amarelo.
  - Textos no singular quando é 1 ("E o outro balde?", "-1 balde", "1 balde parado aqui"); linha do tempo com
    "(para 13/12/2026)" em vez de "(– → …)"; situação "Cancelada por remarcação" na programação.
  - "Pesado hoje · produção de ontem" era só dado da demonstração: o banco recusa pesar para dia que passou (testado).
  - Prints que faltaram: tirados (sobra de hoje na masseira, ajuste A, Usar parcial, devolução com divergência).
- 13/12 (chat, 2ª revisão dos prints pelo dono, APROVADA) · AJUSTES ANTES DE PUBLICAR (publicar tudo junto, uma vez só):
  1. ATRASADOS: viram uma ABA "Atrasados (n)" no fim da fila de abas, cinza, só informativa; a aba só aparece quando
     houver atrasado. Saem da aba "A pesar".
  2. USAR BASES: o pop-up NÃO força a operadora a explicar nada. Só 3 botões grandes:
     "Usar as bases" (azul; aí escolhe quantas, como hoje) · "Pesar sem usar" (contorno; abre o Pesar normal) ·
     "Voltar" (cinza). Sem pergunta de motivo, sem estado "não localizada". As bases não usadas continuam
     "Sem programação" (ex.: ela não achou as 5 na hora, pesa as 10 e envia; depois acha as 5 e elas ficam para a
     próxima programação). Tocar em "Pesar" no card NÃO abre pergunta extra: o aviso amarelo no card já basta.
     Para a engenharia cobrar: todo card "Sem programação" mostra em destaque "parada há N dias" (1 dia = amarelo;
     2 dias ou mais = vermelho), também visível para a engenharia na Programação › Pesagem (bases).
  3. NOME: "balde" vira "BASE" em TODO o sistema (telas, pop-ups, botões, avisos, mensagens do banco, Diário):
     1 base, 2 bases (é balde ou saco plástico).
  4. ABA NOVA "TRANSFERÊNCIAS" na pesagem. "Na pesagem" mostra SÓ o que está com ela e disponível (estoque).
     Em "Transferências", grupos com cor + símbolo: "→ Enviado: esperando a masseira receber" (azul) ·
     "⏰ Agendado: separado aqui, a masseira busca na data" (azul, ícone relógio, com dia da semana e data) ·
     "← Voltando para você: receber" (amarelo, com botão Receber) · "⚠ Diferença: engenharia confere" (vermelho).
     Agendado sai da "Na pesagem" (não está mais disponível para ela usar); cancelar agendamento em "Mais ações".
  5. STATUS NO PRÓPRIO CARD: em qualquer card da receita (A pesar, Na pesagem), à DIREITA, etiquetas grandes com ícone
     dizendo o que já aconteceu com as bases daquela receita/dia: "→ Transferido N" (azul), "⏰ Agendado N · ter
     15/12" (azul), "✓ Recebido N" (verde), "← Voltando N" (amarelo). Ela bate o olho e sabe que já pesou e já
     enviou, sem ir a outra aba.
  6. DATA DO AGENDAMENTO: o botão e os textos SEMPRE mostram dia da semana + data ("Enviar p/ terça 15/12"), nunca só
     "amanhã". A data vem da programação; mudar em "Mais ações" › "Mudar o dia". Mostrar print com programação para
     terça (segunda feriado).
  7. LEITURA "BATER O OLHO" (público: operários em produção, sem tempo para ler; vale para pesagem, transferências,
     masseira e pop-ups da produção):
     - Linha 1 do card = NOME DA RECEITA: 20–22px, NEGRITO, cor de texto principal (preto no claro / branco no escuro),
       bem maior que o resto. Nenhum outro texto do card compete com ele.
     - Linha 2 = o que fazer / situação, com ícone e cor da paleta (ex.: "← RECEBER 10 bases"), negrito.
     - O NÚMERO que importa (falta pesar, bases, sobrando) grande (24–28px) e em negrito; os outros números menores.
     - Rótulos e detalhes (pesado em, quem, motivo, hora) pequenos e CINZA, numa linha só quando der.
     - No máximo 3 informações à vista por card; o resto em "Mais ações" ou ao tocar.
     - Ícone + cor fixa para direção: → indo (azul), ⏰ agendado (azul), ← voltando (amarelo), ✓ recebido (verde),
       ⚠ problema (vermelho).
  8. MASSEIRA (tablet): nome da masseira em cima (pequeno, cinza, maiúsculas); NOME DA RECEITA grande e em destaque
     (regra 7); "começou 15:21 · Maria" maior (16px, cor principal); botão "Perdi esta massa" vira "Perda da massa",
     PEQUENO, discreto (contorno vermelho fino), longe do "Finalizar batelada".
  9. Pop-up "Acima do programado" (R15): paleta + motivos em botões (ver decisão 003).
  PRINTS para o dono antes do backup/produção: abas (A pesar, Na pesagem, Transferências, Feito hoje, Atrasados),
  cards com etiquetas de status à direita, pop-up Usar novo, agendamento para terça, masseira, tablet e celular, claro e
  escuro.
- 14/12 (Code, execução da 2ª revisão) · FEITO na branch de trabalho (não publicado; aguardando o OK do dono nos prints):
  itens 1 a 9 como pedido. Detalhes: as bases devolvidas com problema mostram "Voltou com problema: descarte" em
  vermelho no lugar do "parada há N dias"; o "parada há" conta a partir da devolução (se houve) ou da pesagem; a
  engenharia vê o mesmo painel na Programação › Pesagem (bases). Agendado para hoje (já liberado) aparece em
  "Enviado: esperando a masseira receber". Mensagens do banco (v2.43) e avisos com "base(s)" no feminino
  ("Antecipadas 2 bases", "Base devolvida com problema não pode ser usada: descarte.").
  Correção achada nos testes: a demonstração (e o cálculo de "há N dias") usava o dia em UTC; entre 21h e 24h de
  Brasília já contava o dia seguinte. Agora usa sempre o dia de Brasília. Testes: 52 × OK (pesagem/masseiras) e
  53 × OK (homologação); CONFERÊNCIA da v2.43 toda OK. Prints: 40 (tablet e celular, claro e escuro).
- 13/12 (chat, 3ª revisão dos prints; o dono aprovou estes 4 acertos e pediu para o Code seguir depois deles para backup e produção):
  1. CELULAR: as abas da pesagem ficam cortadas (só aparecem A pesar, Na pesagem e metade de Transferências). No
     celular, mostrar TODAS as abas sem rolar de lado (em 2 linhas, ou ícone + número com nome curto).
  2. DATA DIVERGENTE: o pop-up "Usar as bases" diz "3 bases de Pão hot dog ... pesadas em 12/12", mas o card em
     "Na pesagem › Sem programação" diz "Pesado em 11/12 · Parada há 2 dias". Usar a MESMA data (a da pesagem) nos
     dois lugares; se as bases têm datas diferentes, mostrar a mais antiga ("pesadas desde 11/12").
  3. MASSEIRA: "Perda da massa" vai para ABAIXO do "Finalizar batelada" (hoje está entre o aviso de atraso e o
     Finalizar, perto demais). No aviso "Chegou base da pesagem", o nome da receita no padrão do resto:
     "Pão de forma tradicional", em negrito.
  4. A PESAR: quando a receita tem bases pesadas que ainda estão na pesagem (não enviadas), mostrar também a etiqueta
     à direita "Aqui na pesagem N" (cinza, ícone de caixa), junto de Transferido/Recebido/Agendado.
  5. (pedido do dono, substitui o item 4 acima e as etiquetas/botões de situação dos cards) SEM ETIQUETAS EM FORMA DE
     BOTÃO à direita dos cards (Transferido, Recebido, Agendado, Voltando). A situação das bases vira NÚMEROS no mesmo
     estilo de "Programado" e "Pesado" (rótulo pequeno cinza em cima, número em negrito embaixo), um do lado do outro:
     - Linha 1: Falta pesar (grande) · Programado · Pesado
     - Linha 2: Na pesagem · Transferidos pendentes · Recebidos pela operação
       (+ "Agendados (seg 14/12)" e "Voltando" só quando forem maiores que zero)
     - Significados: Na pesagem = pesadas e ainda aqui; Transferidos pendentes = enviadas e a masseira ainda não
       recebeu; Recebidos pela operação = a masseira já recebeu. A conta tem que fechar com o Pesado
       (ex.: Pesado 14 = Na pesagem 3 + Transferidos pendentes 2 + Recebidos pela operação 9).
     - Vale para os cards da aba "A pesar" e da aba "Na pesagem". No celular, a linha 2 pode quebrar em mais linhas.
  Depois dos 5 acertos: BACKUP COMPLETO → aplicar v2.42 e v2.43 em produção com conferência → publicar → marcar 003 e
  001 como 🟢 IMPLEMENTADO. Mandar ao dono, no resumo final, os prints só destes 5 pontos e o zip do backup.
- 14/12 (Code, execução da 3ª revisão) · os 4 acertos FEITOS: (1) no celular as abas da pesagem ficam numa grade de
  3 por linha (nome em cima, número embaixo), todas à vista, sem rolar de lado; (2) o pop-up Usar e o card "Sem
  programação" usam a MESMA data, a da pesagem no horário de Brasília ("pesadas em 11/12"; datas diferentes =
  "pesadas desde" a mais antiga) — o pop-up lia a data em UTC; (3) masseira: "Perda da massa" abaixo do Finalizar,
  afastado; no "Chegou base da pesagem" o nome da receita com maiúscula e negrito ("2 × **Pão de forma
  tradicional**"); (4) A pesar: etiqueta cinza "Aqui na pesagem N" (ícone de caixa) junto das outras.
- 14/12 (Code) · 5º acerto FEITO: sem etiquetas; linha 2 de números (Na pesagem · Transferidos pendentes · Recebidos
  pela operação, + Agendados (ter 15/12) e Voltando quando houver) nos cards de A pesar e Na pesagem. Na aba "Na
  pesagem" a linha 1 é Na pesagem (grande) · Programado · Pesado e a linha 2 não repete o "Na pesagem". Achado no
  teste: "Recebidos" pelo histórico das transferências não fechava com o Pesado (contava bases recebidas que depois
  voltaram e foram usadas de novo); agora tudo é contado pela situação atual de cada base e a soma sempre fecha.
- 14/12 (Code) · PUBLICADA: backup completo v2.41.0 → ensaio com os dados reais → banco de produção v2.42 e v2.43
  (CONFERÊNCIA 10 × OK cada) → site na `main`. 🟢 IMPLEMENTADO (v2.43.0).
- 13/12 (chat) · HORÁRIO: `liberar_em` = 00:00 da data de produção no horário de Brasília (America/Sao_Paulo), nunca
  UTC (meia-noite UTC = 21h em Brasília). Todo cálculo novo de "dia" usa `public._hoje()`.
- 13/12 (Code, durante a implementação; OK final do dono dado no Code) · Detalhes técnicos que surgiram nos testes:
  - Cancelar um envio AGENDADO (a programação foi cancelada, ou a pesagem desistiu) virou função própria
    `cancelar_envio_mistura` (pesagem ou engenharia; motivo obrigatório): os baldes voltam para "Na pesagem".
  - Envio e devolução dos baldes usam uma transferência interna (`_transf_mistura`) que não exige que o engenheiro
    "opere" o local Pesagem (antes o engenheiro não conseguia cancelar uma programação com envio agendado).
  - Remarcar/antecipar registra no Diário das DUAS programações: a antiga ("Antecipou/Remarcou baldes") e a nova
    ("Recebeu baldes antecipados/remarcados"), para a linha do tempo de cada uma ficar completa.
  - Textos dos avisos com singular/plural certo ("1 balde", "Antecipado 1 balde").
  - A faixa dos avisos rápidos (canto da tela) vazia tampava 8 px de toque no celular: corrigido para TODAS as telas.

---

## Bloco 1 · Decisão 001 (texto enviado ao Code)

```
DECISÃO DO CHAT — VERSÃO FINAL 4 + PALETA (13/12/2026): Data de produção, Pesagem em abas, envio agendado, reaproveitamento, devolução, descarte e Diário da produção
(substitui TODAS as decisões anteriores do dia sobre pesagem/maceiras)

ANTES DE MEXER: me mostre a proposta técnica (banco e telas) e espere meu OK. Não apagar cadastros nem movimentações reais. Testar em modo demonstração com prints (tablet e celular) antes de publicar; atualizar CHANGELOG e ANDAMENTO.

0) PADRÃO VISUAL (público: operários com pouca familiaridade com informática; uso em tablet, celular e PC)
- Fonte maior: títulos de card 16px, informação 14px; botões com no mínimo 44px de altura (botões de pop-up 52px).
- Agrupar por data de produção com FAIXA COLORIDA de cabeçalho: verde "Produção de hoje · domingo 13/12", amarelo "Produção de amanhã · segunda 14/12" (outras datas: amarelo com a data), azul "Devoluções das maceiras para receber", cinza "Sem programação". A data aparece só na faixa (não repetir no card); o card tem barra lateral grossa na cor do grupo.
- Ação principal à direita do card, em azul, com texto que diz o que acontece ("Enviar p/ segunda", "Receber", "Usar 50"). Ação secundária com contorno. Ações raras/perigosas (Descartar, Remarcar) ficam em "Mais ações" no card.
- Contadores das abas em selo colorido: A pesar = amarelo; Na pesagem = azul; Feito hoje = cinza.
- Celular: botão vai para baixo do card, largura total.
- Pop-ups de confirmação: grandes, quantidade com botões − / + grandes, motivos em botões grandes (escolher um), botão de confirmar repete a quantidade ("Sim, devolver 5 baldes").
- Termo padrão em todo o sistema: "Sem programação" (mistura sem programação vinculada).

0.1) PALETA DE DESTAQUE — cada cor tem UM significado, sempre o mesmo. Usar as variáveis de cor do tema (funcionar no tema claro e no escuro, com bom contraste).
- AMARELO = "olhe aqui": títulos de pop-up de confirmação, perguntas do pop-up ("Quantos baldes...?", "E os outros N baldes?"), números digitados/selecionados (grandes, 28px), faixa de data futura.
- AZUL = "toque aqui": botão da ação principal normal (Pesar, Usar, Enviar, Receber, Produzir); caixas de dica e de resultado de conta.
- VERMELHO = "cuidado": perda/irreversível (título, ícone, pergunta e número do pop-up de descarte; botão "Sim, descartar"), ícone de alerta (triângulo) dos pop-ups de confirmação, alertas importantes, erros.
- VERDE = "hoje / concluído": faixa da produção de hoje, recebido, tudo certo.
- CINZA = secundário: histórico, "Não, voltar", "Cancelar", grupo "Sem programação".
- Exceção: botão "Sim, devolver N baldes" em amarelo (muda o plano, não é perda).

1) PROGRAMAÇÃO (engenharia) — DATA DE PRODUÇÃO
- Topo: "Programar produção para:" [Hoje] [Amanhã] [Escolher data]. Padrão Hoje; ao reabrir a tela, volta para Hoje.
- Data fixa para todos os lançamentos até trocar; destaque com dia da semana, cor diferente quando não for hoje.
- Amanhã = dia seguinte do calendário; "Escolher data" cobre sábado e feriados.
- Lista da programação filtra/agrupa por data.
- Ao programar receita com mistura "Sem programação" na pesagem: aviso "Há X baldes desta massa sem programação na pesagem".
- Regra atual mantida: após a 1ª baixa, o dia da programação não muda.

2) TELA DE PESAGEM — ABAS
- Botões de pesagem avulsa sempre no topo.
- Abas: "A pesar (n)" | "Na pesagem (n)" | "Feito hoje (n)". Abre em "A pesar".
- A pesar: grupos Atrasados / Produção de hoje / Produção de amanhã / outras datas. Card: Programado / Pesado (ou Do estoque) / Falta pesar + Pesar.
- Na pesagem: ordem dos grupos: Devoluções para receber → por data de produção → Sem programação. Card: qtd de baldes, "Pesado em DD/MM (há N dias)", origem (pesada / do estoque / devolvida) e botão único Enviar. Mistura devolvida com problema: marca vermelha "Devolvida com problema" e botão Descartar à vista.
- Feito hoje: histórico do dia de TODAS as pesagens (programação e avulsas): hora, receita, qtd, quem pesou, situação (Na pesagem / Enviado HH:MM / Agendado p/ DD/MM / Recebido / Sem programação / Devolvido / Descartado).

3) FIM DA TRANSFERÊNCIA AUTOMÁTICA
- Hoje, ao pesar, a mistura vai sozinha para Produção Maceiras. Localizar e remover. Pesou = fica na Pesagem.

4) DATA DE PRODUÇÃO E ENVIO
- Mistura herda a data de produção da programação; pesagem avulsa: padrão hoje, pode escolher outra.
- Cada lote guarda data/hora da pesagem.
- Botão único Enviar: data = hoje → transferência Pesagem → Produção Maceiras na hora; data futura → envio agendado, só aparece no tablet/fila dos padeiros e para recebimento a partir de 00:00 da data de produção. Confirmar mostrando o que vai acontecer.
- Recebimento nas maceiras igual ao atual (login do local).
- Preferir solução sem rotina agendada (filtro por data de liberação).

5) CANCELAMENTO, REMARCAR E ANTECIPAR
- Programação cancelada com mistura pesada: baldes na pesagem → "Sem programação" (continuam no estoque da Pesagem); agendados e não recebidos → agendamento cancelado, voltam como "Sem programação"; já recebidos → fluxo de devolução (item 7).
- Mistura na pesagem ou agendada e não recebida pode ser remarcada ou antecipada para hoje (pesagem ou engenharia), com motivo obrigatório.

6) REAPROVEITAMENTO DE MISTURA SEM PROGRAMAÇÃO
- Card da programação com mistura "Sem programação" da mesma receita: aviso "Você já tem X baldes desta massa parados aqui. Use antes de pesar" + botão "Usar X".
- Pop-up "Usar massa já pesada?": título em amarelo; texto "Há X baldes de [receita] sem programação, pesados em DD/MM. Confira os baldes antes de confirmar."; pergunta "Quantos baldes estão bons para usar?" em amarelo, com − / + e número em amarelo 28px (padrão e máximo = mínimo entre disponível e falta pesar); resultado ao vivo em caixa azul com números maiores: "Programado 80 · Do estoque 40 · Falta pesar 40".
- Se usar menos que o máximo possível, pergunta em amarelo "E os outros N baldes?": "Estão bons, continuam sem programação" | "Estão com problema, quero descartar" (abre o pop-up de descarte já com a quantidade).
- Botões: "Cancelar" (cinza) e "Usar N baldes" (azul).
- Exige o clique da operadora da pesagem (ela confere os baldes fisicamente); NÃO é automático.
- NÃO baixa matéria-prima de novo: só vincula os baldes à nova programação ("Do estoque"), assumem a nova data e vão para "Na pesagem" prontos para Enviar. Custo continua o da pesagem original.
- Lotes mais antigos primeiro. O que não foi usado continua "Falta pesar".
- Mistura pesada com troca de ingrediente pode ser usada em qualquer programação da mesma receita, com aviso "pesada com troca de ingrediente".

7) DEVOLUÇÃO DAS MACEIRAS → PESAGEM
- Card do padeiro mostra Recebido / Produzido / Sobrando. Com sobra: botão "Devolver" (com contorno, separado de "Produzir").
- POP-UP GRANDE de confirmação:
  - Ícone de alerta (triângulo) em VERMELHO.
  - Título em AMARELO: "Devolver massa para a pesagem?"
  - Texto: "Esta massa de [receita] estava programada para [hoje, domingo 13/12]. Se você devolver, ela sai da sua lista e volta para a pesagem." (receita e data em destaque)
  - "Quantos baldes você está devolvendo?" em AMARELO, com − / + grandes e o número em AMARELO 28px (padrão e máximo = sobrando).
  - "Por que não foi produzido? (escolha um)": "Não houve tempo para produzir hoje" · "Máquina parada ou com defeito" · "Faltou pessoal na produção" · "Massa com problema (contaminada, caiu)" · "Outro motivo (escrever)". Motivo obrigatório; "Outro motivo" abre texto obrigatório. Sem motivo, mostrar aviso e não confirmar.
  - Botões: "Não, voltar" (cinza, lado seguro) e "Sim, devolver N baldes" (amarelo, repete a quantidade).
- Gera transferência Maceiras → Pesagem em trânsito, com login de quem devolveu e o motivo.
- Pesagem recebe no grupo "Devoluções para receber", confirmando a qtd. Diferença fica pendente como divergência + alerta para a engenharia.
- Recebida, volta ao estoque da Pesagem como "Sem programação", com origem "devolvido da maceira em DD/MM"; a programação original registra "X devolvidos". Se o motivo foi "Massa com problema", entra marcada "Devolvida com problema" e com botão Descartar.

8) DESCARTE DE MISTURA (só na pesagem)
- Disponível em mistura no local Pesagem (via "Mais ações", pelo pop-up de usar estoque ou direto em "Devolvida com problema").
- POP-UP: ícone de lixeira e título em VERMELHO "Descartar massa?"; texto "A massa descartada sai do estoque e conta como perda. Isso não pode ser desfeito. A engenharia será avisada."; "Quantos baldes você vai descartar?" em vermelho com − / + e número grande em vermelho; motivo obrigatório (um): "Contaminação" · "Caiu ou derramou" · "Sujeira ou corpo estranho" · "Passou do tempo de uso" · "Outro motivo (escrever)".
- Botões: "Não, voltar" (cinza) e "Sim, descartar N baldes" (vermelho).
- Registra perda de mistura com qtd, motivo, usuário e custo (custo da pesagem original); sem aprovação prévia, mas com AVISO para a engenharia.

9) ALERTAS
- Fim do dia: mistura em "Na pesagem" sem envio → alerta para pesagem e engenharia.
- Transferência liberada e não recebida → continua pendente + ALERTA IMPORTANTE para a engenharia.
- Fim do dia de produção: balde recebido nas maceiras que não foi produzido nem devolvido → ALERTA IMPORTANTE para a engenharia (prestação de contas).
- Todo descarte → aviso para a engenharia.
- Mistura parada há muitos dias: só informativo em relatório.

10) DIÁRIO DA PRODUÇÃO (estrutura para relatórios futuros)
- Tabela própria de eventos da produção, só inclusão (nunca editar/apagar), gravada pelo banco (RPC/trigger), não pela tela.
- Campos mínimos: data/hora, evento, usuário (e papel), programação, receita, lote/mistura, quantidade, valor de → para (ex.: data ou qtd alterada), local origem/destino, motivo (código + texto), custo quando houver (descarte).
- Eventos: programou, alterou qtd, alterou data, cancelou, pesou, usou do estoque, enviou, agendou, recebeu, iniciou batelada, produziu, devolveu, recebeu devolução, divergência, descartou, remarcou, antecipou, finalizou.
- Nesta versão: só a estrutura + uma linha do tempo simples no detalhe da programação. Relatórios (Mapa do dia, Linha do tempo, Mexidas na programação após início da pesagem, motivos de devolução, perdas/descartes) serão desenhados depois com o dono.

11) CONSISTÊNCIA
- Painel de Produção, visão do faturamento e lembrete de "produções de dias anteriores pendentes de finalização" usam a data de produção.

FORA DESTA VERSÃO: etiqueta impressa "PRODUÇÃO DD/MM"; botão "próximo dia útil" com calendário de feriados; telas dos relatórios do Diário da produção.
```

## Bloco 2 · Decisão 002 (só depois de a 001 estar publicada; esforço médio; só proposta)

```
REVISÃO VISUAL GERAL — SÓ PROPOSTA, NÃO ALTERAR NADA (13/12/2026)

Objetivo: o sistema é usado por operários (pesagem, padeiros, almoxarifado) com pouco hábito de leitura e de computador, em tablet e celular. Cada tela precisa deixar óbvio o que olhar e onde tocar.

Fazer: percorrer TODAS as telas e pop-ups em modo demonstração (tablet, celular e PC; tema claro e escuro) e me entregar uma lista priorizada de melhorias, cada uma com print de ANTES e um desenho/print simulado de DEPOIS. Não implementar nada sem meu OK.

Ordem de prioridade das telas: 1) Pesagem; 2) Maceiras/tablet do padeiro; 3) Recebimento e saídas do almoxarifado; 4) Requisição e transferências; 5) Programação (engenharia); 6) demais telas de escritório (compras, cadastros, relatórios).

Checklist por tela:
- Paleta de destaque (item 0.1 da decisão 001): cores com um só significado; títulos, perguntas e números digitados destacados; nada colorido sem motivo.
- Uma ação principal por tela/card, em azul, à direita (no celular, embaixo e com largura total); ações perigosas escondidas em "Mais ações" e com confirmação.
- Tamanhos: texto ≥14px (títulos de card 16px), números importantes grandes, botões ≥44px (telas da produção: ≥56px, regra 2.1 do CLAUDE.md).
- Textos curtos: no máximo 2 linhas de explicação; botão com verbo e o que acontece ("Enviar p/ segunda", "Sim, devolver 5 baldes").
- Ícone junto do texto nas ações e avisos.
- Estados: lista vazia (dizer o que fazer), carregando, erro (dizer o que aconteceu e o que fazer), sucesso (confirmação curta).
- Confirmação obrigatória em tudo que for irreversível ou mexa em estoque/programação.
- Responsividade: nada cortado, sem rolagem lateral, tabelas viram cards no celular.
- Contraste e legibilidade no tema escuro.

Entrega: arquivo docs/REVISAO_VISUAL.md com a lista priorizada (Alta/Média/Baixa) e os prints. Publicar o arquivo para o chat ler.
```
