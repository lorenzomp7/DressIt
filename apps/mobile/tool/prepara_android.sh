#!/usr/bin/env bash
# Prepara la cartella android/ dell'app (non è nella repo): la genera con flutter create, poi mette
# nome «DressIt», il permesso di usare Internet anche nella versione release e l'icona di DressIt.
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
open(p, 'w', encoding='utf-8').write(s)
PY
grep -q 'android:label="DressIt"' android/app/src/main/AndroidManifest.xml
grep -q 'android.permission.INTERNET' android/app/src/main/AndroidManifest.xml
flutter pub get
dart run flutter_launcher_icons
