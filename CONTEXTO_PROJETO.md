# CONTEXTO DO PROJETO ARTAS · documento de passagem (atualizado em 05/12/2026)

> **Para a IA que continuar:** leia este arquivo inteiro e depois, NESTA ordem, o `CLAUDE.md` (regras permanentes,
> obrigatórias, e a visão geral do sistema), o `ANDAMENTO.md` (situação, decisões e pendências) e o `CHANGELOG.md`
> (histórico). O dono NÃO é técnico: português simples; no início de cada resposta diga se entendeu e o que vai fazer;
> avise o andamento em trabalhos longos; no fim diga o que foi feito, testado, o que ficou pendente e o que depende
> dele. Nunca peça a ele para fazer commit/push. Este repositório é PÚBLICO: nunca grave nomes de pessoas, senhas,
> tokens ou dados da empresa aqui.

## 1. Como abrir a conversa nova (o dono copia e cola)

```
Continuar o Projeto Artas. Leia o CONTEXTO_PROJETO.md, o CLAUDE.md, o ANDAMENTO.md e o CHANGELOG.md e me diga em que ponto estamos e o que está pendente.
```

## 2. Onde estamos (05/12/2026)

- **Site** (GitHub Pages da `main`): versão **2.41.0** · https://ipalamoni.github.io/pss-estoque/
- **Banco de produção** (Supabase `estoque-pss`, ref `kuttfnmjvzgzebjpjvvy`): versão **2.41.0** (temperatura da massa, 08/12/2026).
- **Último backup completo:** `backup_artas_v2.40.1_2026-12-05.zip` (código `ad12ad2`), testado: arquivos idênticos,
  restauração 53 × OK, **segurança igual à de produção item por item**, reconstrução do zero com 10 telas iguais ao site.
- **Fase atual:** TESTES e demonstrações. O comprador já faz cadastros REAIS (usuário protegido; ver item 4).

## 3. O que foi feito na conversa de 28/11 a 05/12/2026 (detalhe no CHANGELOG.md)

- Bancos v2.31, v2.33, v2.37, v2.38 e v2.40 aplicados em produção pela Management API (todas as conferências OK).
- Faturamento (v2.33/2.34), relatórios na tela toda (v2.35), revisão geral de UX/desempenho/acessibilidade (v2.36).
- Produção: "Finalizar o dia" pelo engenheiro (v2.37) e "dia que passou, passou" (v2.38).
- Painel do comprador › Farinhas com total e duas barras (v2.39/2.39.1); farinhas com nomes reais e marcas com
  maiúscula (v2.40); aviso compacto de "recebimentos para dar ciência" nas telas do comprador (v2.40.1).
- Tablet da produção: botão Voltar do Android não fecha o Artas; versão visível no topo (v2.39.2/2.39.3).
- Backup de restauração completo (regra no CLAUDE.md, testes guardados em `ferramentas/`), com o ponto de partida das
  demonstrações e a conferência de segurança item por item (`ferramentas/conferir_seguranca.sql`).
- Limpeza repetível da fase de testes (`ferramentas/zerar_demonstracao.sql`), primeira execução em 02/12.
- Documentação: visão geral no CLAUDE.md e CHANGELOG.md; alinhamento com o chat do claude.ai (seção "Decisões do chat"
  no ANDAMENTO).
- Usuário de conferência do Claude (`conferencia`, todos os papéis menos admin) para testar no site oficial.

## 4. Combinados com o dono (todos já gravados no CLAUDE.md / ANDAMENTO.md)

- **Temperatura da massa:** FEITO em 08/12 (v2.41: faixa por PI, temperatura digitada ao finalizar, só registro).
  Futuro: relatório para a Qualidade.
- **"Rodar backup do Artas"** = backup de restauração completo: varrer novidades primeiro, gerar, testar (arquivos,
  restauração, SEGURANÇA igual, reconstrução do zero × site oficial), entregar o zip e registrar no ANDAMENTO.
- **"Volta como estava antes" / "zerar a base de testes"** = `ferramentas/zerar_demonstracao.sql` (volta ao ponto de
  partida das demonstrações, guardado no banco em `demo_base`). **Nada do usuário protegido é apagado** (o comprador
  com cadastros reais; quem é fica só no banco, `demo_base.info`). No FIM dos testes o dono pedirá para apagar tudo
  menos o que esse usuário fez: conferir e mostrar antes, só apagar com OK.
- **Programação:** cada dia é individual; recuperar o que faltou = aumentar a programação de hoje; no dia seguinte o
  engenheiro finaliza o dia; pesagem e masseiras não lançam em dia que passou.
- **Nomes de marca** com maiúscula: lista no banco (`nome_padrao`); marca nova entra por atualização do banco.
- **Chat do claude.ai** lê CLAUDE.md, ANDAMENTO.md e CHANGELOG.md daqui: manter os três publicados a cada entrega.
  Mensagem que começa com "DECISÃO DO CHAT" = registrar no ANDAMENTO com a data e aplicar.
- **Artas = produto da Palamoni Consultoria Empresarial** para comercializar (linhas Artas Indústria e Artas Gourmet).

## 5. Pendências (lista completa no topo do ANDAMENTO.md)

- **⏰ LEMBRAR O DONO EM TODA RESPOSTA (até concluir):** (1) roteiro de testes de compras, transferências e produção,
  feito JUNTO com ele; (2) dividir o sistema em módulos, JUNTO com ele; (3) ele testar o apontamento da temperatura.

- **Varredura de segurança com o Claude Security:** o dono pediu em 05/12, mas NÃO rodou porque esta sessão não tinha
  o modo de fluxos de trabalho (Workflow). Para rodar: ligar `enableWorkflows: true` no `.claude/settings.json` do
  repositório (commit) ou em /config › "Dynamic workflows", abrir sessão NOVA e pedir de novo. O plugin já está
  instalado na conta.
- Relatório de temperatura das massas para a Qualidade (futuro).
- Tablet: falta desligar o reinício automático e ligar "permanecer ativo" (atualização automática desligada, bateria
  80% e tela fixada: feitos).
- Dono: guardar no Drive ("Backups sistema estoque") os backups de 24/11, 30/11 e 05/12 (ainda não guardados);
  registro da marca no INPI; cadastrar operadores reais; usuário do tablet da balança; papéis do engenheiro.
- Propostas aguardando OK: coluna "O que falta" no tablet (Faturar hoje), padeiro criar a própria senha, programação
  em pacotes, troca de farinha da masseira pela regra do grupo.
- ANDAMENTO.md (seções antigas) ainda tem nomes de pessoas e um dado de pagamento: o Claude ofereceu limpar; o dono
  ainda não respondeu.
- Backup do sistema de vendas (outro repositório) pendente.

## 6. Como o Claude trabalha neste ambiente (técnico)

- **Banco de produção:** Management API (`POST https://api.supabase.com/v1/projects/kuttfnmjvzgzebjpjvvy/database/query`);
  o token fica nos **segredos de rede** do ambiente `pss-estoque` (host api.supabase.com, cabeçalho Authorization,
  prefixo Bearer). Acesso só ao banco (não lê configurações de login nem Edge Functions).
- **Site oficial** liberado na rede do ambiente (`ipalamoni.github.io`), para testar com o usuário `conferencia`.
  A senha dele fica SÓ no rascunho da sessão; se perdida, gerar outra pelo banco (autorizado pelo dono em 30/11).
- **Testes:** banco de demonstração (PGlite com `js/demo/banco-demo.sql`), Playwright já instalado.
- **Publicar:** commit e push na `main` (o GitHub Pages publica dela); subir a versão em `versao.js` e `sw.js`.
- **Mudança de banco:** arquivo novo `banco/atualizar-banco-vX.Y.sql` + o mesmo conteúdo no fim de
  `js/demo/banco-demo.sql`; `ferramentas/checar_sql.py` antes; testar com ataques; aplicar pela Management API.
