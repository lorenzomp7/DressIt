// Legge l'output stream-json di `claude -p` (da .claude/crediti.sh) e lo mostra in modo leggibile:
// testi di Claude, strumenti usati (con i subagenti rientrati), permessi negati e costo finale.
import readline from "node:readline";

const rl = readline.createInterface({ input: process.stdin });
const breve = (s, n = 140) => {
  s = String(s ?? "").replace(/\s+/g, " ").trim();
  return s.length > n ? s.slice(0, n - 1) + "…" : s;
};
const descrivi = (nome, input = {}) => {
  if (nome === "Agent" || nome === "Task") return `subagente ${input.subagent_type ?? ""}: ${breve(input.description ?? input.prompt, 90)}`;
  if (nome === "Bash") return breve(input.command);
  if (input.file_path) return input.file_path;
  if (input.pattern) return input.pattern;
  return breve(JSON.stringify(input), 90);
};

let finito = false;
let ultimoCosto = null;
let ultimoTesto = "";
rl.on("line", (riga) => {
  let m;
  try { m = JSON.parse(riga); } catch { return; }
  const rientro = m.parent_tool_use_id ? "    │ " : "";
  if (m.type === "assistant") {
    for (const c of m.message?.content ?? []) {
      if (c.type === "text" && c.text.trim()) {
        // I testi dei subagenti li riporta il loro riepilogo: qui solo quelli della sessione principale.
        if (!rientro) { ultimoTesto = c.text.trim(); console.log("\n" + ultimoTesto + "\n"); }
      } else if (c.type === "tool_use") {
        console.log(`${rientro}→ ${c.name}: ${descrivi(c.name, c.input)}`);
      }
    }
  } else if (m.type === "result") {
    finito = true;
    if (m.is_error && String(m.result ?? "").trim() !== ultimoTesto) console.log(`\n!! Errore: ${m.result ?? m.subtype}`);
    if (m.is_error && /credit balance/i.test(String(m.result))) console.log("!! Crediti finiti o non validi per questo uso: controlla Spesa e utilizzo in Console.");
    if (m.subtype === "error_max_budget_usd") console.log("!! Raggiunto il tetto di spesa del comando (CREDITI_BUDGET).");
    for (const d of m.permission_denials ?? []) {
      console.log(`!! Bloccato (permesso): ${d.tool_name} ${descrivi(d.tool_name, d.tool_input)}`);
    }
    const costo = typeof m.total_cost_usd === "number" ? m.total_cost_usd.toFixed(2) : "?";
    if (costo === ultimoCosto) return; // secondo risultato uguale (subagente in background)
    ultimoCosto = costo;
    console.log(`\n== Fine · costo di questo comando: ${costo} USD · turni: ${m.num_turns ?? "?"}`);
    console.log("== Per rispondere o continuare: bash .claude/crediti.sh -c \"…\"");
  }
});
rl.on("close", () => {
  if (!finito) console.log("\n!! Claude Code si è fermato senza risultato finale (vedi i messaggi sopra).");
});
