// Senza GEMINI_API_KEY l'API parte lo stesso (deploy senza la chiave): le funzioni AI rispondono
// con un errore chiaro (503) invece di fermare il server all'avvio.
import assert from "node:assert/strict";
import { test } from "node:test";

Object.assign(process.env, {
  NODE_ENV: "test",
  DATABASE_URL: "postgres://test:test@127.0.0.1:1/dressit_test",
  JWT_SECRET: "test-secret-di-almeno-trentadue-caratteri",
  GEMINI_API_KEY: "",
});

test("senza GEMINI_API_KEY la configurazione è valida e l'AI risulta spenta", async () => {
  const { config, aiEnabled } = await import("../src/config.js");
  assert.equal(config.GEMINI_API_KEY, undefined);
  assert.equal(aiEnabled, false);
});

test("senza GEMINI_API_KEY il riconoscimento del capo risponde 503 «Assistente AI non attivo»", async () => {
  const { AiError, tagGarment } = await import("../src/services/ai.js");
  await assert.rejects(tagGarment(Buffer.from("x"), "image/jpeg"), (err: unknown) => {
    assert.ok(err instanceof AiError);
    assert.equal(err.statusCode, 503);
    assert.match(err.message, /Assistente AI non attivo/);
    return true;
  });
});
