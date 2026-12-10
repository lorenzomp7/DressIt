#!/usr/bin/env bash
# Eseguito una volta alla creazione del codespace.
set -u
cd "$(dirname "$0")/.."

echo "== Skill (submodule tools/agent-skills)"
git submodule update --init tools/agent-skills || echo "ATTENZIONE: submodule non scaricato"

echo "== Flutter stable e dipendenze dell'app (stesso script delle sessioni cloud)"
bash .claude/hooks/installa_flutter.sh

echo "== Claude Code"
command -v claude >/dev/null || curl -fsSL https://claude.ai/install.sh | bash

echo
echo "Pronto. Verifica dell'app: cd apps/mobile && flutter analyze --no-fatal-infos && flutter test"
echo "Avvia Claude Code con: claude  (al primo avvio scegli 'Claude Console' per usare i crediti API)"
