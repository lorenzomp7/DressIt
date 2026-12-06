// La repo è pubblica: l'IP della VM sta solo nel secret VM_HOST (come in BoatRadar). Nessun file tracciato da git lo
// scrive, né come IP (al posto del secret o della variabile) né dentro un nome sslip.io; l'unico IP ammesso negli
// esempi è 130.61.10.20. Ogni workflow che costruisce un nome da VM_HOST (${VM_HOST//./-}) deve anche nasconderlo
// nei log con ::add-mask:: (deploy-backend.yml lo usa sempre).
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";

const ROOT = resolve(import.meta.dirname, "../../..");
const EXAMPLES = new Set(["130-61-10-20", "130.61.10.20"]);
// indirizzi locali e privati (database dei test, container) non sono l'IP della VM
const LOCAL = /^(127\.|0\.0\.0\.0$|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/;

test("l'IP della VM non è scritto nella repo: solo il secret VM_HOST", () => {
  const tracked = spawnSync("git", ["ls-files", "-z"], { cwd: ROOT, encoding: "utf8" });
  assert.equal(tracked.status, 0, "git ls-files");
  const files = tracked.stdout
    .split("\0")
    .filter((f) => /\.(ya?ml|md|ts|tsx|js|mjs|json|sh)$/.test(f) || f.endsWith("Dockerfile"))
    .filter((f) => !f.endsWith("package-lock.json") && existsSync(join(ROOT, f)));
  assert.ok(files.includes(".github/workflows/deploy-backend.yml"), "file da controllare");
  for (const f of files) {
    const text = readFileSync(join(ROOT, f), "utf8");
    for (const m of text.matchAll(/\b(\d{1,3}(?:-\d{1,3}){3})\.sslip\.io/g)) {
      assert.ok(EXAMPLES.has(m[1]), `${f}: nome sslip.io con un IP vero: usa il secret VM_HOST`);
    }
    for (const m of text.matchAll(/VM_HOST\s*[:=]\s*\$\{\{([^}]*)\}\}/g)) {
      assert.equal(m[1].trim(), "secrets.VM_HOST", `${f}: VM_HOST va preso solo dal secret, senza IP di riserva`);
    }
    if (f.startsWith(".github/workflows/")) {
      for (const m of text.matchAll(/\b\d{1,3}(?:\.\d{1,3}){3}\b/g)) {
        assert.ok(EXAMPLES.has(m[0]) || LOCAL.test(m[0]), `${f}: indirizzo IPv4 scritto nel file: usa il secret VM_HOST`);
      }
    }
  }
  const MASCHERA = /::add-mask::\$\{VM_HOST\/\/\.\/-\}/;
  const workflow = files.filter((f) => f.startsWith(".github/workflows/"));
  assert.ok(workflow.includes(".github/workflows/deploy-backend.yml"), "deploy-backend.yml deve esistere");
  assert.match(readFileSync(join(ROOT, ".github/workflows/deploy-backend.yml"), "utf8"), MASCHERA, "deploy-backend.yml: ::add-mask::");
  for (const f of workflow) {
    const text = readFileSync(join(ROOT, f), "utf8");
    if (text.includes("${VM_HOST//./-}")) {
      assert.match(text, MASCHERA, `${f}: costruisce un nome da VM_HOST, serve ::add-mask::\${VM_HOST//./-}`);
    }
  }
});
