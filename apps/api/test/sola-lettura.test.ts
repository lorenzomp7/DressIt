// Riserva su Render in sola lettura (READ_ONLY=1, deploy/render): letture e accesso sì, ogni modifica 503.
// Come app.test.ts, senza database: il database punta a una porta chiusa, quindi si verifica cosa succede
// prima di qualsiasi query.
import assert from "node:assert/strict";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import type { FastifyInstance } from "fastify";

Object.assign(process.env, {
  NODE_ENV: "test",
  DATABASE_URL: "postgres://test:test@127.0.0.1:1/dressit_test",
  JWT_SECRET: "test-secret-di-almeno-trentadue-caratteri",
  UPLOAD_DIR: mkdtempSync(join(tmpdir(), "dressit-uploads-")),
  CORS_ORIGIN: "http://localhost:3000",
  READ_ONLY: "1",
});
delete process.env.CLOUDINARY_URL;
delete process.env.GEMINI_API_KEY;

let app: FastifyInstance;
let token: string;

before(async () => {
  const { buildApp } = await import("../src/app.js");
  app = await buildApp();
  await app.ready();
  token = app.jwt.sign({ sub: "00000000-0000-4000-8000-000000000001", email: "utente@example.com" });
});

after(async () => {
  await app?.close();
  const { pool } = await import("../src/db/pool.js");
  await pool.end();
});

test("blockedInReadOnly: letture e accesso passano, il resto no", async () => {
  const { blockedInReadOnly } = await import("../src/readOnly.js");
  for (const [method, url] of [
    ["GET", "/items"],
    ["HEAD", "/health"],
    ["OPTIONS", "/items"],
    ["POST", "/auth/login"],
    ["post", "/auth/login/"],
    ["POST", "/auth/login?x=1"],
  ]) {
    assert.equal(blockedInReadOnly(method, url), false, `${method} ${url}`);
  }
  for (const [method, url] of [
    ["POST", "/items"],
    ["POST", "/auth/register"],
    ["POST", "/auth/guest"],
    ["POST", "/auth/upgrade"],
    ["PATCH", "/items/3f1c2b4a-5d6e-4f70-8a9b-0c1d2e3f4a5b"],
    ["DELETE", "/items/3f1c2b4a-5d6e-4f70-8a9b-0c1d2e3f4a5b"],
    ["POST", "/outfits"],
    ["POST", "/mcp"],
    ["PUT", "/qualsiasi"],
  ]) {
    assert.equal(blockedInReadOnly(method, url), true, `${method} ${url}`);
  }
});

test("una modifica risponde 503 con il messaggio, anche senza token e con CORS", async () => {
  for (const [method, url] of [
    ["POST", "/items"],
    ["POST", "/auth/register"],
    ["POST", "/auth/guest"],
    ["DELETE", "/items/3f1c2b4a-5d6e-4f70-8a9b-0c1d2e3f4a5b"],
  ] as const) {
    const res = await app.inject({
      method,
      url,
      headers: { authorization: `Bearer ${token}`, origin: "http://localhost:3000" },
    });
    assert.equal(res.statusCode, 503, `${method} ${url}`);
    assert.equal(res.json().readOnly, true);
    assert.match(res.json().error, /sola lettura/);
    assert.equal(res.headers["access-control-allow-origin"], "http://localhost:3000");
  }
});

test("letture e accesso non sono bloccati", async () => {
  // senza token: 401 dall'autenticazione, non 503
  assert.equal((await app.inject({ method: "GET", url: "/items" })).statusCode, 401);
  // l'accesso arriva alla validazione (400), non al blocco
  const login = await app.inject({ method: "POST", url: "/auth/login", payload: {} });
  assert.equal(login.statusCode, 400);
});

test("/health non cambia senza database", async () => {
  const res = await app.inject({ method: "GET", url: "/health" });
  assert.equal(res.statusCode, 503);
});
