// Test delle regole pure dello stylist (services/outfitRules.ts): niente database né rete.
import assert from "node:assert/strict";
import { describe, test } from "node:test";
import type { Category, Item } from "../src/domain.js";
import {
  addDays,
  composeOutfit,
  correctionPrompt,
  coverage,
  expandForbidden,
  fitsWeather,
  layeringRules,
  localDay,
  mismatchLines,
  selectEligible,
  validateOutfit,
  type LayeringRules,
  type MismatchRule,
} from "../src/services/outfitRules.js";
import type { WeatherSummary } from "../src/services/weather.js";

let seq = 0;
function item(category: Category, warmth = 3, name = `${category} ${warmth}`): Item {
  seq++;
  return {
    id: `id-${seq}`,
    userId: "u",
    imageUrl: "http://localhost/x.jpg",
    imageKey: "x.jpg",
    lastWornAt: null,
    createdAt: "2026-01-01T00:00:00Z",
    updatedAt: "2026-01-01T00:00:00Z",
    name,
    category,
    subcategory: "",
    colors: [],
    pattern: "",
    material: "",
    seasons: [],
    formality: "casual",
    warmth,
    tags: [],
    description: "",
  };
}

function weather(feelsLikeC: number, weatherCode = 0): WeatherSummary {
  return {
    description: "test",
    temperatureC: feelsLikeC,
    feelsLikeC,
    minC: feelsLikeC,
    maxC: feelsLikeC,
    precipitationProbability: 0,
    windKmh: 0,
    weatherCode,
  };
}

describe("layeringRules", () => {
  test("senza meteo: nessun filtro", () => {
    assert.deepEqual(layeringRules(null), {
      band: null,
      temperatureC: null,
      minCapospallaC: null,
      escursioneC: null,
      warmthMin: 1,
      warmthMax: 5,
      outerwear: "facoltativo",
      pioggia: false,
      neve: false,
      strati: false,
      capospallaPerFreddo: false,
      stratoRimovibile: false,
      perOccasione: false,
      occasione: null,
    });
  });

  test("30 °C: caldo, capi leggeri, capospalla escluso", () => {
    const r = layeringRules(weather(30));
    assert.equal(r.band, "caldo");
    assert.equal(r.temperatureC, 30);
    assert.equal(r.warmthMin, 1);
    assert.equal(r.warmthMax, 3);
    assert.equal(r.outerwear, "escluso");
    assert.equal(r.strati, false);
  });

  test("usa la temperatura percepita, non quella misurata", () => {
    const w = { ...weather(8), temperatureC: 14 };
    assert.equal(layeringRules(w).band, "freddo");
  });

  test("confini delle fasce: 25/24, 18/17, 12/11", () => {
    assert.equal(layeringRules(weather(25)).band, "caldo");
    assert.equal(layeringRules(weather(24)).band, "tiepido");
    assert.deepEqual(
      [layeringRules(weather(24)).warmthMax, layeringRules(weather(24)).outerwear],
      [4, "facoltativo"],
    );
    assert.equal(layeringRules(weather(18)).band, "tiepido");
    assert.equal(layeringRules(weather(17)).band, "mite");
    assert.equal(layeringRules(weather(12)).band, "mite");
    assert.equal(layeringRules(weather(11)).band, "freddo");
    assert.equal(layeringRules(weather(11)).warmthMin, 2);
  });

  test("strati sotto i 15 °C: 15 no, 14 sì (e calore minimo 2)", () => {
    assert.equal(layeringRules(weather(15)).strati, false);
    assert.equal(layeringRules(weather(15)).warmthMin, 1);
    assert.equal(layeringRules(weather(14)).strati, true);
    assert.equal(layeringRules(weather(14)).warmthMin, 2);
  });

  test("capospalla obbligatorio sotto i 10 °C: 10 facoltativo, 9 obbligatorio", () => {
    assert.equal(layeringRules(weather(10)).outerwear, "facoltativo");
    assert.equal(layeringRules(weather(9)).outerwear, "obbligatorio");
    assert.equal(layeringRules(weather(6)).outerwear, "obbligatorio");
  });

  test("pioggia dal codice 61: 61 sì, 55 (pioviggine) no", () => {
    const rain = layeringRules(weather(20, 61));
    assert.equal(rain.pioggia, true);
    assert.equal(rain.outerwear, "obbligatorio");
    const drizzle = layeringRules(weather(20, 55));
    assert.equal(drizzle.pioggia, false);
    assert.equal(drizzle.outerwear, "facoltativo");
  });

  test("pioggia anche dalla probabilità: 50% sì, 49% no", () => {
    assert.equal(layeringRules({ ...weather(20), precipitationProbability: 50 }).outerwear, "obbligatorio");
    assert.equal(layeringRules({ ...weather(20), precipitationProbability: 49 }).pioggia, false);
  });

  test("senza previsione oraria l'esclusione guarda solo la percepita di adesso: 27 °C ora, 18 °C di minima", () => {
    const r = layeringRules({ ...weather(27), minC: 18 });
    assert.equal(r.band, "caldo", "la fascia resta quella di adesso");
    assert.equal(r.outerwear, "escluso");
    assert.equal(r.escursioneC, 9);
    assert.equal(r.stratoRimovibile, false, "con la minima a 18 °C niente strati");
  });

  test("senza previsione oraria la minima del giorno (5 °C) con 20 °C percepiti: capospalla facoltativo, strati sì", () => {
    const r = layeringRules({ ...weather(20), minC: 5 });
    assert.equal(r.outerwear, "facoltativo");
    assert.equal(r.capospallaPerFreddo, false);
    assert.equal(r.strati, true);
    assert.equal(r.stratoRimovibile, true);
    assert.equal(r.escursioneC, 15);
  });

  test("28 °C con pioggia (63): capospalla obbligatorio ma sempre leggero", () => {
    const r = layeringRules(weather(28, 63));
    assert.equal(r.band, "caldo");
    assert.equal(r.outerwear, "obbligatorio");
    assert.equal(r.warmthMax, 3);
    assert.equal(fitsWeather(item("outerwear", 2), r), true, "impermeabile leggero");
    assert.equal(fitsWeather(item("outerwear", 5), r), false, "cappotto");
  });
});

describe("fitsWeather", () => {
  test("a 30 °C esclude cappotto e capi pesanti, accessori e borse sempre", () => {
    const r = layeringRules(weather(30));
    assert.equal(fitsWeather(item("outerwear", 1), r), false, "capospalla escluso anche se leggero");
    assert.equal(fitsWeather(item("bottom", 4), r), false);
    assert.equal(fitsWeather(item("bottom", 2), r), true);
    assert.equal(fitsWeather(item("accessory", 5), r), true);
    assert.equal(fitsWeather(item("bag", 5), r), true);
  });

  test("a 5 °C un top leggero resta (si copre con gli strati), un bottom leggero no", () => {
    const r = layeringRules(weather(5));
    assert.equal(fitsWeather(item("top", 1), r), true);
    assert.equal(fitsWeather(item("bottom", 1), r), false);
    assert.equal(fitsWeather(item("shoes", 1), r), false);
    assert.equal(fitsWeather(item("outerwear", 5), r), true);
  });
});

describe("selectEligible", () => {
  test("6 °C senza capospalla: avviso con la temperatura", () => {
    const r = layeringRules(weather(6));
    const wardrobe = [item("top", 2), item("bottom", 3)];
    const { eligible, warnings } = selectEligible(wardrobe, r);
    assert.equal(eligible.length, 2);
    assert.equal(warnings.length, 1);
    assert.match(warnings[0]!, /capospalla \(6 °C\), ma non ne trovo/);
  });

  test("pioggia senza capospalla: avviso che nomina la pioggia; con capospalla adatto nessun avviso", () => {
    const r = layeringRules(weather(20, 63));
    assert.match(selectEligible([], r).warnings[0]!, /\(pioggia\)/);
    const coat = [item("outerwear", 3)];
    assert.deepEqual(selectEligible(coat, r).warnings, []);
  });

  test("con la neve gli avvisi dicono «neve», non «pioggia»", () => {
    const r = layeringRules(weather(-2, 73));
    assert.equal(r.pioggia, true);
    assert.equal(r.neve, true);
    const w = selectEligible([], r).warnings[0]!;
    assert.match(w, /\(-2 °C e neve\)/);
    assert.doesNotMatch(w, /pioggia/);
    assert.equal(layeringRules(weather(5, 63)).neve, false);
  });

  test("nessuna scarpa adatta: resta quella col calore più vicino, con l'avviso", () => {
    const r = layeringRules(weather(30));
    const boots = item("shoes", 5, "Stivali");
    const ankle = item("shoes", 4, "Polacchini");
    const { eligible, warnings } = selectEligible([boots, ankle], r);
    assert.deepEqual(eligible, [ankle]);
    assert.deepEqual(selectEligible([boots, ankle], r).rescuedIds, [ankle.id]);
    assert.equal(warnings[0], "Nessuna delle tue scarpe è davvero adatta a 30 °C: le più vicine sono «Polacchini».");
    assert.doesNotMatch(warnings[0]!, /ti propongo/, "testo neutro: l'outfit finale può non usarle");
    assert.deepEqual(selectEligible([], r).warnings, [], "senza scarpe nell'armadio nessun avviso");
  });

  test("28 °C con pioggia e solo un trench (calore 4): il trench resta tra i capi adatti", () => {
    const r = layeringRules(weather(28, 63));
    const trench = item("outerwear", 4, "Trench");
    const coat = item("outerwear", 5, "Cappotto");
    const { eligible, warnings, rescuedIds, rules } = selectEligible([trench, coat], r);
    assert.deepEqual(eligible, [trench], "il più leggero disponibile");
    assert.deepEqual(rescuedIds, [trench.id]);
    assert.equal(rules.outerwear, "obbligatorio");
    assert.match(warnings[0]!, /\(pioggia\).*«Trench»/);
  });

  test("5 °C con solo una giacca leggera: ripescata, e la temperatura compare una volta sola", () => {
    const giacca = item("outerwear", 1, "Giacca");
    const { eligible, warnings } = selectEligible([giacca], layeringRules(weather(5)));
    assert.deepEqual(eligible, [giacca]);
    assert.deepEqual(warnings, ["Oggi serve un capospalla (5 °C) e nessuno dei tuoi è davvero adatto: il più vicino è «Giacca»."]);
  });

  test("35 °C con temporale e solo un piumino (calore 5): niente ripescaggio, capospalla facoltativo e ombrello", () => {
    const r = layeringRules(weather(35, 95));
    const piumino = item("outerwear", 5, "Piumino");
    const { eligible, warnings, rescuedIds, rules } = selectEligible([piumino], r);
    assert.deepEqual(eligible, []);
    assert.deepEqual(rescuedIds, []);
    assert.equal(rules.outerwear, "facoltativo");
    assert.deepEqual(warnings, ["Oggi piove: nessun tuo capospalla è adatto a 35 °C, porta un ombrello."]);
  });

  test("la temperatura compare tra i motivi del capospalla solo sotto la soglia (10 °C)", () => {
    assert.match(selectEligible([], layeringRules(weather(11, 63))).warnings[0]!, /capospalla \(pioggia\)/);
    assert.match(selectEligible([], layeringRules(weather(9, 63))).warnings[0]!, /capospalla \(9 °C e pioggia\)/);
  });

  test("capospalla facoltativo o escluso: nessun ripescaggio", () => {
    const coat = item("outerwear", 5);
    assert.deepEqual(selectEligible([coat], layeringRules(weather(30))).eligible, []);
  });
});

describe("coverage", () => {
  const shoes = () => item("shoes", 2);

  test("2 top e 1 bottom: niente AI, un outfit possibile, manca un capo sotto", () => {
    const c = coverage([item("top", 2), item("top", 2), item("bottom", 2), shoes()], null);
    assert.equal(c.ok, false);
    assert.equal(c.possible, true);
    assert.deepEqual(c.missing, ["bottom"]);
    assert.equal(
      c.message,
      "Con pochi capi nel tuo armadio ti propongo una combinazione con i capi che non metti da più tempo: " +
        "aggiungi un altro capo sotto per avere proposte diverse.",
    );
  });

  test("a 30 °C un bottom pesante non conta: resta un solo bottom adatto", () => {
    const c = coverage([item("top", 1), item("top", 2), item("bottom", 2), item("bottom", 5)], weather(30));
    assert.equal(c.possible, true);
    assert.deepEqual(c.missing, ["bottom"]);
    assert.match(c.message!, /^Con pochi capi adatti al meteo .*sotto/);
  });

  test("nessun bottom: bloccato, il messaggio usa l'etichetta della app", () => {
    const c = coverage([item("top", 2), item("top", 2), shoes()], null);
    assert.equal(c.possible, false);
    assert.deepEqual(c.missing, ["bottom"]);
    assert.equal(
      c.message,
      "Per proporti un outfit ti mancano capi «Sotto» (pantaloni, gonne o shorts): non ne hai. Aggiungine uno, oppure un abito.",
    );
  });

  test("a 30 °C solo bottom pesanti: «leggeri» con glossa estiva e «quelli che hai non sono adatti»", () => {
    const c = coverage([item("top", 1), item("top", 2), item("bottom", 5)], weather(30));
    assert.equal(c.possible, false);
    assert.equal(
      c.message,
      "Per 30 °C ti mancano capi «Sotto» leggeri (shorts, gonne o pantaloni leggeri): quelli che hai non sono adatti. " +
        "Aggiungine uno, oppure un abito.",
    );
  });

  test("a 5 °C solo bottom leggeri: servono capi più caldi, senza shorts nella glossa", () => {
    const c = coverage([item("top", 1), item("bottom", 1)], weather(5));
    assert.match(c.message!, /capi «Sotto» più caldi \(pantaloni lunghi o gonne pesanti\)/);
    assert.doesNotMatch(c.message!, /shorts/);
  });

  test("solo abiti troppo caldi a 30 °C: il messaggio chiede abiti più leggeri", () => {
    const c = coverage([item("dress", 5), item("dress", 4)], weather(30));
    assert.equal(c.possible, false);
    assert.deepEqual(c.missing, ["top", "bottom"]);
    assert.match(c.message!, /^Per 30 °C ti mancano capi «Sopra» .*: non ne hai e capi «Sotto» .*: non ne hai\./);
    assert.match(c.message!, /Aggiungine almeno uno per tipo, oppure un abito più leggero: i tuoi 2 abiti sono troppo pesanti per 30 °C\.$/);
  });

  test("un solo abito adatto basta per chiamare l'AI", () => {
    const c = coverage([item("dress", 2)], weather(28));
    assert.equal(c.ok, true);
    assert.equal(c.message, null);
    assert.deepEqual(c.missing, []);
  });

  test("6 °C senza capospalla: copertura ok ma avviso non bloccante", () => {
    const c = coverage([item("top", 2), item("top", 3), item("bottom", 3), item("bottom", 4)], weather(6));
    assert.equal(c.ok, true);
    assert.equal(c.rules.outerwear, "obbligatorio");
    assert.equal(c.warnings.length, 1);
    assert.match(c.warnings[0]!, /capospalla/);
  });

  test("a 30 °C il cappotto è escluso dai capi adatti", () => {
    const coat = item("outerwear", 5);
    const c = coverage([item("top", 1), item("top", 1), item("bottom", 1), item("bottom", 2), coat], weather(30));
    assert.equal(c.ok, true);
    assert.ok(!c.eligible.includes(coat));
    assert.equal(c.counts.outerwear, 0);
    assert.deepEqual(c.warnings, [], "col caldo il capospalla non serve: nessun avviso");
  });

  test("a 5 °C un top leggero (warmth 1) conta: si porta sotto", () => {
    const c = coverage([item("top", 1), item("top", 1), item("bottom", 3), item("bottom", 4)], weather(5));
    assert.equal(c.counts.top, 2);
    assert.equal(c.ok, true);
  });
});

describe("composeOutfit", () => {
  test("per ogni ruolo il capo usato meno di recente; capospalla solo se obbligatorio", () => {
    const worn = (category: Category, when: string | null) => ({ ...item(category, 3), lastWornAt: when });
    const topOld = worn("top", "2026-01-01T00:00:00Z");
    const topNew = worn("top", "2026-03-01T00:00:00Z");
    const bottomNever = worn("bottom", null);
    const bottomUsed = worn("bottom", "2026-01-01T00:00:00Z");
    const sneakers = worn("shoes", null);
    const coat = worn("outerwear", null);
    const all = [topNew, topOld, bottomUsed, bottomNever, sneakers, coat];
    assert.deepEqual(composeOutfit(all, layeringRules(weather(20))), [topOld, bottomNever, sneakers]);
    assert.deepEqual(composeOutfit(all, layeringRules(weather(5))), [topOld, bottomNever, sneakers, coat]);
  });
});

describe("validateOutfit", () => {
  const top = item("top", 2, "Camicia");
  const top2 = item("top", 2, "Maglione");
  const bottom = item("bottom", 2, "Chino");
  const bottom2 = item("bottom", 3, "Jeans");
  const dress = item("dress", 2, "Abito");
  const shoes = item("shoes", 2, "Sneakers");
  const shoes2 = item("shoes", 2, "Mocassini");
  const coat = item("outerwear", 5, "Cappotto");
  const acc = [item("accessory", 1), item("accessory", 1), item("accessory", 1)];
  const all = [top, top2, bottom, bottom2, dress, shoes, shoes2, coat, ...acc];

  /** Contesto con tutto l'armadio e i capi adatti secondo il meteo indicato. */
  function ctx(rules: LayeringRules = layeringRules(null), wardrobe = all) {
    return { wardrobe, eligible: wardrobe.filter((i) => fitsWeather(i, rules)), rules };
  }
  const codes = (r: ReturnType<typeof validateOutfit>) => r.problems.map((p) => p.code);

  test("outfit valido: top + bottom + scarpe", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id], ctx());
    assert.equal(r.ok, true);
    assert.deepEqual(r.problems, []);
    assert.deepEqual(r.items, [top, bottom, shoes]);
    assert.equal(r.inventedIds, 0);
  });

  test("abito con top e scarpe è valido, abito con bottom no", () => {
    assert.equal(validateOutfit([dress.id, top.id, shoes.id], ctx()).ok, true);
    const r = validateOutfit([dress.id, bottom.id, shoes.id], ctx());
    assert.deepEqual(codes(r), ["abito_con_bottom"]);
    assert.equal(r.problems[0]!.message, "Un abito non si abbina a pantaloni o gonne.");
  });

  test("ID inventato: contato, segnalato e tolto dai capi", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id, "falso"], ctx());
    assert.equal(r.ok, false);
    assert.equal(r.inventedIds, 1);
    assert.deepEqual(codes(r), ["id_inventato"]);
    assert.deepEqual(r.problems[0]!.itemIds, ["falso"]);
    assert.equal(r.problems[0]!.message, "Un capo proposto non è nel tuo armadio ed è stato tolto.", "per l'utente: niente ID");
    assert.match(r.problems[0]!.modelMessage, /"falso"/, "per il modello: con l'ID");
    assert.equal(r.items.length, 3);
  });

  test("due paia di scarpe: doppione", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id, shoes2.id], ctx());
    assert.deepEqual(codes(r), ["doppione"]);
    assert.deepEqual(r.problems[0]!.itemIds, [shoes.id, shoes2.id]);
    assert.equal(r.problems[0]!.message, "Troppi capi dello stesso tipo («Scarpe»): «Sneakers», «Mocassini».");
    assert.ok(r.problems.every((p) => !p.message.includes(shoes.id)));
  });

  test("solo top: manca la base", () => {
    assert.deepEqual(codes(validateOutfit([top.id, shoes.id], ctx())), ["manca_base"]);
  });

  test("scarpe mancanti: errore solo se l'armadio ne ha di adatte", () => {
    assert.deepEqual(codes(validateOutfit([top.id, bottom.id], ctx())), ["mancano_scarpe"]);
    const noShoes = [top, bottom];
    assert.equal(validateOutfit([top.id, bottom.id], ctx(layeringRules(null), noShoes)).ok, true);
  });

  test("cappotto a 30 °C: capospalla escluso", () => {
    const hot = [top, bottom, shoes, coat];
    const r = validateOutfit([top.id, bottom.id, shoes.id, coat.id], ctx(layeringRules(weather(30)), hot));
    assert.deepEqual(codes(r), ["capospalla_escluso"]);
    assert.match(r.problems[0]!.message, /30 °C/);
  });

  test("a 30 °C un bottom pesante non è adatto", () => {
    const heavy = item("bottom", 5, "Pantaloni di lana");
    const wardrobe = [top, heavy, shoes];
    const r = validateOutfit([top.id, heavy.id, shoes.id], ctx(layeringRules(weather(30)), wardrobe));
    assert.deepEqual(codes(r), ["capo_non_adatto"]);
  });

  test("a 6 °C manca il capospalla se l'armadio ne ha uno adatto", () => {
    const cold = [top, bottom2, shoes, coat];
    const rules = layeringRules(weather(6));
    assert.deepEqual(codes(validateOutfit([top.id, bottom2.id, shoes.id], ctx(rules, cold))), ["manca_capospalla"]);
    assert.equal(validateOutfit([top.id, bottom2.id, shoes.id, coat.id], ctx(rules, cold)).ok, true);
    const noCoat = [top, bottom2, shoes];
    assert.equal(validateOutfit([top.id, bottom2.id, shoes.id], ctx(rules, noCoat)).ok, true, "senza capospalla adatto: solo l'avviso");
  });

  test("due top: ammessi a 12 °C (strati), doppione a 22 °C", () => {
    const ids = [top.id, top2.id, bottom2.id, shoes.id];
    assert.equal(validateOutfit(ids, ctx(layeringRules(weather(12)))).ok, true);
    assert.deepEqual(codes(validateOutfit(ids, ctx(layeringRules(weather(22))))), ["doppione"]);
  });

  test("tre accessori sono ammessi", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id, ...acc.map((a) => a.id)], ctx());
    assert.equal(r.ok, true);
    assert.equal(r.items.length, 6);
  });

  test("un ID ripetuto conta una volta", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id, shoes.id, "x", "x"], ctx());
    assert.deepEqual(r.items, [top, bottom, shoes]);
    assert.equal(r.inventedIds, 1);
    assert.deepEqual(codes(r), ["id_inventato"]);
  });

  test("scarpe e capospalla ammessi in deroga: se mancano è solo un avviso", () => {
    const boots = item("shoes", 5, "Stivali");
    const trench = item("outerwear", 4, "Trench");
    const light = [top, bottom, boots, trench];
    const rules = layeringRules(weather(28, 63));
    const r = validateOutfit([top.id, bottom.id], {
      wardrobe: light,
      eligible: light,
      rules,
      rescuedIds: [boots.id, trench.id],
    });
    assert.equal(r.ok, true);
    assert.deepEqual(r.problems.map((p) => [p.code, p.severity, p.message]), [
      ["mancano_scarpe", "avviso", "Senza scarpe: nessuna delle tue è adatta a oggi."],
      ["manca_capospalla", "avviso", "Senza capospalla: nessuno dei tuoi è adatto a oggi."],
    ]);
    const strict = validateOutfit([top.id, bottom.id], { wardrobe: light, eligible: light, rules });
    assert.equal(strict.ok, false, "senza deroga restano errori");
  });

  test("coppie vietate (punto 33): il controllo è già pronto", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id], { ...ctx(), forbiddenPairs: [[top.id, bottom.id]] });
    assert.deepEqual(codes(r), ["coppia_vietata"]);
  });

  test("correctionPrompt elenca gli outfit da correggere con i loro errori", () => {
    const r = validateOutfit([top.id, "falso"], ctx());
    const text = correctionPrompt([{ title: "Serata", problems: r.problems }]);
    assert.match(text, /«Serata»: .*"falso" non esiste/);
    assert.match(text, /Manca la base/);
    assert.match(text, /al massimo un capo per categoria/);
    assert.match(text, /senza citare questa correzione/);
    assert.doesNotMatch(text, /è stato tolto/, "al modello vanno i testi con gli ID, non quelli per l'utente");
  });
});

describe("regole «Non abbinare» (modifica 33)", () => {
  const typed = (category: Category, subcategory: string, warmth = 3, name = subcategory) => ({
    ...item(category, warmth, name),
    subcategory,
  });
  const capo = (a: Item, b: Item): MismatchRule => ({ kind: "capo", items: [{ id: a.id }, { id: b.id }] });
  const tipi = (ca: Category, sa: string, cb: Category, sb: string): MismatchRule => ({
    kind: "categoria",
    categories: [
      { category: ca, subcategory: sa },
      { category: cb, subcategory: sb },
    ],
  });
  const sorted = (pairs: [string, string][]) => pairs.map((p) => p.join("|")).sort();
  const pair = (a: Item, b: Item) => [a.id, b.id].sort().join("|");

  test("expandForbidden: capo, categoria con tipo (maiuscole e spazi), '' = tutta la categoria, capi inesistenti", () => {
    const camicia = typed("top", "Camicia");
    const polo = typed("top", "polo");
    const jeans = typed("bottom", " Jeans  Slim ");
    const chino = typed("bottom", "chino");
    const wardrobe = [camicia, polo, jeans, chino];
    assert.deepEqual(sorted(expandForbidden(wardrobe, [capo(camicia, chino)])), [pair(camicia, chino)]);
    assert.deepEqual(sorted(expandForbidden(wardrobe, [tipi("top", "camicia", "bottom", "jeans slim")])), [pair(camicia, jeans)]);
    assert.deepEqual(
      sorted(expandForbidden(wardrobe, [tipi("top", "", "bottom", "chino")])),
      [pair(camicia, chino), pair(polo, chino)].sort(),
    );
    const ghost = { id: "non-esiste" } as Item;
    assert.deepEqual(expandForbidden(wardrobe, [capo(camicia, ghost)]), [], "regola con un capo eliminato: ignorata");
    assert.equal(
      expandForbidden(wardrobe, [capo(camicia, chino), capo(chino, camicia), tipi("top", "camicia", "bottom", "")]).length,
      2,
      "senza doppioni",
    );
    for (const [a, b] of expandForbidden(wardrobe, [tipi("top", "", "bottom", "")])) assert.ok(a < b, "coppie ordinate");
  });

  test("validateOutfit: una coppia da regola di categoria è un errore", () => {
    const camicia = typed("top", "camicia");
    const jeans = typed("bottom", "jeans");
    const shoes = typed("shoes", "sneakers");
    const wardrobe = [camicia, jeans, shoes];
    const rules = layeringRules(null);
    const forbiddenPairs = expandForbidden(wardrobe, [tipi("top", "Camicia", "bottom", "")]);
    const r = validateOutfit([camicia.id, jeans.id, shoes.id], { wardrobe, eligible: wardrobe, rules, forbiddenPairs });
    assert.deepEqual(r.problems.map((p) => [p.code, p.severity]), [["coppia_vietata", "errore"]]);
    assert.equal(r.problems[0]!.message, "«camicia», «jeans» non vanno abbinati.");
  });

  test("coverage: 2 top e 2 bottom con le 4 coppie vietate → nessun outfit, per colpa delle regole", () => {
    const tops = [typed("top", "camicia"), typed("top", "polo")];
    const bottoms = [typed("bottom", "jeans"), typed("bottom", "chino")];
    const wardrobe = [...tops, ...bottoms];
    const forbidden = expandForbidden(wardrobe, [tipi("top", "", "bottom", "")]);
    assert.equal(forbidden.length, 4);
    const c = coverage(wardrobe, weather(20), undefined, forbidden);
    assert.equal(c.ok, false);
    assert.equal(c.possible, false);
    assert.equal(c.rulesBlocked, true);
    assert.deepEqual(c.missing, []);
    assert.equal(
      c.message,
      "Oggi con il meteo e le tue regole «Non abbinare» non resta nessun outfit possibile: " +
        "ricontrolla le regole (troppe regole possono impedire le proposte).",
    );
    const three = coverage(wardrobe, weather(20), undefined, forbidden.slice(0, 3));
    assert.equal(three.ok, true, "con una coppia libera si chiama l'AI");
    assert.equal(coverage(wardrobe, weather(20)).rulesBlocked, false);
  });

  test("pioggia a 15 °C, regola sandali + cappotto: bloccato con i soli sandali, ok con le sneakers", () => {
    const base = [typed("top", "camicia"), typed("top", "polo"), typed("bottom", "jeans"), typed("bottom", "chino")];
    const sandali = typed("shoes", "Sandali", 1);
    const cappotto = typed("outerwear", "cappotto", 4);
    const rule = tipi("shoes", "sandali", "outerwear", "cappotto");
    const rain = weather(15, 63);
    const blocked = [...base, sandali, cappotto];
    const c = coverage(blocked, rain, undefined, expandForbidden(blocked, [rule]));
    assert.equal(c.rulesBlocked, true);
    assert.equal(c.ok, false);

    const sneakers = typed("shoes", "sneakers", 2);
    const withSneakers = [...blocked, sneakers];
    const forbidden = expandForbidden(withSneakers, [rule]);
    const ok = coverage(withSneakers, rain, undefined, forbidden);
    assert.equal(ok.ok, true);
    assert.equal(ok.rulesBlocked, false);
    const composed = composeOutfit(ok.eligible, ok.rules, forbidden, ok.rescuedIds);
    assert.ok(composed.includes(sneakers) && composed.includes(cappotto) && !composed.includes(sandali));
  });

  test("composeOutfit evita la coppia vietata e senza regole resta il meno usato di ogni ruolo", () => {
    const worn = (category: Category, when: string | null) => ({ ...item(category, 3), lastWornAt: when });
    const topOld = worn("top", "2026-01-01T00:00:00Z");
    const topNew = worn("top", "2026-03-01T00:00:00Z");
    const bottomNever = worn("bottom", null);
    const bottomUsed = worn("bottom", "2026-01-01T00:00:00Z");
    const sneakers = worn("shoes", null);
    const all = [topNew, topOld, bottomUsed, bottomNever, sneakers];
    const rules = layeringRules(weather(20));
    assert.deepEqual(composeOutfit(all, rules), [topOld, bottomNever, sneakers]);
    assert.deepEqual(composeOutfit(all, rules, []), composeOutfit(all, rules), "identico senza regole");
    const forbidden = expandForbidden(all, [capo(topOld, bottomNever)]);
    assert.deepEqual(composeOutfit(all, rules, forbidden), [topOld, bottomUsed, sneakers]);
    const allPairs = expandForbidden(all, [tipi("top", "", "bottom", "")]);
    assert.deepEqual(composeOutfit(all, rules, allPairs), [], "nessuna combinazione possibile");
  });

  test("con sole scarpe in deroga vietate col resto si propone senza scarpe (è solo un avviso)", () => {
    const top = typed("top", "camicia");
    const bottom = typed("bottom", "jeans");
    const boots = typed("shoes", "stivali", 5);
    const eligible = [top, bottom, boots];
    const forbidden = expandForbidden(eligible, [capo(top, boots)]);
    const rules = layeringRules(weather(30));
    assert.deepEqual(composeOutfit(eligible, rules, forbidden, [boots.id]), [top, bottom]);
    assert.deepEqual(composeOutfit(eligible, rules, forbidden), [], "scarpe non in deroga: obbligatorie");
  });

  test("mismatchLines: solo le regole che toccano capi adatti, in forma compatta", () => {
    const camicia = typed("top", "camicia");
    const chino = typed("bottom", "chino");
    const cappotto = typed("outerwear", "cappotto", 5);
    const eligible = [camicia, chino];
    const lines = mismatchLines(
      [
        capo(camicia, chino),
        capo(camicia, cappotto),
        tipi("top", "Camicia", "bottom", ""),
        tipi("shoes", "sandali", "outerwear", "cappotto"),
      ],
      eligible,
    );
    assert.deepEqual(lines, [`${camicia.id} + ${chino.id}`, "top «camicia» + bottom (tutti)"]);
  });
});

describe("varietà (modifica 8)", () => {
  const TODAY = "2026-12-01";
  const named = (category: Category, name: string, lastWornAt: string | null = null) => ({
    ...item(category, 2, name),
    lastWornAt,
  });
  const camicia = named("top", "Camicia");
  const jeans = named("bottom", "Jeans", "2026-11-30T12:00:00Z");
  const chino = named("bottom", "Chino", "2026-11-20T12:00:00Z");
  const cargo = named("bottom", "Cargo", "2026-10-01T12:00:00Z");
  const sneakers = named("shoes", "Sneakers", "2026-11-30T12:00:00Z");
  const yesterday = (...items: Item[]) => [{ date: "2026-11-30", itemIds: items.map((i) => i.id) }];

  function check(
    ids: Item[],
    wardrobe: Item[],
    history: { date: string; itemIds: string[] }[],
    extra: { rules?: LayeringRules; forbiddenPairs?: [string, string][]; rescuedIds?: string[] } = {},
  ) {
    return validateOutfit(
      ids.map((i) => i.id),
      {
        wardrobe,
        eligible: wardrobe,
        rules: extra.rules ?? layeringRules(null),
        rescuedIds: extra.rescuedIds,
        forbiddenPairs: extra.forbiddenPairs,
        variety: { today: TODAY, history },
      },
    );
  }
  const variety = (r: ReturnType<typeof validateOutfit>) =>
    r.problems.filter((p) => ["ripetuto_ieri", "ieri_senza_alternativa", "combinazione_recente"].includes(p.code));

  test("capo di ieri con alternative: si propone la meno usata di recente, è solo un avviso", () => {
    const r = check([camicia, jeans, sneakers], [camicia, jeans, chino, cargo, sneakers], yesterday(jeans, sneakers));
    assert.equal(r.ok, true);
    const [p, ...rest] = variety(r);
    assert.deepEqual(rest, []);
    assert.equal(p!.code, "ripetuto_ieri");
    assert.equal(p!.severity, "avviso");
    assert.equal(p!.message, "Hai messo «Jeans» ieri: in alternativa c'è «Cargo».");
    assert.match(p!.modelMessage, new RegExp(`"Jeans" \\[${jeans.id}\\].*es\\. "Cargo" \\[${cargo.id}\\], salvo richiesta esplicita`));
    assert.deepEqual(p!.itemIds, [jeans.id, cargo.id]);
  });

  test("capo di ieri senza alternative: mantenuto con la spiegazione (oggi o occasione)", () => {
    const r = check([camicia, jeans, sneakers], [camicia, jeans, sneakers], yesterday(jeans));
    assert.deepEqual(variety(r).map((p) => [p.code, p.message]), [
      ["ieri_senza_alternativa", "Hai messo «Jeans» ieri, ma è l'unico capo «Sotto» adatto a oggi."],
    ]);
    const evening = { ...layeringRules(null), occasione: "domani 20:00–23:00" };
    const r2 = check([camicia, jeans, sneakers], [camicia, jeans, sneakers], yesterday(jeans), { rules: evening });
    assert.equal(variety(r2)[0]!.message, "Hai messo «Jeans» ieri, ma è l'unico capo «Sotto» adatto all'occasione.");
  });

  test("alternativa esclusa da una regola «Non abbinare»: «che si abbina con il resto»", () => {
    const r = check([camicia, jeans, sneakers], [camicia, jeans, chino, sneakers], yesterday(jeans), {
      forbiddenPairs: [[camicia.id, chino.id].sort() as [string, string]],
    });
    assert.deepEqual(variety(r).map((p) => p.message), [
      "Hai messo «Jeans» ieri, ma è l'unico capo «Sotto» adatto a oggi che si abbina con il resto.",
    ]);
  });

  test("scarpe e capospalla di ieri (anche in deroga) e alternative già indossate ieri: nessun ripetuto_ieri", () => {
    const boots = named("shoes", "Stivali");
    const trench = named("outerwear", "Trench");
    const wardrobe = [camicia, jeans, chino, sneakers, boots, trench];
    const r = check([camicia, chino, boots, trench], wardrobe, yesterday(boots, trench, sneakers), { rescuedIds: [boots.id, trench.id] });
    assert.deepEqual(variety(r), []);
    const both = check([camicia, jeans, sneakers], [camicia, jeans, chino, sneakers], yesterday(jeans, chino));
    assert.deepEqual(variety(both).map((p) => p.code), ["ieri_senza_alternativa"], "l'altra è anch'essa di ieri");
  });

  test("combinazione recente: entro 14 giorni sì (il giorno più recente), a 15 no, abito da solo no", () => {
    const wardrobe = [camicia, jeans, chino, sneakers];
    const day = (date: string, ...items: Item[]) => ({ date, itemIds: items.map((i) => i.id) });
    const r14 = check([camicia, chino, sneakers], wardrobe, [day(addDays(TODAY, -14), camicia, chino, sneakers)]);
    assert.deepEqual(variety(r14).map((p) => [p.code, p.severity, p.message]), [
      ["combinazione_recente", "avviso", "Questa combinazione l'hai già indossata il 17 novembre."],
    ]);
    assert.deepEqual(variety(check([camicia, chino, sneakers], wardrobe, [day(addDays(TODAY, -15), camicia, chino)])), []);
    const recent = check([camicia, chino], wardrobe, [day(addDays(TODAY, -10), camicia, chino), day(TODAY, camicia, chino)]);
    assert.equal(variety(recent)[0]!.message, "Questa combinazione l'hai già indossata oggi.");
    const dress = named("dress", "Abito");
    const alone = check([dress, sneakers], [dress, sneakers], [day(addDays(TODAY, -3), dress, sneakers)]);
    assert.deepEqual(variety(alone), [], "un solo capo della base non è una combinazione");
    assert.equal(variety(check([camicia, chino], wardrobe, [day(addDays(TODAY, -2), camicia)])).length, 0, "serve tutta la base");
  });

  test("correctionPrompt include i capi di ieri sostituibili, non le combinazioni recenti", () => {
    const history = [...yesterday(jeans), { date: "2026-11-25", itemIds: [camicia.id, jeans.id] }];
    const r = check([camicia, jeans, sneakers], [camicia, jeans, chino, sneakers], history);
    assert.deepEqual(variety(r).map((p) => p.code), ["ripetuto_ieri", "combinazione_recente"]);
    const text = correctionPrompt([{ title: "Ufficio", problems: r.problems }]);
    assert.match(text, /«Ufficio»: "Jeans" .* sostituiscilo con un capo della stessa categoria/);
    assert.doesNotMatch(text, /combinazione/i);
  });

  test("localDay: fuso non valido → Europe/Rome; addDays attraversa mesi e anni", () => {
    assert.equal(localDay("Europa/Atlantide"), localDay("Europe/Rome"));
    assert.equal(localDay("Europe/Rome", -1), addDays(localDay("Europe/Rome"), -1));
    assert.match(localDay("Asia/Tokyo"), /^\d{4}-\d{2}-\d{2}$/);
    assert.equal(addDays("2026-03-01", -1), "2026-02-28");
    assert.equal(addDays("2026-12-31", 1), "2027-01-01");
  });
});
