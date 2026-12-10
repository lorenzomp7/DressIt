#!/usr/bin/env bash
# Eseguito una volta alla creazione del codespace.
set -u
cd "$(dirname "$0")/.."

echo "== Skill (submodule tools/agent-skills)"
git submodule update --init tools/agent-skills || echo "ATTENZIONE: submodule non scaricato"

echo "== Flutter stable (canale della CI «App Android»)"
if [ ! -x "$HOME/flutter/bin/flutter" ]; then
  git clone --depth 1 -b stable https://github.com/flutter/flutter.git "$HOME/flutter"
fi
export PATH="$HOME/flutter/bin:$PATH"
flutter config --no-analytics >/dev/null
flutter --version

echo "== Dipendenze dell'app"
(cd apps/mobile && flutter pub get)

echo "== Claude Code"
command -v claude >/dev/null || curl -fsSL https://claude.ai/install.sh | bash

echo
echo "Pronto. Verifica dell'app: cd apps/mobile && flutter analyze --no-fatal-infos && flutter test"
echo "Avvia Claude Code con: claude  (al primo avvio scegli 'Claude Console' per usare i crediti API)"
