#!/usr/bin/env bash
# Aspetta un'installazione avviata in background da session_start.sh (funzione background di
# session_lib.sh) e dice com'è andata. Uso: bash .claude/hooks/wait_setup.sh NOME  (es. flutter-sdk)
set -u
NAME="${1:?uso: wait_setup.sh NOME}"
STATE="$(cd "$(dirname "$0")" && pwd)/.state"
STATUS="$STATE/$NAME.status"
[ -f "$STATUS" ] || { echo "$NAME: nessuna installazione avviata (vedi .claude/hooks/session_start.sh)"; exit 1; }
for _ in $(seq 1 120); do
  case "$(cat "$STATUS")" in
    ready) echo "$NAME: pronto"; exit 0 ;;
    failed) echo "$NAME: installazione FALLITA, ultime righe di $STATE/$NAME.log:"; tail -n 20 "$STATE/$NAME.log"; exit 1 ;;
  esac
  if ! kill -0 "$(cat "$STATE/$NAME.pid" 2>/dev/null)" 2>/dev/null; then
    # l'installazione può aver finito proprio adesso: rileggi lo stato una volta
    [ "$(cat "$STATUS")" = ready ] && { echo "$NAME: pronto"; exit 0; }
    echo "$NAME: il processo non c'è più, ultime righe di $STATE/$NAME.log:"; tail -n 20 "$STATE/$NAME.log"; exit 1
  fi
  sleep 5
done
echo "$NAME: ancora in corso dopo 10 minuti, log in $STATE/$NAME.log"; exit 1
