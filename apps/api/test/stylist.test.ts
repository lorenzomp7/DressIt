// Test dello stylist (services/stylist.ts) attraverso POST /outfits/suggest, con il database di test,
// Gemini simulato in locale (GEMINI_BASE_URL) e Open-Meteo simulato (fetch intercettata solo per quell'host).
// Senza TEST_DATABASE_URL i test vengono saltati, come in mcp.test.ts.
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, beforeEach, describe, test } from "node:test";
import type { FastifyInstance } from "fastify";

const TEST_DB = process.env.TEST_DATABASE_URL;
if (TEST_DB && !/test/i.test(new URL(TEST_DB).pathname)) {
  throw new Error("TEST_DATABASE_URL deve puntare a un database di test (il nome deve contenere 'test'): i test lo svuotano");
}

// Gemini simulato: una coda di risposte (outfit o errore HTTP) e i corpi delle richieste ricevute.
type MockReply = { status: number } | { reply: string; outfits: { title: string; item_ids: string[] }[] };
const queue: MockReply[] = [];
const bodies: { systemInstruction?: unknown; contents: { role: string; parts: { text?: string }[] }[] }[] = [];
const gemini: Server = createServer((req, res) => {
  const chunks: Buffer[] = [];
  req.on("data", (c: Buffer) => chunks.push(c));
  req.on("end", () => {
    bodies.push(JSON.parse(Buffer.concat(chunks).toString("utf8")));
    const next = queue.shift() ?? { reply: "Nessuna proposta.", outfits: [] };
    res.setHeader("content-type", "application/json");
    if ("status" in next) {
      res.statusCode = next.status;
      res.end(JSON.stringify({ error: { code: next.status, message: "errore simulato", status: "INTERNAL" } }));
      return;
    }
    const text = JSON.stringify({
      reply: next.reply,
      outfits: next.outfits.map((o) => ({ ...o, explanation: "Test", missing_piece: "" })),
    });
    res.end(JSON.stringify({ candidates: [{ content: { role: "model", parts: [{ text }] }, finishReason: "STOP" }] }));
  });
});
await new Promise<void>((resolve) => gemini.listen(0, "127.0.0.1", resolve));

// Open-Meteo simulato: @google/genai legge la fetch globale a ogni chiamata, quindi basta avvolgerla
// e lasciar passare tutto ciò che non va verso api.open-meteo.com.
let meteo = { apparent: 20, code: 0 };
const realFetch = globalThis.fetch;
globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
  const url = new URL(input instanceof Request ? input.url : String(input));
  if (url.hostname !== "api.open-meteo.com") return realFetch(input, init);
  return new Response(
    JSON.stringify({
      current: { temperature_2m: meteo.apparent, apparent_temperature: meteo.apparent, weather_code: meteo.code, wind_speed_10m: 5 },
      daily: { temperature_2m_max: [meteo.apparent + 3], temperature_2m_min: [meteo.apparent - 3], precipitation_probability_max: [0] },
    }),
    { headers: { "content-type": "application/json" } },
  );
}) as typeof fetch;

Object.assign(process.env, {
  NODE_ENV: "test",
  DATABASE_URL: TEST_DB ?? "postgres://test:test@127.0.0.1:1/dressit_test",
  JWT_SECRET: "test-secret-di-almeno-trentadue-caratteri",
  GEMINI_API_KEY: "test",
  GEMINI_BASE_URL: `http://127.0.0.1:${(gemini.address() as AddressInfo).port}`,
  UPLOAD_DIR: mkdtempSync(join(tmpdir(), "dressit-uploads-")),
  CORS_ORIGIN: "http://localhost:3000",
});
delete process.env.CLOUDINARY_URL;

let app: FastifyInstance;

after(async () => {
  await app?.close();
  if (TEST_DB) {
    const { pool } = await import("../src/db/pool.js");
    await pool.end();
  }
  gemini.close();
  globalThis.fetch = realFetch;
});

describe("stylist con il database di test", { skip: TEST_DB ? false : "TEST_DATABASE_URL non impostata" }, () => {
  let userSeq = 0;

  before(async () => {
    const { buildApp } = await import("../src/app.js");
    const { migrate } = await import("../src/db/migrate.js");
    const { pool } = await import("../src/db/pool.js");
    app = await buildApp();
    await migrate();
    await pool.query("TRUNCATE users CASCADE");
  });

  beforeEach(() => {
    queue.length = 0;
    bodies.length = 0;
    meteo = { apparent: 20, code: 0 };
  });

  /** Nuovo utente con i capi indicati (chiave → [categoria, calore]); restituisce token e id dei capi. */
  async function wardrobe(items: Record<string, [string, number]>) {
    const { pool } = await import("../src/db/pool.js");
    userSeq++;
    const userId = `00000000-0000-4000-8000-${String(userSeq).padStart(12, "0")}`;
    await pool.query("INSERT INTO users (id, email, password_hash) VALUES ($1, $2, 'x')", [userId, `s${userSeq}@example.test`]);
    const ids: Record<string, string> = {};
    for (const [key, [category, warmth]] of Object.entries(items)) {
      const { rows } = await pool.query<{ id: string }>(
        `INSERT INTO items (user_id, image_url, image_key, name, category, warmth)
         VALUES ($1, 'http://localhost/uploads/x.jpg', 'x.jpg', $2, $3, $4) RETURNING id`,
        [userId, key, category, warmth],
      );
      ids[key] = rows[0]!.id;
    }
    return { userId, ids, token: app.jwt.sign({ sub: userId, email: `s${userSeq}@example.test` }) };
  }

  async function suggest(token: string, withWeather = true) {
    const res = await app.inject({
      method: "POST",
      url: "/outfits/suggest",
      headers: { authorization: `Bearer ${token}` },
      payload: { message: "cosa mi metto?", ...(withWeather ? { location: { lat: 45.46, lon: 9.19 } } : {}) },
    });
    assert.equal(res.statusCode, 200, res.body);
    return res.json();
  }

  /** Righe di ai_events dell'utente, aspettando fino a 1 s quelle scritte in background. */
  async function events(userId: string, expected: number) {
    const { pool } = await import("../src/db/pool.js");
    for (let i = 0; ; i++) {
      const { rows } = await pool.query(
        "SELECT kind, ok, invented_ids, rejected_outfits, retry, detail FROM ai_events WHERE user_id = $1 ORDER BY id",
        [userId],
      );
      if (rows.length >= expected || i >= 20) return rows;
      await new Promise((r) => setTimeout(r, 50));
    }
  }

  const BASE: Record<string, [string, number]> = {
    maglietta: ["top", 1],
    camicia: ["top", 2],
    shorts: ["bottom", 1],
    chino: ["bottom", 2],
    sneakers: ["shoes", 2],
  };

  test("a 30 °C il cappotto non arriva a Gemini e il contesto dice capospalla escluso", async () => {
    meteo = { apparent: 30, code: 0 };
    const { ids, token } = await wardrobe({ ...BASE, cappotto: ["outerwear", 5] });
    queue.push({ reply: "Ecco.", outfits: [{ title: "Estate", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] });
    const res = await suggest(token);
    assert.equal(bodies.length, 1);
    const sent = JSON.stringify(bodies[0]);
    assert.ok(!sent.includes(ids.cappotto!), "l'ID del cappotto non deve arrivare al modello");
    assert.ok(sent.includes(ids.maglietta!));
    assert.match(sent, /capospalla escluso; calore capi tra 1 e 3/);
    assert.deepEqual(res.outfits[0].items.map((i: { id: string }) => i.id), [ids.maglietta, ids.shorts, ids.sneakers]);
  });

  test("a 6 °C senza capospalla l'outfit arriva comunque, con l'avviso nella reply", async () => {
    meteo = { apparent: 6, code: 0 };
    const { ids, token } = await wardrobe({ ...BASE, jeans: ["bottom", 3] });
    queue.push({ reply: "Copriti bene.", outfits: [{ title: "Inverno", item_ids: [ids.camicia!, ids.chino!, ids.sneakers!] }] });
    const res = await suggest(token);
    assert.match(res.reply, /^Copriti bene\. /);
    assert.match(res.reply, /capospalla \(6 °C\)/);
    assert.match(JSON.stringify(bodies[0]), /capospalla obbligatorio/);
  });

  test("copertura insufficiente (2 top, 1 bottom): Gemini non viene chiamato e la chiamata saltata è registrata", async () => {
    const { userId, token } = await wardrobe({ maglietta: ["top", 1], camicia: ["top", 2], chino: ["bottom", 2] });
    const res = await suggest(token);
    assert.equal(bodies.length, 0, "il mock di Gemini non deve ricevere richieste");
    assert.match(res.reply, /bottom/);
    assert.deepEqual(res.outfits, []);
    assert.deepEqual(res.missingCategories, ["bottom"]);
    assert.equal(res.weather.feelsLikeC, 20);
    const rows = await events(userId, 1);
    assert.equal(rows.length, 1);
    assert.equal(rows[0].kind, "outfit_skipped");
    assert.equal(rows[0].detail, "bottom");
  });
});
