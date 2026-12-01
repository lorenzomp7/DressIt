// Test della memoria degli utilizzi (modifiche 5, 2, 3, 4 del Piano): conferme dirette con data e
// annullamento, look salvati, calendario pianificato/indossato, più look nello stesso giorno.
// Richiede TEST_DATABASE_URL (un database usa e getta il cui nome contiene "test"), come mcp.test.ts.
// Gemini è simulato in locale (GEMINI_BASE_URL) e registra l'ultimo corpo ricevuto.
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

// Gemini simulato: risponde sempre con una proposta vuota e tiene l'ultimo corpo della richiesta.
let lastGeminiBody = "";
const gemini: Server = createServer((req, res) => {
  const chunks: Buffer[] = [];
  req.on("data", (c: Buffer) => chunks.push(c));
  req.on("end", () => {
    lastGeminiBody = Buffer.concat(chunks).toString("utf8");
    const text = JSON.stringify({ reply: "Ecco.", outfits: [] });
    res.setHeader("content-type", "application/json");
    res.end(JSON.stringify({ candidates: [{ content: { role: "model", parts: [{ text }] }, finishReason: "STOP" }] }));
  });
});
await new Promise<void>((resolve) => gemini.listen(0, "127.0.0.1", resolve));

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

const { dayIn } = await import("../src/domain.js");
const TZ = "Europe/Rome";
// Calcolati prima di ogni test, non al caricamento: la suite può scavalcare la mezzanotte.
let today = "";
let yesterday = "";
beforeEach(() => {
  today = dayIn(TZ);
  yesterday = dayIn(TZ, 1);
});

let app: FastifyInstance;
const USER_A = "00000000-0000-4000-8000-0000000000aa";
const USER_B = "00000000-0000-4000-8000-0000000000bb";
const ids: Record<string, string> = {};

before(async () => {
  const { buildApp } = await import("../src/app.js");
  app = await buildApp();
  await app.ready();
});

after(async () => {
  await app?.close();
  const { pool } = await import("../src/db/pool.js");
  await pool.end();
  gemini.close();
});

let requests = 0;
const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** app.inject con il token dell'utente; restituisce stato e JSON. */
async function http(user: string, method: "GET" | "POST" | "PATCH" | "DELETE", url: string, payload?: unknown) {
  const res = await app.inject({
    method,
    url,
    // Un indirizzo diverso per richiesta: il limite globale (120 al minuto per IP) non è l'oggetto di
    // questi test, che fanno molte richieste in pochi secondi.
    remoteAddress: `10.0.${Math.floor(requests / 250) % 250}.${requests++ % 250}`,
    headers: { authorization: `Bearer ${app.jwt.sign({ sub: user, email: `${user.slice(-2)}@example.test` })}` },
    ...(payload === undefined ? {} : { payload: payload as object }),
  });
  return { status: res.statusCode, body: res.body ? res.json() : null };
}

async function db() {
  return (await import("../src/db/pool.js")).pool;
}

/** Storico dell'utente A come elenco "capo giorno" ordinato. */
async function historyOf(user = USER_A): Promise<string[]> {
  const { rows } = await (await db()).query<{ k: string }>(
    `SELECT DISTINCT i.name || ' ' || h.worn_on::text AS k FROM item_wear_history h JOIN items i ON i.id = h.item_id
     WHERE i.user_id = $1 ORDER BY k`,
    [user],
  );
  return rows.map((r) => r.k);
}

/** Ultimo utilizzo di ogni capo di A, letto dall'API. */
async function lastWorn(): Promise<Record<string, string | null>> {
  const { body } = await http(USER_A, "GET", "/items");
  return Object.fromEntries(body.items.map((i: { name: string; lastWornAt: string | null }) => [i.name, i.lastWornAt]));
}

describe("con il database di test", { skip: TEST_DB ? false : "TEST_DATABASE_URL non impostata" }, () => {
  before(async () => {
    const { migrate } = await import("../src/db/migrate.js");
    const pool = await db();
    await migrate();
    await pool.query("TRUNCATE users CASCADE");
    await pool.query(
      `INSERT INTO users (id, email, password_hash) VALUES ($1, 'aa@example.test', 'x'), ($2, 'bb@example.test', 'x')`,
      [USER_A, USER_B],
    );
    const add = async (key: string, user: string, name: string, category: string) => {
      const { rows } = await pool.query<{ id: string }>(
        `INSERT INTO items (user_id, image_url, image_key, name, category)
         VALUES ($1, 'http://localhost/uploads/x.jpg', 'x.jpg', $2, $3) RETURNING id`,
        [user, name, category],
      );
      ids[key] = rows[0]!.id;
    };
    await add("camicia", USER_A, "camicia", "top");
    await add("jeans", USER_A, "jeans", "bottom");
    await add("giacca", USER_A, "giacca", "outerwear");
    await add("scarpe", USER_A, "scarpe", "shoes");
    await add("altrui", USER_B, "capo di B", "top");
  });

  describe("modifica 5: conferme dirette con data e annullamento", () => {
    test("conferma e annullamento lasciano storico e ultimi utilizzi identici", async () => {
      assert.equal((await http(USER_A, "POST", "/items/wear", { itemIds: [ids.camicia] })).status, 200);
      const historyBefore = await historyOf();
      const lastBefore = await lastWorn();
      assert.equal(lastBefore.camicia, today);

      const wear = await http(USER_A, "POST", "/items/wear", { itemIds: [ids.camicia, ids.jeans, ids.camicia] });
      assert.equal(wear.status, 200);
      assert.deepEqual(wear.body, { updated: 2, date: today, inserted: [ids.jeans] });
      assert.equal((await lastWorn()).jeans, today);

      const undo = await http(USER_A, "DELETE", `/items/wear?date=${today}&itemIds=${wear.body.inserted.join(",")}`);
      assert.deepEqual(undo, { status: 200, body: { removed: 1 } });
      assert.deepEqual(await historyOf(), historyBefore);
      assert.deepEqual(await lastWorn(), lastBefore);
    });

    test("registrare ieri non cambia l'ultimo utilizzo se esiste già oggi", async () => {
      await http(USER_A, "POST", "/items/wear", { itemIds: [ids.giacca] });
      const past = await http(USER_A, "POST", "/items/wear", { itemIds: [ids.giacca], date: yesterday });
      assert.deepEqual(past.body, { updated: 1, date: yesterday, inserted: [ids.giacca] });
      assert.equal((await lastWorn()).giacca, today);
      const history = await historyOf();
      assert.ok(history.includes(`giacca ${today}`) && history.includes(`giacca ${yesterday}`));
      // Il dettaglio del capo legge lo stesso ultimo utilizzo.
      assert.equal((await http(USER_A, "GET", `/items/${ids.giacca}`)).body.item.lastWornAt, today);
    });

    test("30 giorni fa si può segnare, domani e 31 giorni fa no", async () => {
      const oldest = dayIn(TZ, 30);
      assert.equal((await http(USER_A, "POST", "/items/wear", { itemIds: [ids.scarpe], date: oldest })).status, 200);
      const future = await http(USER_A, "POST", "/items/wear", { itemIds: [ids.scarpe], date: dayIn(TZ, -1) });
      assert.equal(future.status, 400);
      assert.match(future.body.error, /futuro/);
      assert.equal((await http(USER_A, "POST", "/items/wear", { itemIds: [ids.scarpe], date: dayIn(TZ, 31) })).status, 400);
      await http(USER_A, "DELETE", `/items/wear?date=${oldest}`);
    });

    test("annullare con un capo altrui risponde 404 e non toglie nulla", async () => {
      const before = await historyOf();
      const res = await http(USER_A, "DELETE", `/items/wear?date=${today}&itemIds=${ids.camicia},${ids.altrui}`);
      assert.equal(res.status, 404);
      assert.deepEqual(await historyOf(), before);
      assert.equal((await http(USER_A, "POST", "/items/wear", { itemIds: [ids.altrui] })).status, 404);
    });

    test("senza itemIds si annullano tutte le conferme dirette del giorno, solo dell'utente", async () => {
      await http(USER_B, "POST", "/items/wear", { itemIds: [ids.altrui] });
      const res = await http(USER_A, "DELETE", `/items/wear?date=${today}`);
      assert.equal(res.status, 200);
      assert.equal(res.body.removed, 2, "camicia e giacca di oggi");
      assert.ok(!(await historyOf()).some((k) => k.endsWith(today)));
      assert.ok((await historyOf()).includes(`giacca ${yesterday}`), "gli altri giorni restano");
      assert.deepEqual(await historyOf(USER_B), [`capo di B ${today}`]);
      await (await db()).query("DELETE FROM item_wear_history");
    });
  });
  describe("modifica 2: look salvati", () => {
    const names = (o: { items: { name: string }[] }) => o.items.map((i) => i.name);
    let lookId = "";

    test("un capo di un altro utente → 404 e nessun look creato", async () => {
      const res = await http(USER_A, "POST", "/outfits", { title: "Misto", itemIds: [ids.camicia, ids.altrui] });
      assert.equal(res.status, 404);
      assert.equal(res.body.error, "Uno o più capi non trovati");
      assert.equal(Number((await (await db()).query("SELECT count(*) FROM outfits")).rows[0].count), 0);
    });

    test("il look rispetta l'ordine dei capi e si rilegge uguale", async () => {
      const res = await http(USER_A, "POST", "/outfits", {
        title: "  Ufficio  ",
        source: "ai",
        itemIds: [ids.scarpe, ids.jeans, ids.camicia],
      });
      assert.equal(res.status, 201);
      lookId = res.body.outfit.id;
      assert.equal(res.body.outfit.title, "Ufficio");
      assert.equal(res.body.outfit.source, "ai");
      assert.equal(res.body.outfit.favourite, false);
      assert.deepEqual(names(res.body.outfit), ["scarpe", "jeans", "camicia"]);
      assert.deepEqual(res.body.outfit.missingItems, []);
      assert.deepEqual((await http(USER_A, "GET", `/outfits/${lookId}`)).body.outfit, res.body.outfit);
      const list = await http(USER_A, "GET", "/outfits");
      assert.deepEqual(list.body.outfits.map((o: { id: string }) => o.id), [lookId]);
    });

    test("PATCH rinomina, segna preferito e sostituisce i capi rinumerandoli", async () => {
      const second = await http(USER_A, "POST", "/outfits", { title: "Secondo", itemIds: [ids.giacca] });
      const res = await http(USER_A, "PATCH", `/outfits/${lookId}`, {
        title: "Ufficio smart",
        favourite: true,
        itemIds: [ids.camicia, ids.giacca, ids.scarpe],
      });
      assert.equal(res.status, 200);
      assert.equal(res.body.outfit.title, "Ufficio smart");
      assert.equal(res.body.outfit.favourite, true);
      assert.deepEqual(names(res.body.outfit), ["camicia", "giacca", "scarpe"]);
      const { rows } = await (await db()).query(
        "SELECT position, item_name FROM outfit_items WHERE outfit_id = $1 ORDER BY position",
        [lookId],
      );
      assert.deepEqual(rows, [
        { position: 0, item_name: "camicia" },
        { position: 1, item_name: "giacca" },
        { position: 2, item_name: "scarpe" },
      ]);
      // Preferiti prima, poi i più recenti.
      const list = await http(USER_A, "GET", "/outfits");
      assert.deepEqual(list.body.outfits.map((o: { id: string }) => o.id), [lookId, second.body.outfit.id]);
      await http(USER_A, "DELETE", `/outfits/${second.body.outfit.id}`);
    });

    test("PATCH con un capo altrui → 404 e look invariato", async () => {
      const before = (await http(USER_A, "GET", `/outfits/${lookId}`)).body.outfit;
      const res = await http(USER_A, "PATCH", `/outfits/${lookId}`, { title: "No", itemIds: [ids.altrui] });
      assert.equal(res.status, 404);
      assert.deepEqual((await http(USER_A, "GET", `/outfits/${lookId}`)).body.outfit, before);
    });

    test("un altro utente non vede, non modifica e non elimina il look", async () => {
      assert.deepEqual((await http(USER_B, "GET", "/outfits")).body, { outfits: [] });
      assert.equal((await http(USER_B, "GET", `/outfits/${lookId}`)).status, 404);
      assert.equal((await http(USER_B, "PATCH", `/outfits/${lookId}`, { title: "Mio" })).status, 404);
      assert.equal((await http(USER_B, "DELETE", `/outfits/${lookId}`)).status, 404);
      assert.equal((await http(USER_A, "GET", `/outfits/${lookId}`)).body.outfit.title, "Ufficio smart");
    });

    test("eliminare un capo lascia il look con i capi rimanenti e lo segnala", async () => {
      assert.equal((await http(USER_A, "DELETE", `/items/${ids.scarpe}`)).status, 204);
      const { outfit } = (await http(USER_A, "GET", `/outfits/${lookId}`)).body;
      assert.deepEqual(names(outfit), ["camicia", "giacca"]);
      assert.deepEqual(outfit.missingItems, ["scarpe"]);
    });

    test("le rotte statiche sotto /outfits non finiscono in /outfits/:id; un look eliminato sparisce", async () => {
      assert.equal((await http(USER_A, "GET", "/outfits/non-un-id")).status, 400);
      assert.equal((await http(USER_A, "POST", "/outfits/suggest", { message: "  " })).status, 400);
      assert.equal((await http(USER_A, "DELETE", `/outfits/${lookId}`)).status, 204);
      assert.equal((await http(USER_A, "GET", `/outfits/${lookId}`)).status, 404);
    });
  });
  describe("modifica 3: look pianificato e look indossato", () => {
    let look = "";
    let planId = "";
    const memory = async (user = USER_A) => (await import("../src/repositories/wearHistory.js")).listWearHistory(user);
    const names = (e: { items: { name: string }[] }) => e.items.map((i) => i.name);
    const calendarOf = async (from: string, to: string, user = USER_A) =>
      (await http(user, "GET", `/outfits/calendar?from=${from}&to=${to}&timezone=${TZ}`)).body.entries;

    test("un look pianificato non entra nella memoria e non cambia l'ultimo utilizzo", async () => {
      look = (await http(USER_A, "POST", "/outfits", { title: "Cena", itemIds: [ids.camicia, ids.jeans] })).body.outfit.id;
      const lastBefore = await lastWorn();
      const plan = await http(USER_A, "POST", "/outfits/calendar", { outfitId: look, plannedOn: today, slot: "sera" });
      assert.equal(plan.status, 201);
      planId = plan.body.entry.id;
      assert.equal(plan.body.entry.status, "pianificato");
      assert.equal(plan.body.entry.plannedOn, today);
      assert.equal(plan.body.entry.wornOn, null);
      assert.equal(plan.body.entry.title, "Cena");
      assert.deepEqual(names(plan.body.entry), ["camicia", "jeans"]);
      // Stesso giorno e momento: il piano aperto viene sostituito, non duplicato.
      const again = await http(USER_A, "POST", "/outfits/calendar", { outfitId: look, plannedOn: today, slot: "sera" });
      assert.equal(again.body.entry.id, planId);
      assert.deepEqual(await memory(), []);
      assert.deepEqual(await lastWorn(), lastBefore);
      assert.deepEqual((await calendarOf(yesterday, dayIn(TZ, -1))).map((e: { id: string }) => e.id), [planId]);
    });

    test("confermato compare una sola volta nella memoria; una seconda conferma → 409", async () => {
      await http(USER_A, "POST", "/items/wear", { itemIds: [ids.camicia] });
      const res = await http(USER_A, "POST", `/outfits/calendar/${planId}/wear`, { timezone: TZ });
      assert.equal(res.status, 200);
      assert.equal(res.body.entry.status, "indossato");
      assert.equal(res.body.entry.wornOn, today);
      assert.deepEqual(await memory(), [
        {
          date: today,
          itemIds: [ids.camicia, ids.jeans].sort(),
          looks: [{ title: "Cena", slot: "sera", itemIds: [ids.camicia, ids.jeans] }],
        },
      ]);
      assert.equal((await lastWorn()).jeans, today);

      assert.equal((await http(USER_A, "POST", `/outfits/calendar/${planId}/wear`, { timezone: TZ })).status, 409);
      const idem = await http(USER_A, "POST", "/outfits/wear", { outfitId: look, timezone: TZ });
      assert.equal(idem.status, 200);
      assert.equal(idem.body.outcome, "già indossato");
      assert.equal(idem.body.entry.id, planId);
      const saved = (await http(USER_A, "GET", `/outfits/${look}`)).body.outfit;
      assert.equal(saved.timesWorn, 1);
      assert.equal(saved.lastWornOn, today);
    });

    test("annullare la conferma torna a «pianificato», toglie le copie e lascia le conferme dirette", async () => {
      const res = await http(USER_A, "DELETE", `/outfits/calendar/${planId}/wear?timezone=${TZ}`);
      assert.equal(res.status, 200);
      assert.equal(res.body.entry.status, "pianificato");
      assert.equal(res.body.entry.wornOn, null);
      assert.deepEqual(await memory(), [{ date: today, itemIds: [ids.camicia] }]);
      assert.equal((await lastWorn()).jeans, null);
      assert.equal((await http(USER_A, "DELETE", `/outfits/calendar/${planId}/wear`)).status, 409);
      assert.equal((await http(USER_A, "GET", `/outfits/${look}`)).body.outfit.timesWorn, 0);
    });

    test("un piano passato non confermato resta visibile come «non indossato»", async () => {
      const { rows } = await (await db()).query<{ id: string }>(
        "INSERT INTO outfit_calendar (user_id, outfit_id, planned_on) VALUES ($1, $2, $3) RETURNING id",
        [USER_A, look, yesterday],
      );
      const past = (await calendarOf(yesterday, today)).find((e: { id: string }) => e.id === rows[0]!.id);
      assert.equal(past.status, "non indossato");
      const res = await http(USER_A, "POST", `/outfits/calendar/${rows[0]!.id}/wear`, { date: yesterday, timezone: TZ });
      assert.equal(res.body.entry.status, "indossato");
      assert.equal(res.body.entry.wornOn, yesterday);
    });

    test("eliminare il look tiene le voci indossate con il titolo e toglie i piani aperti", async () => {
      assert.equal((await http(USER_A, "DELETE", `/outfits/${look}`)).status, 204);
      const entries = await calendarOf(yesterday, today);
      assert.equal(entries.length, 1, "il piano aperto di oggi è sparito");
      assert.equal(entries[0].outfitId, null);
      assert.equal(entries[0].title, "Cena");
      assert.equal(entries[0].status, "indossato");
      assert.deepEqual(names(entries[0]), ["camicia", "jeans"]);
      assert.ok((await memory()).some((d) => d.date === yesterday));
      // Togliere la voce toglie anche le sue copie dalla memoria.
      assert.equal((await http(USER_A, "DELETE", `/outfits/calendar/${entries[0].id}`)).status, 204);
      assert.ok(!(await memory()).some((d) => d.date === yesterday));
    });

    test("look e voci di un altro utente → 404", async () => {
      const bLook = (await http(USER_B, "POST", "/outfits", { title: "Di B", itemIds: [ids.altrui] })).body.outfit.id;
      assert.equal((await http(USER_A, "POST", "/outfits/calendar", { outfitId: bLook, plannedOn: today })).status, 404);
      assert.equal((await http(USER_A, "POST", "/outfits/wear", { outfitId: bLook })).status, 404);
      const bPlan = (await http(USER_B, "POST", "/outfits/calendar", { outfitId: bLook, plannedOn: today })).body.entry.id;
      assert.equal((await http(USER_A, "POST", `/outfits/calendar/${bPlan}/wear`, {})).status, 404);
      assert.equal((await http(USER_A, "DELETE", `/outfits/calendar/${bPlan}/wear`)).status, 404);
      assert.equal((await http(USER_A, "DELETE", `/outfits/calendar/${bPlan}`)).status, 404);
      assert.deepEqual(await calendarOf(yesterday, today), []);
      assert.equal((await http(USER_B, "DELETE", `/outfits/calendar/${bPlan}`)).status, 204);
    });

    test("un look senza più capi non si può segnare indossato (409) e non lascia voci", async () => {
      const { rows } = await (await db()).query<{ id: string }>(
        `INSERT INTO items (user_id, image_url, image_key, name, category)
         VALUES ($1, 'http://localhost/uploads/x.jpg', 'x.jpg', 'cintura', 'accessory') RETURNING id`,
        [USER_A],
      );
      const belt = (await http(USER_A, "POST", "/outfits", { title: "Solo cintura", itemIds: [rows[0]!.id] })).body.outfit.id;
      await http(USER_A, "DELETE", `/items/${rows[0]!.id}`);
      const res = await http(USER_A, "POST", "/outfits/wear", { outfitId: belt });
      assert.equal(res.status, 409);
      assert.equal(res.body.error, "Il look non ha più capi");
      assert.deepEqual(await calendarOf(yesterday, today), []);
      await http(USER_A, "DELETE", `/outfits/${belt}`);
    });
  });
  describe("modifica 4: più look nello stesso giorno senza raddoppiare gli utilizzi", () => {
    const memory = async () => (await import("../src/repositories/wearHistory.js")).listWearHistory(USER_A);
    const todayMemory = async () => (await memory()).find((d) => d.date === today);
    const entries: string[] = [];
    let office = "";

    before(async () => {
      const pool = await db();
      await pool.query("DELETE FROM outfit_calendar");
      await pool.query("DELETE FROM item_wear_history");
    });

    test("due look con una giacca in comune: 2 eventi, 1 giorno per la giacca", async () => {
      office = (await http(USER_A, "POST", "/outfits", { title: "Ufficio", itemIds: [ids.camicia, ids.giacca] })).body.outfit.id;
      // Ordine di registrazione inverso al momento: la memoria li mette comunque giorno → sera.
      const dinner = await http(USER_A, "POST", "/outfits/wear", {
        itemIds: [ids.jeans, ids.giacca],
        title: "Cena",
        slot: "sera",
        timezone: TZ,
      });
      assert.equal(dinner.status, 201);
      assert.equal(dinner.body.outcome, "creato");
      assert.equal(dinner.body.entry.outfitId, null);
      assert.equal(dinner.body.entry.title, "Cena");
      const work = await http(USER_A, "POST", "/outfits/wear", { outfitId: office, slot: "giorno", timezone: TZ });
      assert.equal(work.status, 201);
      entries.push(work.body.entry.id, dinner.body.entry.id);

      const cal = (await http(USER_A, "GET", `/outfits/calendar?from=${today}&to=${today}`)).body.entries;
      assert.deepEqual(cal.map((e: { title: string }) => e.title), ["Ufficio", "Cena"]);

      const day = await todayMemory();
      assert.deepEqual(day?.itemIds, [ids.camicia, ids.giacca, ids.jeans].sort(), "la giacca compare una volta");
      assert.deepEqual(day?.looks, [
        { title: "Ufficio", slot: "giorno", itemIds: [ids.camicia, ids.giacca] },
        { title: "Cena", slot: "sera", itemIds: [ids.jeans, ids.giacca] },
      ]);
      const { rows } = await (await db()).query(
        "SELECT count(DISTINCT worn_on)::int AS days, count(*)::int AS rows FROM item_wear_history WHERE item_id = $1",
        [ids.giacca],
      );
      assert.deepEqual(rows[0], { days: 1, rows: 2 });
      assert.equal((await lastWorn()).giacca, today);
    });

    test("lo stesso look salvato due volte nello stesso giorno resta una voce", async () => {
      const again = await http(USER_A, "POST", "/outfits/wear", { outfitId: office, slot: "sera", timezone: TZ });
      assert.equal(again.status, 200);
      assert.equal(again.body.outcome, "già indossato");
      assert.equal(again.body.entry.id, entries[0]);
      const { rows } = await (await db()).query("SELECT count(*)::int AS n FROM outfit_calendar WHERE outfit_id = $1", [office]);
      assert.equal(rows[0].n, 1);
      assert.equal((await http(USER_A, "GET", `/outfits/${office}`)).body.outfit.timesWorn, 1);
    });

    test("lo stylist riceve i look interi del giorno, non quelli solo pianificati", async () => {
      const pool = await db();
      // Con le regole di copertura (modifica 34) un armadio da 1 sopra + 1 sotto non arriva a Gemini:
      // un capo sopra e uno sotto in più, solo per questo test.
      const { rows: extra } = await pool.query<{ id: string }>(
        `INSERT INTO items (user_id, image_url, image_key, name, category)
         VALUES ($1, 'http://localhost/uploads/x.jpg', 'x.jpg', 'polo', 'top'),
                ($1, 'http://localhost/uploads/x.jpg', 'x.jpg', 'chino', 'bottom') RETURNING id`,
        [USER_A],
      );
      const planned = (await http(USER_A, "POST", "/outfits", { title: "Gita solo pianificata", itemIds: [ids.jeans] })).body.outfit.id;
      try {
        await http(USER_A, "POST", "/outfits/calendar", { outfitId: planned, plannedOn: today, slot: "altro" });
        lastGeminiBody = "";
        const res = await http(USER_A, "POST", "/outfits/suggest", { message: "cosa metto domani?", timezone: TZ });
        assert.equal(res.status, 200);
        assert.match(lastGeminiBody, /looks/);
        assert.match(lastGeminiBody, /Ufficio/);
        assert.match(lastGeminiBody, /Cena/);
        assert.match(lastGeminiBody, /look interi indossati quel giorno/);
        assert.doesNotMatch(lastGeminiBody, /Gita solo pianificata/);
      } finally {
        await http(USER_A, "DELETE", `/outfits/${planned}`);
        await pool.query("DELETE FROM items WHERE id = ANY($1::uuid[])", [extra.map((r) => r.id)]);
      }
    });

    test("annullare un look toglie solo i suoi capi: la giacca resta finché c'è l'altro", async () => {
      assert.equal((await http(USER_A, "DELETE", `/outfits/calendar/${entries[1]}`)).status, 204);
      let day = await todayMemory();
      assert.deepEqual(day?.itemIds, [ids.camicia, ids.giacca].sort());
      assert.equal(day?.looks?.length, 1);

      const undo = await http(USER_A, "DELETE", `/outfits/calendar/${entries[0]}/wear`);
      assert.deepEqual(undo, { status: 200, body: { entry: null } }, "senza piano la voce sparisce");
      day = await todayMemory();
      assert.equal(day, undefined);
      assert.equal((await lastWorn()).giacca, null);
    });

    test("un look AI con un capo altrui → 404 e nessuna voce", async () => {
      const res = await http(USER_A, "POST", "/outfits/wear", { itemIds: [ids.jeans, ids.altrui], title: "Misto" });
      assert.equal(res.status, 404);
      const { rows } = await (await db()).query("SELECT count(*)::int AS n FROM outfit_calendar WHERE user_id = $1", [USER_A]);
      assert.equal(rows[0].n, 0);
    });
  });
  describe("correzioni dopo revisione: concorrenza, doppioni, rete di sicurezza", () => {
    let look = "";
    const pool = () => db();
    const count = async (sql: string, params: unknown[] = []) =>
      Number((await (await pool()).query(sql, params)).rows[0].n);
    const newLook = async (title: string, itemIds: string[]) =>
      (await http(USER_A, "POST", "/outfits", { title, itemIds })).body.outfit.id as string;

    before(async () => {
      const p = await pool();
      await p.query("DELETE FROM outfit_calendar");
      await p.query("DELETE FROM item_wear_history");
      await p.query("DELETE FROM outfits");
    });

    test("conferma ed eliminazione del look in parallelo: mai 500, stato coerente", async () => {
      for (let i = 0; i < 6; i++) {
        look = await newLook(`Corsa ${i}`, [ids.camicia, ids.jeans]);
        const plan = (await http(USER_A, "POST", "/outfits/calendar", { outfitId: look, plannedOn: today })).body.entry.id;
        // Ritardi diversi per incrociare le due transazioni in punti diversi.
        const [confirm, remove] = await Promise.all([
          http(USER_A, "POST", `/outfits/calendar/${plan}/wear`, { timezone: TZ }),
          sleep(i * 3).then(() => http(USER_A, "DELETE", `/outfits/${look}`)),
        ]);
        assert.ok([200, 404, 409].includes(confirm.status), `conferma ${confirm.status}`);
        assert.equal(remove.status, 204);
        // Se la conferma è arrivata prima, la voce resta indossata senza look; altrimenti sparisce.
        const left = await count("SELECT count(*) AS n FROM outfit_calendar WHERE id = $1", [plan]);
        assert.equal(left, confirm.status === 200 ? 1 : 0);
        assert.equal(await count("SELECT count(*) AS n FROM item_wear_history WHERE entry_id = $1", [plan]), left * 2);
        await (await pool()).query("DELETE FROM outfit_calendar");
      }
    });

    test("«Annulla conferma» ed eliminazione del look in parallelo: la voce sparisce, nessun CHECK violato", async () => {
      for (let i = 0; i < 6; i++) {
        look = await newLook(`Annulla ${i}`, [ids.giacca]);
        const plan = (await http(USER_A, "POST", "/outfits/calendar", { outfitId: look, plannedOn: today })).body.entry.id;
        assert.equal((await http(USER_A, "POST", `/outfits/calendar/${plan}/wear`, { timezone: TZ })).status, 200);
        const [undo, remove] = await Promise.all([
          sleep((i % 3) * 3).then(() => http(USER_A, "DELETE", `/outfits/calendar/${plan}/wear`)),
          sleep(Math.floor(i / 3) * 3).then(() => http(USER_A, "DELETE", `/outfits/${look}`)),
        ]);
        assert.equal(undo.status, 200, JSON.stringify(undo.body));
        assert.equal(remove.status, 204);
        assert.equal(await count("SELECT count(*) AS n FROM outfit_calendar WHERE id = $1", [plan]), 0);
        assert.equal(await count("SELECT count(*) AS n FROM item_wear_history WHERE entry_id IS NOT NULL"), 0);
      }
    });

    test("la stessa card AI toccata più volte insieme: una voce, le altre «già indossato»", async () => {
      const orders = [[ids.jeans, ids.giacca], [ids.giacca, ids.jeans], [ids.jeans, ids.giacca, ids.jeans], [ids.giacca, ids.jeans]];
      const res = await Promise.all(
        orders.map((itemIds) => http(USER_A, "POST", "/outfits/wear", { itemIds, title: "Card", timezone: TZ })),
      );
      assert.deepEqual(res.map((r) => r.status).sort(), [200, 200, 200, 201]);
      assert.ok(res.filter((r) => r.status === 200).every((r) => r.body.outcome === "già indossato"));
      assert.equal(new Set(res.map((r) => r.body.entry.id)).size, 1);
      assert.equal(await count("SELECT count(*) AS n FROM outfit_calendar WHERE outfit_id IS NULL AND worn_on = $1", [today]), 1);
      // Un'altra card (capi diversi) nello stesso giorno resta un evento a sé.
      const other = await http(USER_A, "POST", "/outfits/wear", { itemIds: [ids.giacca], title: "Altra", timezone: TZ });
      assert.equal(other.status, 201);
    });

    test("lo stesso look salvato registrato più volte insieme: 201 una volta, poi 200 «già indossato»", async () => {
      look = await newLook("Parallelo", [ids.camicia]);
      const res = await Promise.all([0, 1, 2, 3].map(() => http(USER_A, "POST", "/outfits/wear", { outfitId: look, timezone: TZ })));
      assert.deepEqual(res.map((r) => r.status).sort(), [200, 200, 200, 201]);
      assert.equal(await count("SELECT count(*) AS n FROM outfit_calendar WHERE outfit_id = $1", [look]), 1);
    });

    test("salvare una card già indossata: il giorno conta per il look e niente doppioni", async () => {
      const worn = await http(USER_A, "POST", "/outfits/wear", { itemIds: [ids.camicia, ids.jeans], title: "Brunch" });
      const saved = await http(USER_A, "POST", "/outfits", {
        title: "Brunch",
        source: "ai",
        itemIds: [ids.jeans, ids.camicia],
        fromEntryId: worn.body.entry.id,
      });
      assert.equal(saved.status, 201);
      assert.equal(saved.body.outfit.timesWorn, 1);
      assert.equal(saved.body.outfit.lastWornOn, today);
      const again = await http(USER_A, "POST", "/outfits/wear", { outfitId: saved.body.outfit.id });
      assert.equal(again.body.outcome, "già indossato");
      assert.equal(again.body.entry.id, worn.body.entry.id);

      // La stessa card toccata di nuovo dopo il salvataggio: è la stessa voce, ora del look.
      const card = await http(USER_A, "POST", "/outfits/wear", { itemIds: [ids.jeans, ids.camicia], title: "Brunch" });
      assert.equal(card.status, 200);
      assert.equal(card.body.outcome, "già indossato");
      assert.equal(card.body.entry.id, worn.body.entry.id);
      assert.equal(card.body.entry.outfitId, saved.body.outfit.id);

      const twice = await http(USER_A, "POST", "/outfits", { title: "Brunch bis", source: "ai", itemIds: [ids.camicia, ids.jeans] });
      assert.equal(twice.status, 200);
      assert.equal(twice.body.outfit.id, saved.body.outfit.id);
      // Una voce non dell'utente o con capi diversi non viene collegata.
      const foreign = await http(USER_A, "POST", "/outfits", {
        title: "Giacca",
        source: "ai",
        itemIds: [ids.giacca, ids.camicia],
        fromEntryId: worn.body.entry.id,
      });
      assert.equal(foreign.status, 201);
      assert.equal(foreign.body.outfit.timesWorn, 0);

      const together = await Promise.all(
        [0, 1, 2].map(() => http(USER_A, "POST", "/outfits", { title: "Insieme", source: "ai", itemIds: [ids.giacca, ids.jeans] })),
      );
      assert.deepEqual(together.map((r) => r.status).sort(), [200, 200, 201]);
      assert.equal(new Set(together.map((r) => r.body.outfit.id)).size, 1);
      // Un look manuale con gli stessi capi resta possibile.
      assert.equal((await http(USER_A, "POST", "/outfits", { title: "Mio", itemIds: [ids.giacca, ids.jeans] })).status, 201);
    });

    test("collegare la voce di una card e registrare lo stesso look in parallelo: un solo utilizzo, niente 409", async () => {
      for (let i = 0; i < 6; i++) {
        const p = await pool();
        await p.query("DELETE FROM outfit_calendar");
        await p.query("DELETE FROM outfits WHERE source = 'ai'");
        const items = [ids.camicia, ids.giacca];
        const look = (await http(USER_A, "POST", "/outfits", { title: "Card salvata", source: "ai", itemIds: items })).body.outfit.id;
        // Una voce della stessa card senza look (com'era prima di salvarla).
        const { rows } = await p.query<{ id: string }>(
          `INSERT INTO outfit_calendar (user_id, title, worn_on, slot, worn_recorded_at) VALUES ($1, 'Card', $2, 'giorno', now()) RETURNING id`,
          [USER_A, today],
        );
        await p.query(
          "INSERT INTO item_wear_history (item_id, worn_on, entry_id) SELECT unnest($1::uuid[]), $2, $3",
          [items, today, rows[0]!.id],
        );
        const [save, wear] = await Promise.all([
          sleep((i % 2) * 3).then(() =>
            http(USER_A, "POST", "/outfits", { title: "Card", source: "ai", itemIds: items, fromEntryId: rows[0]!.id }),
          ),
          sleep(((i + 1) % 2) * 3).then(() => http(USER_A, "POST", "/outfits/wear", { outfitId: look, timezone: TZ })),
        ]);
        assert.equal(save.status, 200, JSON.stringify(save.body));
        assert.ok([200, 201].includes(wear.status), JSON.stringify(wear.body));
        assert.equal(await count("SELECT count(*) AS n FROM outfit_calendar WHERE outfit_id = $1 AND worn_on = $2", [look, today]), 1);
        assert.equal((await http(USER_A, "GET", `/outfits/${look}`)).body.outfit.timesWorn, 1);
      }
    });

    test("deadlock e vincoli violati da una corsa diventano 409, mai 500", async () => {
      const { withTransaction, ConflictError } = await import("../src/repositories/outfits.js");
      for (const code of ["40P01", "23505", "23514", "23503"]) {
        await assert.rejects(
          withTransaction(async () => {
            throw Object.assign(new Error("corsa"), { code });
          }),
          (err: unknown) => err instanceof ConflictError && err.statusCode === 409 && err.code === code,
        );
      }
      await assert.rejects(
        withTransaction(async () => {
          throw Object.assign(new Error("altro"), { code: "42P01" });
        }),
        (err: unknown) => !(err instanceof ConflictError),
      );
    });

    test("eliminare un capo restituisce ancora il suo ultimo utilizzo", async () => {
      const p = await pool();
      const { rows } = await p.query<{ id: string }>(
        `INSERT INTO items (user_id, image_url, image_key, name, category)
         VALUES ($1, 'http://localhost/uploads/x.jpg', 'x.jpg', 'sciarpa', 'accessory') RETURNING id`,
        [USER_A],
      );
      await http(USER_A, "POST", "/items/wear", { itemIds: [rows[0]!.id], date: yesterday });
      const { deleteItem } = await import("../src/repositories/items.js");
      assert.equal((await deleteItem(USER_A, rows[0]!.id))?.lastWornAt, yesterday);
    });
  });
  describe("modifiche 3/7: pianificare dall'outfit restituisce il piano sostituito", () => {
    test("replaced: null se il giorno e il momento erano liberi o il look è lo stesso, altrimenti il look precedente", async () => {
      const tomorrow = dayIn(TZ, -1);
      const look = async (title: string, itemIds: string[]) =>
        (await http(USER_A, "POST", "/outfits", { title, itemIds })).body.outfit.id as string;
      const a = await look("Cena A", [ids.camicia!, ids.jeans!]);
      const b = await look("Cena B", [ids.jeans!, ids.giacca!]);
      const plan = (outfitId: string, slot = "sera") =>
        http(USER_A, "POST", "/outfits/calendar", { outfitId, plannedOn: tomorrow, slot, timezone: TZ });

      const first = await plan(a);
      assert.equal(first.status, 201);
      assert.equal(first.body.replaced, null);
      assert.equal((await plan(a)).body.replaced, null, "lo stesso look ripianificato non sostituisce niente");

      const second = await plan(b);
      assert.equal(second.status, 201);
      assert.deepEqual(second.body.replaced, { outfitId: a, title: "Cena A" });
      assert.equal(second.body.entry.id, first.body.entry.id, "il piano aperto del momento è uno solo");
      assert.equal(second.body.entry.title, "Cena B");

      // «Annulla» nella PWA: ripianifica il look sostituito.
      const undo = await plan(a);
      assert.deepEqual(undo.body.replaced, { outfitId: b, title: "Cena B" });
      assert.equal(undo.body.entry.title, "Cena A");

      const day = await plan(b, "giorno");
      assert.equal(day.body.replaced, null, "un altro momento dello stesso giorno è libero");

      // Un look di un altro utente non si pianifica e non rivela il piano.
      assert.equal((await http(USER_B, "POST", "/outfits/calendar", { outfitId: a, plannedOn: tomorrow, slot: "sera" })).status, 404);

      for (const entry of [first.body.entry.id, day.body.entry.id]) {
        assert.equal((await http(USER_A, "DELETE", `/outfits/calendar/${entry}`)).status, 204);
      }
      await http(USER_A, "DELETE", `/outfits/${a}`);
      await http(USER_A, "DELETE", `/outfits/${b}`);
    });
  });
});
