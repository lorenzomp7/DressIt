import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import {
  describeWeather,
  getWeather,
  inferEventTime,
  summarizeForecast,
  toLocalHourKey,
  weatherForRules,
  type WeatherSummary,
} from "../src/services/weather.js";
import { layeringRules, selectEligible, validateOutfit } from "../src/services/outfitRules.js";
import type { Item } from "../src/domain.js";

const realFetch = globalThis.fetch;
afterEach(() => {
  globalThis.fetch = realFetch;
});

function mockFetch(body: unknown, init: { ok?: boolean } = {}) {
  const calls: string[] = [];
  globalThis.fetch = (async (url: string | URL) => {
    calls.push(String(url));
    return { ok: init.ok ?? true, json: async () => body } as Response;
  }) as typeof fetch;
  return calls;
}

const openMeteo = (code: number, precipitation: number | null = 40) => ({
  current: { temperature_2m: 17.6, apparent_temperature: 16.4, weather_code: code, wind_speed_10m: 11.2 },
  daily: { temperature_2m_max: [21.4], temperature_2m_min: [9.5], precipitation_probability_max: [precipitation] },
});

test("converte la risposta Open-Meteo in un riepilogo arrotondato", async () => {
  const calls = mockFetch(openMeteo(61));
  const w = await getWeather(45.46421, 9.19);
  // I 7 campi di prima restano identici.
  assert.equal(w?.description, "pioggia leggera");
  assert.equal(w?.temperatureC, 18);
  assert.equal(w?.feelsLikeC, 16);
  assert.equal(w?.minC, 10);
  assert.equal(w?.maxC, 21);
  assert.equal(w?.precipitationProbability, 40);
  assert.equal(w?.windKmh, 11);
  assert.equal(w?.weatherCode, 61, "il codice meteo attuale serve alle regole dello stylist");
  assert.equal(w?.event, undefined, "senza hourly niente finestra, e nessun errore");
  const url = new URL(calls[0]!);
  assert.equal(url.hostname, "api.open-meteo.com");
  assert.equal(url.searchParams.get("latitude"), "45.464", "coordinate ridotte a 3 decimali");
  assert.equal(url.searchParams.get("current"), "temperature_2m,apparent_temperature,weather_code,wind_speed_10m");
  assert.equal(
    url.searchParams.get("hourly"),
    "temperature_2m,apparent_temperature,precipitation_probability,weather_code,wind_speed_10m",
  );
  assert.equal(url.searchParams.get("timezone"), "auto");
  assert.equal(url.searchParams.get("timeformat"), "unixtime", "istanti, non ore locali: niente ambiguità col cambio d'ora");
  assert.equal(url.searchParams.get("forecast_days"), "3");
});

test("codice meteo sconosciuto = 'variabile', probabilità mancante = 0", async () => {
  mockFetch(openMeteo(42, null));
  const w = await getWeather(0, 0);
  assert.equal(w?.description, "variabile");
  assert.equal(w?.precipitationProbability, 0);
  assert.equal(w?.weatherCode, 42, "il codice grezzo resta disponibile per le regole dello stylist");
});

test("se Open-Meteo risponde con errore restituisce null", async () => {
  mockFetch({}, { ok: false });
  assert.equal(await getWeather(0, 0), null);
});

test("se la rete fallisce restituisce null senza lanciare eccezioni", async () => {
  globalThis.fetch = (async () => {
    throw new TypeError("fetch failed");
  }) as typeof fetch;
  assert.equal(await getWeather(0, 0), null);
});

// --- Previsioni orarie (modifica 7) ---

interface HourValues {
  temp: number | null;
  apparent: number | null;
  precip: number | null;
  code: number;
  wind: number;
}

const ROME = "Europe/Rome";
const localOf = (ms: number) => toLocalHourKey(new Date(ms).toISOString(), ROME)!;

/**
 * Open-Meteo con timeformat=unixtime, fuso Europe/Rome. Di base 72 ore dal 30/11/2026 00:00 (ora di
 * Roma) e "adesso" = 30/11 14:10. `override` riceve l'ora locale e quella UTC ("YYYY-MM-DDTHH").
 */
function hourlyFixture(
  opts: {
    startUtc?: string;
    hours?: number;
    nowUtc?: string;
    override?: (local: string, utc: string) => Partial<HourValues>;
  } = {},
) {
  const start = Date.parse(opts.startUtc ?? "2026-11-29T23:00:00Z");
  const time: number[] = [];
  const rows: HourValues[] = [];
  for (let h = 0; h < (opts.hours ?? 72); h++) {
    const ms = start + h * 3_600_000;
    time.push(ms / 1000);
    const extra = opts.override?.(localOf(ms), new Date(ms).toISOString().slice(0, 13)) ?? {};
    rows.push({ temp: 10, apparent: 9, precip: 10, code: 1, wind: 5, ...extra });
  }
  return {
    timezone: ROME as string | undefined,
    utc_offset_seconds: 3600,
    current: {
      time: Date.parse(opts.nowUtc ?? "2026-11-30T13:10:00Z") / 1000,
      temperature_2m: 12.2,
      apparent_temperature: 11.4,
      weather_code: 2,
      wind_speed_10m: 7.6,
    },
    daily: { temperature_2m_max: [14, 13, 12], temperature_2m_min: [6, 5, 4], precipitation_probability_max: [20, 90, 10] },
    hourly: {
      time,
      temperature_2m: rows.map((r) => r.temp) as unknown,
      apparent_temperature: rows.map((r) => r.apparent) as unknown,
      precipitation_probability: rows.map((r) => r.precip) as unknown,
      weather_code: rows.map((r) => r.code) as unknown,
      wind_speed_10m: rows.map((r) => r.wind) as unknown,
    },
  };
}

/** Domani sera piove (20-22), oggi alle 20 no. */
const rainyTomorrowEvening = () =>
  hourlyFixture({
    override: (t) => {
      if (t === "2026-12-01T20:00") return { temp: 6.4, apparent: 3.6, precip: 60, code: 63, wind: 18.4 };
      if (t === "2026-12-01T21:00") return { temp: 5.6, apparent: 2.4, precip: 80, code: 61, wind: 12 };
      if (t === "2026-12-01T22:00") return { temp: 5.2, apparent: 2.2, precip: 70, code: 3, wind: 9 };
      if (t.startsWith("2026-11-30T2")) return { temp: 15, apparent: 15, precip: 0, code: 0, wind: 2 };
      return {};
    },
  });

test("at = domani 20:00 usa le ore 20-22 di domani, non quelle di oggi", () => {
  const w = summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T20:00:00+01:00" });
  assert.equal(w?.temperatureC, 12, "il meteo attuale resta quello di adesso");
  assert.deepEqual(w?.event, {
    start: "2026-12-01T20:00",
    end: "2026-12-01T23:00",
    label: "domani 20:00–23:00",
    source: "selettore",
    description: "pioggia",
    weatherCode: 63,
    minC: 5,
    maxC: 6,
    minApparentC: 2,
    maxApparentC: 4,
    precipitationProbability: 80,
    windKmh: 18,
  });
});

test("lo stesso istante in UTC (Z) o senza secondi dà la stessa finestra", () => {
  const plus1 = summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T20:00:00+01:00" });
  assert.deepEqual(summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T19:00:00Z" })?.event, plus1?.event);
  assert.deepEqual(summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T20:00+01:00" })?.event, plus1?.event);
});

test("mattina 5 °C e pomeriggio 20 °C: escursione di 15 gradi per le regole", () => {
  const data = hourlyFixture({
    override: (t) => {
      if (!t.startsWith("2026-12-01T")) return {};
      const h = Number(t.slice(11, 13));
      if (h >= 8 && h <= 11) return { apparent: 5, temp: 6 };
      if (h >= 14 && h <= 17) return { apparent: 20, temp: 21 };
      return {};
    },
  });
  const w = summarizeForecast(data, { at: "2026-12-01T08:00:00+01:00" });
  assert.equal(w?.event?.minApparentC, 5);
  assert.equal(w?.event?.maxApparentC, 5);
  assert.deepEqual(w?.swing, {
    from: "2026-12-01T08:00",
    to: "2026-12-01T20:00",
    minApparentC: 5,
    maxApparentC: 20,
    rangeC: 15,
    precipitationProbability: 10,
    weatherCode: 1,
  });
  assert.deepEqual(weatherForRules(w), {
    source: "selettore",
    eventApparentMinC: 5,
    eventApparentMaxC: 5,
    swingMinC: 5,
    swingMaxC: 20,
    rangeC: 15,
    precipitationProbability: 10,
    weatherCode: 1,
  });
});

test("le regole vedono la pioggia peggiore di tutta l'uscita, non solo della finestra", () => {
  const data = hourlyFixture({
    override: (t) => (t === "2026-12-01T23:00" ? { precip: 70, code: 63 } : {}),
  });
  const w = summarizeForecast(data, { at: "2026-12-01T20:00:00+01:00" });
  assert.equal(w?.event?.precipitationProbability, 10);
  const rules = weatherForRules(w);
  assert.equal(rules?.precipitationProbability, 70);
  assert.equal(rules?.weatherCode, 63);
});

test("l'escursione finisce al massimo alle 02:00 del giorno dopo e copre la finestra", () => {
  const evening = summarizeForecast(hourlyFixture(), { at: "2026-12-01T18:00:00+01:00" });
  assert.equal(evening?.swing?.to, "2026-12-02T02:00");
  const late = summarizeForecast(hourlyFixture(), { at: "2026-12-01T23:00:00+01:00" });
  assert.equal(late?.event?.label, "domani 23:00–02:00");
  assert.equal(late?.swing?.to, "2026-12-02T02:00");
  const morning = summarizeForecast(hourlyFixture(), { at: "2026-12-01T08:00:00+01:00" });
  assert.equal(morning?.swing?.to, "2026-12-01T20:00", "12 ore dopo l'uscita");
});

test("vicino alla fine dei dati usa le ore disponibili, senza riga d'escursione di un'ora", () => {
  const w = summarizeForecast(hourlyFixture(), { at: "2026-12-02T23:00:00+01:00" });
  assert.equal(w?.event?.start, "2026-12-02T23:00");
  assert.equal(w?.event?.end, "2026-12-03T00:00");
  assert.equal(w?.event?.label, "dopodomani 23:00–00:00");
  assert.ok(!describeWeather(w).some((l) => l.startsWith("Escursione")), "niente «23:00–23:00»");
});

test("oltre i 3 giorni: niente finestra, nota e meteo attuale per le regole", () => {
  const w = summarizeForecast(hourlyFixture(), { at: "2026-12-05T20:00:00+01:00" });
  assert.equal(w?.event, undefined);
  assert.equal(w?.swing, undefined);
  assert.equal(w?.note, "Previsione oraria non disponibile per 5 dicembre 20:00: uso il meteo attuale.");
  assert.deepEqual(weatherForRules(w), {
    source: "attuale",
    eventApparentMinC: 11,
    eventApparentMaxC: 11,
    swingMinC: 6,
    swingMaxC: 14,
    rangeC: 8,
    precipitationProbability: 20,
    weatherCode: 2,
  });
  assert.equal(weatherForRules(null), null);
});

test("probabilità di pioggia oraria mancante (null) = 0", () => {
  const w = summarizeForecast(hourlyFixture({ override: () => ({ precip: null }) }), { at: "2026-12-01T20:00:00+01:00" });
  assert.equal(w?.event?.precipitationProbability, 0);
});

test("senza at né parole chiave la finestra parte dall'ora corrente", () => {
  const w = summarizeForecast(hourlyFixture(), { text: "cosa mi metto per l'ufficio?" });
  assert.equal(w?.event?.source, "adesso");
  assert.equal(w?.event?.label, "oggi 14:00–17:00");
  assert.equal(w?.note, undefined);
});

test("inferEventTime: parole del messaggio → ora locale dell'occasione", () => {
  const now = "2026-11-30T14:10";
  const cases: [string, string | null][] = [
    ["Ho una cena elegante stasera", "2026-11-30T20:00"],
    ["questa sera teatro", "2026-11-30T20:00"],
    ["stasera alle 21:30", "2026-11-30T21:00"],
    ["stasera alle 7", "2026-11-30T19:00"],
    ["questa sera alle 9", "2026-11-30T21:00"],
    ["stasera alle 3 amiche vengono a cena", "2026-11-30T20:00"],
    ["stamattina riunione", "2026-11-30T14:00"],
    ["oggi pomeriggio", "2026-11-30T15:00"],
    ["oggi pomeriggio alle 4", "2026-11-30T16:00"],
    ["oggi alle 21", "2026-11-30T21:00"],
    ["alle 20 ho un aperitivo", "2026-11-30T20:00"],
    ["alle 9 ho il treno", "2026-12-01T09:00"],
    ["stanotte festa", "2026-11-30T22:00"],
    ["stanotte alle 2", "2026-12-01T02:00"],
    ["domani", "2026-12-01T09:00"],
    ["Domani Mattina colloquio", "2026-12-01T08:00"],
    ["domattina", "2026-12-01T08:00"],
    ["domani a pranzo dai suoceri", "2026-12-01T13:00"],
    ["domani pomeriggio", "2026-12-01T15:00"],
    ["domani sera", "2026-12-01T20:00"],
    ["domani in serata", "2026-12-01T20:00"],
    ["domani notte", "2026-12-01T22:00"],
    ["domani sera alle 8", "2026-12-01T20:00"],
    ["domani alle 8:00 di sera", "2026-12-01T20:00"],
    ["domani alle 8", "2026-12-01T08:00"],
    ["domani alle 18", "2026-12-01T18:00"],
    ["domani alle ore 18.30", "2026-12-01T18:00"],
    ["dopodomani", "2026-12-02T09:00"],
    ["dopo domani sera", "2026-12-02T20:00"],
    ["ufficio", null],
    ["Cosa mi metto oggi per l'ufficio?", null],
    ["una serata in discoteca", null],
    ["esco adesso, stasera rientro tardi", null],
    ["cosa mi metto ora?", null],
    ["devo uscire subito", null],
    ["che orario fa il negozio domani?", "2026-12-01T09:00"],
    // «ora» non temporale e precedenza di un altro giorno su adesso/ora/subito
    ["domani all'ora di pranzo", "2026-12-01T13:00"],
    ["domani all’ora di pranzo", "2026-12-01T13:00"],
    ["per ora niente, domani sera cena", "2026-12-01T20:00"],
    ["domani a quest'ora", "2026-12-01T14:00"],
    ["ora che fa freddo cosa metto stasera?", null],
    ["a che ora chiude? stasera", "2026-11-30T20:00"],
    ["tra un'ora esco, stasera cena", "2026-11-30T20:00"],
    ["l'ora di cena stasera", "2026-11-30T20:00"],
    ["adesso piove ma domani mattina ho un colloquio", "2026-12-01T08:00"],
    ["subito, per dopodomani", "2026-12-02T09:00"],
    // orari 13-23 sempre validi, «ore N», «verso le N», «dalle N»
    ["domani alle 18 colloquio", "2026-12-01T18:00"],
    ["domani alle 9 colloquio", "2026-12-01T09:00"],
    ["cena ore 20", "2026-11-30T20:00"],
    ["domani verso le 21 aperitivo", "2026-12-01T21:00"],
    ["domani dalle 16 riunione", "2026-12-01T16:00"],
    ["cena domani", "2026-12-01T20:00"],
  ];
  for (const [text, expected] of cases) assert.equal(inferEventTime(text, now), expected, text);
  assert.equal(inferEventTime("domani", "2026-12-31T14:10"), "2027-01-01T09:00", "cambio d'anno");
  assert.equal(inferEventTime("stanotte alle 2", "2026-11-30T01:30"), "2026-11-30T02:00", "detto dopo mezzanotte: oggi");
  assert.equal(inferEventTime("stanotte alle 2", "2026-11-30T03:15"), "2026-11-30T03:00", "già passato: adesso");
  assert.equal(inferEventTime("stanotte alle 2", "2026-11-30T06:00"), "2026-12-01T02:00");
  assert.equal(inferEventTime("dopodomani", "2026-11-30T14:10"), "2026-12-02T09:00", "cambio di mese");
});

test("getWeather deduce l'ora da «stasera» se manca at", async () => {
  mockFetch(rainyTomorrowEvening());
  const w = await getWeather(45.46, 9.19, { text: "cena elegante stasera" });
  assert.equal(w?.event?.source, "testo");
  assert.equal(w?.event?.label, "oggi 20:00–23:00");
  assert.equal(w?.event?.description, "sereno");
});

test("at entro un'ora da adesso (voce «Adesso» della PWA) vale come prossime ore", () => {
  const now = summarizeForecast(rainyTomorrowEvening(), { at: "2026-11-30T13:12:00Z", text: "stasera" });
  assert.equal(now?.event?.source, "adesso");
  assert.equal(now?.event?.label, "oggi 14:00–17:00");
  assert.ok(!describeWeather(now).some((l) => l.includes("scelta dall'utente") || l.startsWith("Scegli i capi")));
  const later = summarizeForecast(rainyTomorrowEvening(), { at: "2026-11-30T14:15:00Z" });
  assert.equal(later?.event?.source, "selettore", "oltre un'ora è un'occasione scelta");
});

test("at vince sul testo", () => {
  const w = summarizeForecast(rainyTomorrowEvening(), { at: "2026-11-30T20:00:00+01:00", text: "domani mattina" });
  assert.equal(w?.event?.source, "selettore");
  assert.equal(w?.event?.start, "2026-11-30T20:00");
});

test("senza indizi nel messaggio usa il messaggio utente precedente, ma «adesso» vince", () => {
  const fromHistory = summarizeForecast(rainyTomorrowEvening(), { text: "qualcosa di più comodo?", previousText: "cena domani sera" });
  assert.equal(fromHistory?.event?.source, "testo");
  assert.equal(fromHistory?.event?.start, "2026-12-01T20:00");
  const now = summarizeForecast(rainyTomorrowEvening(), { text: "e adesso invece?", previousText: "cena domani sera" });
  assert.equal(now?.event?.source, "adesso");
});

test("toLocalHourKey: ora legale e fuso non valido", () => {
  assert.equal(toLocalHourKey("2027-03-28T01:30:00Z", ROME), "2027-03-28T03:00");
  assert.equal(toLocalHourKey("2026-12-01T19:00:00Z", ROME), "2026-12-01T20:00");
  assert.equal(toLocalHourKey("2026-12-01T19:00:00Z", "Marte/Olympus", 3600), "2026-12-01T20:00");
  assert.equal(toLocalHourKey("non è una data", ROME), null);
});

test("passaggio all'ora legale (28/03/2027): le 02:00 non esistono", () => {
  // 27/03 00:00 CET → 71 ore (il 28 ne ha 23); apparente = ora UTC, per riconoscere le ore.
  const data = hourlyFixture({
    startUtc: "2027-03-26T23:00:00Z",
    hours: 71,
    nowUtc: "2027-03-27T13:10:00Z",
    override: (_l, utc) => ({ apparent: Number(utc.slice(11, 13)) }),
  });
  const w = summarizeForecast(data, { at: "2027-03-28T01:00:00+01:00" });
  assert.equal(w?.event?.label, "domani 01:00–05:00", "tre ore vere: 01, 03, 04");
  assert.equal(w?.event?.minApparentC, 0);
  assert.equal(w?.event?.maxApparentC, 2);
  const fromText = summarizeForecast(data, { text: "domani alle 2" });
  assert.equal(fromText?.event?.start, "2027-03-28T03:00", "ora inesistente: la prima ora dopo");
});

test("ritorno all'ora solare (25/10/2026): le due 02:00 restano distinte", () => {
  // 24/10 00:00 CEST → 73 ore (il 25 ne ha 25).
  const data = hourlyFixture({
    startUtc: "2026-10-23T22:00:00Z",
    hours: 73,
    nowUtc: "2026-10-24T12:10:00Z",
    override: (_l, utc) => ({ apparent: Number(utc.slice(11, 13)) }),
  });
  const summer = summarizeForecast(data, { at: "2026-10-25T02:30:00+02:00" });
  const winter = summarizeForecast(data, { at: "2026-10-25T02:30:00+01:00" });
  assert.equal(summer?.event?.label, "domani 02:00–04:00");
  assert.equal(summer?.event?.minApparentC, 0);
  assert.equal(summer?.event?.maxApparentC, 2);
  assert.equal(winter?.event?.label, "domani 02:00–05:00");
  assert.equal(winter?.event?.minApparentC, 1);
  assert.equal(winter?.event?.maxApparentC, 3);
});

test("senza timezone usa utc_offset_seconds", () => {
  const data = rainyTomorrowEvening();
  data.timezone = undefined;
  const w = summarizeForecast(data, { at: "2026-12-01T19:00:00Z" });
  assert.equal(w?.timezone, undefined);
  assert.equal(w?.event?.label, "domani 20:00–23:00");
  assert.equal(w?.event?.weatherCode, 63);
});

test("dati orari incompleti o di tipo sbagliato non fanno cadere il meteo", () => {
  const at = "2026-12-01T20:00:00+01:00";
  const short = hourlyFixture();
  short.hourly.apparent_temperature = (short.hourly.apparent_temperature as number[]).slice(0, 30);
  const s = summarizeForecast(short, { at });
  assert.equal(s?.temperatureC, 12);
  assert.equal(s?.event, undefined);
  assert.match(s?.note ?? "", /^Previsione oraria non disponibile per domani 20:00/);

  const nullTemps = hourlyFixture({ override: (t) => (t.startsWith("2026-12-01T2") ? { temp: null } : {}) });
  const n = summarizeForecast(nullTemps, { at });
  assert.equal(n?.event, undefined);
  assert.match(n?.note ?? "", /meteo attuale/);

  const wrongTypes = hourlyFixture();
  wrongTypes.hourly.precipitation_probability = "tanta";
  wrongTypes.hourly.weather_code = { 0: 63 };
  wrongTypes.hourly.wind_speed_10m = (wrongTypes.hourly.wind_speed_10m as number[]).map(String);
  const t = summarizeForecast(wrongTypes, { at });
  assert.equal(t?.event?.precipitationProbability, 0, "campo sbagliato ignorato");
  assert.equal(t?.event?.weatherCode, 2, "codice orario sbagliato: quello attuale");
  assert.equal(t?.event?.windKmh, 8, "vento orario sbagliato: quello attuale");
  assert.equal(t?.event?.minApparentC, 9);

  assert.equal(summarizeForecast({ current: { temperature_2m: "caldo" } }), null);
});

test("describeWeather: non disponibile, occasione, prossime ore, nota", () => {
  assert.deepEqual(describeWeather(null), ["Meteo: non disponibile (considera la stagione in base alla data)"]);

  const current = "parzialmente nuvoloso, 12°C (percepiti 11°C), min 6°C / max 14°C, probabilità pioggia 20%, vento 8 km/h";
  const event = describeWeather(summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T20:00:00+01:00" }));
  assert.deepEqual(event, [
    `Meteo adesso: ${current}`,
    "Occasione: domani 20:00–23:00 (ora del luogo, scelta dall'utente)",
    "Meteo previsto per l'occasione: pioggia, percepiti 2–4°C (temperatura 5–6°C), probabilità pioggia 80%, vento fino a 18 km/h",
    "Scegli i capi per il meteo dell'occasione, non per quello di adesso.",
    "Escursione tra uscita e rientro (20:00–02:00): percepiti da 2°C a 9°C (7 gradi)",
  ]);
  const fromText = describeWeather(summarizeForecast(rainyTomorrowEvening(), { text: "domani sera" }));
  assert.equal(fromText[1], "Occasione: domani 20:00–23:00 (ora del luogo, dedotta dal messaggio)");

  const now = describeWeather(summarizeForecast(hourlyFixture()));
  assert.equal(now[0], `Meteo: ${current}`, "senza occasione la prima riga resta quella di prima");
  assert.equal(now[1], "Prossime 3 ore (14:00–17:00): prevalentemente sereno, percepiti 9°C (temperatura 10°C), probabilità pioggia 10%, vento fino a 5 km/h");
  assert.match(now[2] ?? "", /^Escursione tra uscita e rientro \(14:00–02:00\)/);

  const far = describeWeather(summarizeForecast(hourlyFixture(), { at: "2026-12-05T20:00:00+01:00" }));
  assert.deepEqual(far, [`Meteo: ${current}`, "Previsione oraria non disponibile per 5 dicembre 20:00: uso il meteo attuale."]);
});

test("describeWeather: «1 grado» al singolare e temperature negative leggibili", () => {
  const frost = hourlyFixture({
    override: (t) => {
      if (!t.startsWith("2026-12-01T")) return {};
      const h = Number(t.slice(11, 13));
      return h >= 6 && h <= 8 ? { temp: -2 - (h - 6), apparent: -2 - (h - 6) } : { temp: -1, apparent: -1 };
    },
  });
  const lines = describeWeather(summarizeForecast(frost, { at: "2026-12-01T06:00:00+01:00" }));
  assert.match(lines[2] ?? "", /percepiti da -4 a -2°C \(temperatura da -4 a -2°C\)/);
  assert.match(lines[4] ?? "", /percepiti da -4°C a -1°C \(3 gradi\)/);

  const oneDegree = hourlyFixture({ override: (t) => (t === "2026-12-01T21:00" ? { apparent: 10 } : {}) });
  const one = describeWeather(summarizeForecast(oneDegree, { at: "2026-12-01T20:00:00+01:00" }));
  assert.match(one.at(-1) ?? "", /\(1 grado\)$/);
});

test("WeatherSummary resta compatibile con i 7 campi di prima", () => {
  const legacy: WeatherSummary = {
    description: "sereno",
    temperatureC: 20,
    feelsLikeC: 20,
    minC: 15,
    maxC: 25,
    precipitationProbability: 0,
    windKmh: 3,
  };
  const rules = weatherForRules(legacy);
  assert.equal(rules?.weatherCode, 0);
  assert.equal(rules?.swingMinC, 15);
  assert.equal(rules?.swingMaxC, 25);
  assert.equal(rules?.rangeC, 10);
});

// Regole dello stylist sul meteo dell'occasione (Piano, voce 7).
test("regole: mattina 5 °C e pomeriggio 20 °C → strato da togliere e capospalla obbligatorio", () => {
  const data = hourlyFixture({
    override: (t) => {
      if (!t.startsWith("2026-12-01T")) return {};
      const h = Number(t.slice(11, 13));
      if (h >= 8 && h <= 11) return { apparent: 5, temp: 6 };
      if (h >= 12 && h <= 20) return { apparent: 20, temp: 21 };
      return {};
    },
  });
  const rules = layeringRules(summarizeForecast(data, { at: "2026-12-01T08:00:00+01:00" }));
  assert.equal(rules.temperatureC, 5);
  assert.equal(rules.band, "freddo");
  assert.equal(rules.escursioneC, 15);
  assert.equal(rules.stratoRimovibile, true);
  assert.equal(rules.outerwear, "obbligatorio");
  assert.equal(rules.capospallaPerFreddo, true);
});

test("regole: at domani 20:00 con pioggia → capospalla obbligatorio anche se adesso è sereno", () => {
  const data = hourlyFixture({
    override: (t) => {
      if (t === "2026-12-01T20:00" || t === "2026-12-01T21:00") return { apparent: 18, temp: 19, precip: 80, code: 63 };
      return { apparent: 18, temp: 19, precip: 0, code: 0 };
    },
  });
  data.current.weather_code = 0;
  data.current.apparent_temperature = 18;
  data.daily.precipitation_probability_max = [0, 0, 0];
  data.daily.temperature_2m_min = [17, 17, 17];

  const now = layeringRules(summarizeForecast(data));
  assert.equal(now.pioggia, false, "adesso è sereno");
  assert.equal(now.outerwear, "facoltativo");

  const evening = layeringRules(summarizeForecast(data, { at: "2026-12-01T20:00:00+01:00" }));
  assert.equal(evening.pioggia, true);
  assert.equal(evening.outerwear, "obbligatorio");
  assert.equal(evening.capospallaPerFreddo, false);
  assert.equal(evening.band, "tiepido");
});

test("regole per un'occasione di domani: i testi per l'utente non dicono «Oggi»", () => {
  const data = hourlyFixture({ override: () => ({ apparent: 18, temp: 19, precip: 80, code: 63 }) });
  const rules = layeringRules(summarizeForecast(data, { at: "2026-12-01T20:00:00+01:00" }));
  assert.equal(rules.perOccasione, true);
  assert.equal(rules.occasione, "domani 20:00–23:00");
  const coat = { id: "c", category: "outerwear", warmth: 5, name: "Piumino" } as Item;
  const top = { id: "t", category: "top", warmth: 2, name: "Camicia" } as Item;
  const bottom = { id: "b", category: "bottom", warmth: 2, name: "Chino" } as Item;
  const { warnings, eligible, rules: r } = selectEligible([coat], { ...rules, band: "caldo", warmthMax: 3, temperatureC: 30 });
  assert.deepEqual(eligible, []);
  assert.deepEqual(warnings, ["Per domani 20:00–23:00 piove: nessun tuo capospalla è adatto a 30 °C, porta un ombrello."]);
  assert.equal(r.outerwear, "facoltativo");
  const light = { ...coat, id: "l", warmth: 2, name: "Impermeabile" };
  const check = validateOutfit(["t", "b"], { wardrobe: [top, bottom, light], eligible: [top, bottom, light], rules });
  assert.deepEqual(check.problems.map((p) => p.message), ["Per l'occasione serve un capospalla."]);
});

test("occasione di oggi: «Regole per l'occasione» ma i testi possono dire «Oggi»", () => {
  const rules = layeringRules(summarizeForecast(hourlyFixture(), { at: "2026-11-30T20:00:00+01:00" }));
  assert.equal(rules.perOccasione, true);
  assert.equal(rules.occasione, null);
  assert.equal(layeringRules(summarizeForecast(hourlyFixture())).perOccasione, false, "senza at né testo: adesso");
});
