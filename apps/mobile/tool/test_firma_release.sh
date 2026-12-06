#!/usr/bin/env bash
# Prova di tool/firma_release.py sul build.gradle.kts vero di flutter create e su copie rovinate:
# patch, idempotenza, errori chiari se il modello di Flutter cambia, a capo di Windows.
# Serve solo bash e python3. Uso: bash tool/test_firma_release.sh (da qualunque cartella).
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/firma_release.py"
command -v python3 >/dev/null || { echo "manca python3"; exit 1; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
ok() { echo "  ✓ $*"; }
ko() { echo "  ✗ $*"; exit 1; }
# Lancia lo script fuori da GitHub Actions (prefisso «ERRORE: »): in CI gli errori attesi dai casi
# sotto non devono diventare annotazioni ::error:: del job. Mette l'uscita in $OUT e il codice in $RC.
patch() { RC=0; OUT="$(env -u GITHUB_ACTIONS python3 -I "$SCRIPT" "$1" 2>&1)" || RC=$?; }
# Righe uguali alla riga di aggancio (spazi a parte, \r compreso)
aggancio() { python3 -I -c 'import sys
print(sum(r.strip() == "signingConfig = signingConfigs.getByName(\"debug\")" for r in open(sys.argv[1], encoding="utf-8")))' "$1"; }
graffe() { python3 -I -c 'import sys; t = open(sys.argv[1], encoding="utf-8").read(); print(t.count("{") - t.count("}"))' "$1"; }

# Modello vero: packages/flutter_tools/templates/app/android-kotlin.tmpl/app/build.gradle.kts.tmpl di
# Flutter stable (https://raw.githubusercontent.com/flutter/flutter/stable/...), scaricato il 06/12/2026,
# con {{androidIdentifier}} reso come fa flutter create --org it.lorenzomp7 --project-name dressit.
ORIG="$W/originale.gradle.kts"
cat > "$ORIG" <<'GRADLE'
plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "it.lorenzomp7.dressit"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "it.lorenzomp7.dressit"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
GRADLE
[ "$(aggancio "$ORIG")" = 1 ] || ko "il modello di prova non ha una sola riga di aggancio"

echo "1. Patch del modello di flutter create"
F="$W/1.gradle.kts"; cp "$ORIG" "$F"
patch "$F"
[ "$RC" = 0 ] || ko "uscita $RC: $OUT"
[ "$(grep -c 'firma-dressit v1' "$F")" = 1 ] || ko "la marca «firma-dressit v1» non c'è una volta sola"
[ "$(aggancio "$F")" = 0 ] || ko "la riga di aggancio è ancora nel file"
grep -qF 'signingConfigs.maybeCreate("dressit")' "$F" || ko "manca signingConfigs.maybeCreate(\"dressit\")"
grep -qx '            val chiave: Properties = Properties()' "$F" || ko "il blocco non ha il rientro di release { }"
[ "$(graffe "$F")" = "$(graffe "$ORIG")" ] || ko "graffe sbilanciate: $(graffe "$F") contro $(graffe "$ORIG")"
ok "blocco al posto della riga di debug, rientro e graffe a posto"
# AGP 9 ombreggia «java» dentro release { }: Properties arriva da un'import in riga 1, mai java.util. nel blocco
[ "$(grep -c '^import java\.util\.Properties' "$F")" = 1 ] || ko "l'import di Properties non c'è una volta sola"
head -n 1 "$F" | grep -q '^import java\.util\.Properties //' || ko "l'import non è in riga 1"
[ "$(grep -c 'java\.util\.' "$F")" = 1 ] || ko "nel blocco c'è ancora java.util."
grep -qF 'val chiave: Properties = Properties()' "$F" || ko "manca val chiave: Properties = Properties()"
{ echo 'import java.util.Properties'; cat "$ORIG"; } > "$W/1b.gradle.kts"
patch "$W/1b.gradle.kts"
[ "$RC" = 0 ] || ko "con l'import già presente: uscita $RC: $OUT"
[ "$(grep -c '^import java\.util\.Properties' "$W/1b.gradle.kts")" = 1 ] || ko "import duplicato"
ok "import di java.util.Properties una sola volta, in riga 1"

echo "2. Idempotenza"
cp "$F" "$W/2.gradle.kts"
patch "$W/2.gradle.kts"
[ "$RC" = 0 ] || ko "seconda passata: uscita $RC: $OUT"
cmp -s "$F" "$W/2.gradle.kts" || ko "la seconda passata ha cambiato il file"
grep -q 'già configurata' <<<"$OUT" || ko "manca il messaggio «già configurata»: $OUT"
ok "seconda passata senza cambiamenti"

echo "3. Riga di aggancio sparita"
grep -vF 'signingConfig = signingConfigs.getByName("debug")' "$ORIG" > "$W/3.gradle.kts"
cp "$W/3.gradle.kts" "$W/3.prima"
patch "$W/3.gradle.kts"
[ "$RC" != 0 ] || ko "uscita 0 senza riga di aggancio"
grep -q 'modello di flutter create è cambiato' <<<"$OUT" || ko "messaggio non chiaro: $OUT"
grep -q '^ERRORE: ' <<<"$OUT" || ko "fuori da GitHub Actions manca il prefisso «ERRORE: »: $OUT"
cmp -s "$W/3.gradle.kts" "$W/3.prima" || ko "il file è stato cambiato"
ok "errore chiaro e file invariato"

echo "4. Riga di aggancio doppia"
sed '/signingConfig = signingConfigs.getByName("debug")/p' "$ORIG" > "$W/4.gradle.kts"
[ "$(aggancio "$W/4.gradle.kts")" = 2 ] || ko "la copia di prova non ha due righe di aggancio"
patch "$W/4.gradle.kts"
[ "$RC" != 0 ] || ko "uscita 0 con due righe di aggancio"
grep -q 'compare 2 volte' <<<"$OUT" || ko "messaggio non chiaro: $OUT"
ok "errore con due righe di aggancio"

echo "5. File che non c'è (android/ di un Flutter vecchio, in Groovy)"
patch "$W/non-esiste.gradle.kts"
[ "$RC" != 0 ] || ko "uscita 0 con un file che non c'è"
grep -q 'Flutter vecchio' <<<"$OUT" || ko "messaggio non chiaro: $OUT"
ok "errore che parla di Flutter vecchio"

echo "6. Firma di una versione precedente dello script"
{ echo '// firma-dressit v0'; cat "$ORIG"; } > "$W/6.gradle.kts"
cp "$W/6.gradle.kts" "$W/6.prima"
patch "$W/6.gradle.kts"
[ "$RC" != 0 ] || ko "uscita 0 con la marca firma-dressit v0"
grep -q 'versione precedente' <<<"$OUT" || ko "messaggio non chiaro: $OUT"
cmp -s "$W/6.gradle.kts" "$W/6.prima" || ko "il file è stato cambiato"
ok "errore con la marca di un'altra versione"

echo "7. A capo di Windows (CRLF)"
sed 's/$/\r/' "$ORIG" > "$W/7.gradle.kts"
patch "$W/7.gradle.kts"
[ "$RC" = 0 ] || ko "uscita $RC con CRLF: $OUT"
grep -q 'firma-dressit v1' "$W/7.gradle.kts" || ko "manca la marca con CRLF"
[ "$(aggancio "$W/7.gradle.kts")" = 0 ] || ko "con CRLF la riga di aggancio è ancora nel file"
[ "$(grep -c $'\r$' "$W/7.gradle.kts")" = "$(wc -l < "$W/7.gradle.kts")" ] \
  || ko "con CRLF qualche riga è finita solo con LF"
head -n 1 "$W/7.gradle.kts" | grep -q $'^import java\\.util\\.Properties .*\r$' || ko "con CRLF l'import in riga 1 non finisce con CR"
ok "patch con CRLF, tutte le righe ancora in CRLF, import compreso"

echo "8. Dentro GitHub Actions"
RC=0; OUT="$(GITHUB_ACTIONS=true python3 -I "$SCRIPT" "$W/3.gradle.kts" 2>&1)" || RC=$?
[ "$RC" != 0 ] || ko "uscita 0 senza riga di aggancio"
grep -q '^::error::' <<<"$OUT" || ko "manca il prefisso ::error:: con GITHUB_ACTIONS=true"
ok "errore come annotazione ::error::"

echo "Tutto ok"
