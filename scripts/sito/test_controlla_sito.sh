#!/usr/bin/env bash
# Prova del controllo sul link a mobile.yml in scripts/sito/controlla_sito.py, con una copia di site/
# in una cartella temporanea (il sito vero non si tocca). Serve solo bash, sed e python3.
# Uso: bash scripts/sito/test_controlla_sito.sh (da qualunque cartella).
set -euo pipefail

RADICE="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$RADICE/scripts/sito/controlla_sito.py"
command -v python3 >/dev/null || { echo "manca python3"; exit 1; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
ok() { echo "  ✓ $*"; }
ko() { echo "  ✗ $*"; exit 1; }

# Il link giusto com'è oggi in site/index.html; ogni caso lo sostituisce con un'altra query.
GIUSTO='?query=branch%3Amain+event%3Apush+is%3Asuccess'
grep -qF "actions/workflows/mobile.yml$GIUSTO" "$RADICE/site/index.html" || ko "in site/index.html il link a mobile.yml non è più quello atteso"

# $1 = nuova query (può essere vuota); copia site/ in $W/s e la mette nel link
prepara() {
  rm -rf "${W:?}/s"; cp -R "$RADICE/site" "$W/s"
  local nuova="${1//&/\\&}"  # in sed «&» nel testo nuovo vorrebbe dire «quello trovato»
  sed -i "s|actions/workflows/mobile.yml$GIUSTO|actions/workflows/mobile.yml$nuova|" "$W/s/index.html"
  grep -qF "actions/workflows/mobile.yml$1\"" "$W/s/index.html" || ko "la sostituzione nel link non è riuscita ($1)"
}
lancia() { RC=0; OUT="$(python3 -I "$SCRIPT" "$W/s" 2>&1)" || RC=$?; }
blocca() {
  prepara "$1"; lancia
  [ "$RC" != 0 ] || ko "uscita 0, doveva bloccare «$1»: $OUT"
  grep -qF "il link a mobile.yml deve mostrare solo le build di main" <<<"$OUT" || ko "manca il messaggio sul link per «$1»: $OUT"
}
passa() {
  prepara "$1"; lancia
  [ "$RC" = 0 ] || ko "uscita $RC, doveva passare «$1»: $OUT"
}

echo "1. Il sito com'è passa"
RC=0; OUT="$(python3 -I "$SCRIPT" "$RADICE/site" 2>&1)" || RC=$?
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
ok "passa"

echo "2. Link senza filtro o con un altro ramo"
blocca ""
blocca "?query=event%3Apush"
blocca "?query=branch%3Amain_claude+event%3Apush"
blocca "?query=branch%3Amain_claude"
blocca "?query=branch%3Amain-x"
blocca "?query=branch%3Amain.x"
blocca "?query=branch%3Amainx"
blocca "?query=branch%3Adevelop"
ok "senza filtro, main_claude, main-x, main.x, mainx e altri rami bloccano"

echo "3. Ramo con la barra scritta in percento"
blocca "?query=branch%3Amain%2Ffoo"
blocca "?query=branch%3Amain%5Fclaude+event%3Apush"
blocca "?query=branch%3Amain%252Ffoo"
ok "main%2F…, main%5F… e main%25… bloccano"

echo "4. Varianti valide"
passa "?query=branch%3Amain"
passa "?query=branch%3Amain+is%3Asuccess"
passa "?query=event%3Apush+branch%3Amain"
passa "?query=branch%3Amain&x=1"
ok "il filtro su main passa, anche in fondo alla query o prima di &"

echo "Tutto ok"
