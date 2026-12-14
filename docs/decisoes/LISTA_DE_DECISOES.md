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
| 001 | 13/12/2026 | Pesagem em abas, data de produção, envio agendado, reaproveitamento, devolução das masseiras, descarte, paleta de destaque e Diário da produção | 🔵 EM ANDAMENTO: proposta v2.42 discutida (4 pontos decididos); motivos da perda da massa aprovados; ajustes finais do chat registrados no arquivo (remarcar diminui a programação antiga; sobra na masseira sempre volta; horário de Brasília). 2ª revisão dos prints: ajustes de tela anotados (aba Transferências, status no card, base, leitura bater o olho); v2.43 publicada junto com a 003; 14/12: ajustes da 2ª revisão FEITOS na branch, prints enviados, aguardando o OK do dono ([resumo](2026-12-13_001_resumo-da-conversa-com-o-code.md)) | [2026-12-13_pesagem-maceiras.md](2026-12-13_pesagem-maceiras.md) |
| 002 | 13/12/2026 | Revisão visual geral de todas as telas (só proposta, sem alterar) | ⚪ AGUARDANDO: começar só depois de a 001 estar publicada | [2026-12-13_pesagem-maceiras.md](2026-12-13_pesagem-maceiras.md) (Bloco 2) |
| 003 | 13/12/2026 | Publicar as decisões da homologação de 09/12 (pedido, nota fiscal, inventário com OK do comprador, R$ escondido, diretoria só consulta, pesagem acima do programado, requisição só de embalagem, grafia Masseira) como v2.42 · EXECUTAR ANTES DE TERMINAR A 001 | 🔵 EM ANDAMENTO (13/12): juntada na branch de trabalho e testada (53 regras do banco + telas); prints APROVADOS pelo dono com 1 correção (pop-up Acima do programado) FEITA em 14/12, prints enviados, aguardando o OK do dono | [2026-12-13_homologacao-09-12.md](2026-12-13_homologacao-09-12.md) |

## A decidir no chat (ainda não são decisões)
- Bug na visualização das masseiras: o dono vai mandar print ao chat. Vira a decisão 003 quando a correção for combinada.

## Melhorias futuras
Ideias que o dono deixou para depois: [MELHORIAS_FUTURAS.md](MELHORIAS_FUTURAS.md) (não executar sem decisão nova).
