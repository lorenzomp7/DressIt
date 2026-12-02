// Riserva su Render (render.yaml, deploy/render): immagine, chiavi dal workflow «Chiavi su Render», sola lettura.
// render.yaml si legge con espressioni regolari, senza dipendenze in più.
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";

const ROOT = join(import.meta.dirname, "..", "..", "..");
const read = (p: string) => readFileSync(join(ROOT, p), "utf8");
const RENDER = read("render.yaml");
const DOCKERFILE = read("deploy/render/Dockerfile");
const AVVIO = read("deploy/render/avvio.sh");
const WORKFLOW = read(".github/workflows/chiavi-render.yml");

const field = (name: string) => RENDER.match(new RegExp(`^\\s+${name}:\\s*(\\S+)\\s*$`, "m"))?.[1];
const listOf = (name: string) => (WORKFLOW.match(new RegExp(`${name}:\\s*"([^"]*)"`))?.[1] ?? "").split(/\s+/).filter(Boolean);

test("Blueprint: Docker dalla cartella principale con deploy/render/Dockerfile, piano Free", () => {
  assert.equal(field("runtime"), "docker");
  assert.equal(field("plan"), "free");
  assert.equal(field("branch"), "main");
  assert.equal(field("dockerfilePath"), "./deploy/render/Dockerfile");
  assert.equal(field("dockerContext"), ".");
  assert.equal(field("healthCheckPath"), "/health");
  assert.ok(existsSync(join(ROOT, "deploy/render/Dockerfile")));
});

test("buildFilter copre ogni file che il Dockerfile copia", () => {
  const paths = (RENDER.match(/paths:\s*\[(.*)\]/)?.[1] ?? "").split(",").map((p) => p.trim());
  const covered = (src: string) =>
    src.includes("*")
      ? paths.some((p) => p.startsWith(src.slice(0, src.indexOf("*"))))
      : paths.some((p) => p === src || (p.endsWith("/**") && src.startsWith(p.slice(0, -2))) || p === `${src}/**`);
  const sources = [...DOCKERFILE.matchAll(/^COPY\s+(?!--from)(.+)\s+\S+$/gm)].flatMap((m) => m[1]!.trim().split(/\s+/));
  assert.ok(sources.length > 5);
  for (const src of sources) assert.ok(covered(src), src);
  assert.ok(paths.includes("render.yaml"));
});

test("la porta di Render è quella dell'API", () => {
  assert.match(RENDER, /- key: PORT\s*\n\s+value:\s*"4000"/);
  assert.match(DOCKERFILE, /PORT=4000/);
});

test("JWT_SECRET generata da Render e poi copiata dal workflow; chiavi del backup mai scritte nella repo", () => {
  assert.match(RENDER, /- key: JWT_SECRET\s*\n\s+generateValue: true/);
  for (const key of ["BACKUP_FERNET_KEY", "RCLONE_DRIVE_TOKEN", "CLOUDINARY_URL"]) {
    assert.match(RENDER, new RegExp(`- key: ${key}\\s*\\n\\s+sync: false`), key);
  }
  const chiavi = listOf("CHIAVI");
  for (const key of ["JWT_SECRET", "BACKUP_FERNET_KEY", "RCLONE_DRIVE_TOKEN"]) {
    assert.ok(chiavi.includes(key), key);
    assert.ok(WORKFLOW.includes(`${key}: \${{ secrets.${key} }}`), key);
  }
  assert.deepEqual(listOf("OBBLIGATORIE"), ["JWT_SECRET"]);
  assert.ok(!chiavi.includes("GEMINI_API_KEY"), "la riserva è in sola lettura: l'AI non serve");
});

test("avvio: ripristino dell'ultimo backup, ruolo in sola lettura, API con READ_ONLY=1", () => {
  assert.match(AVVIO, /restore-db latest/);
  assert.match(AVVIO, /ALTER ROLE dressit SET default_transaction_read_only = on/);
  assert.match(AVVIO, /export READ_ONLY=1\s*\nexec node dist\/server\.js/);
  // Postgres raggiungibile solo dal container
  assert.match(AVVIO, /listen_addresses=127\.0\.0\.1/);
  // l'ordine conta: ripristino e migrazioni prima della sola lettura
  assert.ok(AVVIO.indexOf("restore-db") < AVVIO.indexOf("migrate.js"));
  assert.ok(AVVIO.indexOf("migrate.js") < AVVIO.indexOf("default_transaction_read_only"));
});

test("avvio: il database in /tmp, mai nel PGDATA dell'immagine postgres (VOLUME montato su Render)", () => {
  // con «${PGDATA:-…}» lo script ereditava /var/lib/postgresql/data e «rm -rf» falliva: Device or resource busy
  assert.match(AVVIO, /^PGDATA=\/tmp\/pgdata$/m);
  assert.ok(!AVVIO.includes("${PGDATA:-"));
  assert.match(DOCKERFILE, /ENV [^\n]*PGDATA=\/tmp\/pgdata/);
});

test("nessun IP nel Blueprint né nello script di avvio", () => {
  for (const text of [RENDER, AVVIO]) {
    assert.ok(!/\b(?!127\.0\.0\.1\b)\d{1,3}(?:[.-]\d{1,3}){3}\b/.test(text));
  }
});
