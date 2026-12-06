// DressIt: questo service worker serve solo a togliere quello della vecchia versione web (PWA).
// La PWA di apps/web registrava /DressIt/sw.js con ambito /DressIt/ e usava le cache «dressit-v…-static»
// e «dressit-v…-pages». I browser che l'avevano ricontrollano questo file a ogni visita: trovano questa
// versione, la installano, e lei cancella le cache di DressIt, si disinstalla e ricarica le pagine aperte,
// che da quel momento arrivano dalla rete senza service worker. Le pagine del sito non lo registrano.
// lorenzomp7.github.io è un'unica origine per tutti i progetti: si cancellano solo le cache «dressit-».
// Nessun gestore «fetch»: finché è attivo, ogni richiesta va direttamente alla rete.
"use strict";

const PREFISSO_CACHE = "dressit-";

self.addEventListener("install", () => {
  self.skipWaiting();
});

self.addEventListener("activate", (event) => {
  event.waitUntil(ripulisci());
});

async function ripulisci() {
  try {
    const nomi = await caches.keys();
    await Promise.all(nomi.filter((nome) => nome.startsWith(PREFISSO_CACHE)).map((nome) => caches.delete(nome)));
  } catch {
    // senza Cache Storage non c'è niente da cancellare: si va avanti con la disinstallazione
  }
  await self.registration.unregister();
  const finestre = await self.clients.matchAll({ type: "window" });
  await Promise.all(
    finestre.map((finestra) =>
      typeof finestra.navigate === "function" ? finestra.navigate(finestra.url).catch(() => null) : null,
    ),
  );
}
