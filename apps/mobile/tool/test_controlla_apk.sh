#!/usr/bin/env bash
# Prova di tool/controlla_apk.py con badging, elenco file e pubspec sintetici (nessun dato reale).
# Serve solo bash e python3. Uso: bash tool/test_controlla_apk.sh (da qualunque cartella).
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/controlla_apk.py"
command -v python3 >/dev/null || { echo "manca python3"; exit 1; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
ok() { echo "  ✓ $*"; }
ko() { echo "  ✗ $*"; exit 1; }

# Dati di partenza che passano. Ogni caso ne cambia uno solo.
base_badging() {
  cat <<'B'
package: name='it.lorenzomp7.dressit' versionCode='7' versionName='2.0.0-dev' platformBuildVersionName='15'
sdkVersion:'26'
targetSdkVersion:'36'
uses-permission: name='android.permission.INTERNET'
uses-permission: name='it.lorenzomp7.dressit.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'
application-label:'DressIt'
B
}
base_badging > "$W/badging.txt"
printf 'AndroidManifest.xml\nclasses.dex\nMETA-INF/com.android.version\nMETA-INF/androidx.core_core.version\nassets/flutter_assets/AssetManifest.bin\n' > "$W/file_apk.txt"
cat > "$W/pubspec.lock" <<'L'
packages:
  path:
    dependency: "direct main"
    description:
      name: path
      sha256: "0000"
      url: "https://pub.dev"
    source: hosted
    version: "1.9.0"
  sqflite:
    dependency: "direct main"
    description:
      name: sqflite
    source: hosted
    version: "2.4.0"
L
printf 'name: dressit\nversion: 2.0.0-dev+1\n' > "$W/pubspec.yaml"

# $1 = cartella con i quattro file; mette l'uscita in $OUT e il codice in $RC (fuori da GitHub Actions)
lancia() {
  RC=0
  OUT="$(env -u GITHUB_ACTIONS python3 -I "$SCRIPT" "$1/badging.txt" "$1/file_apk.txt" "$1/pubspec.lock" "$1/pubspec.yaml" 2>&1)" || RC=$?
}
# copia i dati base in $W/$1 e lascia modificare un file
caso() { rm -rf "${W:?}/$1"; mkdir "$W/$1"; cp "$W/badging.txt" "$W/file_apk.txt" "$W/pubspec.lock" "$W/pubspec.yaml" "$W/$1/"; }
blocca() { # $1 cartella, $2 testo atteso nel messaggio
  lancia "$W/$1"
  [ "$RC" != 0 ] || ko "uscita 0, doveva bloccare: $OUT"
  grep -qF "$2" <<<"$OUT" || ko "manca «$2» nel messaggio: $OUT"
  grep -q '^ERRORE: ' <<<"$OUT" || ko "manca il prefisso «ERRORE: »: $OUT"
}

echo "1. Solo INTERNET e DYNAMIC_RECEIVER"
lancia "$W"
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
ok "passa"

echo "2. CAMERA e ACCESS_COARSE_LOCATION"
caso 2
echo "uses-permission: name='android.permission.CAMERA'
uses-permission: name='android.permission.ACCESS_COARSE_LOCATION' maxSdkVersion='35'" >> "$W/2/badging.txt"
lancia "$W/2"
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
ok "passano"

echo "2b. I permessi di ML Kit e di Gemini Nano"
caso 2
echo "uses-permission: name='android.permission.ACCESS_NETWORK_STATE'
uses-permission: name='com.google.android.apps.aicore.service.BIND_SERVICE'" >> "$W/2/badging.txt"
lancia "$W/2"
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
ok "ACCESS_NETWORK_STATE e BIND_SERVICE di AICore passano"

echo "3. Permessi non ammessi"
for p in android.permission.WAKE_LOCK com.google.android.c2dm.permission.RECEIVE android.permission.ACCESS_FINE_LOCATION android.permission.READ_MEDIA_IMAGES com.google.android.gms.permission.AD_ID; do
  caso 3
  echo "uses-permission: name='$p'" >> "$W/3/badging.txt"
  blocca 3 "$p"
done
ok "WAKE_LOCK, c2dm.RECEIVE, FINE_LOCATION, READ_MEDIA_IMAGES e AD_ID bloccano col nome"

echo "4. uses-permission-sdk-23"
caso 4
echo "uses-permission-sdk-23: name='android.permission.READ_EXTERNAL_STORAGE'" >> "$W/4/badging.txt"
blocca 4 android.permission.READ_EXTERNAL_STORAGE
caso 4
echo "uses-permission-sdk-23: name='android.permission.CAMERA'" >> "$W/4/badging.txt"
blocca 4 uses-permission-sdk-23
ok "non ammesso, nemmeno per un permesso altrimenti ammesso"

echo "5. INTERNET mancante"
caso 5
grep -v 'permission.INTERNET' "$W/badging.txt" > "$W/5/badging.txt"
blocca 5 android.permission.INTERNET
ok "blocca"

echo "6. minSdk"
caso 6
sed "s/sdkVersion:'26'/sdkVersion:'24'/" "$W/badging.txt" > "$W/6/badging.txt"
blocca 6 "sdkVersion:'24'"
caso 6
grep -v '^sdkVersion' "$W/badging.txt" > "$W/6/badging.txt"
blocca 6 "minSdk"
ok "24 e sdkVersion assente bloccano"

echo "7. versionName"
caso 7
sed "s/versionName='2.0.0-dev'/versionName='1.0.0'/" "$W/badging.txt" > "$W/7/badging.txt"
blocca 7 "1.0.0"
ok "versionName diverso blocca"

echo "8. Librerie vietate in pubspec.lock"
for lib in firebase_analytics google_mobile_ads sentry_flutter facebook_app_events appsflyer_sdk firebase_crashlytics \
           mixpanel_flutter amplitude_flutter posthog_flutter onesignal_flutter adjust_sdk bugsnag_flutter \
           datadog_flutter_plugin appcenter unity_ads_plugin applovin_max; do
  caso 8
  printf '  %s:\n    dependency: "direct main"\n    source: hosted\n    version: "1.0.0"\n' "$lib" >> "$W/8/pubspec.lock"
  blocca 8 "$lib"
done
ok "bloccate col nome"

echo "9. File di librerie vietate nell'APK"
for f in META-INF/com.google.firebase_firebase-analytics.version META-INF/com.google.firebase_firebase-crashlytics.version \
         META-INF/com.google.android.gms_play-services-measurement.version META-INF/com.google.android.gms_play-services-ads.version; do
  caso 9
  echo "$f" >> "$W/9/file_apk.txt"
  blocca 9 "$f"
done
ok "META-INF di firebase-analytics, crashlytics, measurement e ads bloccano"

echo "9b. File firebase-iid e firebase-installations (pacchetto pub di ML Kit)"
for f in META-INF/com.google.firebase_firebase-iid.version META-INF/com.google.firebase_firebase-installations.version; do
  caso 9
  echo "$f" >> "$W/9/file_apk.txt"
  blocca 9 "$f"
done
ok "firebase-iid e firebase-installations bloccano"

echo "10. File di Firebase innocui (Google Sign-In)"
caso 10
printf 'META-INF/com.google.firebase_firebase-components.version\nMETA-INF/com.google.firebase_firebase-encoders.version\nMETA-INF/com.google.firebase_firebase-encoders-json.version\n' >> "$W/10/file_apk.txt"
lancia "$W/10"
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
ok "firebase-components e firebase-encoders passano"

echo "11. File che manca"
caso 11
rm "$W/11/pubspec.lock"
lancia "$W/11"
[ "$RC" != 0 ] || ko "uscita 0 con pubspec.lock mancante"
grep -q '^ERRORE: non riesco a leggere .*pubspec.lock' <<<"$OUT" || ko "messaggio non chiaro: $OUT"
grep -q 'Traceback' <<<"$OUT" && ko "c'è un traceback: $OUT"
ok "errore leggibile, senza traceback"

echo "12. Versione di pubspec.yaml tra virgolette"
caso 12
printf 'name: dressit\nversion: "2.0.0-dev+1"\n' > "$W/12/pubspec.yaml"
lancia "$W/12"
[ "$RC" = 0 ] || ko "uscita $RC con le virgolette doppie: $OUT"
printf "name: dressit\nversion: '2.0.0-dev+1'\n" > "$W/12/pubspec.yaml"
lancia "$W/12"
[ "$RC" = 0 ] || ko "uscita $RC con le virgolette singole: $OUT"
ok "virgolette doppie e singole"

echo "13. Dentro GitHub Actions"
caso 13
echo "META-INF/com.google.firebase_firebase-analytics.version" >> "$W/13/file_apk.txt"
RC=0; OUT="$(GITHUB_ACTIONS=true python3 -I "$SCRIPT" "$W/13/badging.txt" "$W/13/file_apk.txt" "$W/13/pubspec.lock" "$W/13/pubspec.yaml" 2>&1)" || RC=$?
[ "$RC" != 0 ] || ko "uscita 0"
grep -q '^::error::' <<<"$OUT" || ko "manca il prefisso ::error::"
RC=0; OUT="$(GITHUB_ACTIONS=true python3 -I "$SCRIPT" "$W/13/non-esiste.txt" "$W/13/file_apk.txt" "$W/13/pubspec.lock" "$W/13/pubspec.yaml" 2>&1)" || RC=$?
[ "$RC" != 0 ] || ko "uscita 0 con un file che manca"
grep -q '^::error::non riesco a leggere' <<<"$OUT" || ko "file mancante: manca ::error::: $OUT"
ok "errore come annotazione ::error::, anche con un file che manca"

echo "14. Nomi di pacchetto: «firebase» blocca, «facebookish» no"
caso 14
printf '  firebase:\n    dependency: "direct main"\n    source: hosted\n    version: "1.0.0"\n' >> "$W/14/pubspec.lock"
blocca 14 firebase
caso 14
printf '  facebookish:\n    dependency: "direct main"\n    source: hosted\n    version: "1.0.0"\n' >> "$W/14/pubspec.lock"
lancia "$W/14"
[ "$RC" = 0 ] || ko "«facebookish» non è una libreria di tracciamento nota e deve passare: $OUT"
ok "firebase blocca; facebookish passa (si bloccano solo i pacchetti Facebook noti)"

passa() { lancia "$W/$1"; [ "$RC" = 0 ] || ko "uscita $RC, doveva passare: $OUT"; }

echo "14b. Altri SDK di pubblicità e tracciamento, e nomi simili ma legittimi"
for lib in branch_sdk flutter_branch_sdk admob_flutter ironsource_mediation startapp_sdk appodeal_flutter adcolony_flutter; do
  caso 14
  printf '  %s:\n    dependency: "direct main"\n    source: hosted\n    version: "1.0.0"\n' "$lib" >> "$W/14/pubspec.lock"
  blocca 14 "$lib"
done
for lib in branch_x branching startup_kit ironclad adcolor_picker admob_ui; do
  caso 14
  printf '  %s:\n    dependency: "direct main"\n    source: hosted\n    version: "1.0.0"\n' "$lib" >> "$W/14/pubspec.lock"
  lancia "$W/14"
  [ "$RC" = 0 ] || ko "«$lib» non è una libreria vietata e deve passare: $OUT"
done
ok "i SDK noti bloccano; branch_x, branching e simili passano"

echo "15. Formato reale di aapt dump badging (righe in più)"
caso 11
cat >> "$W/11/badging.txt" <<'R'
uses-permission: name='android.permission.CAMERA' maxSdkVersion='35' usesPermissionFlags='neverForLocation'
uses-implied-permission: name='android.permission.READ_EXTERNAL_STORAGE' reason='requested WRITE_EXTERNAL_STORAGE'
uses-feature: name='android.hardware.camera' required='false'
supports-screens: 'small' 'normal' 'large' 'xlarge'
native-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'
R
passa 11
ok "maxSdkVersion, flag, implied-permission e altre righe non danno falsi allarmi"

echo "16. Nomi con prefisso simile"
for p in android.permission.ACCESS_COARSE_LOCATION_EXTRA android.permission.ACCESS_COARSE_LOCATIONS \
         android.permission.CAMERA2 android.permission.INTERNET.X android.permission.ACCESS_BACKGROUND_LOCATION \
         it.lorenzomp7.dressit.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION2 other.pkg.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION; do
  caso 12
  echo "uses-permission: name='$p'" >> "$W/12/badging.txt"
  blocca 12 "permesso non ammesso nell'APK: $p"
done
ok "il confronto è sul nome intero"

echo "17. A capo di Windows (CRLF) in tutti i file"
caso 13
for f in badging.txt file_apk.txt pubspec.lock pubspec.yaml; do sed -i 's/$/\r/' "$W/13/$f"; done
passa 13
sed -i "s/versionName='2.0.0-dev'/versionName='9.9.9'/" "$W/13/badging.txt"
blocca 13 "9.9.9"
ok "CRLF passa quando è giusto e blocca quando è sbagliato"

echo "18. Nomi vietati solo come sottostringa o fuori dall'elenco dei pacchetti"
caso 14
cat >> "$W/14/pubspec.lock" <<'L'
  analytics_free:
    dependency: transitive
    source: hosted
    version: "1.0.0"
L
# (analytics_free contiene «analytics»: la regola lo blocca di proposito, vedi sotto)
blocca 14 "analytics_free"
caso 14
cat > "$W/14/pubspec.lock" <<'L'
packages:
  path:
    dependency: "direct main"
    description:
      name: path
      url: "https://sentry.example/firebase_core/google_mobile_ads"
    source: hosted
    version: "1.9.0"
  sentinel_flutter_ui:
    dependency: transitive
    source: hosted
    version: "1.0.0"
  facebookish:
    dependency: transitive
    source: hosted
    version: "1.0.0"
  firebase:
    dependency: transitive
    source: hosted
    version: "1.0.0"
L
lancia "$W/14"
# «sentinel…» non è «sentry…»; «firebase» senza «_» blocca e «facebookish» no (caso 14)
echo "$OUT" | grep -qF sentinel_flutter_ui && ko "falso positivo su sentinel_flutter_ui: $OUT"
echo "$OUT" | grep -qF "firebase_core" && ko "ha letto l'URL e non il nome del pacchetto: $OUT"
ok "righe annidate e nomi simili non danno falsi positivi (analytics è bloccato per regola; facebookish no, vedi il caso 14)"

echo "19. versionName con + e -"
caso 15
sed "s/versionName='2.0.0-dev'/versionName='2.0.0-dev+1'/" "$W/badging.txt" > "$W/15/badging.txt"
blocca 15 "2.0.0-dev+1"
caso 15
sed "s/versionName='2.0.0-dev'/versionName='2.0.0-dev2'/" "$W/badging.txt" > "$W/15/badging.txt"
blocca 15 "2.0.0-dev2"
caso 15
printf 'version: 2.0.0+5\n' > "$W/15/pubspec.yaml"
blocca 15 "2.0.0-dev"
sed "s/versionName='2.0.0-dev'/versionName='2.0.0'/" "$W/badging.txt" > "$W/15/badging.txt"
passa 15
caso 15
printf 'name: x\n' > "$W/15/pubspec.yaml"
blocca 15 "riga version: non trovata"
ok "si confronta la parte prima del +, intera"

echo "20. minSdk con valori simili"
for v in 2 260 8 21 36; do
  caso 16
  sed "s/^sdkVersion:'26'/sdkVersion:'$v'/" "$W/badging.txt" > "$W/16/badging.txt"
  blocca 16 "minSdk"
done
caso 16
sed "/^sdkVersion/d; s/^targetSdkVersion:'36'/targetSdkVersion:'26'/" "$W/badging.txt" > "$W/16/badging.txt"
blocca 16 "minSdk"
ok "solo sdkVersion:'26' esatto passa (targetSdkVersion 26 da solo no)"

echo "21. Tutti i problemi insieme"
caso 17
: > "$W/17/badging.txt"
lancia "$W/17"
[ "$RC" != 0 ] || ko "badging vuoto: uscita 0"
for t in "manca il permesso android.permission.INTERNET" minSdk "versionName"; do
  grep -qF "$t" <<<"$OUT" || ko "manca «$t» con badging vuoto: $OUT"
done
ok "badging vuoto blocca con tutti i messaggi"

echo "22. Argomenti sbagliati"
RC=0; OUT="$(python3 -I "$SCRIPT" "$W/badging.txt" 2>&1)" || RC=$?
[ "$RC" != 0 ] || ko "uscita 0 con un solo argomento"
RC=0; OUT="$(python3 -I "$SCRIPT" "$W/non_esiste" "$W/file_apk.txt" "$W/pubspec.lock" "$W/pubspec.yaml" 2>&1)" || RC=$?
[ "$RC" != 0 ] || ko "uscita 0 con un file mancante"
ok "uscita con errore"

echo "23. Il passo del workflow"
WF="$(cd "$(dirname "$0")/../../.." && pwd)/.github/workflows/mobile.yml"
if [ -f "$WF" ]; then
  n_tool="$(grep -n 'tool/test_controlla_apk.sh' "$WF" | head -1 | cut -d: -f1)"
  n_prep="$(grep -n 'run: bash tool/prepara_android.sh' "$WF" | head -1 | cut -d: -f1)"
  n_build="$(grep -n 'run: flutter build apk' "$WF" | head -1 | cut -d: -f1)"
  n_ctrl="$(grep -n 'python3 tool/controlla_apk.py badging.txt file_apk.txt pubspec.lock pubspec.yaml' "$WF" | head -1 | cut -d: -f1)"
  n_firma="$(grep -n 'name: Controlla la firma dell' "$WF" | head -1 | cut -d: -f1)"
  for v in n_tool n_prep n_build n_ctrl n_firma; do [ -n "${!v}" ] || ko "nel workflow manca il passo $v"; done
  [ "$n_tool" -lt "$n_prep" ] && [ "$n_prep" -lt "$n_build" ] && [ "$n_build" -lt "$n_ctrl" ] && [ "$n_ctrl" -lt "$n_firma" ] \
    || ko "ordine dei passi sbagliato: test $n_tool, prepara $n_prep, build $n_build, controlli $n_ctrl, firma $n_firma"
  ok "test, prepara, build, controlli APK, firma: in quest'ordine"
else
  ok "workflow non trovato, passo saltato"
fi

echo "Tutto ok"
