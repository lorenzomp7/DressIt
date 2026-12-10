#!/usr/bin/env bash
# Installa Flutter stable (lo stesso canale della CI «App Android») in ${FLUTTER_HOME:-~/flutter}
# e scarica le dipendenze dell'app (apps/mobile). Lo lancia session_start.sh in background nelle
# sessioni cloud; si può anche eseguire a mano. Scrive ready/failed in $STATUS_FILE se impostato.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FLUTTER_HOME="${FLUTTER_HOME:-$HOME/flutter}"
esito() { if [ -n "${STATUS_FILE:-}" ]; then echo "$1" > "$STATUS_FILE"; fi; }
trap 'esito failed' ERR
set -e
if [ ! -x "$FLUTTER_HOME/bin/flutter" ]; then
  rm -rf "$FLUTTER_HOME"   # resto di un clone interrotto
  git clone --depth 1 -b stable https://github.com/flutter/flutter.git "$FLUTTER_HOME"
fi
export PATH="$FLUTTER_HOME/bin:$PATH"
flutter config --no-analytics >/dev/null
flutter --version
(cd "$ROOT/apps/mobile" && flutter pub get)
esito ready
echo "Flutter pronto: $FLUTTER_HOME/bin"
