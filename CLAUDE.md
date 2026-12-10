@AGENTS.md

## Istruzioni specifiche per Claude Code

AGENTS.md (importato sopra) vale per tutti gli agenti; qui solo ciò che riguarda Claude Code.

### Metodo di lavoro

- Un compito per sessione. Tra un compito e il successivo usa `/clear`.
- Modifiche su più file o di architettura: prima plan mode, fai approvare il piano, poi implementa.
- Prima di modificare leggi i file coinvolti e i test esistenti. Niente refactor non richiesti.
- Ogni cambio di comportamento va con un test; esegui la verifica standard di AGENTS.md.
- Alla fine riporta: cosa è cambiato, comandi eseguiti con esito, cosa resta da fare.
- Subagenti solo se l'utente lo chiede. Il suo metodo è `/sviluppa <compito>` (`.claude/commands/sviluppa.md`): architect → developer → qa-tester → reviewer (`.claude/agents/`), quattro ruoli separati con revisione indipendente, senza saltarne nessuno per fare prima.

### Ambiente (sessioni cloud)

- All'avvio di ogni sessione cloud `.claude/hooks/session_start.sh` scarica il submodule `tools/agent-skills` (skill), esegue `npm ci` per API e web (vecchia 1.x) e avvia in background l'installazione di Flutter stable con `flutter pub get` in `apps/mobile` (`.claude/hooks/installa_flutter.sh`). Il messaggio iniziale della sessione riporta l'esito.
- Prima di usare Flutter in una sessione cloud: `bash .claude/hooks/wait_setup.sh flutter-sdk`. Se l'installazione fallisce (per esempio perché la rete della sessione non raggiunge i server di Flutter), dillo invece di dare per buoni analyze e test.
- In GitHub Codespaces l'ambiente è in `.devcontainer/` (Flutter, Node 22, Claude Code). I crediti API mensili della Console (inclusi nel piano Max) non coprono le sessioni interattive di Claude Code, ma coprono `claude -p` con una chiave API: per usarli il proprietario lancia `bash .claude/crediti.sh "compito"` (e `-c "…"` per continuare), con la chiave nel Codespaces secret `ANTHROPIC_CREDITI_KEY`. In quelle esecuzioni commit, push e `gh` sono bloccati.
- Se qualcosa manca, i dettagli sono in `.claude/hooks/.state/session-setup.log`; per ripetere la preparazione: `CLAUDE_SETUP_FORCE=1 bash .claude/hooks/session_start.sh`.

### Hook automatici (`.claude/settings.json`)

- Gli hook partono tramite `.claude/hooks/run.sh`, che usa il primo Python 3.9+ disponibile (`python3`, `python` o `py`). Se Python manca vengono saltati senza bloccare.
- Dopo ogni modifica un controllo rapido del file (sintassi, nomi non definiti, JSON/YAML validi). Se segnala un errore, correggilo subito.
- Prima di chiudere il turno partono le verifiche dei file modificati (`.claude/hooks/verify.json`): `flutter analyze --no-fatal-infos` e `flutter test` se hai toccato `apps/mobile`; typecheck e test dell'API o typecheck della web app solo se hai toccato quelle cartelle. Un passo il cui ambiente non è pronto (Flutter non installato, dipendenze mancanti) viene saltato con un avviso. Se falliscono correggi, oppure spiega perché il problema non dipende dalle tue modifiche. Per disattivarli in una sessione: `CLAUDE_SKIP_STOP_TESTS=1`.

### Skill

- Le 5 procedure indicate in AGENTS.md sono in `.claude/skills/`, collegate al submodule `tools/agent-skills` che l'avvio della sessione scarica in automatico.
- `.claude/skills/gemini-api-dev` è una copia della skill ufficiale di Google (Apache-2.0, origine in `SOURCE.md`): serve solo per modifiche alla vecchia API (`apps/api/src/services/ai.ts`), come dice AGENTS.md.

### Server MCP

- `rea` ([REA](https://github.com/morluto/rea) di morluto, MIT, 6.10.1) è dichiarato in `.mcp.json`
  (`node .claude/rea/rea.mjs`, uguale su Linux, macOS e Windows) e attivo in `.claude/settings.json`:
  in ogni sessione Claude Code su questa repo, nel cloud e sul PC, ci sono i suoi 61 strumenti per gli
  APK (famiglie `android,apktool,artifact,adb,flutter`: manifest, firma, risorse, classi, Flutter, adb).
  JADX e Apktool li installa `.claude/rea/installa.sh` (nel cloud parte da solo all'avvio della
  sessione; prima della prima analisi `bash .claude/rea/installa.sh --attendi`) o, sul PC Windows,
  `.claude\rea\installa-windows.ps1`, che registra REA anche in Claude Desktop. Come usarlo: skill
  `rea`. Controllo: `node .claude/rea/check.mjs [file.apk]`.
- Gli altri server non partono nel cloud: Playwriter richiede il Chrome dell'utente con l'estensione, Vibetest la chiave Google, container-use Docker. Sono in `.mcp.optional.json` solo per un uso locale. Playwriter e Vibetest servono per la vecchia web app; i controlli nel browser girano nelle GitHub Actions delle pull request.
