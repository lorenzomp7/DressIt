// Test HTTP dell'API senza database né chiavi reali: il database punta a una porta
// chiusa, quindi qui si verificano autenticazione e validazione degli input, che
// avvengono prima di qualsiasi query.
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import type { FastifyInstance } from "fastify";

Object.assign(process.env, {
  NODE_ENV: "test",
  DATABASE_URL: "postgres://test:test@127.0.0.1:1/dressit_test",
  JWT_SECRET: "test-secret-di-almeno-trentadue-caratteri",
  GEMINI_API_KEY: "test",
  UPLOAD_DIR: mkdtempSync(join(tmpdir(), "dressit-uploads-")),
  ADMIN_EMAILS: "admin@example.com",
  CORS_ORIGIN: "http://localhost:3000",
});
delete process.env.CLOUDINARY_URL;

let app: FastifyInstance;
let userToken: string;
const ITEM_ID = "3f1c2b4a-5d6e-4f70-8a9b-0c1d2e3f4a5b";

before(async () => {
  const { buildApp } = await import("../src/app.js");
  app = await buildApp();
  await app.ready();
  userToken = app.jwt.sign({ sub: "00000000-0000-4000-8000-000000000001", email: "utente@example.com" });
});

after(async () => {
  await app?.close();
  const { pool } = await import("../src/db/pool.js");
  await pool.end();
});

const auth = (token = userToken) => ({ authorization: `Bearer ${token}` });

test("/health segnala database non raggiungibile con 503", async () => {
  const res = await app.inject({ method: "GET", url: "/health" });
  assert.equal(res.statusCode, 503);
  assert.deepEqual(res.json(), { status: "degraded", database: "unreachable" });
});

test("le rotte protette rispondono 401 senza token o con token non valido", async () => {
  for (const url of ["/items", "/auth/me", "/weather?lat=45&lon=9"]) {
    assert.equal((await app.inject({ method: "GET", url })).statusCode, 401, url);
  }
  const forged = await app.inject({ method: "GET", url: "/items", headers: auth("token.non.valido") });
  assert.equal(forged.statusCode, 401);
});

/** JWT HS256 firmato a mano con il segreto del test, senza passare da @fastify/jwt. */
function handmadeJwt(payload: Record<string, unknown>): string {
  const b64 = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const body = `${b64({ alg: "HS256", typ: "JWT" })}.${b64(payload)}`;
  const signature = createHmac("sha256", process.env.JWT_SECRET!).update(body).digest("base64url");
  return `${body}.${signature}`;
}

// Contesto: GHSA-x937-hj6v-793p (fast-jwt <=6.3.3 poteva accettare dalla cache del verificatore
// un token scaduto senza iat). In DressIt la cache dei token di fast-jwt non è attiva, quindi questo
// test non dimostra la correzione: verifica che un token scaduto senza iat sia rifiutato anche a
// richieste ripetute, così una futura attivazione della cache o un cambio di default non passa inosservato.
test("un token scaduto senza iat è rifiutato anche a richieste ripetute", async () => {
  const now = Math.floor(Date.now() / 1000);
  const sub = "00000000-0000-4000-8000-000000000002";
  // Controllo: lo stesso token costruito a mano ma non scaduto supera l'autenticazione
  // e arriva alla validazione delle coordinate (400), quindi la firma è corretta.
  const valid = await app.inject({
    method: "GET",
    url: "/weather?lat=999&lon=9",
    headers: auth(handmadeJwt({ sub, exp: now + 600 })),
  });
  assert.equal(valid.statusCode, 400);
  // Scaduto da un minuto e senza iat. Coordinate non valide: se l'autenticazione lo lasciasse
  // passare, la risposta sarebbe un 400 netto, senza richieste al servizio meteo.
  const expired = handmadeJwt({ sub, exp: now - 60 });
  for (const attempt of [1, 2]) {
    const res = await app.inject({ method: "GET", url: "/weather?lat=999&lon=9", headers: auth(expired) });
    assert.equal(res.statusCode, 401, `tentativo ${attempt}`);
  }
});

test("le rotte admin rispondono 403 a un utente normale", async () => {
  const res = await app.inject({ method: "GET", url: "/admin/stats", headers: auth() });
  assert.equal(res.statusCode, 403);
});

test("login e registrazione validano i dati prima di interrogare il database", async () => {
  const login = await app.inject({ method: "POST", url: "/auth/login", payload: { email: "non-una-email", password: "x" } });
  assert.equal(login.statusCode, 400);
  const register = await app.inject({
    method: "POST",
    url: "/auth/register",
    payload: { email: "nuovo@example.com", password: "corta" },
  });
  assert.equal(register.statusCode, 400);
  assert.match(register.json().error, /almeno 8 caratteri/);
});

test("i capi rifiutano ID non validi e modifiche fuori scala", async () => {
  const badId = await app.inject({ method: "GET", url: "/items/123", headers: auth() });
  assert.equal(badId.statusCode, 400);
  const badWarmth = await app.inject({
    method: "PATCH",
    url: `/items/${ITEM_ID}`,
    headers: auth(),
    payload: { warmth: 9 },
  });
  assert.equal(badWarmth.statusCode, 400);
});

test("'indossato oggi' richiede ID validi e un fuso orario esistente", async () => {
  const empty = await app.inject({ method: "POST", url: "/items/wear", headers: auth(), payload: { itemIds: [] } });
  assert.equal(empty.statusCode, 400);
  const badZone = await app.inject({
    method: "POST",
    url: "/items/wear",
    headers: auth(),
    payload: { itemIds: [ITEM_ID], timezone: "Europe/Atlantide" },
  });
  assert.equal(badZone.statusCode, 400);
});

test("'indossato' rifiuta giorni futuri o troppo vecchi prima di interrogare il database", async () => {
  const { dayIn } = await import("../src/domain.js");
  for (const date of [dayIn("Europe/Rome", -1), dayIn("Europe/Rome", 31), "2026-02-30"]) {
    const res = await app.inject({
      method: "POST",
      url: "/items/wear",
      headers: auth(),
      payload: { itemIds: [ITEM_ID], date, timezone: "Europe/Rome" },
    });
    assert.equal(res.statusCode, 400, date);
  }
});

test("annullare una conferma richiede un giorno valido e ID validi", async () => {
  for (const url of ["/items/wear", "/items/wear?date=ieri", `/items/wear?date=2026-01-01&itemIds=${ITEM_ID},123`]) {
    const res = await app.inject({ method: "DELETE", url, headers: auth() });
    assert.equal(res.statusCode, 400, url);
  }
  assert.equal((await app.inject({ method: "DELETE", url: "/items/wear?date=2026-01-01" })).statusCode, 401);
});

test("i look richiedono il token e validano titolo e capi", async () => {
  for (const [method, url] of [["GET", "/outfits"], ["POST", "/outfits"], ["GET", `/outfits/${ITEM_ID}`], ["PATCH", `/outfits/${ITEM_ID}`], ["DELETE", `/outfits/${ITEM_ID}`]] as const) {
    assert.equal((await app.inject({ method, url })).statusCode, 401, `${method} ${url}`);
  }
  for (const payload of [
    { title: "Ufficio", itemIds: [] },
    { title: "Ufficio", itemIds: [ITEM_ID, ITEM_ID] },
    { title: "x".repeat(81), itemIds: [ITEM_ID] },
    { title: "   ", itemIds: [ITEM_ID] },
    { title: "Ufficio", itemIds: [ITEM_ID], source: "altro" },
  ]) {
    const res = await app.inject({ method: "POST", url: "/outfits", headers: auth(), payload });
    assert.equal(res.statusCode, 400, JSON.stringify(payload));
  }
  const emptyPatch = await app.inject({ method: "PATCH", url: `/outfits/${ITEM_ID}`, headers: auth(), payload: {} });
  assert.equal(emptyPatch.statusCode, 400);
  assert.equal((await app.inject({ method: "GET", url: "/outfits/123", headers: auth() })).statusCode, 400);
});

test("il calendario dei look valida giorni e intervalli prima di interrogare il database", async () => {
  const { dayIn } = await import("../src/domain.js");
  const tz = "Europe/Rome";
  for (const plannedOn of [dayIn(tz, 1), dayIn(tz, -61), "domani"]) {
    const res = await app.inject({
      method: "POST",
      url: "/outfits/calendar",
      headers: auth(),
      payload: { outfitId: ITEM_ID, plannedOn, timezone: tz },
    });
    assert.equal(res.statusCode, 400, plannedOn);
  }
  const badSlot = await app.inject({
    method: "POST",
    url: "/outfits/calendar",
    headers: auth(),
    payload: { outfitId: ITEM_ID, plannedOn: dayIn(tz), slot: "notte" },
  });
  assert.equal(badSlot.statusCode, 400);
  for (const range of ["from=2026-03-02&to=2026-03-01", "from=2026-01-01&to=2026-03-05", "from=2026-01-01"]) {
    const res = await app.inject({ method: "GET", url: `/outfits/calendar?${range}`, headers: auth() });
    assert.equal(res.statusCode, 400, range);
  }
  const future = await app.inject({
    method: "POST",
    url: `/outfits/calendar/${ITEM_ID}/wear`,
    headers: auth(),
    payload: { date: dayIn(tz, -1) },
  });
  assert.equal(future.statusCode, 400);
  const wearFuture = await app.inject({
    method: "POST",
    url: "/outfits/wear",
    headers: auth(),
    payload: { outfitId: ITEM_ID, date: dayIn(tz, -1) },
  });
  assert.equal(wearFuture.statusCode, 400);
  for (const [method, url] of [["GET", "/outfits/calendar?from=2026-01-01&to=2026-01-02"], ["POST", "/outfits/wear"], ["DELETE", `/outfits/calendar/${ITEM_ID}`]] as const) {
    assert.equal((await app.inject({ method, url })).statusCode, 401, url);
  }
});

test("«Indosso questo» vuole un look salvato oppure i capi di una card, non entrambi", async () => {
  for (const payload of [
    { outfitId: ITEM_ID, itemIds: [ITEM_ID] },
    {},
    { itemIds: [], title: "Cena" },
    { itemIds: [ITEM_ID], title: "x".repeat(81) },
    { itemIds: [ITEM_ID], slot: "notte" },
  ]) {
    const res = await app.inject({ method: "POST", url: "/outfits/wear", headers: auth(), payload });
    assert.equal(res.statusCode, 400, JSON.stringify(payload));
  }
});

test("un ConflictError (corsa tra richieste) risponde 409 con il messaggio, senza dettagli del database", async () => {
  const { buildApp } = await import("../src/app.js");
  const { ConflictError } = await import("../src/repositories/outfits.js");
  const probe = await buildApp();
  const cause = Object.assign(new Error("deadlock detected"), { code: "40P01", detail: "Process 1 waits for ShareLock" });
  probe.get("/prova-conflitto", async () => {
    throw new ConflictError("40P01", cause);
  });
  await probe.ready();
  const res = await probe.inject({ method: "GET", url: "/prova-conflitto" });
  await probe.close();
  assert.equal(res.statusCode, 409);
  assert.deepEqual(res.json(), { error: "Il look o il calendario sono cambiati nel frattempo: riprova." });
  const err = new ConflictError("23505", Object.assign(new Error("duplicate"), { constraint: "outfit_calendar_outfit_day_idx" }));
  assert.equal(err.constraint, "outfit_calendar_outfit_day_idx");
  assert.equal((err.cause as Error).message, "duplicate");
});

test("meteo e suggerimenti validano coordinate e messaggio", async () => {
  const weather = await app.inject({ method: "GET", url: "/weather?lat=999&lon=9", headers: auth() });
  assert.equal(weather.statusCode, 400);
  const suggest = await app.inject({
    method: "POST",
    url: "/outfits/suggest",
    headers: auth(),
    payload: { message: "   " },
  });
  assert.equal(suggest.statusCode, 400);
});

test("l'ora dell'occasione (at) deve essere ISO con fuso, non passata e entro 7 giorni", async () => {
  const suggest = (at: string) =>
    app.inject({ method: "POST", url: "/outfits/suggest", headers: auth(), payload: { message: "cena elegante", at } });
  for (const at of ["domani", "2026-12-01T20:00", "2026-12-01T20:00+0100"]) {
    const res = await suggest(at);
    assert.equal(res.statusCode, 400, at);
    assert.match(res.json().error, /ISO 8601 con fuso/, at);
  }
  const notString = await app.inject({ method: "POST", url: "/outfits/suggest", headers: auth(), payload: { message: "cena", at: 1796151600000 } });
  assert.equal(notString.statusCode, 400);
  assert.match(notString.json().error, /^Ora dell'occasione non valida/);
  const past = await suggest("2020-01-01T00:00:00Z");
  assert.equal(past.statusCode, 400);
  assert.equal(past.json().error, "L'ora dell'occasione è già passata");
  const far = await suggest(new Date(Date.now() + 8 * 86_400_000).toISOString());
  assert.equal(far.statusCode, 400);
  assert.match(far.json().error, /troppo lontana/);
  const other = await app.inject({ method: "POST", url: "/outfits/suggest", headers: auth(), payload: { message: "" } });
  assert.equal(other.json().error, "Richiesta non valida", "gli altri errori restano generici");

  const { EventTimeSchema } = await import("../src/services/weather.js");
  const inOneDay = new Date(Date.now() + 86_400_000);
  const pad = (n: number) => String(n).padStart(2, "0");
  const noSeconds = `${inOneDay.getUTCFullYear()}-${pad(inOneDay.getUTCMonth() + 1)}-${pad(inOneDay.getUTCDate())}T${pad(inOneDay.getUTCHours())}:00+00:00`;
  assert.equal(EventTimeSchema.safeParse(noSeconds).success, true, "senza secondi ma con fuso");
  assert.equal(EventTimeSchema.safeParse(inOneDay.toISOString()).success, true, "con millisecondi e Z");
});
