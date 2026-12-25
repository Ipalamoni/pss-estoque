# Decisão 007 · Lembrar o último filtro de cada usuário + botão "Limpar filtros" (25/12/2026)

Situação: 🟢 IMPLEMENTADO (v2.49.1, 25/12/2026). Só site, o banco não muda.

## Texto completo da decisão (como veio do chat, aprovada pelo dono)

DECISÃO DO CHAT: LEMBRAR O ÚLTIMO FILTRO DE CADA USUÁRIO + BOTÃO "LIMPAR FILTROS" (25/12/2026). APROVADA PELO DONO.
Substitui qualquer versão anterior desta decisão. Só site, o banco NÃO muda.
Registre em docs/decisoes/ e na lista de decisões. Pode executar direto, sem mostrar proposta antes.

A) TELAS QUE LEMBRAM O ÚLTIMO FILTRO
Estoque por local, Posição de estoque, Kardex, Produtos, Painel do comprador, Pedidos de compra, Relatórios (cada
relatório guarda o seu), Painel de Estoque e Compras e Central de Custos (cada aba guarda o seu).
NÃO lembrar no Inventário nem na Contagem inicial: filtro esquecido esconderia item na contagem.

B) COMO GUARDAR
1. Criar um hook único em js/ui.js (ex.: useFiltroSalvo), usando js/preferencias.js (tabela preferencias_usuario).
   Uma preferência por tela, relatório ou aba, com todos os filtros juntos (ex.: chave "filtro.estoque-local").
   Gravar cerca de 1 segundo depois da última mudança, e só se mudou.
2. SALVAR NO USUÁRIO (vale depois de desligar e em outro aparelho): unidade, local, tipo, categoria, grupo,
   classificação, situação, usuários (Kardex), caixinhas, período pronto (ex.: "este mês") e a aba/visão aberta.
3. GUARDAR SÓ ENQUANTO O SISTEMA ESTÁ ABERTO (memória; some ao sair do login ou recarregar): texto da busca,
   produto ou fornecedor escolhido e datas digitadas.
4. Lista vazia ("Todos") é uma escolha válida e também deve ser lembrada.
5. Quem chega por cartão, aviso ou atalho com filtro próprio (estadoRota) vê o filtro do atalho só naquela visita.
   Isso não troca o filtro salvo.
6. Valor salvo que não existe mais, ou que o usuário não pode ver, é ignorado sem erro.
7. As preferências chegam do banco depois da tela abrir: aplicar quando chegarem, mas nunca por cima do que a pessoa
   já mexeu. Trocar de usuário no mesmo aparelho não herda filtro do outro. Em "ver como outro perfil", não gravar.
8. Sem conexão na hora de gravar: usa o que está no aparelho, sem mostrar erro.

C) BOTÃO "LIMPAR FILTROS" EM TODAS AS TELAS COM FILTRO (inclusive as que não lembram)
9. Fazer no componente comum (Filtros), igual em todas as telas. Aparece só quando há algo filtrado.
   No celular, fica fora da gaveta de filtros. Área de toque de pelo menos 44 px.
10. Um toque tira tudo: escolhas voltam para "Todos", busca, produto e fornecedor ficam vazios, e caixinhas e datas
    voltam ao padrão da tela.
11. O estado limpo também é lembrado: limpou, saiu do sistema e voltou = tela limpa, não o filtro antigo nem o filtro
    inicial da tela. O filtro inicial (ex.: matéria-prima + embalagem) vale só para quem nunca mexeu nos filtros.
12. Padronizar os botões que já existem ("Limpar filtros" do financeiro, "Limpar fornecedor", "Limpar produto").

D) TESTAR em 390, 800 e 1280 px, nos dois temas
- Filtrar só Embalagem, sair da tela e voltar; recarregar; sair e entrar de novo: continua Embalagem.
- Limpar filtros, sair do sistema e entrar de novo: continua limpa.
- Dois relatórios com filtros diferentes: cada um mantém o seu.
- Outro usuário no mesmo aparelho: vê o filtro dele.
- Entrar por "Itens zerados ou críticos" no Início e depois abrir pelo menu: volta o filtro salvo.
- Excel e PDF saem com o mesmo filtro da tela.

E) ENTREGA
Com tudo testado, publique o site (subir a versão), atualize CHANGELOG e ANDAMENTO e me avise com
"PRONTO PARA O CHAT CONFERIR" e a versão que ficou no ar.


## Como foi feito (v2.49.1)
- `useFiltroSalvo` (js/ui.js) + `preferencias.js`: uma preferência por tela, relatório ou aba (`filtro.estoque-local`,
  `filtro.posicao-estoque`, `filtro.kardex`, `filtro.produtos`, `filtro.painel-comprador`, `filtro.pedidos`,
  `filtro.relatorios` (aba aberta) + `filtro.relatorio.<pedidos|compras-produto|recebimentos|producoes|consumo|ajustes>`,
  `filtro.painel`, `filtro.custos` (aba aberta) + `filtro.custos.<produtos|fichas|acabado|valorizado|perdas>`).
- Grava 1 s depois da última mudança, só se mudou; nunca em "ver como outro perfil" nem durante visita por atalho.
- Busca, produto, fornecedor e datas digitadas ficam só na memória (somem ao sair ou recarregar). O período pronto
  (Este mês, 30 dias...) fica no usuário.
- "Limpar filtros" dentro do componente `Filtros` em todas as telas com filtro (o Inventário e as demais
  telas só limpam, não lembram; a Contagem inicial tem só a busca, que já tem o X para apagar). No celular fica fora da gaveta, ao lado do botão Filtros. "Limpar produto" e
  "Limpar fornecedor" com o mesmo visual; o "Limpar filtros" próprio do Financeiro passou para o padrão.

## Ajustes durante a execução
- (nenhum)
