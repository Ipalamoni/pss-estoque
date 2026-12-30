# CHANGELOG · Artas Indústria (Projeto Artas)

Do mais recente para o mais antigo. Reconstruído só a partir do que existe: histórico do git (começa em 24/11/2026,
versão 2.23.0), `ANDAMENTO.md`, `CONTEXTO_PROJETO.md`, a tabela `versao_banco` do banco de produção, os cabeçalhos
dos arquivos em `banco/` e as marcas de versão no código (`css/app.css`, comentários "v2.x"). Onde a fonte só dá um
resumo, o item fica resumido. "App" = site (telas); "Banco" = atualização do banco de produção.

---

## 30/12/2026 · v2.56.0 (app + banco v2.56) · MAIS TELA PARA O RELATÓRIO E CUSTO NO KARDEX
- Pedido do dono: filtros, contagem e botões (Excel, PDF, imprimir, WhatsApp, Colunas) numa linha só. A faixa se aperta
  sozinha (`ajustarFaixas`, ui.js): os botões ficam só com o ícone até caber; se não couber, usa o menor número de linhas.
- Explicação da tela saiu de baixo do título e foi para o ⓘ ao lado dele; caminho e título numa linha só (computador e tablet).
  Vale para todas as telas de relatório e lista. Botões de exportar num grupo único e discreto.
- Kardex: colunas "Custo unit." (do lançamento) e "C. médio após" (▲ subiu / ▼ baixou marca quem mudou o custo médio),
  também no Excel, no PDF e no detalhe. Resumo do produto em faixa, com o custo médio no período. Com um produto escolhido,
  código e nome ficam no título (não se repetem em cada linha). Título igual ao do menu: "Kardex (movimentações)".
- Banco: `kardex_custo_medio` (só leitura): refaz a conta do custo médio linha a linha; se não fechar com o de hoje, fica "–".
- Corrigido: "Pedidos em aberto" alargava a página no celular.

## 30/12/2026 · v2.55.0 (app + banco v2.55) · CORRIGIR PREÇO DA ENTRADA E NOVO VISUAL DO AVISO
- Aviso do recebimento redesenhado: preço lançado grande em vermelho, último custo (data em azul) e custo médio em verde,
  total do item, e "Corrigir o preço" como botão principal.
- "Corrigir preço" (administrador e comprador, com motivo): no Kardex (clicar na entrada) e no "Dar ciência" do recebimento.
  Mostra antes e depois, refaz o custo médio e o custo dos lançamentos seguintes; a quantidade não muda. Histórico em
  `correcoes_preco` e na auditoria. "Corrigir este lançamento" virou "Corrigir quantidade".
- Preço fora do normal confirmado no recebimento passa a avisar o comprador também quando há pedido.
- Banco: `corrigir_preco_entrada` (só grava se a conta refeita bater com o custo médio atual). O extrato continua protegido:
  só custo e valor mudam, e só dentro dessa função. Pesagens e bateladas já feitas guardam o custo do dia.

## 30/12/2026 · v2.54.0 (app + banco v2.54) · CONFIRA O PREÇO ANTES DE GRAVAR O RECEBIMENTO
- Pedido do dono: preço por unidade mais de 10% acima ou abaixo do último custo abre um aviso no recebimento (com ou sem
  pedido) com o preço lançado, o último custo (com a data) e o custo médio. Botões "Corrigir o preço" (volta direto ao campo)
  e "Conferi, está certo". Produto sem custo anterior: pede para conferir a primeira entrada.
- Banco: `conferir_custos_recebimento` faz a conta (converte unidade; entrada zerada por correção não serve de referência);
  `registrar_recebimento` só grava com a confirmação e guarda em `recebimentos.custo_conferido` (e no detalhe que o comprador
  vê, quando há divergência). Limite no parâmetro `alerta_custo_pct` (Configurações).

## 30/12/2026 · v2.53.0 (app) · CUSTOS UNITÁRIOS NO ESTOQUE POR LOCAL
- Resumo da empresa: colunas "C. médio" (custo médio por unidade) e "Últ. custo" (último custo de entrada) antes do valor,
  também no Excel e no PDF. Só para quem vê custos (administrador e diretoria). Sem mudança no banco.

## 29/12/2026 · v2.52.0 (app + banco v2.52) · REQUISIÇÃO ATENDIDA EM PARTE NÃO FICA PENDENTE
- Pedido do dono: quando o almoxarifado manda menos ou mais do que foi pedido (bobina com peso fechado, ex.: pediu
  10 kg e foram 8), a requisição vai para ATENDIDA e sai de "A atender" e "Pedidas em aberto".
- Banco: `_situacao_requisicao` passa a marcar atendida com qualquer quantidade separada/enviada; sem nada enviado (ou
  separação cancelada) volta a pendente. Requisições "parcial" viram atendida (em produção não havia nenhuma).
- Histórico: etiqueta "Atendida (parcial)" quando algum item foi menos do que o pedido (também no Excel/PDF), com
  pedido · enviado · recebido de cada item. Texto da janela "Atender requisição" atualizado.

## 29/12/2026 · v2.51.0 (app + banco v2.51) · ESTOQUE DE TERCEIROS
- Recebimento sem pedido ganha o botão "Estoque de terceiros": mercadoria do cliente entra só pela quantidade, sem custo,
  sem aviso ao comprador, fora das compras e do financeiro. Nota fiscal opcional.
- Produto marcado "de terceiros" (com o cliente dono): etiqueta em Produtos e na Posição de estoque; caixinha no cadastro
  (administrador e comprador); filtro no relatório de Recebimentos.

## 29/12/2026 · v2.50.0 (app + banco v2.50) · CONSUMO MÉDIO A PARTIR DA ENTRADA DE CADA PRODUTO (decisão 008)
- Consumo médio, desvio, cobertura e dias de histórico contam do 1º movimento de cada produto, não do 1º do sistema.
- Mínimo calculado só com 30 dias de histórico do próprio produto; até lá vale o definido.
- Posição de estoque e detalhe mostram "histórico curto · N dias" e quantos dias faltam; PDF ganha "Dias de histórico".

## 29/12/2026 · só dados (app e estrutura do banco não mudam) · CONTAGEM E FUBÁ DE TESTE APAGADO
- Contagem do dono lançada como Inventário no PCP e no Almoxarifado: MP078, MP079, MP080 e MP081.
- Fichas B019 e B020: gergelim de teste (MP033) trocado pelo Gergelim branco (MP079, 1,2 kg); MP033 apagado; cópia em
  `backup_mp033_20261229`.
- Fuba grosso italiano da carga de teste (0000008, antigo MP004) apagado; cópia em `backup_fuba_20261229`.

## 28/12/2026 · só dados (app e estrutura do banco não mudam) · PRODUTO DE TESTE MP066 APAGADO
- Fichas B015 a B018: Sunset glaze de teste (MP066, 3,1 kg) trocado pelo Sunset real (MP078, 3,1 L). MP066, saldo e
  lançamento de teste apagados, também do ponto de partida das demonstrações; cópia em `backup_mp066_20261228`.

## 28/12/2026 · v2.49.2 (só app; banco não muda) · REQUISIÇÃO: TEXTO SEGUE O PARÂMETRO (feita pelo chat, a pedido do dono)
- O engenheiro não conseguia requisitar gergelim, fubá e Sunset: o parâmetro `requisicao_categorias` só libera embalagem
  (R20, v2.42; o banco também barra). Liberação = o dono muda em Configurações › Parâmetros para
  `embalagem, materia_prima`. Continuam aparecendo só os produtos marcados "Por requisição / consumo no setor".
- Nova requisição: o aviso dizia fixo "só de embalagem"; agora mostra as categorias do parâmetro.

## 25/12/2026 · v2.49.1 (só app; banco não muda) · FILTROS LEMBRADOS POR USUÁRIO + "LIMPAR FILTROS" (decisão 007)
- Lembram o último filtro de cada pessoa (no usuário, vale em qualquer aparelho): Estoque por local, Posição de estoque,
  Kardex, Produtos, Painel do comprador, Pedidos de compra, Relatórios (cada relatório o seu, e a aba aberta), Painel
  de Estoque e Compras (período) e Central de Custos (cada aba o seu, e a aba aberta).
- Ficam guardados: unidade, local, tipo, categoria, grupo, classificação, situação, usuários, caixinhas, período pronto
  (Este mês, 30 dias...) e a aba/visão. Só enquanto o sistema está aberto: busca, produto, fornecedor e datas digitadas.
- Vindo de cartão/aviso/atalho com filtro próprio: vale só naquela visita; abrir pelo menu volta o filtro salvo.
  "Ver como outro perfil" não grava. Outro usuário no mesmo aparelho não herda o filtro. Sem internet, fica o do aparelho.
- Botão "Limpar filtros" igual em todas as telas com filtro (aparece só quando há algo filtrado; 44 px; no celular fora
  da gaveta). O limpo também fica lembrado. Inventário, Contagem e as demais telas só limpam, não lembram.
  "Limpar produto"/"Limpar fornecedor" com o mesmo visual; o do Financeiro passou para o padrão.

## 23/12/2026 · v2.48.3 (só app; banco não muda) · REQUISIÇÕES: "IMPRIMIR PARA SEPARAR"
- Requisições › A atender: botão "Imprimir para separar" (modelo aprovado pelo dono em 23/12). Abre uma janela com as
  requisições em aberto (todas marcadas; dá para desmarcar) e os botões Imprimir e Baixar PDF.
- Folha A4 em preto e branco, margens de 7 mm: Req. · Código · Produto · Pedido · Separado (quadro para anotar à
  caneta) · Observação; faixa cinza por requisição (quem pediu, quando, de onde para onde, itens, observação);
  assinaturas "Separado por / Conferido por / Lançado em" no fim. Sai só o que FALTA enviar (atendida em parte mostra
  "pedido X · já enviado Y"); bobinas mostram a 2ª medida. Cerca de 25 itens por página.
- Quebra de página: cada página repete o cabeçalho e, se uma requisição continua, abre com
  "REQUISIÇÃO N (continuação)". Rodapé com "Página X de Y".
- Testado na cópia com os dados reais (entrando como o almoxarifado) em 1280/800/390 px, sem erros; folha longa de
  3 páginas conferida.

## 23/12/2026 · v2.48.2 (só app; banco não muda) · CONSUMO NO SETOR: BUSCA E MATÉRIA-PRIMA NO TOPO
- Requisições › Consumo no setor: campo "Buscar produto (nome ou código)" e lista em grupos por tipo (Matéria-prima
  primeiro, depois Embalagem e o resto), cada grupo em ordem alfabética, com a contagem de itens e de itens já com
  quantidade. Motivo (dono, 23/12): o engenheiro não achava Sunset, gergelim branco, gergelim preto e fubá; eles estavam
  no fim de uma lista de 65 itens (62º a 65º). Os dados e o acesso estavam certos. A busca só esconde: o que já foi
  digitado em outro item entra na baixa.
## 18–23/12/2026 · v2.49.0 (app + banco v2.49) · DECISÕES 005 E 006 · PUBLICADA EM 23/12/2026 (banco aplicado às 16:58, CONFERÊNCIA 16/16 OK)
- Ajustes do chat (23/12, só telas): consertados os restos da junção com a v2.48.1 no `css/app.css` (cinzas e legenda
  no tema claro, "Total do item" no recebimento); "Emprestada" virou "De outra linha" em todos os textos; parada é
  amarela também no Painel ("Atrasos e paradas" amarelo só com paradas) e no Histórico; masseira parada com batelada
  aberta não gera alerta de atraso no Painel ("Masseira parada" em Tempo das bateladas); regra das bases: cada base
  vale para uma masseira só, inclusive a que faz massa de outra linha (que fica vermelha com base na própria fila) e
  a que acabou de começar massa de outra linha não nasce vermelha.
- Novas cores das masseiras (decisão 006 do chat, 21/12): VERMELHO = o padeiro precisa agir agora ("Batendo há muito
  tempo · Finalize", passou do tempo + tolerância; "Inativa há muito tempo · Inicie", livre com base na fila além do
  "Tempo máximo de inatividade" da masseira, campo novo no cadastro, padrão 10, de 1 a 240, validado no banco);
  AMARELO = parada (manutenção / sem carrinho ou forma); verde "Pronta para finalizar?" entre o tempo e a tolerância
  (selo verde, sem âmbar); cinzas "Aguardando programação", "Aguardando pesagem", "Base chegando · receba". A inatividade
  só corre com base na fila, a partir do mais tarde entre fim da última batelada, fim da última parada, início do turno e
  chegada da base mais antiga na fila (banco: `fluxo_producao.recebimentos`); com menos bases do que masseiras livres,
  só as livres há mais tempo ficam vermelhas. Sai o amarelo "tem base esperando" (1,5 × T). "Emprestada" com contorno
  neutro. Legenda, Tempos e semáforo e Painel de Produção com a mesma regra. Demonstração: botão "Montar os 9 estados".
  Banco v2.49 (mesmo arquivo): `maceiras.inatividade_max_min`, `salvar_maceira`, `fluxo_producao`, parâmetro do início do
  turno das masseiras = 00:00 (decisão do dono, 22/12: "não vamos ficar esse período ocioso"; gravado só na 1ª
  aplicação; a tela usa 00:00 se o parâmetro faltar).
- **Ajustes de 20/12 (dono)**: selos de tempo do pop-up da masseira ("Atrasada · 1h12", "No prazo · 12 min") numa
  linha só, em pílula; título do pop-up da masseira centralizado; botões de confirmar ação séria ("Sim, parar a
  masseira", "Sim, parar", "Sim, apontar perda", "Cancelar batelada", "Sair do tablet") em vermelho forte com letra
  branca nos dois temas (antes salmão no tema escuro).
- **Fila compartilhada por LINHA** (sai o "Dividir"); quadro das masseiras do PCP em colunas por linha.
- **Produção Masseiras** em blocos por linha (Programado, % já batido, Já batido, Na fila = bases recebidas esperando),
  um quadrado por masseira colorido pelo estado (batendo, livre, livre há muito tempo, aguardando, parada).
- **Finalizar só pela masseira**: sem a faixa "Masseiras em produção" no topo; o pop-up abre com FINALIZAR BATELADA no
  topo; o quadrado mostra "Batendo · N min" + quem iniciou e "Pronta para finalizar?" depois do tempo médio.
- **Paradas de masseira** (manutenção; sem carrinho ou forma) e **massa de outra linha** (empréstimo), com registro
  que não se apaga, Diário da produção e aviso à engenharia.
- **Pesagem**: "Apontar perda" direto no card (quantidade começa em 1, campo digitável); mudar o dia só a engenharia;
  a pesagem resolve a diferença no recebimento ("Enviar de novo" ou "Apontar perda"); base pesada nunca volta a ser pó
  (correção da baixa dos pós recusada para todos).
- **Etiquetas de pendência ao lado do título** (premissa de 17/12): avisos da Pesagem e "bases chegando da pesagem"
  das masseiras viram pílulas compactas com a ação; nada de faixa.
- Botão discreto padrão (`btn-discreto`) no lugar dos botões que pareciam texto sublinhado.

## 22/12/2026 · Limpeza dos testes preserva os produtos reais (só ferramenta; site e banco não mudaram)
- `ferramentas/zerar_demonstracao.sql`: além das embalagens, a limpeza nunca toca os produtos da lista
  `demo_base.info` › `produtos_reais` (hoje as 4 matérias-primas do PCP cadastradas em 22/12). Conferência ajustada.

## 22/12/2026 · v2.48.1 (só app; banco NÃO mudou) · PUBLICADA (feita pelo chat, a pedido do dono)
- **Receber mercadoria: "Total da nota" visível para o almoxarifado**, com e sem pedido, para conferir com a nota.
  Sem pedido: o total já existia, mas aparecia "—" (R$ escondido da operação desde a v2.42). Com pedido: não existia;
  agora há "Total do item" e "Total da nota" (quantidade que chegou × preço do pedido, ou o preço da nota se marcado).
  O total também aparece na confirmação. Avisa quando falta somar item sem preço. Centavos arredondados item a item.
- Exceção à regra do R$ escondido (R13): `moedaNota` (`js/util.js`), usada SÓ nos totais do recebimento.

## 17/12/2026 · v2.48.0 (app + banco) · PUBLICADA (banco de produção aplicado com CONFERÊNCIA 6 × OK; site na `main`)
- **Receber mercadoria** (pedido do dono): a caixinha "A mercadoria veio sem nota fiscal" virou o botão pequeno
  **"Informar compras"** (mesma função: libera deixar a nota em branco, com o motivo). O comprador recebe o aviso
  **"O almoxarifado não soube informar o número da nota. Cheque com o fornecedor."**, mesmo quando pedido, fornecedor e
  produto estão certos (contagem "sem nota fiscal" no aviso compacto e item próprio no sininho).
- **"Avisei o comprador e ele autorizou receber"** começa desmarcado; sem marcar, o sistema pergunta "Você avisou o
  comprador? Se sim, clique na opção…" e leva até a caixinha (recebimento sem pedido e com divergência; o banco exige).
- Botões **"+ Pré-cadastro"** (fornecedor e produto) em verde-claro discreto, com o nome escrito; produto com mais
  espaço e quantidade/preço um pouco para o lado; revisado em celular, tablet e computador, nos dois temas.
- **Banco v2.48**: `registrar_recebimento` marca o sem nota para o comprador dar ciência e exige a confirmação do aviso;
  **correção**: recebimento SEM pedido e SEM nota era recusado (regra da v2.11) apesar de a tela oferecer a opção;
  agora entra quando o motivo é escrito.

## 17/12/2026 · Banco v2.47 · APLICADO · Limpeza dos testes + 69 embalagens reais
- Dados de teste apagados; matéria-prima de volta ao ponto de partida; 69 embalagens reais da planilha do dono
  (EM001-EM069, Almoxarifado, baixa por requisição). Backup completo v2.44.7 feito antes.
- Banco: "EP" e marcas novas na padronização de nomes; produto sem custo pega o preço da 1ª compra (sem média com
  zero); mínimo calculado pelo consumo (`usar_minimo = calculado`).
- `zerar_demonstracao.sql`: as próximas limpezas não mexem mais nas embalagens.

## 17/12/2026 · Ferramenta (sem mudança no site) · Vídeos de treinamento + manuais da requisição atualizados
- Roteiro ÚNICO `ferramentas/manuais/requisicao-roteiro.cjs`: o mesmo passo a passo gera os prints dos 3 manuais
  (modo manual) e grava o vídeo (modo video: legenda, cursor, voz sintética em cada passo). Casos: 20 kg → 20 kg;
  20 kg → bobina inteira de 21 kg; 200 caixas → 198 recebidas pelo celular com motivo e as 2 voltando ao almoxarifado;
  comprador vendo o antes e o depois. Recebimento pelo celular numa moldura (`celular.html`, só na cópia de demonstração).
- `ferramentas/videos/fala.py` (voz piper pt_BR-faber, aprovada pelo dono) e `montar_video.py` (corta as telas
  carregando, encaixa as falas, cartões de abertura/fim; completo + 1 curto por pessoa + .srt).
- `requisicao-pdf.cjs` com os textos novos (cada passo aponta a foto pelo nome; título de seção nunca sozinho no fim
  da página); `gerar_manuais.sh` com `VIDEO=1`. Saiu o `requisicao-prints.cjs` (roteiro antigo).

## 17/12/2026 · v2.44.7 (app) + banco v2.46 · APLICADO E PUBLICADO · Diferença não recebida volta para "A receber" da origem
- Pedido do dono depois do teste (PCP recebeu 1 kg de 1,550 kg): a diferença NÃO volta mais para "Separadas". Vai para
  "A receber" de quem enviou, num cartão laranja "Diferença não recebida" com o que não chegou e o motivo escrito por
  quem recebeu (com nome e hora). O almoxarifado (responsável ou assistente) clica "Receber" (ciência: quem e quando) e
  tudo volta para o estoque dele; sem mudar quantidade, sem cancelar; se o estoque estiver errado, acerto por inventário.
- A REQUISIÇÃO continua "Atendida": a diferença é só informação. O histórico das requisições (e o Excel) mostra
  "pedido · enviado · recebido (não chegou X, voltou ao estoque)". Vale igual para bobinas (mandou 21, era de 19).
- Só material de ESTOQUE: pesagem ↔ masseiras (bases) continuam como antes (a Decisão 005 mexe nessa parte).
- Banco v2.46 (a v2.45 fica para a Decisão 005): `receber_transferencia` (diferença → transferência "enviada" para a
  origem marcada `diferenca`; ciência sem quantidade; `requisicao_itens.recebido`), `cancelar_transferencia` (diferença
  não se cancela); a diferença antiga do teste (nº 73) convertida; conferência 6 × OK; ataque de teste no banco real
  (almoxarifado e PCP tentando cancelar: recusados). Testado antes no demonstração (conversão de diferença antiga,
  fluxo novo, sem motivo, cancelamentos, PCP recebendo no lugar do almoxarifado, assistente dando ciência; telas em
  390/800/1280 px, claro e escuro).

## 17/12/2026 · v2.44.6 (só app) · PUBLICADA · Requisições: enviar mais do que foi pedido é normal (bobinas)
- Correção pedida pelo dono: o aviso só aparece quando vai enviar MAIS DO QUE TEM no estoque. Mais do que foi
  pedido não avisa nada: bobina não é padronizada (pediu 20 kg, vai a bobina fechada de 21 ou 19 kg). A dica embaixo do
  campo ("Vai enviar: 6,200 kg (6 kg e 200 g)") continua, sem o "mais do que foi pedido".
- Testado no modo demonstração (estoque 300 kg: enviar 301 → aviso; pedido de 2 kg, enviar 3 → envia direto).

## 17/12/2026 · v2.44.5 (só app) · PUBLICADA · Requisições: confirmar quando enviar mais do que tem ou do que foi pedido
- Decisão do dono: enviar MAIS DO QUE TEM no estoque (ou mais do que foi pedido) NÃO trava (pode ser problema de
  inventário), mas pede confirmação: "Confira antes de enviar · É isso mesmo? Você contou certo?", com a lista do que
  passou e "Se o estoque ficar negativo, o acerto é feito depois pelo inventário" (botões "Voltar e corrigir" /
  "Sim, contei certo").
- Embaixo do campo "Separado", como o sistema entendeu o número: "Vai enviar: 6,200 kg (6 kg e 200 g)" ou
  "6.200,000 kg · mais do que foi pedido" (o ponto separa milhar: evita o erro do teste, 6.200 kg num pedido de 5,5 kg).
- Testado no modo demonstração (claro 1280 e escuro 390: aviso aparece; "Voltar" não grava; "Sim" grava).

## 17/12/2026 · v2.44.4 (app) + banco v2.44 · Requisições: só quem pediu cancela
- Pedido do dono depois do teste: o almoxarifado conseguia cancelar a requisição do PCP. Agora o botão "Cancelar" /
  "Encerrar o que falta" só aparece para QUEM FEZ a requisição (e para o administrador), e some enquanto houver
  separação ou envio em andamento. O almoxarifado só atende (ou desfaz a própria separação/envio em Transferências).
- Banco v2.44 APLICADO em produção (17/12, depois do backup completo v2.44.4): `cancelar_requisicao` só aceita quem
  pediu (solicitante) ou o administrador; recusa com separação/envio em andamento; motivo até 300 letras.
  Conferência 4 × OK; ataque de teste no banco real (como almoxarifado, transação desfeita): recusado. Testado antes no
  banco de demonstração (11 casos: almoxarifado, assistente, outro do PCP, sem motivo, quem pediu, com separação,
  depois de desfazer a separação, admin, sem login).

## 17/12/2026 · v2.44.3 (só app) · PUBLICADA · Requisições: sem "Consumo no setor" em local de armazenagem
- Pedido do dono: Almoxarifado e Depósito só GUARDAM, não consomem. A aba "Consumo no setor" some para quem só
  trabalha nesses locais (almoxarifado e assistente) e a lista de locais do consumo não mostra mais Almoxarifado nem
  Depósito. PCP e demais setores continuam iguais. Testado no modo demonstração (almoxarifado, assistente, PCP).
- Criadas no site mais 2 embalagens FICTÍCIAS para o teste: EM066 (kg, 100 kg) e EM067 (un, 500 un), no Almoxarifado.

## 17/12/2026 · v2.44.2 (só app) · PUBLICADA · Requisições: cartão com destaque visual
- Proposta pedida pelo dono (prints aprovados em 2 rodadas). Cada produto numa caixinha própria; **nome em verde**
  (cor da marca) com o código ao lado; **Pedido** e **Enviado** em dois quadradinhos com número grande, CENTRALIZADOS;
  em kg quebrado aparece embaixo "20 kg e 450 g".
- Cor do **Enviado** e da barrinha = situação: laranja (nada enviado), azul (em parte, com "faltam X"), verde (tudo);
  sempre com ícone + texto ("Aguardando o almoxarifado enviar", "Enviado em parte", "Enviado tudo").
- Testado no modo demonstração (PCP e almoxarifado; 390/800/1280 px; claro e escuro; sem erros). Banco sem mudança.

## 17/12/2026 · v2.44.1 (só app) · PUBLICADA · Requisições: cartão mais claro
- Pedido do dono depois de testar a requisição ("0 de 20,45" estava confuso). Cada item do cartão agora diz
  **Pedido: 20,450 kg** e **Enviado: 0 kg** (com "faltam X" quando foi enviado só uma parte); kg sempre com 3 casas
  (20,450 kg = 20 kg e 450 g); unidade sem casas à toa.
- Linha de situação com ícone + texto: "Aguardando o almoxarifado enviar" ou "Enviado tudo".
- Estoque de quem atende no próprio cartão: "No Almoxarifado: 100,000 kg"; em laranja com ícone de aviso quando não
  dá: "Sem estoque no Almoxarifado" ou "No Almoxarifado só tem X".
- Testado no modo demonstração (PCP e almoxarifado; 390/800/1280 px; claro e escuro; pendente, parcial e sem estoque;
  sem erros). Banco sem mudança.

## 15/12/2026 · v2.44.0 (só app) · PUBLICADA · Decisão 004: abas em formato de pasta
- **Todas as abas do sistema** (19 telas) viram pastas: faixa um pouco mais escura que o fundo, cada aba uma caixa com
  **ícone + nome** (7 ícones novos no mesmo traço: balança, mapa, lista, grade, árvore, histórico, linhas).
- **Aba ativa**: tema claro = verde-escuro, texto branco, traço laranja de 4 px; tema escuro (opção B) = fundo
  verde-escuro do tema, contorno e texto verdes, traço laranja. Contraste medido ≥ 5:1 em tudo.
- **Contagem sempre em selo** (nunca entre parênteses): amarelo quando há algo a fazer (A receber, Separadas,
  A atender, Para apontar, Não parametrizados, Aguardando seu OK; Pesagem mantém as cores combinadas), cinza quando é
  só informação; **zero é sempre cinza**.
- **Nenhuma aba é cortada**: no computador e no tablet descem para a 2ª linha; no celular, grade de 2 por linha até 6
  abas (Pesagem: 3 por linha, ícone + número em cima); só tela com mais de 6 abas rola para o lado com a seta ›.
- Altura: 44 px no computador; 56 px na Pesagem e no tablet (quiosque). Setas do teclado, Início e Fim trocam de aba.
- No celular, o caminho no topo ("Início › grupo") não repete mais o nome da tela (já é o título logo abaixo).

## 14/12/2026 · Backup completo v2.43.0 (sem mudança no site)
- Backup do sistema como está agora (código `6aded9e`), todos os testes OK; o de v2.41.0 fica como ponto de volta.
- Arquivo da v2.42 e banco de demonstração: a trava do inventário fechada também para usuário logado (igual à
  produção, onde já estava assim; nada mudou lá).
- Guia do dono e prompt de reconstrução: ligar a proteção contra senha vazada no Supabase e o 2FA da conta.

## 14/12/2026 · v2.43.0 (app + banco) · PUBLICADA (banco de produção aplicado com CONFERÊNCIA 10 × OK; site na `main`)
- Decisão 001 do chat (pesagem e masseiras). **Banco v2.43**: cada pesagem vira um lote de baldes com data de produção;
  pesar NÃO envia mais sozinho; um botão "Enviar" (hoje = vai agora; data futura = os padeiros só veem a partir das
  00:00 de Brasília); cancelar envio agendado, remarcar e antecipar (a programação antiga diminui; em zero, "Cancelada
  por remarcação"); baldes "Sem programação" reaproveitados com "Usar X" (sem nova baixa de matéria-prima); devolução
  da masseira com motivo; descarte só na pesagem (perda pelo custo original); "Perdi esta massa" na batelada;
  sobra de ontem na masseira; avisos para a engenharia; Diário da produção (só inclusão) com a linha do tempo de cada
  programação.
- **Telas**: Pesagem em abas A pesar / Na pesagem / Feito hoje, com faixas por data e pop-ups grandes; Programação
  por data (Hoje / Amanhã / Escolher data) e aba "Pesagem (baldes)"; tablet da masseira com a caixa "Sobra de ontem",
  Devolver e Perdi esta massa; paleta fixa (amarelo = olhe aqui, azul = toque aqui, vermelho = cuidado).
- Correção geral: a área dos avisos rápidos vazia tampava uma faixa de toque no celular.
- **Correções da revisão dos prints (13/12)**: balde devolvido "com problema" nunca aparece no "Usar" e o banco recusa
  usá-lo (segurança alimentar); ao receber a devolução com problema, o pop-up diz "Volta marcado com problema: depois
  de receber, descarte." e o card mostra Descartar à vista; atrasados em cinza e no fim da aba "A pesar" (só
  informativo); etiqueta "Devolvido" em amarelo no "Feito hoje"; programação toda antecipada aparece como "Cancelada
  por remarcação"; grafia "Masseira" também no cargo do usuário do tablet; singular/plural nos pop-ups
  ("E o outro balde?") e na linha do tempo ("-1 balde", "para 14/12").
- Montada em cima da v2.42 (homologação): a pesagem acima do programado (R15) continua pedindo o motivo, agora
  contando o que já foi pesado pelos baldes.
- **2ª revisão dos prints (14/12)**: "balde" virou **base** em todo o sistema (telas, pop-ups, mensagens do banco,
  Diário); aba **Transferências** na pesagem (Enviado, Agendado, Voltando para você, Diferença) e "Na pesagem" só com
  o que está disponível; aba **Atrasados** (cinza, só informativa, só aparece se houver); etiquetas de situação à
  direita dos cards (Transferido, Agendado · ter 15/12, Recebido, Voltando); agendamento sempre com dia da semana e
  data ("Enviar p/ terça 15/12"); pop-up **Usar** com 3 botões (Usar as bases · Pesar sem usar · Voltar), sem pergunta
  de motivo; cards "Sem programação" com "Parada há N dias" (1 dia amarelo, 2+ vermelho); leitura "bater o olho"
  (nome da receita grande, linha do que fazer com ícone e cor, número principal grande, detalhes pequenos em cinza);
  tablet da masseira com o nome da masseira pequeno em cima, receita em destaque, "começou 15:21 · Maria" maior e
  botão discreto **Perda da massa** longe do Finalizar.
- **Pop-up "Acima do programado"** (decisão 003, R15): paleta amarela, números grandes e motivo por botões (Engenharia
  pediu · Adiantar a produção de amanhã · Repor perda · Outro motivo (escrever)); o motivo continua gravado.
- **3ª revisão dos prints (14/12)**: abas da pesagem todas à vista no celular (grade de 3 por linha); a mesma data
  de pesagem no pop-up Usar e no card "Sem programação" ("pesadas desde" a mais antiga quando são datas diferentes);
  "Perda da massa" abaixo do Finalizar batelada; nome da receita com maiúscula e negrito no "Chegou base da pesagem";
  situação das bases em NÚMEROS nos cards de "A pesar" e "Na pesagem" (sem etiquetas): Na pesagem · Transferidos
  pendentes · Recebidos pela operação (+ Agendados e Voltando quando houver), contados pela situação atual de cada
  base, fechando sempre com o Pesado.
- Ferramenta "zerar a base de testes" (`ferramentas/zerar_demonstracao.sql`): passa a copiar, conferir o usuário
  protegido e apagar também as bases (`misturas_lotes`) e o Diário da produção (`producao_diario`); antes deixaria
  bases soltas apontando para programações apagadas. Testada numa cópia com os dados reais (4 × OK).
- Antes de aplicar: BACKUP COMPLETO v2.41.0 (estado de produção) e ensaio das duas atualizações numa cópia restaurada
  com os dados reais (tudo OK, nenhum lançamento de estoque alterado; as 9 pesagens existentes viraram bases).
- Correção: na demonstração e no "há N dias", o dia era o de UTC (entre 21h e 24h já contava o dia seguinte); agora
  é sempre o dia de Brasília.

## 09/12/2026 · v2.42.0 (app + banco) · decisões da homologação (questionário do dono) · PUBLICADA em 14/12 junto com a v2.43 (banco: CONFERÊNCIA 10 × OK)
- **Pedido de compra**: preço do item travado depois do recebimento (R1); data do pedido travada depois de emitido e
  motivo obrigatório ao mudar a previsão de entrega, com histórico no pedido (R2); data de pagamento já lançada pelo
  financeiro só muda pelo financeiro ou administrador (R3); data do pedido não pode ser depois de hoje e preço zero só
  em item marcado como **bonificação** (R12); botão **Copiar pedido** (pedido novo com o mesmo fornecedor e itens; o
  cancelado continua sem reabrir) (R11).
- **Recebimento**: nota fiscal obrigatória; "veio sem nota fiscal" só com o motivo (R10).
- **Inventário**: todo ajuste com motivo e observação; ajuste acima de R$ 5.000,00 (parâmetro
  `inventario_limite_aprovacao`) espera o OK do comprador e só mexe no estoque depois do OK; aba "Aguardando seu OK",
  aviso no Início e no sininho do comprador (R5).
- **Valores em R$** escondidos também do almoxarifado e do recebimento (antes só pesagem e padeiro) (R13).
- **Diretoria só consulta**: não muda mais a ordem da simulação do faturamento (R9). Na tela só de consulta, os
  cartões dos pedidos ficam alinhados sem o espaço dos botões de mover (antes o nome do cliente aparecia cortado).
- **Pesagem acima do programado**: aviso e motivo obrigatório, gravado na pesagem (R15).
- **Requisição só de embalagem** por enquanto (parâmetro `requisicao_categorias`) (R20).
- **Grafia "Masseira"** nos nomes (local, masseiras, usuário do tablet) e nas mensagens do banco (X1).
- Banco v2.42 (`banco/atualizar-banco-v2.42.sql`).

## 08/12/2026 · v2.41.0 (app + banco)
- Pendências novas com lembrete ativo (CLAUDE.md/ANDAMENTO): roteiro de testes (compras, transferências, produção) e
  divisão do sistema em módulos, ambos junto com o dono; dono testar o apontamento da temperatura.
- **Temperatura da massa**: "Controlar temperatura" com faixa mínima e máxima (°C) no cadastro de cada PI (ficha técnica);
  no tablet da masseira, ao finalizar a batelada de um PI com o controle, teclado grande para digitar a temperatura
  (gravada na batelada). Fora da faixa só registra (sem aviso nem trava). Temperatura também em Finalizar bateladas
  (opcional para o engenheiro), nas finalizadas/Excel e no Histórico da produção. Banco v2.41 aplicado (6 × OK).

## 07/12/2026
- Temperatura da massa: desenho decidido pelo dono e anotado no ANDAMENTO (opção "Controlar temperatura" no cadastro do PI,
  faixa mín./máx. por PI, temperatura digitada ao finalizar a batelada). Não implementado: aguarda o engenheiro dizer o que
  fazer fora da faixa.
- Backup de 05/12 conferido no OneDrive do dono (SHA-256 idêntico); local dos backups registrado no CLAUDE.md e no ANDAMENTO.

## 05/12/2026
- **Documento de passagem** (`CONTEXTO_PROJETO.md` reescrito, sem nomes de pessoas): situação, combinados, pendências
  e mensagem para abrir a conversa nova. Varredura do Claude Security pedida e não rodada (sessão sem o modo Workflow).
- **Backup completo v2.40.1** (`44ae3a3`, `ad12ad2`): o backup passou a incluir o ponto de partida das demonstrações
  e os usuários protegidos (`demo_base`) e a conferência de SEGURANÇA item por item (`ferramentas/conferir_seguranca.sql`;
  referência de produção no zip; comparação no `testar_restauracao.mjs`, item 7). Prompt de reconstrução atualizado.
  Testes: arquivos idênticos, restauração 53 × OK, segurança igual (139 funções, 48 tabelas, 47 regras, 75 gatilhos),
  limpeza funcionando no reconstruído, 10 telas iguais ao site oficial.

## 02/12/2026
- **Alinhamento com o chat do claude.ai** (documentação): teste confirmou a recarga automática quando o CSS não
  carrega (`conferirVisual`, existente desde v2.27.1/v2.28.0); CLAUDE.md com o Artas como produto da Palamoni
  (linhas Artas Indústria e Artas Gourmet; INPI a fazer) e a regra de manter CLAUDE.md/ANDAMENTO.md/CHANGELOG.md
  publicados para o chat ler, com registro das mensagens "DECISÃO DO CHAT"; pendências do tablet e do Drive atualizadas.
- **Documentação**: visão geral do sistema no CLAUDE.md e este CHANGELOG.md (commit `1856558`).
- **Pendência ativa registrada** (commit `5193ee3`): marcação da TEMPERATURA da massa na finalização da batelada;
  lembrete no CLAUDE.md a cada tarefa até resolver; perguntas para a Qualidade no ANDAMENTO. Nada implementado ainda.
- **Limpeza repetível da fase de testes** (`c95e1ae`): ponto de partida das demonstrações guardado no banco (schema
  `demo_base`: carga de 29/11 + ajuste das farinhas de 30/11; usuários protegidos); `ferramentas/zerar_demonstracao.sql`
  (trava se houver registro de usuário protegido, cópia em `backup_demo_<data>`, apaga o operacional, recoloca saldos
  e custos, registra "LIMPEZA DOS TESTES" na auditoria, conferência). Primeira execução: 75 lançamentos, 13
  programações, 5 pesagens, 5 bateladas, 4 transferências, 1 recebimento e 27 avisos removidos. Regra no CLAUDE.md.
- **v2.40.1 (app)** (`d9377d9`): aviso COMPACTO "N recebimentos para dar ciência (com diferença do pedido · sem
  pedido) [Ver e dar ciência]" (`AvisoRecebimentos`, `js/resumos.js`) no Painel do comprador, Pedidos de compra
  (substitui a faixa grande), Posição de estoque e Kardex; só para quem dá ciência (comprador/admin).
- **v2.40.0 (banco)**: `nome_padrao` mantém em maiúscula nomes próprios de marca (Nordeste, Coamo, Anniela, Realta,
  Maria, Inês). Farinhas renomeadas: MP001 Farinha Nordeste (A), MPF2 Coamo (B), MPF3 Anniela (C), MPF4 Realta (D),
  MPF5 Maria Inês (E).

## 30/11/2026
- **v2.39.3 (app)** (`258816d`): tablet fixado: a proteção do botão Voltar também é criada no 1º toque (o Chrome do
  Android ignora a criada sem toque); versão visível no topo do tablet ("Tablet da produção · versão X").
- **v2.39.2 (app)** (`ece40be`): no tablet da produção (quiosque) o botão Voltar do Android não fecha mais o Artas
  (com a tela fixada ele ficava preso na abertura).
- **v2.39.1 (app)** (`b56a150`): Painel do comprador › Farinhas: só o grupo exatamente "Farinha" (integral passou
  para o grupo "Farinha integral"); linha de TOTAL; duas barras menores: verde "Comparado às outras" (com tracinho do
  estoque mínimo e "⚠ abaixo do mínimo") e azul "% do total".
- **v2.39.0 (app)** (`7d5117b`): bloco Farinhas pela regra do grupo (soja e fubá foram para "Ingrediente"),
  classificação A–E nas farinhas 1–5, ordem do maior saldo para o menor, barra do saldo. Saldos de teste
  diferenciados por inventário.
- **Backup completo v2.38.0** (`f6e3f9d`, `f5d0b1f`, `d86c4b6`, `074d18c`, `6c79cc3`, `a7d58e1`): banco completo
  atualizado até a v2.38; modelos do pacote ganharam o passo de religar a integração do ERP (8C) e os tablets (8D);
  regra do "backup de restauração completo" no CLAUDE.md (varrer novidades primeiro; testar restauração e
  reconstrução do zero); testes guardados em `ferramentas/testar_restauracao.mjs` e `ferramentas/reconstruir_e_comparar.cjs`.
  Último pacote: código `6c79cc3`, 157 arquivos idênticos, restauração 48 × OK, 10 telas iguais ao site oficial.
- **v2.38 (banco + app)** (`28c9097`): "dia que passou, passou": `registrar_producao` e `iniciar_batelada` recusam
  programação de dia anterior; tablet da pesagem só "Hoje" e "Amanhã"; dia passado na Programação = só consulta.
  Pendências consolidadas no topo do ANDAMENTO.
- **v2.37 (banco + app)** (`acd27ae`): "Finalizar o dia": `programacao_dia_resumo` e `finalizar_dia` (só dia que
  passou; batelada batendo impede; grava "Dia finalizado: feitas X de Y receitas"); aviso compacto "Produção de DD/MM
  para finalizar [Finalizar o dia]" no Início e na Programação, janela com massa × programado × feito × % cumprido.
- **v2.36 (app)** (`72e9c18`): revisão geral: valor dos cartões nunca quebra (diminui até caber); service worker
  guarda só o núcleo na instalação; `demo.js` só no modo demonstração; adiantar telas respeita economia de dados;
  Auditoria abre com os 500 mais recentes ("Buscar mais"); área de toque de 44 px em botões pequenos; faixas de
  etiquetas não alargam a página no celular; rótulos para leitor de tela.
- **v2.35 (app)** (`a89ffda`): relatórios usam a largura toda no computador; tabela até o fim da janela, cabeçalho e
  total sempre à vista; a página não desce junto ao fim da rolagem (`iniciarAjustesTela`).
- **Bancos v2.31 e v2.33 aplicados em produção** (`5fd7152`).
- **v2.34 (app)** (`66cd6ab`): Simulação do faturamento com cartões arrastáveis (mouse, dedo e teclado).
- **v2.33 (banco + app)** (`d05f578`): módulo FATURAMENTO: Pedidos pendentes, Faturar hoje (pedidos × produção de
  hoje, por pedido, por massa e não parametrizados) e Simulação da ordem (tabela `faturamento_ordens`, histórico);
  dados por uma função (`faturamento_dados`); perfil Faturamento vê só estas telas.
- **v2.32 (app)** (`095695e`): Painel do comprador (sinais clicáveis, bloco das farinhas com cobertura × prazo,
  resumo matéria-prima × embalagem, "Precisa de ação" com sinalizador do pedido, principais, próximas entregas,
  sobrando).
- **v2.31 (banco + app)** (`0e30027`): aviso da masseira só depois que a pesagem envia a base
  (`avisos_producao.liberado_em`, gatilho `liberar_avisos_envio`); telas só mostram avisos de hoje.
- Registros no ANDAMENTO (`d28ad6f`, `586dae4`, `5785bc6`, `5caebb1`): rendimento das fichas em pacotes (2ª etapa
  com o engenheiro); 6 masseiras e operadores de demonstração; teste do fluxo completo das 27 massas.

## 29/11/2026
- Carga de dados de teste no banco oficial (`529557c`, `c630a47`): 77 matérias-primas, 64 embalagens, 27 receitas em
  cascata (base + massa), 63 produtos comerciais; farinhas 1–5 e estoque de teste (implantação).
- **v2.30.0 (banco + app)** (`6f0017f`): células produtivas (`celulas`, `salvar_celula`, "Feito na célula") e
  estrutura do produto em cascata (PI dentro de PI, sem laço); ficha completa com custo por nível.
- **v2.29.1 (app)** (`255aec5`): balança e masseiras somam os lançamentos da mesma massa.
- **v2.29.0 (banco + app)** (`48dfb2d`): programação por produto comercial (PA) ou massa (PI) com destino
  (`produto_comercial_id`, `definir_destino_programacao`); nome da base na ficha; aviso da pesagem com a operadora.
- **v2.28.0 (banco + app)** (`474721d`, `6e2c833`): tablet da produção em modo QUIOSQUE para masseira e balança
  (sem menu; cada ação com nome + senha e saída automática); operadores com área (masseira/pesagem); base avulsa com
  motivo; atualização automática em momento seguro; recarrega se o CSS não carregar.
- Decisões registradas no ANDAMENTO (`b4b58de` a `513b249`): configuração do tablet, níveis base/massa, programação
  por PA/PI, quem define o destino.

## 27/11/2026
- **v2.27.0 (banco + app)** (`c322042`, `594f3ec`): Produtos comerciais (de-para pão do ERP × nome da produção, peso
  do pacote; sugestão "N produtos vieram do ERP sem cadastro"); ficha técnica passa a ser o "nome da produção".
- **v2.26.1 (app)** (`59e3ef4`): carga de dados e tempo real sob medida por papel; Início mais leve (`js/resumos.js`).
- **v2.26.0 (banco + app)** (`cbd0411`): consumo médio lê só a janela do cálculo; "Pedidos em aberto" no cache.

## 26/11/2026
- **Integração ERP 1.1.0** (`7995fd2`): envio opcional também para o sistema de vendas (`config-vendas.ini`).
- **v2.25.1 (app)** (`024399a`): grupos do menu no tema claro em grafite claro.
- **v2.25.0 (banco + app)** (`a9e0d01`): módulo Previsão (só admin), tela Pedidos em aberto (itens do ERP com valores,
  busca, filtros, totais, Excel/PDF, selo da última atualização).
- Integração ligada no servidor (`a8742d9`); programa 1.0.2 sem o nome "robô" (`e1d16e1`); 1.0.1 período de 30 dias
  (`94e7b30`); consulta só pedidos em aberto (`712e11f`).
- **v2.24.1 (app)** (`8209f02`): nomes dos grupos do menu lateral em destaque (faixa grafite).
- **v2.24.0 (banco + app)** (`2d15a52`, `b6339e8`): integração com o ERP etapa 1: papel `integracao`,
  `erp_pedidos_itens` (espelho), `erp_sincronizacoes`, RPC `erp_receber_pedidos`; programa PowerShell em
  `integracao/artas-erp/`. Função `admin-usuarios` republicada (aceita frota e integracao). Causa dos tokens
  "inválidos" encontrada (prefixo Bearer vazio no segredo de rede).
- Limpeza dos dados de teste feita (`5d9e1f7`) e procedimento registrado no CLAUDE.md (`cd40ed2`).

## 25/11/2026
- Nome do sistema definido: Artas (Artas Indústria); PSS é a empresa do piloto (`22943cb`, `089c083`).
- `CONTEXTO_PROJETO.md`, documento de passagem (`8fa3e2b`).
- **v2.23.1 (app)** (`e1dd2cb`): frota: notas antes de 01/11/2026 podem ser apontadas e ter a placa resolvida de forma
  opcional; avisos compactos lado a lado no celular; estouro de largura do Início corrigido.
- Supabase no plano Pro, projetos em Micro (`3abfd2b`, `e89c3f5`); backup do sistema de vendas iniciado e parado por
  falta de token válido (`bb6e3cf`, `9db957f`).
- Backup completo do estoque v2.23.0 feito e testado (43 conferências OK, 6.170 registros) e entregue ao dono.

## 24/11/2026
- **v2.23.0 (banco + app)** (`155ef49`, 1º commit do histórico atual): frota com data de início do apontamento
  (01/11/2026; parâmetro `frota_inicio_apontamento`) e dados da frota protegidos contra a limpeza de testes.
- **v2.22.0 (app)**: Painel da frota com "Caminhões por tipo" e filtro; categoria "Caminhão toco".
- **v2.21.3 / v2.21.2 / v2.21.1 (app)**: placa nunca encolhe; histórico do veículo com destaques; frota sem centavos
  (Excel exato).
- **v2.21.0 (banco)**: correção da importação da frota (UPDATE com WHERE); importar só para admin;
  `ferramentas/checar_sql.py`.
- **v2.20.0 (banco + app)**: módulo MANUTENÇÃO DE VEÍCULOS (Painel, Apontar despesas com divisão de nota, Veículos com
  raio-x, Placas a resolver, Importar despesas incremental, Tipos de manutenção); carga inicial de 58 veículos e 43
  correções de placa (fora do repositório).
- **v2.19.0 (banco + app)**: consumo só pode ser corrigido até 1 hora depois; transferência não se corrige.
- **v2.18.0 (banco + app)**: prazo para corrigir lançamento (mesmo dia; admin a qualquer momento); aviso "Prazo para
  correção encerrado" com ida ao Inventário.
- **v2.17.0 (banco)**: cidades, bairros, endereços, pessoas e nome fantasia com cada palavra maiúscula.
- **v2.16.0 (banco + app)**: padrão dos nomes por gatilho (1ª letra maiúscula; razão social e UF em maiúsculas;
  siglas preservadas); 78 nomes arrumados.
- **v2.15.0 (app)**: "Abrir em nova janela" e Ctrl+clique no menu; tempo sem uso contado junto entre janelas.
- **v2.14.0 (app)**: relatórios com filtros, contagem e Excel/PDF/Imprimir/WhatsApp/Colunas numa faixa só; filtros de
  vários itens com caixinhas em 18 telas.
- **v2.13.0 (banco + app)**: preferências de cada pessoa (colunas visíveis nos relatórios, `preferencias_usuario`);
  listas em "modo planilha" (cabeçalho e 1ª coluna travados, zebrado; cartões no celular).
- Backup completo do dia (código, banco, dados, usuários sem senhas, guia e prompt).

## 22–23/11/2026 (sem histórico de git; fontes: `versao_banco`, `banco/`, `css/app.css`, CONTEXTO_PROJETO)
- **v2.12 / v2.12.1 (app)**: tablet das masseiras centralizado, letras maiores e ícone da masseira; legibilidade em
  todo o sistema (nenhum texto de apoio abaixo de ~14 px); faixas de título das seções do tablet.
- **v2.11.0 (banco + app)**: pré-cadastro de produto/fornecedor no recebimento sem pedido (comprador revisa); sininho
  por responsável.
- **v2.10.0 (banco + app)**: padeiro finaliza a batelada no tablet (rendimento médio); tempo e tolerância por receita;
  selo de tempo das bateladas (cor fixa + ícone + texto).
- **v2.9.0 (banco + app)**: ordem da pesagem e botão urgente; avisos amarelos (pesagem também); "mistura" passa a se
  chamar "base"; faixa "Receber base"; fila inteligente da masseira.
- **v2.8 / v2.8.1 (app)**: identidade visual ARTAS INDÚSTRIA (símbolo "Silos", grafite/branco por tema); ajuste da fila
  da masseira.
- **v2.7.0 (banco + app)**: papel Gestor da produção; avisos de mudança na programação no tablet; produção fora da
  ordem; correções de batelada; confirmações simples no tablet.
- **v2.6 (banco)**: reforço de segurança (regras de acesso) e tempo real.
- **v2.5 (app + banco opcional)**: desempenho em celular e tablet; `tempo-real-v2.5.sql` (tempo real para pedidos,
  recebimentos e cadastros).
- **v2.4 (app)**: revisão de UX dos painéis (acessibilidade e leitura).
- **v2.3 (app)**: semáforo azul na produção (marca no CSS).
- **v2.1 (app)**: revisão de layout e navegação.

## 13–21/11/2026 (fonte: `versao_banco`)
- **2.0.0 (21/11)**: estoque por unidade e local, transferências, requisição, bobinas (2ª medida), novo fluxo da
  produção (pesagem → mistura → masseiras), bateladas, Painel de Produção e Central de Custos.
- **1.3.3 (19/11)**: fornecedor pessoa física/jurídica; CNPJ/CPF sem pontuação e com conferência dos dígitos.
- **1.3.0 (13/11)**: contagem inicial pelo almoxarifado (saldo inicial em duas etapas).
- **1.2.0 (13/11)**: gestão de custos (último custo e custo médio; fichas com custo) e últimas compras.
- **1.1.0 (13/11)**: financeiro (contas a pagar dos pedidos), previsão de produção e perfil faturamento.
- **1.0.0 (13/11)**: instalação inicial (compras e estoque).
