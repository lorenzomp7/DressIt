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
// Con `hourly` la risposta ha anche la previsione oraria (72 ore, fuso UTC per non dipendere dall'ora legale)
// con quei valori costanti.
type Meteo = { apparent: number; code: number; min?: number; max?: number; hourly?: { precip: number } };
let meteo: Meteo = { apparent: 20, code: 0 };
const HOUR = 3_600_000;
function hourly(m: Meteo) {
  const start = Math.floor(Date.now() / HOUR) * HOUR - 2 * HOUR;
  const time = Array.from({ length: 72 }, (_, h) => (start + h * HOUR) / 1000);
  const all = <T,>(v: T) => time.map(() => v);
  return {
    time,
    temperature_2m: all(m.apparent),
    apparent_temperature: all(m.apparent),
    precipitation_probability: all(m.hourly!.precip),
    weather_code: all(m.code),
    wind_speed_10m: all(5),
  };
}
const realFetch = globalThis.fetch;
globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
  const url = new URL(input instanceof Request ? input.url : String(input));
  if (url.hostname !== "api.open-meteo.com") return realFetch(input, init);
  return new Response(
    JSON.stringify({
      timezone: "UTC",
      utc_offset_seconds: 0,
      ...(meteo.hourly ? { hourly: hourly(meteo) } : {}),
      current: { time: Math.floor(Date.now() / 1000), temperature_2m: meteo.apparent, apparent_temperature: meteo.apparent, weather_code: meteo.code, wind_speed_10m: 5 },
      daily: {
        temperature_2m_max: [meteo.max ?? meteo.apparent + 3],
        temperature_2m_min: [meteo.min ?? meteo.apparent - 3],
        precipitation_probability_max: [0],
      },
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
  ADMIN_EMAILS: "admin@example.test",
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

  /** Nuovo utente con i capi indicati (chiave → [categoria, calore, tipo?]); restituisce token e id dei capi. */
  async function wardrobe(items: Record<string, [string, number, string?]>) {
    const { pool } = await import("../src/db/pool.js");
    userSeq++;
    const userId = `00000000-0000-4000-8000-${String(userSeq).padStart(12, "0")}`;
    await pool.query("INSERT INTO users (id, email, password_hash) VALUES ($1, $2, 'x')", [userId, `s${userSeq}@example.test`]);
    const ids: Record<string, string> = {};
    for (const [key, [category, warmth, subcategory]] of Object.entries(items)) {
      const { rows } = await pool.query<{ id: string }>(
        `INSERT INTO items (user_id, image_url, image_key, name, category, warmth, subcategory)
         VALUES ($1, 'http://localhost/uploads/x.jpg', 'x.jpg', $2, $3, $4, $5) RETURNING id`,
        [userId, key, category, warmth, subcategory ?? ""],
      );
      ids[key] = rows[0]!.id;
    }
    return { userId, ids, token: app.jwt.sign({ sub: userId, email: `s${userSeq}@example.test` }) };
  }

  function post(token: string, at?: string) {
    return app.inject({
      method: "POST",
      url: "/outfits/suggest",
      // Un indirizzo per utente: il limite di /outfits/suggest (15 al minuto per IP) vale per tutto il file.
      remoteAddress: `127.0.1.${userSeq}`,
      headers: { authorization: `Bearer ${token}` },
      payload: { message: "cosa mi metto?", location: { lat: 45.46, lon: 9.19 }, ...(at ? { at } : {}) },
    });
  }

  async function suggest(token: string, at?: string) {
    const res = await post(token, at);
    assert.equal(res.statusCode, 200, res.body);
    return res.json();
  }

  /**
   * Righe di ai_events dell'utente, aspettando fino a 1 s quelle scritte in background.
   * Le scritture partono senza attesa e possono arrivare in ordine inverso: prima il primo tentativo.
   */
  async function events(userId: string, expected: number) {
    const { pool } = await import("../src/db/pool.js");
    for (let i = 0; ; i++) {
      const { rows } = await pool.query(
        "SELECT kind, ok, invented_ids, rejected_outfits, retry, detail FROM ai_events WHERE user_id = $1 ORDER BY retry, id",
        [userId],
      );
      if (rows.length >= expected || i >= 20) return rows;
      await new Promise((r) => setTimeout(r, 50));
    }
  }

  /** Aggiunge una regola «Non abbinare» dalla sua rotta. */
  async function rule(token: string, payload: unknown) {
    const res = await app.inject({
      method: "POST",
      url: "/mismatch-rules",
      headers: { authorization: `Bearer ${token}` },
      payload: payload as Record<string, unknown>,
    });
    assert.equal(res.statusCode, 201, res.body);
  }

  const BASE: Record<string, [string, number, string?]> = {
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

  test("2 top e 1 bottom: Gemini non viene chiamato, il codice compone l'unico outfit e registra la chiamata saltata", async () => {
    const { userId, ids, token } = await wardrobe({ maglietta: ["top", 1], camicia: ["top", 2], chino: ["bottom", 2] });
    const res = await suggest(token);
    assert.equal(bodies.length, 0, "il mock di Gemini non deve ricevere richieste");
    assert.match(
      res.reply,
      /^Con pochi capi adatti al meteo ti propongo una combinazione con i capi che non metti da più tempo: aggiungi un altro capo sotto/,
    );
    assert.equal(res.outfits.length, 1);
    assert.equal(res.outfits[0].title, "Proposta con pochi capi");
    assert.equal(res.outfits[0].missingPiece, null);
    assert.equal(res.outfits[0].complete, true);
    assert.deepEqual(res.outfits[0].items.map((i: { category: string }) => i.category), ["top", "bottom"]);
    assert.ok(res.outfits[0].items.some((i: { id: string }) => i.id === ids.chino));
    assert.deepEqual(res.missingCategories, ["bottom"]);
    assert.equal(res.weather.feelsLikeC, 20);
    const rows = await events(userId, 1);
    assert.equal(rows.length, 1);
    assert.equal(rows[0].kind, "outfit_skipped");
    assert.equal(rows[0].detail, "bottom");
  });

  test("nessun bottom: nessun outfit possibile, la reply dice cosa aggiungere e riporta gli avvisi", async () => {
    meteo = { apparent: 6, code: 0 };
    const { userId, token } = await wardrobe({ maglietta: ["top", 1], camicia: ["top", 2], sneakers: ["shoes", 2] });
    const res = await suggest(token);
    assert.equal(bodies.length, 0);
    assert.deepEqual(res.outfits, []);
    assert.deepEqual(res.missingCategories, ["bottom"]);
    assert.match(res.reply, /capi «Sotto» \(pantaloni, gonne o shorts\): non ne hai/);
    assert.match(res.reply, /capospalla \(6 °C\), ma non ne trovo/);
    assert.equal((await events(userId, 1))[0].kind, "outfit_skipped");
  });

  test("ID inventato e poi valido: secondo tentativo con l'errore spiegato, outfit completo", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    const first = { reply: "Prima.", outfits: [{ title: "Sbagliato", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!, "inventato-1"] }] };
    queue.push(first, { reply: "Corretto.", outfits: [{ title: "Giusto", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] });
    const res = await suggest(token);
    assert.equal(bodies.length, 2);
    const turns = bodies[1]!.contents;
    const model = turns.at(-2)!;
    assert.equal(model.role, "model");
    assert.equal(JSON.parse(model.parts[0]!.text!).outfits[0].item_ids.at(-1), "inventato-1", "la risposta precedente come turno del modello");
    assert.equal(turns.at(-1)!.role, "user");
    assert.match(turns.at(-1)!.parts[0]!.text!, /«Sbagliato».*"inventato-1" non esiste/);
    assert.equal(res.reply, "Corretto.");
    assert.equal(res.outfits[0].title, "Giusto");
    assert.equal(res.outfits[0].complete, true);
    assert.deepEqual(res.outfits[0].problems, []);
    const rows = await events(userId, 2);
    assert.deepEqual(
      rows.map((r) => [r.kind, r.invented_ids, r.rejected_outfits, r.retry]),
      [
        ["outfit", 1, 1, false],
        ["outfit", 0, 0, true],
      ],
    );
  });

  test("non valido due volte: esattamente 2 richieste e outfit marcato incompleto", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    const twoTops = { reply: "Due top.", outfits: [{ title: "Doppio", item_ids: [ids.maglietta!, ids.camicia!, ids.sneakers!] }] };
    queue.push(twoTops, twoTops, twoTops);
    const res = await suggest(token);
    assert.equal(bodies.length, 2, "un solo secondo tentativo");
    assert.equal(res.outfits[0].complete, false);
    assert.equal(res.outfits[0].items.length, 3);
    assert.ok(res.outfits[0].problems.includes("Manca la base: serve un abito oppure un capo sopra e uno sotto."));
    assert.ok(res.outfits[0].problems.some((p: string) => /stesso tipo \(«Sopra»\)/.test(p)), "due top senza strati");
    assert.ok(res.outfits[0].problems.every((p: string) => !p.includes(ids.maglietta!)), "nessun ID nei testi per l'utente");
    const rows = await events(userId, 2);
    assert.deepEqual(rows.map((r) => [r.rejected_outfits, r.retry]), [[1, false], [1, true]]);
  });

  test("se il secondo tentativo fallisce (500) resta il primo, marcato incompleto", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    queue.push({ reply: "Senza scarpe.", outfits: [{ title: "Scalzo", item_ids: [ids.camicia!, ids.chino!] }] }, { status: 500 });
    const res = await suggest(token);
    assert.equal(bodies.length, 2);
    assert.equal(res.reply, "Senza scarpe.");
    assert.equal(res.outfits[0].complete, false);
    assert.match(res.outfits[0].problems.join(" "), /scarpe/);
    const rows = await events(userId, 2);
    assert.deepEqual(
      rows.map((r) => [r.ok, r.retry, r.detail]),
      [
        [true, false, null],
        [false, true, "errori"],
      ],
      "il motivo del secondo tentativo resta anche se fallisce",
    );
  });

  test("se il secondo tentativo è peggiore resta il primo; gli outfit validi vengono prima", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    const bad = { title: "Doppio", item_ids: [ids.maglietta!, ids.camicia!, ids.sneakers!] };
    const good = { title: "Buono", item_ids: [ids.camicia!, ids.chino!, ids.sneakers!] };
    queue.push({ reply: "Primo.", outfits: [bad, good] }, { reply: "Secondo.", outfits: [bad] });
    const res = await suggest(token);
    assert.equal(bodies.length, 2);
    assert.equal(res.reply, "Primo.");
    assert.deepEqual(res.outfits.map((o: { title: string; complete: boolean }) => [o.title, o.complete]), [
      ["Buono", true],
      ["Doppio", false],
    ]);
    await events(userId, 2);
  });

  test("se la prima chiamata fallisce non c'è secondo tentativo e la rotta risponde con l'errore", async () => {
    const { userId, token } = await wardrobe(BASE);
    queue.push({ status: 500 });
    const res = await post(token);
    assert.equal(res.statusCode, 503);
    assert.match(res.json().error, /non disponibile/);
    assert.equal(bodies.length, 1);
    const rows = await events(userId, 1);
    assert.deepEqual(rows.map((r) => [r.ok, r.retry]), [[false, false]]);
  });

  test("se nessun outfit ha capi dell'armadio la reply lo dice, senza annunciare outfit inesistenti", async () => {
    const { userId, token } = await wardrobe(BASE);
    const ghost = { reply: "Ecco tre outfit perfetti!", outfits: [{ title: "Fantasma", item_ids: ["inventato-2"] }] };
    queue.push(ghost, ghost);
    const res = await suggest(token);
    assert.equal(bodies.length, 2);
    assert.deepEqual(res.outfits, []);
    assert.match(res.reply, /^Non sono riuscito a comporre un outfit/);
    await events(userId, 2);
  });

  test("una reply senza outfit (es. «grazie») resta quella del modello", async () => {
    const { userId, token } = await wardrobe(BASE);
    queue.push({ reply: "Prego!", outfits: [] });
    const res = await suggest(token);
    assert.equal(bodies.length, 1, "nessun outfit da correggere: nessun secondo tentativo");
    assert.equal(res.reply, "Prego!");
    await events(userId, 1);
  });

  test("35 °C con temporale e solo un piumino: niente piumino, outfit completo e invito all'ombrello", async () => {
    meteo = { apparent: 35, code: 95 };
    const { ids, token } = await wardrobe({ ...BASE, sneakers: ["shoes", 1], piumino: ["outerwear", 5] });
    queue.push({ reply: "Leggero.", outfits: [{ title: "Afa", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] });
    const res = await suggest(token);
    assert.equal(bodies.length, 1, "nessun secondo tentativo");
    assert.ok(!JSON.stringify(bodies[0]).includes(ids.piumino!));
    assert.match(JSON.stringify(bodies[0]), /capospalla facoltativo/);
    assert.equal(res.outfits[0].complete, true);
    assert.match(res.reply, /Oggi piove: nessun tuo capospalla è adatto a 35 °C, porta un ombrello\./);
  });

  test("a 35 °C con soli stivali: gli stivali sono ammessi in deroga e l'outfit senza scarpe resta completo", async () => {
    meteo = { apparent: 35, code: 0 };
    const { userId, ids, token } = await wardrobe({ ...BASE, sneakers: ["shoes", 5] });
    queue.push({ reply: "Sandali no.", outfits: [{ title: "Scalzo", item_ids: [ids.maglietta!, ids.shorts!] }] });
    const res = await suggest(token);
    assert.equal(bodies.length, 1, "l'avviso sulle scarpe non provoca un secondo tentativo");
    assert.match(JSON.stringify(bodies[0]), new RegExp(`Capi ammessi in deroga \\(nessuno adatto in categoria\\): ${ids.sneakers}`));
    assert.equal(res.outfits[0].complete, true);
    assert.deepEqual(res.outfits[0].problems, []);
    assert.deepEqual(res.outfits[0].warnings, ["Senza scarpe: nessuna delle tue è adatta a oggi."]);
    assert.match(res.reply, /Nessuna delle tue scarpe è davvero adatta a 35 °C: le più vicine sono «sneakers»\./);
    assert.doesNotMatch(res.reply, /ti propongo/);
    await events(userId, 1);
  });

  test("escursione ampia: il contesto chiede uno strato da togliere e il capospalla", async () => {
    meteo = { apparent: 14, code: 0, min: 5, max: 17 };
    const { ids, token } = await wardrobe({ ...BASE, jeans: ["bottom", 3], giacca: ["outerwear", 3] });
    queue.push({ reply: "A strati.", outfits: [{ title: "Strati", item_ids: [ids.camicia!, ids.jeans!, ids.sneakers!, ids.giacca!] }] });
    const res = await suggest(token);
    const sent = JSON.stringify(bodies[0]);
    assert.match(sent, /Escursione 12 gradi: prevedi uno strato da togliere/);
    assert.match(sent, /Regole di oggi \(applicate dal codice\): capospalla facoltativo/, "la minima del giorno conta solo per gli strati");
    assert.match(sent, /strati sì/);
    assert.equal(res.outfits[0].complete, true);
  });

  test("occasione domani sera con temporale: i testi parlano dell'occasione, non di «oggi»", async () => {
    meteo = { apparent: 35, code: 95, hourly: { precip: 90 } };
    const { ids, token } = await wardrobe({ ...BASE, sneakers: ["shoes", 1], piumino: ["outerwear", 5] });
    const tomorrow = new Date(Date.now() + 86_400_000).toISOString().slice(0, 10);
    queue.push({ reply: "Leggero.", outfits: [{ title: "Sera", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] });
    const res = await suggest(token, `${tomorrow}T20:00:00Z`);
    const sent = JSON.stringify(bodies[0]);
    assert.match(sent, /Regole per l'occasione \(applicate dal codice\)/);
    assert.match(res.reply, /Per domani 20:00–23:00 piove: nessun tuo capospalla è adatto a 35 °C, porta un ombrello\./);
    assert.doesNotMatch(res.reply, /Oggi/);
    assert.equal(res.outfits[0].complete, true);
  });

  test("coppia vietata proposta due volte: 2 richieste, poi l'outfit lo compone il codice nel rispetto delle regole", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    await rule(token, { kind: "capo", itemIds: [ids.maglietta, ids.shorts] });
    const pair = { reply: "Ecco.", outfits: [{ title: "Vietato", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] };
    queue.push(pair, pair, pair);
    const res = await suggest(token);
    assert.equal(bodies.length, 2, "un solo secondo tentativo");
    const system = JSON.stringify(bodies[0]!.systemInstruction);
    assert.match(system, /Abbinamenti vietati dall'utente \(mai nello stesso outfit\):/);
    assert.ok(system.includes(`- ${ids.maglietta} + ${ids.shorts}`));
    assert.match(bodies[1]!.contents.at(-1)!.parts[0]!.text!, /«Vietato».*non vanno abbinati/);
    assert.equal(res.outfits.length, 1, "l'outfit con la coppia non si mostra: al suo posto quello composto");
    const composed = res.outfits[0].items.map((i: { id: string }) => i.id);
    assert.ok(!(composed.includes(ids.maglietta) && composed.includes(ids.shorts)), "senza la coppia vietata");
    assert.equal(res.outfits[0].complete, true);
    assert.equal(res.rulesBlocked, false, "le regole lasciano combinazioni: non sono loro a bloccare");
    assert.equal(res.reply, "Ti propongo una combinazione con i capi adatti che non metti da più tempo.");
    assert.equal((await events(userId, 2)).length, 2, "nessuna chiamata in più");
  });

  test("coppia vietata e poi una variante valida: vince la seconda risposta", async () => {
    const { ids, token } = await wardrobe(BASE);
    await rule(token, { kind: "capo", itemIds: [ids.shorts, ids.maglietta] });
    queue.push(
      { reply: "Prima.", outfits: [{ title: "Vietato", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] },
      { reply: "Seconda.", outfits: [{ title: "Giusto", item_ids: [ids.maglietta!, ids.chino!, ids.sneakers!] }] },
    );
    const res = await suggest(token);
    assert.equal(bodies.length, 2);
    assert.equal(res.reply, "Seconda.");
    assert.deepEqual(res.outfits.map((o: { title: string; complete: boolean }) => [o.title, o.complete]), [["Giusto", true]]);
    assert.equal(res.rulesBlocked, false);
  });

  test("pioggia con la regola sandali + cappotto: l'outfit finale ha le sneakers", async () => {
    meteo = { apparent: 15, code: 63 };
    const { ids, token } = await wardrobe({
      camicia: ["top", 2],
      maglia: ["top", 3],
      chino: ["bottom", 2],
      jeans: ["bottom", 3],
      sandali: ["shoes", 2, "Sandali"],
      sneakers: ["shoes", 2, "sneakers"],
      cappotto: ["outerwear", 3, "cappotto"],
    });
    await rule(token, { kind: "categoria", a: { category: "shoes", subcategory: "sandali" }, b: { category: "outerwear", subcategory: "Cappotto" } });
    queue.push(
      { reply: "Sandali.", outfits: [{ title: "Pioggia", item_ids: [ids.camicia!, ids.chino!, ids.sandali!, ids.cappotto!] }] },
      { reply: "Sneakers.", outfits: [{ title: "Pioggia", item_ids: [ids.camicia!, ids.chino!, ids.sneakers!, ids.cappotto!] }] },
    );
    const res = await suggest(token);
    assert.equal(bodies.length, 2);
    assert.match(JSON.stringify(bodies[0]!.systemInstruction), /- shoes «sandali» \+ outerwear «cappotto»/);
    const outfitIds = res.outfits[0].items.map((i: { id: string }) => i.id);
    assert.deepEqual(outfitIds, [ids.camicia, ids.chino, ids.sneakers, ids.cappotto]);
    assert.equal(res.outfits[0].complete, true);
  });

  test("regole che azzerano le combinazioni: nessuna chiamata, avviso e chiamata saltata «regole»", async () => {
    const { userId, token } = await wardrobe(BASE);
    await rule(token, { kind: "categoria", a: { category: "top" }, b: { category: "bottom" } });
    const res = await suggest(token);
    assert.equal(bodies.length, 0, "il mock di Gemini non deve ricevere richieste");
    assert.deepEqual(res.outfits, []);
    assert.equal(res.rulesBlocked, true);
    assert.deepEqual(res.missingCategories, []);
    assert.match(res.reply, /^Oggi con il meteo e le tue regole «Non abbinare» non resta nessun outfit possibile/);
    const rows = await events(userId, 1);
    assert.deepEqual(rows.map((r) => [r.kind, r.detail]), [["outfit_skipped", "regole"]]);
  });

  /** Segna i capi come indossati `daysAgo` giorni fa (giorno di Europe/Rome, il fuso di base delle richieste). */
  async function wornOn(userId: string, ids: string[], daysAgo: number) {
    const { markWorn } = await import("../src/repositories/items.js");
    const { localDay } = await import("../src/services/outfitRules.js");
    assert.equal((await markWorn(userId, ids, "Europe/Rome", localDay("Europe/Rome", -daysAgo)))?.count, ids.length);
  }

  /** Testo di una richiesta a Gemini senza l'escape delle virgolette del JSON. */
  const plain = (body: unknown) => JSON.stringify(body).replace(/\\"/g, '"');

  test("varietà: il capo di ieri con un'alternativa viene sostituito con un secondo tentativo", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    await wornOn(userId, [ids.shorts!], 1);
    queue.push(
      { reply: "Prima.", outfits: [{ title: "Ieri", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] },
      { reply: "Seconda.", outfits: [{ title: "Nuovo", item_ids: [ids.maglietta!, ids.chino!, ids.sneakers!] }] },
    );
    const res = await suggest(token);
    assert.equal(bodies.length, 2);
    const first = plain(bodies[0]);
    const { localDay } = await import("../src/services/outfitRules.js");
    assert.ok(first.includes(`"ultimo":"${localDay("Europe/Rome", -1)}","usi":[1,1]`), "data dell'ultimo uso e usi nel guardaroba");
    assert.ok(first.includes(`"ultimo":null,"usi":[0,0]`), "capo mai indossato");
    assert.ok(!first.includes("last_worn"));
    assert.ok(first.includes(`Capi indossati ieri: ${ids.shorts}`));
    const correction = bodies[1]!.contents.at(-1)!.parts[0]!.text!;
    assert.match(correction, new RegExp(`«Ieri».*"shorts" \\[${ids.shorts}\\] è stato indossato ieri.*"chino" \\[${ids.chino}\\]`));
    assert.equal(res.reply, "Seconda.");
    assert.deepEqual(res.outfits.map((o: { title: string; warnings: string[] }) => [o.title, o.warnings]), [["Nuovo", []]]);
    const rows = await events(userId, 2);
    assert.deepEqual(rows.map((r) => [r.retry, r.detail]), [
      [false, null],
      [true, "varieta"],
    ]);
  });

  test("varietà: senza alternative il capo di ieri resta, con la spiegazione e senza secondo tentativo", async () => {
    const { userId, ids, token } = await wardrobe({ maglietta: ["top", 1], camicia: ["top", 2], shorts: ["bottom", 1], abito: ["dress", 2], sneakers: ["shoes", 2] });
    await wornOn(userId, [ids.shorts!], 1);
    queue.push({ reply: "Ecco.", outfits: [{ title: "Ieri", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] });
    const res = await suggest(token);
    assert.equal(bodies.length, 1);
    assert.equal(res.outfits[0].complete, true);
    assert.deepEqual(res.outfits[0].warnings, ["Hai messo «shorts» ieri, ma è l'unico capo «Sotto» adatto a oggi."]);
  });

  test("varietà: con un outfit fresco non c'è secondo tentativo, il fresco va prima e l'altro ha l'avviso", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    await wornOn(userId, [ids.shorts!], 1);
    queue.push({
      reply: "Due idee.",
      outfits: [
        { title: "Ieri", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] },
        { title: "Fresco", item_ids: [ids.camicia!, ids.chino!, ids.sneakers!] },
      ],
    });
    const res = await suggest(token);
    assert.equal(bodies.length, 1);
    assert.deepEqual(res.outfits.map((o: { title: string; warnings: string[] }) => [o.title, o.warnings]), [
      ["Fresco", []],
      ["Ieri", ["Hai messo «shorts» ieri: in alternativa c'è «chino»."]],
    ]);
  });

  test("varietà: una combinazione indossata 3 giorni fa è segnalata senza secondo tentativo", async () => {
    const { userId, ids, token } = await wardrobe(BASE);
    await wornOn(userId, [ids.camicia!, ids.chino!, ids.sneakers!], 3);
    const { localDay } = await import("../src/services/outfitRules.js");
    const label = new Date(`${localDay("Europe/Rome", -3)}T00:00:00Z`).toLocaleDateString("it-IT", {
      day: "numeric",
      month: "long",
      timeZone: "UTC",
    });
    queue.push({ reply: "Ecco.", outfits: [{ title: "Di nuovo", item_ids: [ids.camicia!, ids.chino!, ids.sneakers!] }] });
    const res = await suggest(token);
    assert.equal(bodies.length, 1);
    assert.equal(res.outfits[0].complete, true);
    assert.deepEqual(res.outfits[0].warnings, [`Questa combinazione l'hai già indossata il ${label}.`]);
  });

  test("varietà con i look salvati: la combinazione recente si confronta con i look interi del giorno", async () => {
    const { ids, token } = await wardrobe(BASE);
    const { localDay } = await import("../src/services/outfitRules.js");
    const date = localDay("Europe/Rome", -3);
    const label = new Date(`${date}T00:00:00Z`).toLocaleDateString("it-IT", { day: "numeric", month: "long", timeZone: "UTC" });
    // Due look nello stesso giorno: giorno (camicia, chino, sneakers) e sera (maglietta, shorts).
    for (const [slot, itemIds] of [
      ["giorno", [ids.camicia!, ids.chino!, ids.sneakers!]],
      ["sera", [ids.maglietta!, ids.shorts!]],
    ] as const) {
      const res = await app.inject({
        method: "POST",
        url: "/outfits/wear",
        remoteAddress: `127.0.2.${userSeq}`,
        headers: { authorization: `Bearer ${token}` },
        payload: { itemIds, title: `Look ${slot}`, slot, date, timezone: "Europe/Rome" },
      });
      assert.equal(res.statusCode, 201, res.body);
    }
    queue.push({
      reply: "Ecco.",
      outfits: [
        { title: "Misto", item_ids: [ids.camicia!, ids.shorts!, ids.sneakers!] },
        { title: "Di nuovo", item_ids: [ids.camicia!, ids.chino!, ids.sneakers!] },
      ],
    });
    const res = await suggest(token);
    assert.equal(bodies.length, 1);
    assert.deepEqual(
      res.outfits.map((o: { title: string; warnings: string[] }) => [o.title, o.warnings]),
      [
        ["Misto", []],
        ["Di nuovo", [`Questa combinazione l'hai già indossata il ${label}.`]],
      ],
      "camicia del giorno + shorts della sera non sono mai stati indossati insieme",
    );
  });

  test("varietà nel ramo composto: sceglie l'altro top senza chiamate e spiega il bottom di ieri", async () => {
    const { userId, ids, token } = await wardrobe({ maglietta: ["top", 1], camicia: ["top", 2], chino: ["bottom", 2], sneakers: ["shoes", 2] });
    await wornOn(userId, [ids.camicia!], 10);
    await wornOn(userId, [ids.maglietta!, ids.chino!], 1);
    const res = await suggest(token);
    assert.equal(bodies.length, 0);
    assert.deepEqual(res.outfits[0].items.map((i: { id: string }) => i.id), [ids.camicia, ids.chino, ids.sneakers]);
    assert.deepEqual(res.outfits[0].warnings, ["Hai messo «chino» ieri, ma è l'unico capo «Sotto» adatto a oggi."]);
  });

  test("statistiche d'uso: oggi, 29, 30, 89 e 90 giorni fa → ultimo oggi, 2 usi in 30, 4 in 90; capi altrui esclusi", async () => {
    const { listWearStats } = await import("../src/repositories/wearStats.js");
    const { localDay } = await import("../src/services/outfitRules.js");
    const { userId, ids } = await wardrobe({ usato: ["top", 2], nuovo: ["top", 2] });
    const other = await wardrobe({ altrui: ["top", 2] });
    for (const days of [0, 29, 30, 89, 90]) await wornOn(userId, [ids.usato!], days);
    await wornOn(other.userId, [other.ids.altrui!], 0);
    const stats = await listWearStats(userId, localDay("Europe/Rome"));
    assert.deepEqual(Object.fromEntries(stats), {
      [ids.usato!]: { lastWorn: localDay("Europe/Rome"), uses30: 2, uses90: 4 },
      [ids.nuovo!]: { lastWorn: null, uses30: 0, uses90: 0 },
    });
    const past = await listWearStats(userId, localDay("Europe/Rome", -30));
    assert.deepEqual(
      past.get(ids.usato!),
      { lastWorn: localDay("Europe/Rome", -30), uses30: 1, uses90: 3 },
      "i giorni dopo `today` non contano",
    );
  });

  test("varietà con l'occasione domani: conta il giorno prima dell'occasione (oggi), non ieri", async () => {
    meteo = { apparent: 20, code: 0, hourly: { precip: 0 } };
    const { localDay } = await import("../src/services/outfitRules.js");
    const { userId, ids, token } = await wardrobe({ maglietta: ["top", 1], camicia: ["top", 2], shorts: ["bottom", 1], abito: ["dress", 2], sneakers: ["shoes", 2] });
    await wornOn(userId, [ids.shorts!], 0);
    await wornOn(userId, [ids.maglietta!], 1);
    queue.push({ reply: "Ecco.", outfits: [{ title: "Domani", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] });
    const res = await suggest(token, `${localDay("Europe/Rome", 1)}T12:00:00Z`);
    assert.equal(bodies.length, 1);
    assert.equal(res.weather.event.source, "selettore");
    assert.deepEqual(res.outfits[0].warnings, ["Hai messo «shorts» oggi, ma è l'unico capo «Sotto» adatto all'occasione."], "la maglietta è di ieri: due giorni prima");
    const sent = plain(bodies[0]);
    assert.ok(sent.includes(`Capi indossati il giorno prima dell'occasione (oggi): ${ids.shorts}`));
    assert.ok(!sent.includes(`Capi indossati ieri`));
  });

  test("ripetuto_ieri: senza alternative di stile simile il capo resta con la spiegazione", async () => {
    const { pool } = await import("../src/db/pool.js");
    const { userId, ids, token } = await wardrobe(BASE);
    await pool.query("UPDATE items SET formality = 'formal' WHERE id = $1", [ids.chino]);
    await wornOn(userId, [ids.shorts!], 1);
    queue.push({ reply: "Ecco.", outfits: [{ title: "Ieri", item_ids: [ids.maglietta!, ids.shorts!, ids.sneakers!] }] });
    const res = await suggest(token);
    assert.equal(bodies.length, 1, "nessuna alternativa: nessun secondo tentativo");
    assert.deepEqual(res.outfits[0].warnings, ["Hai messo «shorts» ieri, ma gli altri capi «Sotto» adatti a oggi hanno uno stile troppo diverso."]);
  });

  test("il pannello admin conta chiamate saltate, ID inventati, outfit scartati e secondi tentativi", async () => {
    const { pool } = await import("../src/db/pool.js");
    const expected = (
      await pool.query(
        `SELECT count(*) FILTER (WHERE kind = 'outfit_skipped')::int AS skipped,
                coalesce(sum(invented_ids), 0)::int AS invented,
                coalesce(sum(rejected_outfits), 0)::int AS rejected,
                count(*) FILTER (WHERE retry)::int AS retries
         FROM ai_events`,
      )
    ).rows[0];
    assert.ok(expected.skipped >= 1 && expected.invented >= 1 && expected.retries >= 3);
    const token = app.jwt.sign({ sub: "00000000-0000-4000-8000-0000000000ad", email: "admin@example.test" });
    const stats = await app.inject({ method: "GET", url: "/admin/stats", headers: { authorization: `Bearer ${token}` } });
    assert.equal(stats.statusCode, 200);
    assert.deepEqual(stats.json().stylist, {
      skipped7d: expected.skipped,
      inventedIds7d: expected.invented,
      rejectedOutfits7d: expected.rejected,
      retries7d: expected.retries,
    });
    assert.deepEqual(stats.json().ai.map((a: { kind: string }) => a.kind), ["tag", "outfit"]);

    const users = await app.inject({ method: "GET", url: "/admin/users", headers: { authorization: `Bearer ${token}` } });
    const skippedUser = (
      await pool.query("SELECT user_id FROM ai_events WHERE kind = 'outfit_skipped' LIMIT 1")
    ).rows[0].user_id;
    const row = users.json().users.find((u: { id: string }) => u.id === skippedUser);
    assert.equal(row.aiCalls, 0, "una chiamata saltata non è una chiamata AI");
  });
});
