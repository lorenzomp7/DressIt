#!/usr/bin/env bash
# Usa i crediti API mensili della Console (inclusi nel piano Max) con Claude Code.
# Le sessioni interattive di Claude Code non sono coperte da quei crediti; `claude -p` con una
# chiave API sì. Questo script lancia `claude -p` con la chiave della Console, mostra man mano
# cosa fa e alla fine quanto ha speso.
#
#   bash .claude/crediti.sh "compito o domanda"        nuova conversazione
#   bash .claude/crediti.sh -c "risposta"              continua l'ultima (es. dopo il piano)
#
# Esempi:
#   bash .claude/crediti.sh "/sviluppa sostituisci material.dart deprecato con material_ui"
#   bash .claude/crediti.sh -c "piano approvato, procedi"
#   bash .claude/crediti.sh "leggi _locale/Piano.xlsx e dimmi le prime 3 modifiche per DressIt"
#
# La chiave: Codespaces secret ANTHROPIC_CREDITI_KEY (oppure `export ANTHROPIC_CREDITI_KEY=...`
# nel terminale). Si usa solo per questo comando: `claude` interattivo resta com'è.
# Variabili facoltative: CREDITI_MODELLO (default sonnet), CREDITI_BUDGET (USD per comando, default 15).
# Commit, push e gh sono bloccati: li fai tu dopo aver letto il riepilogo.
set -euo pipefail
QUI="$(cd "$(dirname "$0")" && pwd)"
cd "$QUI/.."

CONTINUA=()
if [ "${1:-}" = "-c" ]; then CONTINUA=(--continue); shift; fi
if [ $# -eq 0 ] || [ -z "$*" ]; then
  sed -n '6,13p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
fi

if [ -z "${ANTHROPIC_CREDITI_KEY:-}" ]; then
  echo "Manca la chiave API: aggiungi il Codespaces secret ANTHROPIC_CREDITI_KEY e riavvia il codespace,"
  echo "oppure, solo per questo terminale:  export ANTHROPIC_CREDITI_KEY=sk-ant-..."
  exit 1
fi
command -v claude >/dev/null || { echo "Claude Code non è installato (bash .devcontainer/post-create.sh)"; exit 1; }

PERMESSI=(
  Read Grep Glob Edit Write NotebookEdit Agent Task TodoWrite Skill WebSearch WebFetch
  "Bash(flutter:*)" "Bash(dart:*)" "Bash(cd:*)" "Bash(ls:*)" "Bash(cat:*)" "Bash(head:*)"
  "Bash(tail:*)" "Bash(grep:*)" "Bash(find:*)" "Bash(wc:*)" "Bash(mkdir:*)"
  "Bash(git status:*)" "Bash(git diff:*)" "Bash(git log:*)" "Bash(git show:*)"
  "Bash(python3:*)" "Bash(pip:*)" "Bash(pip3:*)" "Bash(bash .claude/hooks/wait_setup.sh:*)"
  "Bash(bash tool/*)" "Bash(bash apps/mobile/tool/*)" "Bash(bash scripts/*)"
  "Bash(sed:*)" "Bash(awk:*)" "Bash(sort:*)" "Bash(uniq:*)" "Bash(cut:*)" "Bash(tr:*)"
  "Bash(diff:*)" "Bash(echo:*)" "Bash(printf:*)" "Bash(stat:*)" "Bash(file:*)" "Bash(jq:*)"
  # Gli stessi script scritti con il percorso assoluto della repo (i subagenti a volte li scrivono così).
  "Bash(bash $(pwd)/.claude/hooks/wait_setup.sh:*)"
  "Bash(bash $(pwd)/tool/*)" "Bash(bash $(pwd)/apps/mobile/tool/*)" "Bash(bash $(pwd)/scripts/*)"
)
VIETATI=(
  "Bash(git push:*)" "Bash(git commit:*)" "Bash(git reset:*)" "Bash(git checkout:*)"
  "Bash(gh:*)" "Bash(rm -rf:*)"
)

echo "== Claude Code con i crediti API (modello ${CREDITI_MODELLO:-sonnet}, tetto ${CREDITI_BUDGET:-15} USD). Può richiedere diversi minuti."
ANTHROPIC_API_KEY="$ANTHROPIC_CREDITI_KEY" CLAUDE_CODE_AUTO_CONNECT_IDE=false \
  claude -p "$*" "${CONTINUA[@]}" \
    --model "${CREDITI_MODELLO:-sonnet}" \
    --max-budget-usd "${CREDITI_BUDGET:-15}" \
    --permission-mode acceptEdits \
    --allowedTools "${PERMESSI[@]}" \
    --disallowedTools "${VIETATI[@]}" \
    --output-format stream-json --verbose < /dev/null \
  | node "$QUI/crediti-output.mjs"
