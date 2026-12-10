#!/usr/bin/env bash
# Prepara la cartella android/ dell'app (non è nella repo): la genera con flutter create, poi mette
# nome «DressIt», il permesso di usare Internet anche nella versione release, la posizione approssimativa
# (ACCESS_COARSE_LOCATION; quella precisa è rimossa con tools:node="remove") e l'icona di DressIt.
# Con tool/firma_release.py la release si firma con la chiave fissa di DressIt (variabili DRESSIT_KEY*
# o android/key.properties), così ogni APK si installa come aggiornamento sopra il precedente.
# Con tool/min_sdk.py il minSdk è 26 (Android 8.0), non quello predefinito di Flutter.
# Spegne il backup automatico di Android (allowBackup, fullBackupContent, dataExtractionRules che
# escludono tutto): i dati di DressIt escono dal telefono solo con il backup cifrato dell'app, come dice
# l'informativa sulla privacy (site/privacy/).
# Uso: bash tool/prepara_android.sh (dalla cartella apps/mobile o da qualunque altra).
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -f android/app/src/main/AndroidManifest.xml ]; then
  # file già presenti (lib/, test/widget_test.dart, pubspec.yaml) restano com'erano
  flutter create --platforms=android --org it.lorenzomp7 --project-name dressit --no-pub .
fi
python3 - <<'PY'
import re
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()
s = re.sub(r'android:label="[^"]*"', 'android:label="DressIt"', s, count=1)
if 'android.permission.INTERNET' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
# Posizione: solo approssimativa (ACCESS_COARSE_LOCATION), per il meteo, come dice site/privacy/. Quella
# precisa (ACCESS_FINE_LOCATION) non serve e non deve entrare nell'APK nemmeno dal manifest di una libreria:
# tools:node="remove" la toglie in fase di unione dei manifest.
if 'xmlns:tools=' not in s:
    s = s.replace('<manifest', '<manifest xmlns:tools="http://schemas.android.com/tools"', 1)
if 'android.permission.ACCESS_COARSE_LOCATION' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>\n    <application', 1)
s = re.sub(r'\n?[ \t]*<uses-permission\s+android:name="android\.permission\.ACCESS_FINE_LOCATION"[^>]*/>', '', s)
s = s.replace('<application', '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" tools:node="remove"/>\n    <application', 1)
# niente backup automatico di Android: attributi messi (o corretti) nel tag <application>
def senza_backup(m):
    tag = m.group(0)
    for nome, valore in (('allowBackup', 'false'), ('fullBackupContent', 'false'),
                         ('dataExtractionRules', '@xml/data_extraction_rules')):
        attributo = f'android:{nome}="{valore}"'
        tag, trovati = re.subn(rf'android:{nome}="[^"]*"', attributo, tag)
        if not trovati:
            tag = tag.replace('<application', f'<application\n        {attributo}', 1)
    return tag
s = re.sub(r'<application\b[^>]*>', senza_backup, s, count=1)
open(p, 'w', encoding='utf-8').write(s)
PY
mkdir -p android/app/src/main/res/xml
cat > android/app/src/main/res/xml/data_extraction_rules.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<!-- Generato da tool/prepara_android.sh: nessun dato di DressIt nel backup su cloud di Android né nel
     trasferimento da un telefono all'altro (Android 12 e successivi). I dati escono dal telefono solo
     con il backup cifrato dell'app. -->
<data-extraction-rules>
    <cloud-backup>
        <exclude domain="root" path="." />
        <exclude domain="file" path="." />
        <exclude domain="database" path="." />
        <exclude domain="sharedpref" path="." />
        <exclude domain="external" path="." />
        <exclude domain="device_root" path="." />
        <exclude domain="device_file" path="." />
        <exclude domain="device_database" path="." />
        <exclude domain="device_sharedpref" path="." />
    </cloud-backup>
    <device-transfer>
        <exclude domain="root" path="." />
        <exclude domain="file" path="." />
        <exclude domain="database" path="." />
        <exclude domain="sharedpref" path="." />
        <exclude domain="external" path="." />
        <exclude domain="device_root" path="." />
        <exclude domain="device_file" path="." />
        <exclude domain="device_database" path="." />
        <exclude domain="device_sharedpref" path="." />
    </device-transfer>
</data-extraction-rules>
XML
grep -q 'android:label="DressIt"' android/app/src/main/AndroidManifest.xml
grep -q 'android.permission.INTERNET' android/app/src/main/AndroidManifest.xml
grep -q 'xmlns:tools="http://schemas.android.com/tools"' android/app/src/main/AndroidManifest.xml
grep -q '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>' android/app/src/main/AndroidManifest.xml
grep -q '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" tools:node="remove"/>' android/app/src/main/AndroidManifest.xml
grep -q 'android:allowBackup="false"' android/app/src/main/AndroidManifest.xml
grep -q 'android:fullBackupContent="false"' android/app/src/main/AndroidManifest.xml
grep -q 'android:dataExtractionRules="@xml/data_extraction_rules"' android/app/src/main/AndroidManifest.xml
grep -q '<cloud-backup>' android/app/src/main/res/xml/data_extraction_rules.xml
python3 tool/min_sdk.py android/app/build.gradle.kts
grep -q 'minSdk = 26' android/app/build.gradle.kts
python3 tool/firma_release.py android/app/build.gradle.kts
grep -q 'firma-dressit v1' android/app/build.gradle.kts
flutter pub get
dart run flutter_launcher_icons
