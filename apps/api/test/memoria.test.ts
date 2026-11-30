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
import { after, before, describe, test } from "node:test";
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
const today = dayIn(TZ);
const yesterday = dayIn(TZ, 1);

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

/** app.inject con il token dell'utente; restituisce stato e JSON. */
async function http(user: string, method: "GET" | "POST" | "PATCH" | "DELETE", url: string, payload?: unknown) {
  const res = await app.inject({
    method,
    url,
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
});
