# Manuais de uso com prints (gerados a partir do modo demonstração)

## Requisição de embalagem (PCP · almoxarifado · comprador)
Feitos em 17/12/2026 a pedido do dono. Ele vai pedir alterações na tela da requisição e, depois, **os mesmos manuais
atualizados** (mesmo formato: um PDF por pessoa, passo a passo, print de cada tela com números vermelhos de onde clicar).

```bash
bash ferramentas/manuais/gerar_manuais.sh <pasta-de-saída> "Nome do PCP,Nome do almoxarifado,Nome do comprador"
```
- `REF=origin/main` (padrão): manual da versão NO AR. `REF=HEAD`: versão do ramo atual (para conferir antes de publicar).
- Os nomes das pessoas vêm só pela linha de comando (o dono diz quem são). Nada de nomes no repositório.
- Saída: 3 PDFs + `fotos/` (19 prints). **Conferir cada foto antes de entregar** (marcações no lugar certo).
- Entregar ao dono pela pasta do projeto (fora do git, ex.: `manuais-requisicao/` no `.git/info/exclude`):
  arquivo no rascunho do Claude não baixou no app do dono em 17/12.

Arquivos:
- `requisicao-prints.cjs`: o roteiro (quem entra, onde clica, o que digita) e as marcações numeradas.
- `requisicao-pdf.cjs`: os textos de cada passo (lista `MANUAIS`) e o visual do PDF.
- `gerar_manuais.sh`: monta a cópia do site em modo demonstração, sobe um servidor local e roda os dois.

Quando a tela mudar: ajustar o roteiro e os textos juntos (o número do passo no texto = o número vermelho no print).
