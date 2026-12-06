// Test di site/sw.js senza browser: lo esegue in un ambiente finto (node:vm) e controlla che si installi
// subito, cancelli solo le cache di DressIt, si disinstalli e ricarichi le pagine aperte.
// Uso: node scripts/sito/test_sw.mjs site/sw.js
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const codice = readFileSync(process.argv[2] ?? "site/sw.js", "utf8");
// nessun gestore fetch, in nessuna forma: addEventListener("fetch") o self.onfetch = …
assert.doesNotMatch(codice, /addEventListener\(\s*["']fetch|\bonfetch\s*=/, "sw.js non deve gestire le richieste (fetch)");
const PAGINA = "https://lorenzomp7.github.io/DressIt/";

function ambiente({ cache = [], cacheRotte = false } = {}) {
  const stato = { gestori: {}, cancellate: [], skipWaiting: 0, unregister: 0, ricaricate: [] };
  const finestra = { url: PAGINA, navigate: async (url) => { stato.ricaricate.push(url); return finestra; } };
  const self = {
    addEventListener: (tipo, gestore) => { stato.gestori[tipo] = gestore; },
    skipWaiting: () => { stato.skipWaiting += 1; return Promise.resolve(); },
    registration: { scope: PAGINA, unregister: async () => { stato.unregister += 1; return true; } },
    clients: { matchAll: async () => [finestra], claim: async () => {} },
  };
  const caches = {
    keys: async () => { if (cacheRotte) throw new Error("Cache Storage non disponibile"); return [...cache]; },
    delete: async (nome) => { stato.cancellate.push(nome); return true; },
  };
  vm.runInNewContext(codice, { self, caches, console });
  stato.self = self;
  return stato;
}

async function attiva(stato) {
  let attesa;
  stato.gestori.activate({ waitUntil: (p) => { attesa = p; } });
  assert.ok(attesa, "activate deve usare event.waitUntil");
  await attesa;
}

{ // si installa subito, cancella solo le cache «dressit-», si disinstalla e ricarica
  // anche nomi che contengono «dressit» senza iniziare con «dressit-»: sono di altri progetti, restano
  const s = ambiente({ cache: ["dressit-v2-static", "dressit-v2-pages", "dressit-v1-static", "freeway-v3", "boatradar",
    "xdressit-altro", "freeway-dressit-copia"] });
  assert.equal(s.gestori.fetch, undefined, "nessun gestore fetch: le richieste vanno alla rete");
  assert.equal(s.self.onfetch, undefined, "nessun self.onfetch: le richieste vanno alla rete");
  s.gestori.install({ waitUntil() {} });
  assert.equal(s.skipWaiting, 1);
  await attiva(s);
  assert.deepEqual([...s.cancellate].sort(), ["dressit-v1-static", "dressit-v2-pages", "dressit-v2-static"]);
  assert.equal(s.unregister, 1);
  assert.deepEqual(s.ricaricate, [PAGINA]);
}
{ // anche se Cache Storage dà errore, si disinstalla e ricarica lo stesso
  const s = ambiente({ cacheRotte: true });
  await attiva(s);
  assert.equal(s.unregister, 1);
  assert.deepEqual(s.ricaricate, [PAGINA]);
}
console.log("OK: sw.js cancella solo le cache di DressIt, si disinstalla e ricarica le pagine aperte");
