// Test delle rotte /mismatch-rules (regole «Non abbinare», modifica 33) con il database di test.
// Senza TEST_DATABASE_URL resta solo il controllo dell'autenticazione, come in mcp.test.ts.
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, describe, test } from "node:test";
import type { FastifyInstance } from "fastify";

const TEST_DB = process.env.TEST_DATABASE_URL;
if (TEST_DB && !/test/i.test(new URL(TEST_DB).pathname)) {
  throw new Error("TEST_DATABASE_URL deve puntare a un database di test (il nome deve contenere 'test'): i test lo svuotano");
}

Object.assign(process.env, {
  NODE_ENV: "test",
  DATABASE_URL: TEST_DB ?? "postgres://test:test@127.0.0.1:1/dressit_test",
  JWT_SECRET: "test-secret-di-almeno-trentadue-caratteri",
  GEMINI_API_KEY: "test",
  UPLOAD_DIR: mkdtempSync(join(tmpdir(), "dressit-uploads-")),
  CORS_ORIGIN: "http://localhost:3000",
});
delete process.env.CLOUDINARY_URL;

let app: FastifyInstance;

before(async () => {
  const { buildApp } = await import("../src/app.js");
  app = await buildApp();
  await app.ready();
});

after(async () => {
  await app?.close();
  const { pool } = await import("../src/db/pool.js");
  await pool.end();
});

test("/mismatch-rules senza token risponde 401", async () => {
  for (const [method, url] of [
    ["GET", "/mismatch-rules"],
    ["POST", "/mismatch-rules"],
    ["DELETE", "/mismatch-rules/3f1c2b4a-5d6e-4f70-8a9b-0c1d2e3f4a5b"],
  ] as const) {
    assert.equal((await app.inject({ method, url })).statusCode, 401, `${method} ${url}`);
  }
});

describe("con il database di test", { skip: TEST_DB ? false : "TEST_DATABASE_URL non impostata" }, () => {
  let userSeq = 0;

  before(async () => {
    const { migrate } = await import("../src/db/migrate.js");
    const { pool } = await import("../src/db/pool.js");
    await migrate();
    await pool.query("TRUNCATE users CASCADE");
  });

  /** Nuovo utente con i capi indicati (chiave → [categoria, tipo]). */
  async function user(items: Record<string, [string, string]>) {
    const { pool } = await import("../src/db/pool.js");
    userSeq++;
    const userId = `00000000-0000-4000-8000-${String(userSeq).padStart(12, "0")}`;
    await pool.query("INSERT INTO users (id, email, password_hash) VALUES ($1, $2, 'x')", [userId, `r${userSeq}@example.test`]);
    const ids: Record<string, string> = {};
    for (const [key, [category, subcategory]] of Object.entries(items)) {
      const { rows } = await pool.query<{ id: string }>(
        `INSERT INTO items (user_id, image_url, image_key, name, category, subcategory)
         VALUES ($1, $2, 'x.jpg', $3, $4, $5) RETURNING id`,
        [userId, `http://localhost/uploads/${key}.jpg`, key, category, subcategory],
      );
      ids[key] = rows[0]!.id;
    }
    const token = app.jwt.sign({ sub: userId, email: `r${userSeq}@example.test` });
    const call = (method: "GET" | "POST" | "DELETE", url: string, payload?: unknown) =>
      app.inject({ method, url, headers: { authorization: `Bearer ${token}` }, ...(payload ? { payload } : {}) });
    return { userId, ids, call };
  }

  const ruleCount = async (userId: string) => {
    const { pool } = await import("../src/db/pool.js");
    return Number((await pool.query("SELECT count(*) FROM mismatch_rules WHERE user_id = $1", [userId])).rows[0].count);
  };

  test("regola tra capi: 201, poi 200 con l'ordine inverso e una sola riga", async () => {
    const { userId, ids, call } = await user({ camicia: ["top", "camicia"], jeans: ["bottom", "jeans"] });
    const first = await call("POST", "/mismatch-rules", { kind: "capo", itemIds: [ids.camicia, ids.jeans] });
    assert.equal(first.statusCode, 201, first.body);
    const rule = first.json().rule;
    assert.equal(first.json().created, true);
    assert.equal(rule.kind, "capo");
    assert.deepEqual(rule.items.map((i: { id: string }) => i.id), [ids.camicia, ids.jeans]);
    const again = await call("POST", "/mismatch-rules", { kind: "capo", itemIds: [ids.jeans!.toUpperCase(), ids.camicia] });
    assert.equal(again.statusCode, 200);
    assert.equal(again.json().created, false, "la pagina può dire «C'è già questa regola»");
    assert.equal(again.json().rule.id, rule.id);
    assert.equal(await ruleCount(userId), 1);
  });

  test("capo di un altro utente: 404 «Capo non trovato», senza riga", async () => {
    const other = await user({ giacca: ["outerwear", "giacca"] });
    const { userId, ids, call } = await user({ camicia: ["top", "camicia"] });
    const res = await call("POST", "/mismatch-rules", { kind: "capo", itemIds: [ids.camicia, other.ids.giacca] });
    assert.equal(res.statusCode, 404);
    assert.equal(res.json().error, "Capo non trovato");
    assert.equal(await ruleCount(userId), 0);
  });

  test("stesso capo due volte, categoria non valida o lati uguali: 400", async () => {
    const { userId, ids, call } = await user({ camicia: ["top", "camicia"] });
    const same = await call("POST", "/mismatch-rules", { kind: "capo", itemIds: [ids.camicia, ids.camicia!.toUpperCase()] });
    assert.equal(same.statusCode, 400);
    assert.equal(same.json().error, "Scegli due capi diversi.");
    const bad = await call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "cappello" }, b: { category: "top" } });
    assert.equal(bad.statusCode, 400);
    const equal = await call("POST", "/mismatch-rules", {
      kind: "categoria",
      a: { category: "shoes", subcategory: "Sandali" },
      b: { category: "shoes", subcategory: " sandali " },
    });
    assert.equal(equal.statusCode, 400);
    assert.equal(equal.json().error, "Scegli due tipi di capo diversi.");
    assert.equal((await call("POST", "/mismatch-rules", { kind: "altro" })).statusCode, 400);
    assert.equal(
      (await call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "top", subcategory: "x".repeat(41) }, b: { category: "bottom" } }))
        .statusCode,
      400,
    );
    assert.equal(await ruleCount(userId), 0);
  });

  test("regola tra tipi: tipo normalizzato, stessa regola con lati invertiti e maiuscole", async () => {
    const { userId, call } = await user({});
    const res = await call("POST", "/mismatch-rules", {
      kind: "categoria",
      a: { category: "shoes", subcategory: "  Sandali   Bassi " },
      b: { category: "outerwear" },
    });
    assert.equal(res.statusCode, 201, res.body);
    assert.deepEqual(res.json().rule.categories, [
      { category: "shoes", subcategory: "sandali bassi" },
      { category: "outerwear", subcategory: "" },
    ]);
    const again = await call("POST", "/mismatch-rules", {
      kind: "categoria",
      a: { category: "outerwear", subcategory: "" },
      b: { category: "shoes", subcategory: "SANDALI BASSI" },
    });
    assert.equal(again.statusCode, 200);
    assert.equal(await ruleCount(userId), 1);
  });

  test("GET elenca le regole con nomi e foto dei capi e il limite", async () => {
    const { ids, call } = await user({ camicia: ["top", "Camicia"], jeans: ["bottom", "jeans"] });
    await call("POST", "/mismatch-rules", { kind: "capo", itemIds: [ids.camicia, ids.jeans] });
    await call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "top" }, b: { category: "dress" } });
    const res = await call("GET", "/mismatch-rules");
    assert.equal(res.statusCode, 200);
    assert.equal(res.json().limit, 100);
    const rules = res.json().rules;
    assert.deepEqual(rules.map((r: { kind: string }) => r.kind).sort(), ["capo", "categoria"]);
    const capo = rules.find((r: { kind: string }) => r.kind === "capo");
    assert.deepEqual(capo.items[0], {
      id: ids.camicia,
      name: "camicia",
      category: "top",
      subcategory: "Camicia",
      imageUrl: "http://localhost/uploads/camicia.jpg",
    });
    assert.ok(!("userId" in capo) && typeof capo.createdAt === "string");
  });

  test("DELETE: 204 poi 404; una regola altrui è 404 e resta; ID non valido 400", async () => {
    const a = await user({ camicia: ["top", "camicia"], jeans: ["bottom", "jeans"] });
    const b = await user({});
    const id = (await a.call("POST", "/mismatch-rules", { kind: "capo", itemIds: [a.ids.camicia, a.ids.jeans] })).json().rule.id;
    const foreign = await b.call("DELETE", `/mismatch-rules/${id}`);
    assert.equal(foreign.statusCode, 404);
    assert.equal(foreign.json().error, "Regola non trovata");
    assert.equal(await ruleCount(a.userId), 1);
    assert.equal((await a.call("DELETE", `/mismatch-rules/${id}`)).statusCode, 204);
    assert.equal((await a.call("DELETE", `/mismatch-rules/${id}`)).statusCode, 404);
    assert.equal((await a.call("DELETE", "/mismatch-rules/non-un-uuid")).statusCode, 400);
  });

  test("eliminare un capo elimina le sue regole", async () => {
    const { userId, ids, call } = await user({ camicia: ["top", "camicia"], jeans: ["bottom", "jeans"] });
    await call("POST", "/mismatch-rules", { kind: "capo", itemIds: [ids.camicia, ids.jeans] });
    await call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "top" }, b: { category: "bottom" } });
    assert.equal((await call("DELETE", `/items/${ids.jeans}`)).statusCode, 204);
    const left = (await call("GET", "/mismatch-rules")).json().rules;
    assert.deepEqual(left.map((r: { kind: string }) => r.kind), ["categoria"], "le regole di tipo restano");
    assert.equal(await ruleCount(userId), 1);
  });

  test("al limite di 100 regole una nuova risponde 409; una già presente resta 200", async () => {
    const { pool } = await import("../src/db/pool.js");
    const { userId, ids, call } = await user({ camicia: ["top", "camicia"], jeans: ["bottom", "jeans"] });
    const existing = await call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "top" }, b: { category: "dress" } });
    assert.equal(existing.statusCode, 201);
    await pool.query(
      `INSERT INTO mismatch_rules (user_id, kind, category_a, subcategory_a, category_b, subcategory_b)
       SELECT $1, 'categoria', 'top', 'tipo ' || n, 'bottom', '' FROM generate_series(1, 99) AS n`,
      [userId],
    );
    assert.equal(await ruleCount(userId), 100);
    const res = await call("POST", "/mismatch-rules", { kind: "capo", itemIds: [ids.camicia, ids.jeans] });
    assert.equal(res.statusCode, 409);
    assert.equal(res.json().error, "Hai già 100 regole: eliminane qualcuna prima di aggiungerne altre.");
    const same = await call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "dress" }, b: { category: "top" } });
    assert.equal(same.statusCode, 200);
    assert.equal(await ruleCount(userId), 100);
  });

  test("concorrenza: 5 richieste insieme con 99 regole salvate → una sola creata, il limite di 100 tiene", async () => {
    const { pool } = await import("../src/db/pool.js");
    const { userId, call } = await user({});
    await pool.query(
      `INSERT INTO mismatch_rules (user_id, kind, category_a, subcategory_a, category_b, subcategory_b)
       SELECT $1, 'categoria', 'top', 'tipo ' || n, 'bottom', '' FROM generate_series(1, 99) AS n`,
      [userId],
    );
    const shoes = ["sandali", "stivali", "mocassini", "sneakers", "ciabatte"];
    const results = await Promise.all(
      shoes.map((s) => call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "shoes", subcategory: s }, b: { category: "outerwear" } })),
    );
    assert.deepEqual(results.map((r) => r.statusCode).sort(), [201, 409, 409, 409, 409]);
    assert.equal(await ruleCount(userId), 100);
  });

  test("tipo di 40 caratteri (il menu tronca i tipi più lunghi): 201", async () => {
    const { subcategoryKey } = await import("../src/services/outfitRules.js");
    const { call } = await user({});
    const key = subcategoryKey("Sneakers basse in tela con suola in gomma naturale bianca");
    const res = await call("POST", "/mismatch-rules", { kind: "categoria", a: { category: "shoes", subcategory: key }, b: { category: "outerwear" } });
    assert.equal(res.statusCode, 201, res.body);
    assert.equal(res.json().rule.categories[0].subcategory, key);
  });
});
