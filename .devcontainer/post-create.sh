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

echo "== Comando breve per i crediti API: crediti \"compito\""
grep -q "alias crediti=" ~/.bashrc 2>/dev/null || echo "alias crediti='bash $(pwd)/.claude/crediti.sh'" >> ~/.bashrc

echo
echo "Pronto. Verifica dell'app: cd apps/mobile && flutter analyze --no-fatal-infos && flutter test"
echo "Con i crediti API della Console: crediti \"compito\" (vedi .claude/crediti.sh). claude interattivo usa l'abbonamento."
