#!/bin/bash
# =====================================================================
# MANUAIS DA REQUISIÇÃO DE EMBALAGEM (PCP · almoxarifado · comprador)
# Gera os prints (modo demonstração) e os 3 PDFs com o passo a passo e os números de onde clicar.
#
# uso:  bash ferramentas/manuais/gerar_manuais.sh <pasta-de-saída> ["Nome PCP,Nome almox,Nome comprador"]
#   REF=origin/main  (padrão) → manual da versão que está NO AR; REF=HEAD → versão do ramo atual (antes de publicar)
#
# Os nomes das pessoas vêm só pela linha de comando (o repositório é público: nada de nomes aqui).
# Quando a tela da requisição mudar: ajustar os passos em requisicao-prints.cjs (cliques e marcações)
# e os textos em requisicao-pdf.cjs (MANUAIS), rodar de novo e conferir cada foto antes de entregar.
# Precisa: node + playwright (já instalados no ambiente do Claude Code), python3, git.
# =====================================================================
set -euo pipefail
[ $# -ge 1 ] || { echo 'uso: bash ferramentas/manuais/gerar_manuais.sh <pasta-de-saída> ["Nome PCP,Nome almox,Nome comprador"]'; exit 1; }
AQUI=$(cd "$(dirname "$0")" && pwd)
RAIZ=$(cd "$AQUI/../.." && pwd)
SAIDA=$(realpath -m "$1"); NOMES="${2:-}"; REF="${REF:-origin/main}"
TMP=$(mktemp -d); SITE="$TMP/site"; mkdir -p "$SITE" "$SAIDA/fotos"
rm -f "$SAIDA"/fotos/*.png

# 1) cópia do site na versão pedida, em modo demonstração
[ "$REF" = "origin/main" ] && git -C "$RAIZ" fetch -q origin main
git -C "$RAIZ" archive "$REF" | tar -x -C "$SITE"
sed -i "s/MODO: 'supabase'/MODO: 'demo'/" "$SITE/config.js"
cat >> "$SITE/js/demo.js" <<'X'
// ---- só na cópia dos manuais (nunca no site) ----
export async function _q(login, sql) {
  const b = await abrir();
  if (!login) { return (await b.query(sql)).rows; }
  const id = (await b.query('select user_id from perfis where usuario=$1', [login])).rows[0].user_id;
  return b.transaction(async (tx) => { await tx.query("select set_config('request.jwt.claim.sub',$1,true)", [id]); return (await tx.query(sql)).rows; });
}
export async function _uid(login) { const b = await abrir(); return (await b.query('select user_id from perfis where usuario=$1', [login])).rows[0].user_id; }
X

# 2) servidor local só enquanto gera
PORTA=$((8200 + RANDOM % 600))
python3 -m http.server "$PORTA" --bind 127.0.0.1 --directory "$SITE" >/dev/null 2>&1 &
SRV=$!; trap 'kill $SRV 2>/dev/null; rm -rf "$TMP"' EXIT
for _ in $(seq 1 30); do curl -s -o /dev/null "http://127.0.0.1:$PORTA/index.html" && break; sleep 0.5; done

# 3) prints e PDFs
node "$AQUI/requisicao-prints.cjs" "$SAIDA/fotos" "http://127.0.0.1:$PORTA/index.html"
node "$AQUI/requisicao-pdf.cjs" "$SAIDA" "$NOMES"
echo "Pronto: $SAIDA (PDFs) e $SAIDA/fotos (prints). Confira as fotos antes de entregar."
