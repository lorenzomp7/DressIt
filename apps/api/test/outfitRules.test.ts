// Test delle regole pure dello stylist (services/outfitRules.ts): niente database né rete.
import assert from "node:assert/strict";
import { describe, test } from "node:test";
import type { Category, Item } from "../src/domain.js";
import {
  addDays,
  afterForbiddenOnly,
  composeOutfit,
  correctionPrompt,
  coverage,
  expandForbidden,
  findCombination,
  fitsWeather,
  layeringRules,
  localDay,
  MAX_SEARCH_NODES,
  mismatchLines,
  occasionDay,
  selectEligible,
  subcategoryKey,
  validateOutfit,
  wornCombinations,
  type LayeringRules,
  type MismatchRule,
  type VarietyDay,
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
    history: VarietyDay[],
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

  test("capo di ieri con alternative: prima il calore più vicino, poi la meno usata di recente", () => {
    // A 8 °C ieri il maglione (calore 4); la t-shirt (calore 1) è la meno usata ma la felpa (2) è più vicina.
    const cold = layeringRules(weather(8));
    const warmItem = (name: string, warmth: number, lastWornAt: string | null) => ({ ...named("top", name, lastWornAt), warmth });
    const maglione = warmItem("Maglione", 4, "2026-11-30T12:00:00Z");
    const tshirt = warmItem("T-shirt", 1, null);
    const felpa = warmItem("Felpa", 2, "2026-11-25T12:00:00Z");
    const wardrobe = [maglione, tshirt, felpa, chino, sneakers];
    const r = check([maglione, chino, sneakers], wardrobe, yesterday(maglione), { rules: cold });
    assert.deepEqual(variety(r).map((p) => [p.code, p.message, p.itemIds]), [
      ["ripetuto_ieri", "Hai messo «Maglione» ieri: in alternativa c'è «Felpa».", [maglione.id, felpa.id]],
    ]);
    // A parità di distanza vince la meno usata di recente.
    const cardigan = warmItem("Cardigan", 3, "2026-11-28T12:00:00Z");
    const pile = warmItem("Pile", 5, null);
    const r2 = check([maglione, chino, sneakers], [...wardrobe, cardigan, pile], yesterday(maglione), { rules: cold });
    assert.equal(variety(r2)[0]!.message, "Hai messo «Maglione» ieri: in alternativa c'è «Pile».");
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
    assert.deepEqual(variety(both).map((p) => [p.code, p.message]), [
      ["ieri_senza_alternativa", "Hai messo «Jeans» ieri, ma anche gli altri capi «Sotto» adatti li hai messi ieri."],
    ], "l'altra è anch'essa di ieri");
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

  test("combinazione recente con i look salvati: confronto con i look interi del giorno, non con l'unione", () => {
    const maglietta = named("top", "Maglietta");
    const wardrobe = [camicia, maglietta, jeans, chino, sneakers];
    const ids = (...items: Item[]) => items.map((i) => i.id);
    const date = addDays(TODAY, -3);
    // Giorno: camicia + chino; sera: maglietta + jeans. L'unione dei capi del giorno li contiene tutti.
    const twoLooks: VarietyDay = {
      date,
      itemIds: ids(camicia, maglietta, jeans, chino, sneakers),
      looks: [{ itemIds: ids(camicia, chino, sneakers) }, { itemIds: ids(maglietta, jeans) }],
    };
    const varietyMessages = (outfit: Item[], history: VarietyDay[]) => variety(check(outfit, wardrobe, history)).map((p) => p.message);
    assert.deepEqual(varietyMessages([camicia, jeans, sneakers], [twoLooks]), [], "camicia del giorno + jeans della sera: mai indossati insieme");
    assert.deepEqual(varietyMessages([camicia, chino, sneakers], [twoLooks]), ["Questa combinazione l'hai già indossata il 28 novembre."]);
    assert.deepEqual(varietyMessages([maglietta, jeans], [twoLooks]), ["Questa combinazione l'hai già indossata il 28 novembre."]);
    // Senza look resta l'insieme dei capi del giorno (anche con looks vuoto).
    const plain = { date, itemIds: twoLooks.itemIds };
    assert.equal(varietyMessages([camicia, jeans, sneakers], [plain]).length, 1);
    assert.equal(varietyMessages([camicia, jeans, sneakers], [{ ...plain, looks: [] }]).length, 1);
    // Capi confermati a parte nello stesso giorno di un look: sono un'altra combinazione.
    const mixed: VarietyDay = { date, itemIds: ids(camicia, chino, maglietta, jeans), looks: [{ itemIds: ids(camicia, chino) }] };
    assert.deepEqual(wornCombinations(mixed), [ids(camicia, chino), ids(maglietta, jeans)]);
    assert.equal(varietyMessages([maglietta, jeans], [mixed]).length, 1, "conferma diretta di maglietta + jeans");
    assert.deepEqual(varietyMessages([camicia, jeans], [mixed]), [], "il look e la conferma diretta non si mescolano");
    assert.deepEqual(wornCombinations(plain), [plain.itemIds]);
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

describe("correzioni dopo revisione e QA (modifiche 33 e 8)", () => {
  const typed = (category: Category, subcategory: string, extra: Partial<Item> = {}) => ({
    ...item(category, 2, subcategory),
    subcategory,
    ...extra,
  });
  const many = (category: Category, n: number, warmth = 2) =>
    Array.from({ length: n }, (_, k) => ({ ...item(category, warmth, `${category} ${k}`), subcategory: category }));

  test("prestazioni: 100 top, 100 bottom, 50 scarpe, 50 capispalla con scarpe × capispalla vietati, sotto 100 ms", () => {
    const wardrobe = [...many("top", 100), ...many("bottom", 100), ...many("shoes", 50), ...many("outerwear", 50, 3)];
    const rule: MismatchRule = {
      kind: "categoria",
      categories: [
        { category: "shoes", subcategory: "" },
        { category: "outerwear", subcategory: "" },
      ],
    };
    const forbidden = expandForbidden(wardrobe, [rule]);
    assert.equal(forbidden.length, 2500);
    const started = performance.now();
    const c = coverage(wardrobe, weather(15, 63), undefined, forbidden);
    const composed = composeOutfit(c.eligible, c.rules, forbidden, c.rescuedIds);
    const ms = performance.now() - started;
    assert.ok(ms < 100, `coverage e composeOutfit in ${ms.toFixed(1)} ms`);
    assert.equal(c.rulesBlocked, true, "con la pioggia servono scarpe e capospalla: tutte le coppie sono vietate");
    assert.deepEqual(composed, []);
  });

  /**
   * Tre ruoli a due «colori» con divieti tra capi dello stesso colore in ogni coppia di ruoli: ogni capo ha
   * compagni compatibili in ogni altro ruolo (l'arc consistency non toglie nulla) ma nessuna terna è valida.
   */
  function oddCycle(n: number) {
    const roles = (["top", "bottom", "shoes"] as const).map((c) => many(c, n));
    const forbidden: [string, string][] = [];
    for (let a = 0; a < 3; a++) {
      for (let b = a + 1; b < 3; b++) {
        roles[a]!.forEach((x, i) =>
          roles[b]!.forEach((y, j) => {
            if (i % 2 === j % 2) forbidden.push(x.id < y.id ? [x.id, y.id] : [y.id, x.id]);
          }),
        );
      }
    }
    return { wardrobe: roles.flat(), forbidden };
  }

  test("oltre il tetto di nodi la ricerca si ferma: truncated, copertura «possibile», composeOutfit vuoto", () => {
    const small = oddCycle(10);
    assert.deepEqual(findCombination(small.wardrobe, layeringRules(null), small.forbidden), { items: null, truncated: false });
    assert.deepEqual(findCombination(small.wardrobe, layeringRules(null), small.forbidden, [], 20), { items: null, truncated: true });

    const big = oddCycle(210);
    assert.ok(210 * 105 > MAX_SEARCH_NODES, "il caso supera il tetto");
    const started = performance.now();
    const c = coverage(big.wardrobe, null, undefined, big.forbidden);
    assert.equal(c.ok, true, "si chiama l'AI: il resto lo fanno validateOutfit e il secondo tentativo");
    assert.equal(c.possible, true);
    assert.equal(c.rulesBlocked, false);
    assert.deepEqual(composeOutfit(c.eligible, c.rules, big.forbidden, c.rescuedIds), []);
    assert.ok(performance.now() - started < 2000, "senza bloccare a lungo");
  });

  test("dopo proposte con sole coppie vietate: componi, regole o (ricerca fermata al tetto) messaggio generico", () => {
    const small = oddCycle(10);
    const rules = layeringRules(null);
    assert.equal(afterForbiddenOnly(findCombination(small.wardrobe, rules, small.forbidden)), "regole");
    assert.equal(afterForbiddenOnly(findCombination(small.wardrobe, rules, small.forbidden, [], 20)), "generico");
    assert.equal(afterForbiddenOnly(findCombination(small.wardrobe, rules, small.forbidden.slice(1))), "componi");
  });

  test("tipo più lungo di 40 caratteri: la regola col tipo troncato vale per il capo", () => {
    const long = "Sneakers basse in tela con suola in gomma naturale bianca";
    const key = subcategoryKey(long);
    assert.equal(key.length <= 40, true);
    assert.equal(key, "sneakers basse in tela con suola in gomm");
    assert.equal(subcategoryKey("  Sandali   "), "sandali");
    const shoes = typed("shoes", long);
    const coat = typed("outerwear", "cappotto");
    const rule: MismatchRule = {
      kind: "categoria",
      categories: [
        { category: "shoes", subcategory: key },
        { category: "outerwear", subcategory: "cappotto" },
      ],
    };
    assert.deepEqual(expandForbidden([shoes, coat], [rule]), [[shoes.id, coat.id].sort()]);
  });

  test("varietà con l'occasione domani: «ieri» è oggi e i 14 giorni contano dal giorno dell'occasione", () => {
    const camicia = typed("top", "camicia");
    const jeans = typed("bottom", "jeans");
    const chino = typed("bottom", "chino");
    const sneakers = typed("shoes", "sneakers");
    const wardrobe = [camicia, jeans, chino, sneakers];
    const today = "2026-12-01";
    const ctx = (day: string, history: { date: string; itemIds: string[] }[]) => ({
      wardrobe,
      eligible: wardrobe,
      rules: { ...layeringRules(null), occasione: "domani 20:00–23:00" },
      variety: { today, day, history },
    });
    const messages = (r: ReturnType<typeof validateOutfit>) => r.problems.map((p) => p.message);
    const tomorrow = ctx("2026-12-02", [
      { date: today, itemIds: [jeans.id] },
      { date: "2026-11-30", itemIds: [camicia.id] },
    ]);
    const r = validateOutfit([camicia.id, jeans.id, sneakers.id], tomorrow);
    assert.deepEqual(messages(r), ["Hai messo «jeans» oggi: in alternativa c'è «chino»."], "la camicia è di due giorni prima");
    assert.match(r.problems[0]!.modelMessage, /indossato il giorno prima dell'occasione \(2026-12-01\)/);

    const later = validateOutfit([camicia.id, jeans.id, sneakers.id], ctx("2026-12-03", [{ date: "2026-12-02", itemIds: [jeans.id] }]));
    assert.deepEqual(messages(later), ["Hai messo «jeans» il giorno prima: in alternativa c'è «chino»."]);

    const combo = (date: string) =>
      messages(validateOutfit([camicia.id, jeans.id, sneakers.id], ctx("2026-12-02", [{ date, itemIds: [camicia.id, jeans.id] }])));
    assert.deepEqual(combo("2026-11-18"), ["Questa combinazione l'hai già indossata il 18 novembre."], "14 giorni prima dell'occasione");
    assert.deepEqual(combo("2026-11-17"), [], "15 giorni prima dell'occasione");
  });

  test("occasionDay: finestra dell'occasione, «adesso», at senza previsione", () => {
    const w = (event?: Partial<NonNullable<WeatherSummary["event"]>>) =>
      ({ ...weather(20), timezone: "Europe/Rome", ...(event ? { event } : {}) }) as WeatherSummary;
    assert.equal(occasionDay(w({ start: "2026-12-02T20:00", source: "selettore" }), undefined, "Europe/Rome"), "2026-12-02");
    assert.equal(occasionDay(w({ start: "2026-12-01T09:00", source: "adesso" }), "2026-12-03T20:00:00Z", "Europe/Rome"), null);
    assert.equal(occasionDay(null, "2026-12-02T23:30:00Z", "Europe/Rome"), "2026-12-03", "at nel fuso dell'utente");
    assert.equal(occasionDay(w(), "2026-12-02T23:30:00Z", "UTC"), "2026-12-03", "at nel fuso del luogo");
    assert.equal(occasionDay(null, undefined, "Europe/Rome"), null);
  });

  test("alternativa al capo di ieri solo con formalità entro ±1", () => {
    const top = typed("top", "camicia", { formality: "casual" });
    const jeans = typed("bottom", "jeans", { formality: "casual" });
    const formal = typed("bottom", "pantaloni da smoking", { formality: "formal" });
    const smart = typed("bottom", "chino", { formality: "smart_casual" });
    const sneakers = typed("shoes", "sneakers");
    const check = (wardrobe: Item[]) =>
      validateOutfit([top.id, jeans.id, sneakers.id], {
        wardrobe,
        eligible: wardrobe,
        rules: layeringRules(null),
        variety: { today: "2026-12-01", history: [{ date: "2026-11-30", itemIds: [jeans.id] }] },
      }).problems.map((p) => [p.code, p.message]);
    assert.deepEqual(check([top, jeans, formal, sneakers]), [
      ["ieri_senza_alternativa", "Hai messo «jeans» ieri, ma gli altri capi «Sotto» adatti a oggi hanno uno stile troppo diverso."],
    ]);
    assert.deepEqual(check([top, jeans, formal, smart, sneakers]), [
      ["ripetuto_ieri", "Hai messo «jeans» ieri: in alternativa c'è «chino»."],
    ]);
  });
});
