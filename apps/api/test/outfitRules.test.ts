// Test delle regole pure dello stylist (services/outfitRules.ts): niente database né rete.
import assert from "node:assert/strict";
import { describe, test } from "node:test";
import type { Category, Item } from "../src/domain.js";
import {
  correctionPrompt,
  coverage,
  fitsWeather,
  layeringRules,
  validateOutfit,
  weatherWarnings,
  type LayeringRules,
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
      warmthMin: 1,
      warmthMax: 5,
      outerwear: "facoltativo",
      pioggia: false,
      strati: false,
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

describe("weatherWarnings", () => {
  test("6 °C senza capospalla adatto: avviso con la temperatura", () => {
    const r = layeringRules(weather(6));
    const wardrobe = [item("top", 2), item("bottom", 3)];
    const warnings = weatherWarnings(wardrobe, wardrobe, r);
    assert.equal(warnings.length, 1);
    assert.match(warnings[0]!, /capospalla \(6 °C\)/);
  });

  test("pioggia senza capospalla: avviso che nomina la pioggia; con capospalla nessun avviso", () => {
    const r = layeringRules(weather(20, 63));
    assert.match(weatherWarnings([], [], r)[0]!, /\(pioggia\)/);
    const coat = [item("outerwear", 3)];
    assert.deepEqual(weatherWarnings(coat, coat, r), []);
  });

  test("scarpe presenti ma nessuna adatta: avviso", () => {
    const r = layeringRules(weather(30));
    const boots = item("shoes", 5);
    assert.match(weatherWarnings([boots], [], r)[0]!, /scarpe/);
    assert.deepEqual(weatherWarnings([], [], r), [], "senza scarpe nell'armadio nessun avviso");
  });
});

describe("coverage", () => {
  const shoes = () => item("shoes", 2);

  test("un solo bottom e nessun abito: niente AI, il messaggio nomina i bottom", () => {
    const c = coverage([item("top", 2), item("top", 2), item("bottom", 2), shoes()], null);
    assert.equal(c.ok, false);
    assert.deepEqual(c.missing, ["bottom"]);
    assert.equal(c.counts.bottom, 1);
    assert.equal(
      c.message,
      "Per proporti un outfit servono almeno 2 top e 2 bottom (oppure un abito): ti mancano bottom " +
        "(pantaloni, gonne o shorts): ne hai 1, ne servono almeno 2. Aggiungine uno, oppure un abito.",
    );
  });

  test("a 30 °C un bottom pesante non conta: messaggio con temperatura e «leggeri»", () => {
    const c = coverage([item("top", 1), item("top", 2), item("bottom", 2), item("bottom", 5)], weather(30));
    assert.equal(c.ok, false);
    assert.deepEqual(c.missing, ["bottom"]);
    assert.equal(
      c.message,
      "Per 30 °C ti mancano bottom leggeri (pantaloni, gonne o shorts): ne hai 1 adatto, ne servono almeno 2. " +
        "Aggiungine uno, oppure un abito adatto.",
    );
  });

  test("mancano sia top sia bottom: entrambi nel messaggio", () => {
    const c = coverage([item("top", 2)], null);
    assert.deepEqual(c.missing, ["top", "bottom"]);
    assert.match(c.message!, /top .*; e bottom/);
  });

  test("un solo abito adatto basta", () => {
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
    assert.deepEqual(codes(validateOutfit([dress.id, bottom.id, shoes.id], ctx())), ["abito_con_bottom"]);
  });

  test("ID inventato: contato, segnalato e tolto dai capi", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id, "falso"], ctx());
    assert.equal(r.ok, false);
    assert.equal(r.inventedIds, 1);
    assert.deepEqual(codes(r), ["id_inventato"]);
    assert.deepEqual(r.problems[0]!.itemIds, ["falso"]);
    assert.equal(r.items.length, 3);
  });

  test("due paia di scarpe: doppione", () => {
    const r = validateOutfit([top.id, bottom.id, shoes.id, shoes2.id], ctx());
    assert.deepEqual(codes(r), ["doppione"]);
    assert.deepEqual(r.problems[0]!.itemIds, [shoes.id, shoes2.id]);
    assert.match(r.problems[0]!.message, /scarpe/);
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
  });
});
