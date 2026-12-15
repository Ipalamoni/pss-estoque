# Decisão 004 · Abas em formato de pasta em todo o sistema (15/12/2026)

Situação: ver `LISTA_DE_DECISOES.md`. Aprovada pelo dono no chat em 15/12/2026, depois de ver os desenhos
(tema claro e as duas opções do tema escuro; ele escolheu a **opção B** para o escuro).

## Contexto
- Hoje as abas (`Abas` em `js/ui.js` + `.abas`/`.aba` em `css/app.css`) são só texto, com um traço verde embaixo
  da aba ativa. Quem tem pouco hábito de computador (pesagem, padeiros) não percebe que são botões nem que
  existem outras telas.
- O dono mostrou um modelo de outro sistema: cada aba é uma "caixinha" (orelha de pasta) com ícone + nome, numa
  faixa atrás das abas; a aba aberta fica cheia de cor, com um traço embaixo. Pediu o mesmo estilo no Artas.
- A peça é única: mudando o componente `Abas`, mudam as 16 telas que usam abas (Pesagem, Programação, Finalizar
  bateladas, Transferências, Requisições, Saídas, Inventário, Estoque por local, Custos, Faturamento, Previsão,
  Relatórios, Frota, Cadastros da produção, Configurações, Usuários). Todas devem ficar iguais.

## O que fazer
1. **Formato de pasta**: as abas ficam numa faixa um pouco mais escura que o fundo da tela. Cada aba é uma caixa
   (fundo `--cartao`, borda `--borda`, cantos de cima arredondados, sem borda embaixo). A aba ativa "encaixa" no
   conteúdo logo abaixo, como a orelha de uma pasta. Sem faixa colorida forte atrás das abas (o topo do Artas já
   tem a linha verde e laranja).
2. **Ícone + nome em toda aba**: `Abas` passa a aceitar `icone` por aba (ícones de `js/icones.js`; criar os que
   faltarem, no mesmo traço dos atuais). Toda aba do sistema recebe um ícone que lembre o que tem nela.
3. **Aba ativa, tema claro**: fundo verde-escuro (`--cor-escura`), texto e ícone brancos, texto em negrito,
   traço laranja (`--destaque`) de 4 px embaixo.
4. **Aba ativa, tema escuro (opção B, escolhida pelo dono)**: fundo verde bem escuro (`--cor-clara` do tema
   escuro), contorno, texto e ícone verdes (`--cor` do tema escuro), traço laranja (`--destaque`) de 4 px embaixo.
   Abas fechadas no escuro: fundo `--cartao`, letra clara, ícone cinza.
5. **Números (selos) nas abas**: continuam com a cor do significado (amarelo = olhe, azul, cinza, vermelho). Na
   aba ativa ganham um contorno de 2 px (branco no claro; cor do fundo no escuro) para não sumirem.
6. **Tamanho**: altura mínima de 44 px no computador; 56 px nas telas da produção (tablets: Pesagem, Produção
   Masseiras e demais telas de quiosque), conforme a regra 2.1 do CLAUDE.md.
7. **Celular**: a Pesagem mantém a grade de 3 abas por linha (aprovada na 3ª revisão dos prints), agora no mesmo
   visual de caixa: ícone + número em cima, nome embaixo; aba ativa como nos itens 3 e 4. Nas outras telas, o Code
   propõe nos prints: grade igual à da Pesagem quando couber em até 2 linhas; senão, rolagem de lado com a seta ›
   que já existe.
8. **Acessibilidade**: contraste ≥ 4,5:1 em texto e selos nos dois temas; foco visível; `role="tab"` e
   `aria-selected` mantidos; tudo usável pelo teclado.

## Antes de publicar
- Prints nas três larguras (390, 800 e 1280 px) e nos dois temas de, pelo menos: Pesagem, uma tela com muitas abas
  (Custos ou Relatórios) e Frota. O dono confere com o chat e só depois publica.
- Ao publicar: subir a versão, CHANGELOG, ANDAMENTO e esta decisão como 🟢 IMPLEMENTADO (versão).
- A revisão visual geral (decisão 002) passa a considerar as abas resolvidas por esta decisão.

## Ajustes durante a execução

### 1ª revisão dos prints (15/12/2026, aprovada pelo dono no chat)
Prints conferidos (Pesagem, Central de Custos, Relatórios, Apontar despesas, Transferências; 3 larguras × 2 temas):
visual aprovado, fiel à decisão; opção B no escuro ficou boa. Aplicar antes de publicar:
1. **Selo com zero fica CINZA** em todas as abas (ex.: Pesagem "Transferências 0" hoje aparece azul e parece ter
   algo a fazer). Zero = nada a fazer = cinza.
2. **Contagem sempre em SELO, nunca entre parênteses**: trocar "A receber (0)", "Separadas (0)", "Para apontar (2)"
   etc. pelo mesmo selo da Pesagem em TODAS as telas. Cor: **amarelo** quando há algo para a pessoa fazer naquela
   aba (ex.: A receber, Para apontar, A pesar); **cinza** quando é zero ou só informação (ex.: Enviadas, Já
   apontadas). Mantém as cores já combinadas na Pesagem quando o número é maior que zero.
3. **Nunca cortar aba** (o objetivo da decisão é a pessoa ver que existem outras telas):
   - **Computador e tablet**: se as abas não couberem numa linha, descem para a SEGUNDA linha (nada de cortar nem
     de esconder atrás da seta ›). Nos prints, Custos a 800 px escondia "Avulsas e perdas" e Relatórios a 1280 px
     (com o menu lateral aberto) cortava "Consumo".
   - **Celular**: grade de **2 por linha** em toda tela com **até 6 abas** (Custos, Relatórios, Faturamento,
     Cadastros da produção etc.; número ímpar: a última ocupa a linha inteira, como já está na Frota). A Pesagem
     continua com a grade de 3 por linha. Só tela com **mais de 6 abas** (hoje, a Programação, com 8) continua
     rolando para o lado com a seta ›.
4. **Fora das abas, aproveitar a mesma rodada**: na Frota › Apontar despesas, no celular, "Apontar despesas"
   aparece duas vezes no topo (no caminho e no título). Mostrar só uma vez (regra "sem informação repetida").

Depois: novos prints das mesmas telas (3 larguras × 2 temas) e, se possível, da Programação no celular; o dono
confere com o chat antes de publicar.

**Execução da 1ª revisão (15/12/2026, Claude Code; ainda não publicado, prints enviados ao dono):** os 4 ajustes
aplicados. Contagem pelo próprio componente `Abas` (`conta` + `cor`; zero = cinza). Amarelo: A receber, Separadas
(falta enviar — interpretação a confirmar), A atender, Para apontar, Não parametrizados, Aguardando seu OK; cinza:
Enviadas, Pedidas em aberto, Feito hoje, Atrasados. A seta › só fica para tela com mais de 6 abas no celular; hoje
nenhuma passa de 6 (a Programação tem 4 abas por vista). O item 4 foi aplicado em todas as telas: no celular o caminho
não repete o nome da tela (é o título logo abaixo).

**Aprovado e publicado (15/12/2026):** o dono aprovou os prints da 1ª revisão (inclusive "Separadas" em amarelo).
Publicado na v2.44.0 (só o site; sem mudança no banco).
