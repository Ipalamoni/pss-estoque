# Lista de decisões do chat (Projeto Artas)

Painel das decisões tomadas no chat do Claude (claude.ai) com o dono. Cada decisão tem um arquivo próprio nesta pasta,
com o texto completo. O Code executa a partir daqui; o chat lê daqui o que já foi feito.

## Como usar
- **Chat**: quando o dono disser "vamos fazer", grava a decisão completa num arquivo `AAAA-MM-DD_assunto.md` e põe uma
  linha nesta lista com a situação 🟡 PENDENTE.
- **Code**: quando o dono pedir "execute as decisões pendentes", ler esta lista, pegar só as 🟡 PENDENTE (na ordem do
  número), ler o arquivo de cada uma e mostrar a proposta técnica antes de alterar (como sempre).
  - Ao começar: mudar para 🔵 EM ANDAMENTO.
  - Ao publicar: mudar para 🟢 IMPLEMENTADO (versão X), registrar no CHANGELOG e no ANDAMENTO.
  - Se o dono mudar algo durante a execução: anotar no arquivo da decisão (seção "Ajustes durante a execução").
- Ninguém apaga linha desta lista: decisão desistida vira ⚫ CANCELADO, com o motivo.

## Situações
🟡 PENDENTE · 🔵 EM ANDAMENTO · 🟢 IMPLEMENTADO (versão X) · ⚪ AGUARDANDO (depende de outra) · ⚫ CANCELADO

## Decisões

| Nº | Data | Assunto | Situação | Arquivo |
|---|---|---|---|---|
| 001 | 13/12/2026 | Pesagem em abas, data de produção, envio agendado, reaproveitamento, devolução das masseiras, descarte, paleta de destaque e Diário da produção | 🟢 IMPLEMENTADO (v2.43.0, 14/12/2026): 3 revisões dos prints aplicadas; banco de produção e site publicados | [2026-12-13_pesagem-maceiras.md](2026-12-13_pesagem-maceiras.md) |
| 002 | 13/12/2026 | Revisão visual geral de todas as telas (só proposta, sem alterar) | ⚪ AGUARDANDO: pode começar (a 001 foi publicada em 14/12); só proposta | [2026-12-13_pesagem-maceiras.md](2026-12-13_pesagem-maceiras.md) (Bloco 2) |
| 003 | 13/12/2026 | Publicar as decisões da homologação de 09/12 (pedido, nota fiscal, inventário com OK do comprador, R$ escondido, diretoria só consulta, pesagem acima do programado, requisição só de embalagem, grafia Masseira) como v2.42 · EXECUTAR ANTES DE TERMINAR A 001 | 🟢 IMPLEMENTADO (v2.42.0, publicada junto com a v2.43 em 14/12/2026; pop-up Acima do programado com motivos em botões) | [2026-12-13_homologacao-09-12.md](2026-12-13_homologacao-09-12.md) |
| 004 | 15/12/2026 | Abas em formato de pasta em todo o sistema (ícone + nome; aba ativa verde-escura com traço laranja no tema claro; opção B no tema escuro; prints antes de publicar) | 🟢 IMPLEMENTADO (v2.44.0, 15/12/2026) | [2026-12-15_abas-em-formato-de-pasta.md](2026-12-15_abas-em-formato-de-pasta.md) |
| 005 | 16/12/2026 | Ajustes da Pesagem (Apontar perda, avisos que dizem o que fazer, mudar o dia só engenharia), base pesada nunca volta a matéria-prima, fila compartilhada por LINHA (sai o Dividir), Produção Masseiras em blocos por linha, paradas de masseira (manutenção e sem carrinho/forma) e massa de outra linha | 🟢 IMPLEMENTADO (v2.49.0, publicada em 23/12/2026 com o OK do dono; banco CONFERÊNCIA 16/16 OK) | [2026-12-16_ajustes-pesagem-masseiras.md](2026-12-16_ajustes-pesagem-masseiras.md) |
| 006 | 21/12/2026 | Novas cores das masseiras: VERMELHO = o padeiro precisa agir agora (batendo há muito tempo · inativa há muito tempo), AMARELO = parada; tempo máximo de inatividade no cadastro da masseira; contagem só com base na fila; cinzas com o que falta (programação, pesagem, base chegando). Entra na v2.49, antes do ensaio | 🟢 IMPLEMENTADO (v2.49.0, publicada em 23/12/2026 com o OK do dono; banco CONFERÊNCIA 16/16 OK) | [2026-12-21_novas-cores-das-masseiras.md](2026-12-21_novas-cores-das-masseiras.md) |
| 007 | 25/12/2026 | Lembrar o último filtro de cada usuário (Estoque por local, Posição, Kardex, Produtos, Painel do comprador, Pedidos de compra, Relatórios e Central de Custos por aba, Painel de Estoque e Compras) + botão "Limpar filtros" igual em todas as telas | 🟢 IMPLEMENTADO (v2.49.1, 25/12/2026; só site) | [2026-12-25_lembrar-filtros-e-limpar.md](2026-12-25_lembrar-filtros-e-limpar.md) |
| 008 | 29/12/2026 | Consumo médio, cobertura e mínimo calculado contados a partir da entrada de cada produto (não do 1º lançamento do sistema); "histórico curto" até 30 dias; antes × depois das embalagens antes de publicar | 🟢 IMPLEMENTADO (v2.50.0, 29/12/2026; banco CONFERÊNCIA 4/4 OK) | [2026-12-29_consumo-medio-por-produto.md](2026-12-29_consumo-medio-por-produto.md) |

## A decidir no chat (ainda não são decisões)
- Bug na visualização das masseiras: o dono vai mandar print ao chat. Vira a próxima decisão quando a correção for combinada
  (a 005 refaz a tela Produção Masseiras; conferir se o bug continua depois dela).

## Melhorias futuras
Ideias que o dono deixou para depois: [MELHORIAS_FUTURAS.md](MELHORIAS_FUTURAS.md) (não executar sem decisão nova).
