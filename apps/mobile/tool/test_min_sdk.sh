#!/usr/bin/env bash
# Prova di tool/min_sdk.py su un modello di build.gradle.kts e su copie rovinate: sostituzione,
# idempotenza, errori chiari con il file intatto, a capo di Windows.
# Serve solo bash e python3. Uso: bash tool/test_min_sdk.sh (da qualunque cartella).
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/min_sdk.py"
command -v python3 >/dev/null || { echo "manca python3"; exit 1; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
ok() { echo "  ✓ $*"; }
ko() { echo "  ✗ $*"; exit 1; }
# Fuori da GitHub Actions (prefisso «ERRORE: »); uscita in $OUT, codice in $RC.
patch() { RC=0; OUT="$(env -u GITHUB_ACTIONS python3 -I "$SCRIPT" "$1" 2>&1)" || RC=$?; }

ORIG="$W/originale.gradle.kts"
cat > "$ORIG" <<'GRADLE'
android {
    namespace = "it.lorenzomp7.dressit"
    compileSdk = flutter.compileSdkVersion

    defaultConfig {
        applicationId = "it.lorenzomp7.dressit"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
    }
}
GRADLE

echo "1. Sostituzione"
F="$W/1.gradle.kts"; cp "$ORIG" "$F"
patch "$F"
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
[ "$(grep -c '^        minSdk = 26$' "$F")" = 1 ] || ko "manca «minSdk = 26» con il rientro giusto"
grep -q 'flutter.minSdkVersion' "$F" && ko "c'è ancora flutter.minSdkVersion"
[ "$(wc -l < "$F")" = "$(wc -l < "$ORIG")" ] || ko "il numero di righe è cambiato"
ok "minSdk = 26 al posto di flutter.minSdkVersion"

echo "2. Secondo passaggio"
cp "$F" "$W/2.gradle.kts"
patch "$W/2.gradle.kts"
[ "$RC" = 0 ] || ko "seconda passata: uscita $RC: $OUT"
cmp -s "$F" "$W/2.gradle.kts" || ko "la seconda passata ha cambiato il file"
grep -q 'già 26' <<<"$OUT" || ko "manca il messaggio «già 26»: $OUT"
ok "file invariato"

echo "3. Altro valore"
sed 's/minSdk = flutter.minSdkVersion/minSdk = 21/' "$ORIG" > "$W/3.gradle.kts"
patch "$W/3.gradle.kts"
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
cmp -s "$W/3.gradle.kts" "$F" || ko "il valore 21 non è diventato 26"
ok "21 portato a 26"

echo "4. Riga mancante"
grep -v 'minSdk' "$ORIG" > "$W/4.gradle.kts"
cp "$W/4.gradle.kts" "$W/4.prima"
patch "$W/4.gradle.kts"
[ "$RC" != 0 ] || ko "uscita 0 senza la riga minSdk"
grep -q 'compare 0 volte' <<<"$OUT" || ko "messaggio non chiaro: $OUT"
grep -q '^ERRORE: ' <<<"$OUT" || ko "manca il prefisso «ERRORE: »: $OUT"
cmp -s "$W/4.gradle.kts" "$W/4.prima" || ko "il file è stato cambiato"
ok "errore chiaro e file invariato"

echo "5. Riga doppia"
sed '/minSdk = /p' "$ORIG" > "$W/5.gradle.kts"
cp "$W/5.gradle.kts" "$W/5.prima"
patch "$W/5.gradle.kts"
[ "$RC" != 0 ] || ko "uscita 0 con due righe minSdk"
grep -q 'compare 2 volte' <<<"$OUT" || ko "messaggio non chiaro: $OUT"
cmp -s "$W/5.gradle.kts" "$W/5.prima" || ko "il file è stato cambiato"
ok "errore con due righe e file invariato"

echo "6. A capo di Windows (CRLF)"
sed 's/$/\r/' "$ORIG" > "$W/6.gradle.kts"
patch "$W/6.gradle.kts"
[ "$RC" = 0 ] || ko "uscita $RC con CRLF: $OUT"
grep -q $'^        minSdk = 26\r$' "$W/6.gradle.kts" || ko "con CRLF manca «minSdk = 26» con CR"
[ "$(grep -c $'\r$' "$W/6.gradle.kts")" = "$(wc -l < "$W/6.gradle.kts")" ] || ko "con CRLF qualche riga è finita solo con LF"
cp "$W/6.gradle.kts" "$W/6.prima"
patch "$W/6.gradle.kts"
cmp -s "$W/6.gradle.kts" "$W/6.prima" || ko "con CRLF la seconda passata ha cambiato il file"
ok "CRLF mantenuto, idempotente"

echo "7. Dentro GitHub Actions"
RC=0; OUT="$(GITHUB_ACTIONS=true python3 -I "$SCRIPT" "$W/4.gradle.kts" 2>&1)" || RC=$?
[ "$RC" != 0 ] || ko "uscita 0 senza la riga minSdk"
grep -q '^::error::' <<<"$OUT" || ko "manca il prefisso ::error:: con GITHUB_ACTIONS=true"
ok "errore come annotazione ::error::"

echo "Tutto ok"
