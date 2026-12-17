# Manuais de uso com prints (gerados a partir do modo demonstração)

## Requisição de embalagem (PCP · almoxarifado · comprador)
Feitos em 17/12/2026 a pedido do dono. Ele vai pedir alterações na tela da requisição e, depois, **os mesmos manuais
atualizados** (mesmo formato: um PDF por pessoa, passo a passo, print de cada tela com números vermelhos de onde clicar).

```bash
bash ferramentas/manuais/gerar_manuais.sh <pasta-de-saída> "Nome do PCP,Nome do almoxarifado,Nome do comprador"
```
- `REF=origin/main` (padrão): manual da versão NO AR. `REF=HEAD`: versão do ramo atual (para conferir antes de publicar).
- Os nomes das pessoas vêm só pela linha de comando (o dono diz quem são). Nada de nomes no repositório.
- Saída: 3 PDFs + `fotos/` (23 prints). **Conferir cada foto antes de entregar** (marcações no lugar certo).
- **Vídeos de treinamento** (mesmo roteiro, gravado com legenda, cursor e voz sintética): acrescente
  `VIDEO=1 PIPER_PY=<python do venv com piper-tts e numpy> PIPER_VOZ=<pt_BR-faber-medium.onnx>` antes do comando.
  Saem em `videos/`: o completo, um curto por pessoa (PCP, almoxarifado, comprador) e a legenda `.srt`.
  Como instalar a voz: `ferramentas/videos/LEIA-ME.md`. **Assistir (ou ver por quadros) antes de entregar.**
- Entregar ao dono pela pasta do projeto (fora do git, ex.: `manuais-requisicao/` no `.git/info/exclude`):
  arquivo no rascunho do Claude não baixou no app do dono em 17/12.

Roteiro (versão de 17/12/2026, pedido do dono): o PCP pede 20 kg de bobina + 200 caixas; o almoxarifado SEPARA e
depois ENVIA; o PCP pede mais 20 kg; o almoxarifado manda a bobina inteira de 21 kg (separa e envia de uma vez); o PCP
recebe pelo CELULAR, contando na frente de quem entregou: 20 kg certo, 198 caixas (motivo "faltaram 2"), 21 kg certo;
as 2 caixas voltam ao almoxarifado ("Diferença não recebida" → Receber); o comprador vê 1.000 → 802 caixas no
Almoxarifado e 198 no PCP (Estoque por local e Kardex). Os produtos do treino (EMB101/EMB102) são criados só na cópia.

Arquivos:
- `requisicao-roteiro.cjs`: o roteiro ÚNICO (quem entra, onde clica, o que digita, as marcações e as falas do vídeo).
  `manual` = prints em alta; `video` = gravação + marcas.json para o `ferramentas/videos/montar_video.py`.
- `celular.html`: moldura de celular (a cena do recebimento pelo celular). Só vai para a cópia de demonstração.
- `requisicao-pdf.cjs`: os textos de cada passo (lista `MANUAIS`, cada passo aponta a foto pelo nome) e o visual do PDF.
- `gerar_manuais.sh`: monta a cópia do site em modo demonstração, sobe um servidor local e roda tudo.

Quando a tela mudar: ajustar o roteiro e os textos juntos (o número do passo no texto = o número vermelho no print).
Vídeos e PDFs nunca vão para o repositório (têm nomes de pessoas): entregar pela pasta do projeto fora do git.
