# Decisão 006 · NOVAS CORES DAS MASSEIRAS (21/12/2026)

Origem: DECISÃO DO CHAT, trazida pelo dono em 21/12/2026. Entra na **v2.49**, ANTES do ensaio.
Os 3 ajustes de 20/12 da decisão 005 foram APROVADOS. Esta decisão muda os itens 13, 17 e 18 da decisão 005; onde
conflitar, vale este texto.

**Regra: VERMELHO = o padeiro precisa agir agora. AMARELO = máquina parada, não depende dele.**

## Texto da decisão (como veio do chat)

### A) O QUE MUDA
1. Batendo: verde. Passou do tempo + tolerância da receita: quadrado VERMELHO, "Batendo há muito tempo · 1h12 · Finalize".
   Entre o tempo e a tolerância: continua verde com "Pronta para finalizar?", e o selo do pop-up também fica verde (sem âmbar).
   O selo "Atrasada" continua vermelho. No pop-up, a faixa do estado acompanha a cor do quadrado.
2. Livre com base na fila: azul até o limite; depois VERMELHO, "Inativa há muito tempo · 2h40 · Inicie".
   Sai o amarelo "tem base esperando" e a regra de 1,5 x T.
3. Cadastro da masseira: campo novo "Tempo máximo de inatividade (min)", padrão 10, validado no banco.
4. Contagem da inatividade: só corre com base na fila. Começa no mais tarde entre: fim da última batelada, fim da
   última parada, início do turno e o momento em que a fila deixou de estar vazia. Base que acabou de chegar não nasce vermelha.
5. Se houver menos bases na fila do que masseiras livres na linha, só ficam vermelhas tantas quantas as bases
   (as livres há mais tempo).
6. Paradas (manutenção e sem carrinho ou forma): quadrado, ícone e faixa do pop-up em AMARELO. Não contam inatividade.
   O botão "Sim, parar" continua vermelho (confirmar ação séria).
7. Cinza: nada programado = "Aguardando programação"; programado e a pesagem ainda não enviou = "Aguardando pesagem";
   base já enviada = "Base chegando · receba".
8. Etiqueta "Emprestada": trocar o amarelo por contorno neutro, para não confundir com parada.
9. Atualizar legenda, textos de "Tempos e semáforo" e Painel de Produção com a mesma regra.
10. Conferir o início do turno no cadastro real (os padeiros começam à 00:00) e me dizer o valor. Não mudar sem meu OK.

### B) TOKEN E BACKUP
11. Me passe o passo a passo, clique a clique, do token novo do Supabase. Não vou colar o token na conversa.
12. Faça o backup completo e confirme que o arquivo abre e tem todas as tabelas.
13. NÃO faça o ensaio, não aplique o banco e não publique sem meu OK.

### C) ENTREGA (não precisa de prints nem zip: o chat abre o ramo em modo demonstração e confere direto)
14. Refaça os testes e envie tudo (push) para o ramo claude/pensive-edison-fo9lp8, com a demonstração funcionando.
15. Deixe na demonstração um jeito de ver cada estado: batendo no tempo, batendo há muito tempo, livre, inativa há muito
    tempo, parada manutenção, parada sem carrinho, aguardando programação, aguardando pesagem e base chegando.
    Escreva no ANDAMENTO.md como chegar em cada um, o que mudou e o resultado dos testes.
16. Não coloque no repositório senhas, tokens, o backup nem dados reais da empresa.
17. Quando terminar, me avise com "PRONTO PARA O CHAT CONFERIR" e me diga o início do turno do cadastro real.

## Execução (Code, 21/12/2026) · no ramo `claude/pensive-edison-fo9lp8`, nada publicado, banco real intocado

### Como ficou (regra única em `js/producao-util.js` › `semaforo()` e `semaforos()`)
| Cor | Estado | Texto no quadrado |
|---|---|---|
| verde | batendo, até o tempo da receita | "Batendo · 12 min" + massa + padeiro |
| verde | batendo, entre o tempo e o tempo + tolerância | o mesmo + "Pronta para finalizar?" (selo do pop-up verde "Pronta para finalizar?") |
| vermelho | batendo além do tempo + tolerância | "Batendo há muito tempo" + massa + "1h15 · Finalize" (selo do pop-up "Atrasada", vermelho) |
| azul | livre, com base na fila, até o tempo máximo de inatividade | "Livre · pode iniciar · livre há 3 min" |
| vermelho | livre, com base na fila, além do tempo máximo | "Inativa há muito tempo · 1h05 · Inicie" |
| amarelo | parada (manutenção / sem carrinho ou forma) | "Parada · manutenção · há 26 min" (faixa, quadro do pop-up e histórico em amarelo) |
| cinza | nada programado | "Aguardando programação" |
| cinza | programado, pesagem ainda não enviou | "Aguardando pesagem" |
| cinza | base enviada, não recebida | "Base chegando · receba" |
| cinza | tudo batido | "Programação concluída" (mantido: não é "nada programado") |

- Contagem da inatividade (item 4): o banco agora diz QUANDO cada base chegou na masseira (`fluxo_producao.recebimentos`).
  A tela pega a base MAIS ANTIGA que ainda está na fila (as bases saem na ordem de chegada): desde ela a fila não ficou
  vazia. Começa no mais tarde entre isso, o fim da última batelada (desta masseira, hoje), o fim da última parada e o
  início do turno. Nunca conta a mais (na dúvida, conta a menos).
- Limite pelas bases (item 5): `semaforos()` junta as masseiras livres da mesma fila (a linha; na massa de outra linha,
  a linha da massa) e só deixa vermelhas as N livres há mais tempo, N = bases na fila.
- Banco v2.49 (mesmo arquivo `banco/atualizar-banco-v2.49.sql`, item 8 do cabeçalho; idêntico no fim do
  `js/demo/banco-demo.sql`): `maceiras.inatividade_max_min` (inteiro, padrão 10, regra da tabela 1 a 240);
  `salvar_maceira` valida (número inteiro de 1 a 240; vazio = mantém); `fluxo_producao` devolve `recebimentos`;
  parâmetro `producao_inicio_turno` = 00:00 (decisão do dono de 22/12, ver "Ajustes durante a execução"); 3 linhas
  novas na CONFERÊNCIA.
- Telas: Produção Masseiras (quadrados, pop-up, legenda), Painel de Produção (tabela, cartão "Atrasos e paradas",
  alertas: inativa em vermelho, paradas em amarelo; "Tempo das bateladas" chama de "Na tolerância" a batelada já
  terminada entre o tempo e a tolerância), Cadastros › Masseiras (campo novo + cartão) e Tempos e semáforo (regra
  nova, uma cor por linha). O Quadro das masseiras do PCP não mostra estado de masseira: não mudou.
- Saiu da tela "Tempos e semáforo" o campo "Tolerância para começar (min)" (`producao_tolerancia_min`): desde a v2.49
  ele não era usado em nenhuma conta (o parâmetro continua no banco, sem efeito).

### Item 10 · início do turno no cadastro REAL (consultado em 21/12, só leitura)
O banco real **não tem** o parâmetro "Início do turno das masseiras" (`producao_inicio_turno`): ele só existe na
demonstração. Sem ele, a tela usa **04:00**. Efeito com a regra nova: entre 00:00 e 04:00 nenhuma masseira fica
vermelha por inatividade (a contagem nunca começa antes do turno). A v2.49 cria o parâmetro com 04:00 (o mesmo valor
de hoje, para o campo aparecer em Cadastros › Tempos e semáforo). **Mudar para 00:00 só com o OK do dono** (é 1 clique
depois de publicada, ou entra na própria v2.49 se ele pedir).

### Como ver cada estado na demonstração (item 15)
1. Abrir o ramo em modo demonstração (na cópia local, `MODO: 'demo'` no `config.js`; servir a pasta e abrir o
   `index.html`). Se esse navegador já abriu a demonstração antes: **"reiniciar dados"** no topo (o banco do navegador
   precisa ser montado de novo com a v2.49 de 21/12).
2. Entrar como **Maceiras** (padeiro, tablet) ou **Ithalo** (admin) e abrir **Produção Masseiras**.
3. No fim da tela, faixa tracejada "Demonstração": botão **Montar os 9 estados** (só existe no modo demonstração; o
   arquivo `js/demo/estados-masseiras.js` nunca é carregado no site oficial). Em poucos segundos:
   - Pão de forma 1: batendo no tempo (12 min) · Pão de forma 2: batendo há muito tempo (1h15 · Finalize)
   - Hot e bisnaguinha 1: inativa há muito tempo (Inicie) · Hot e bisnaguinha 2: livre (azul)
   - Hambúrguer 1: parada manutenção · Hambúrguer 2: parada sem carrinho ou forma
   - Hambúrguer 3: base chegando · receba · Hot dog 1: aguardando pesagem · Pão de leite 1: aguardando programação
   (as 3 últimas masseiras são criadas pelo botão; na demonstração o turno passa a começar 00:00).
4. Outros casos: "Pronta para finalizar?" aparece sozinho na Pão de forma 1 entre 31 e 40 min de batelada (receita de
   30 min + 10 de tolerância); receber a base da Hambúrguer 3 (etiqueta azul no topo › Receber) mostra a regra "base
   que acabou de chegar não nasce vermelha" (azul, livre há 0 min; vermelha só depois de 10 min); a linha Hot e
   bisnaguinha tem 1 base e 2 livres: só a livre há mais tempo fica vermelha.
5. Painel de Produção (admin/engenharia) mostra os mesmos estados; Cadastros › Masseiras e operadores › Masseiras
   (campo "Tempo máximo de inatividade") e › Tempos e semáforo (regra das cores).

### Testes (21/12)
- Banco (configurado como o Supabase, com o ataque de teste): **101 OK, 0 falha** (18 novos: sem login, conta sem perfil,
  padeiro e pesagem não salvam masseira; 500, 0, texto e 2,5 recusados; 15 aceito; sem o campo mantém; nova nasce com
  10; ninguém altera a tabela direto; a regra da tabela recusa 999; fluxo traz `recebimentos`; sem login não lê o fluxo).
- v2.49 aplicada 2 vezes num banco no formato do real: CONFERÊNCIA 16 × OK, 2ª vez 0 atenções (idempotente).
- Telas (navegador, demonstração, botão "Montar os 9 estados"): **30 conferências OK, 0 erro** — os 9 estados com a cor
  e o texto certos; faixas e selos dos pop-ups; 35 min = verde "Pronta para finalizar?" (selo e faixa verdes); 41 min =
  vermelho; base recebida agora = azul 0 min, 11 min depois = vermelho; 1 base e 2 livres = 1 vermelha; 2 bases = 2
  vermelhas; parada amarela mesmo com base na fila; Painel de Produção; cadastro (10 padrão, 500 recusado, 15 salvo).
  Imagens conferidas: tablet em pé e deitado, celular, claro e escuro.
- `node --check` em todos os arquivos; ESLint sem erros.

### Ajustes durante a execução
- **22/12/2026 · início do turno = MEIA-NOITE (00:00)** (dono: "é meia-noite, tá? Não vamos ficar esse período ocioso").
  A v2.49 grava 00:00 na 1ª aplicação (reaplicar não mexe; a CONFERÊNCIA confere 00:00) e a tela, se o parâmetro faltar,
  usa 00:00. Efeito: a partir de 00:00 a masseira livre com base na fila fica vermelha depois do tempo máximo de
  inatividade. Testes refeitos: banco 101 OK, CONFERÊNCIA 16 × OK (2ª aplicação 0 atenções), telas 30 OK.
- **23/12/2026 · ajustes do chat antes de publicar** (conferido no commit `0289c9e`): 1) restos da junção no `css/app.css`
  (abertura do comentário "VERSÃO 2.49 — decisão 005", `=======` solto, `/* =====` aberto no fim); 2) "Emprestada" →
  "De outra linha · [massa]" no quadrado, "De outra linha · [linha]" na fila, "de outra linha" no pop-up, "Hoje nesta
  masseira", Painel e Histórico; 3) parada amarela no Painel (cartão "Atrasos e paradas" amarelo só com paradas) e no
  Histórico (etiqueta e cartão; "de outra linha" neutra); 4) masseira parada com batelada aberta não gera alerta nem
  conta como atraso no Painel; 5) `semaforos()`: cada base vale para uma masseira só entre as que podem batê-la
  (própria linha + massa de outra linha), livres há mais tempo primeiro. Acrescentado (achado no teste): sem base da
  própria linha, a inatividade de quem faz massa de outra linha começa no início dessa massa (não nasce vermelha).
  Testes: regra 13 OK; telas novas 34 OK; telas anteriores 30 OK; banco 101 OK. Banco v2.49 não mudou.
- **23/12/2026 · PUBLICADA**: dono deu o OK ("Pode publicar agora"); banco v2.49 aplicado numa transação única
  (CONFERÊNCIA 16/16 OK) e site 2.49.0 publicado em seguida. Status: 🟢 IMPLEMENTADO (v2.49.0).
