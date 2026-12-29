# Decisão 008 · Consumo médio contado a partir da entrada de cada produto (29/12/2026)

Situação: 🟢 IMPLEMENTADO (v2.50.0, 29/12/2026). Muda o banco (função `estatisticas_estoque`) e o site (`js/calc.js` e telas).

## Texto completo da decisão (como veio do chat, aprovada pelo dono em 29/12/2026, 11h03)

DECISÃO DO CHAT: CONSUMO MÉDIO, COBERTURA E MÍNIMO CALCULADO CONTADOS A PARTIR DA ENTRADA DE CADA PRODUTO (29/12/2026).
APROVADA PELO DONO. Registre em docs/decisoes/ e na lista de decisões. Mostre a proposta técnica e o "antes × depois"
das embalagens ao dono antes de aplicar o banco de produção.

### O problema (exemplo dado ao dono)
Hoje a média divide o consumo pelos dias desde o 1º lançamento do SISTEMA (até 90 dias), igual para todos os produtos.
Embalagem que entrou em 17/12 e consumiu 1.000 un/dia por 11 dias: o sistema divide 11.000 por ~33 dias = 333/dia
(o real é 1.000/dia); cobertura de 30.000 un sai 90 dias (o real é 30). Pior: `dias_historico` também é do sistema,
então com `usar_minimo = calculado` o mínimo da planilha já pode ter sido trocado por um calculado com esse consumo
baixo, e a embalagem aparece "OK" quando devia estar em "Comprar" (e a sugestão de compra sai menor).

### O que fazer
1. Início de cada produto = dia (horário de Brasília) do 1º movimento do PRODUTO, de qualquer tipo (saldo inicial,
   inventário, entrada, transferência...). A janela de cada produto = do maior entre (esse início, hoje − janela)
   até ontem. Produto sem nenhum movimento: 0 dias de histórico, consumo 0, sem mínimo calculado.
2. `estatisticas_estoque`: série diária, média, desvio e `dias_historico` POR PRODUTO, com essa janela. Dias sem
   saída dentro da janela do produto continuam contando como zero. Nada mais muda (tipos de consumo, correções,
   prazo de entrega, a receber). Transferência continua NÃO sendo consumo (confirmado pelo dono: só muda de lugar).
3. Mínimo calculado só com 30 dias de histórico DO PRODUTO (`dias_minimos_calculo`). Até lá vale o mínimo definido
   (planilha), como `usar_minimo = calculado` já faz quando o calculado não existe.
4. `calcularEstatisticas` (modo demonstração, `js/calc.js`) com a mesma regra. Aproveitar e incluir o tipo `consumo`
   (consumo da requisição) nas saídas do modo demonstração: hoje só o banco conta esse tipo.
5. Telas: enquanto o produto tiver menos de 30 dias, mostrar "histórico curto · N dias" (pequeno, cinza) junto do
   consumo e da cobertura na Posição de estoque e no detalhe do produto; o mínimo calculado continua "aguardando"
   com a dica "faltam X dias". Mesma informação no Excel/PDF (coluna "Dias de histórico", que já existe).
6. Quando a tela Estoque por local ganhar consumo e cobertura (pendência ainda sem OK), usar este mesmo cálculo.

### Conferência antes de publicar (mostrar ao dono)
- Tabela "antes × depois" de TODAS as embalagens e matérias-primas que mudam: consumo/dia, cobertura, dias de
  histórico, mínimo usado (definido ou calculado) e situação. Destacar as que saem de "OK" para "Comprar"/"Crítico"
  e as que tinham o mínimo da planilha trocado pelo calculado.
- Testes (PGlite e demonstração): produto que entrou há 11 dias; produto antigo (90 dias, resultado igual ao de
  hoje); produto sem movimento; correção de saída; produto com exatamente 30 dias.
- Prints: Posição de estoque filtrada em Embalagem e o detalhe de uma embalagem, no PC e no celular.
