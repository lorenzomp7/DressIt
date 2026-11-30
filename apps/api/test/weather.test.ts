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
  assert.equal(url.searchParams.get("forecast_days"), "3");
});

test("codice meteo sconosciuto = 'variabile', probabilità mancante = 0", async () => {
  mockFetch(openMeteo(42, null));
  const w = await getWeather(0, 0);
  assert.equal(w?.description, "variabile");
  assert.equal(w?.precipitationProbability, 0);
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
  temp: number;
  apparent: number;
  precip: number | null;
  code: number;
  wind: number;
}

/** Open-Meteo con 72 ore (30 novembre – 2 dicembre 2026, Europe/Rome), "adesso" = 30/11 14:10. */
function hourlyFixture(override: (time: string) => Partial<HourValues> = () => ({})) {
  const time: string[] = [];
  const rows: HourValues[] = [];
  for (let h = 0; h < 72; h++) {
    const t = `${new Date(Date.UTC(2026, 10, 30, h)).toISOString().slice(0, 13)}:00`;
    time.push(t);
    rows.push({ temp: 10, apparent: 9, precip: 10, code: 1, wind: 5, ...override(t) });
  }
  return {
    timezone: "Europe/Rome",
    utc_offset_seconds: 3600,
    current: { time: "2026-11-30T14:10", temperature_2m: 12.2, apparent_temperature: 11.4, weather_code: 2, wind_speed_10m: 7.6 },
    daily: { temperature_2m_max: [14, 13, 12], temperature_2m_min: [6, 5, 4], precipitation_probability_max: [20, 90, 10] },
    hourly: {
      time,
      temperature_2m: rows.map((r) => r.temp),
      apparent_temperature: rows.map((r) => r.apparent),
      precipitation_probability: rows.map((r) => r.precip),
      weather_code: rows.map((r) => r.code),
      wind_speed_10m: rows.map((r) => r.wind),
    },
  };
}

/** Domani sera piove (20-22), oggi alle 20 no. */
const rainyTomorrowEvening = () =>
  hourlyFixture((t) => {
    if (t === "2026-12-01T20:00") return { temp: 6.4, apparent: 3.6, precip: 60, code: 63, wind: 18.4 };
    if (t === "2026-12-01T21:00") return { temp: 5.6, apparent: 2.4, precip: 80, code: 61, wind: 12 };
    if (t === "2026-12-01T22:00") return { temp: 5.2, apparent: 2.2, precip: 70, code: 3, wind: 9 };
    if (t.startsWith("2026-11-30T2")) return { temp: 15, apparent: 15, precip: 0, code: 0, wind: 2 };
    return {};
  });

test("at = domani 20:00 usa le ore 20-22 di domani, non quelle di oggi", () => {
  const w = summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T20:00:00+01:00" });
  assert.equal(w.temperatureC, 12, "il meteo attuale resta quello di adesso");
  assert.deepEqual(w.event, {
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

test("lo stesso istante in UTC (Z) dà la stessa finestra", () => {
  const plus1 = summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T20:00:00+01:00" });
  const utc = summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T19:00:00Z" });
  assert.deepEqual(utc.event, plus1.event);
});

test("mattina 5 °C e pomeriggio 20 °C: escursione di 15 gradi per le regole", () => {
  const data = hourlyFixture((t) => {
    if (t.startsWith("2026-12-01T")) {
      const h = Number(t.slice(11, 13));
      if (h >= 8 && h <= 11) return { apparent: 5, temp: 6 };
      if (h >= 14 && h <= 17) return { apparent: 20, temp: 21 };
    }
    return {};
  });
  const w = summarizeForecast(data, { at: "2026-12-01T08:00:00+01:00" });
  assert.equal(w.event?.minApparentC, 5);
  assert.equal(w.event?.maxApparentC, 5);
  assert.deepEqual(w.swing, {
    from: "2026-12-01T08:00",
    to: "2026-12-01T20:00",
    minApparentC: 5,
    maxApparentC: 20,
    rangeC: 15,
  });
  const rules = weatherForRules(w);
  assert.equal(rules.scope, "evento");
  assert.equal(rules.rangeC, 15);
  assert.equal(rules.apparentMinC, 5);
  assert.equal(rules.apparentMaxC, 20);
});

test("l'escursione si ferma alle 23 dello stesso giorno ma copre sempre la finestra", () => {
  const evening = summarizeForecast(hourlyFixture(), { at: "2026-12-01T18:00:00+01:00" });
  assert.equal(evening.swing?.to, "2026-12-01T23:00");
  const late = summarizeForecast(hourlyFixture(), { at: "2026-12-01T23:00:00+01:00" });
  assert.equal(late.event?.label, "domani 23:00–02:00");
  assert.equal(late.swing?.to, "2026-12-02T01:00");
});

test("vicino alla fine dei dati usa le ore disponibili", () => {
  const w = summarizeForecast(hourlyFixture(), { at: "2026-12-02T23:00:00+01:00" });
  assert.equal(w.event?.start, "2026-12-02T23:00");
  assert.equal(w.event?.end, "2026-12-03T00:00");
  assert.equal(w.event?.label, "dopodomani 23:00–00:00");
});

test("oltre i 3 giorni: niente finestra, nota e meteo attuale per le regole", () => {
  const w = summarizeForecast(hourlyFixture(), { at: "2026-12-05T20:00:00+01:00" });
  assert.equal(w.event, undefined);
  assert.equal(w.swing, undefined);
  assert.equal(w.note, "Previsione oraria non disponibile per 5 dicembre 20:00: uso il meteo attuale.");
  assert.match(w.note ?? "", /meteo attuale/);
  const rules = weatherForRules(w);
  assert.deepEqual(rules, {
    scope: "attuale",
    apparentMinC: 11,
    apparentMaxC: 11,
    precipitationProbability: 20,
    weatherCode: 2,
    rangeC: 8,
  });
});

test("probabilità di pioggia oraria mancante (null) = 0", () => {
  const w = summarizeForecast(hourlyFixture(() => ({ precip: null })), { at: "2026-12-01T20:00:00+01:00" });
  assert.equal(w.event?.precipitationProbability, 0);
});

test("senza at né parole chiave la finestra parte dall'ora corrente", () => {
  const w = summarizeForecast(hourlyFixture(), { text: "cosa mi metto per l'ufficio?" });
  assert.equal(w.event?.source, "adesso");
  assert.equal(w.event?.label, "oggi 14:00–17:00");
  assert.equal(w.note, undefined);
});

test("inferEventTime: parole del messaggio → ora locale dell'occasione", () => {
  const now = "2026-11-30T14:10";
  const cases: [string, string | null][] = [
    ["Ho una cena elegante stasera", "2026-11-30T20:00"],
    ["questa sera teatro", "2026-11-30T20:00"],
    ["stasera alle 21:30", "2026-11-30T21:00"],
    ["stamattina riunione", "2026-11-30T14:00"],
    ["oggi pomeriggio", "2026-11-30T15:00"],
    ["stanotte festa", "2026-11-30T22:00"],
    ["domani", "2026-12-01T09:00"],
    ["Domani Mattina colloquio", "2026-12-01T08:00"],
    ["domattina", "2026-12-01T08:00"],
    ["domani pomeriggio", "2026-12-01T15:00"],
    ["domani sera", "2026-12-01T20:00"],
    ["domani alle 18", "2026-12-01T18:00"],
    ["dopodomani", "2026-12-02T09:00"],
    ["dopodomani sera", "2026-12-02T20:00"],
    ["ufficio", null],
    ["una serata in discoteca", null],
  ];
  for (const [text, expected] of cases) assert.equal(inferEventTime(text, now), expected, text);
  assert.equal(inferEventTime("domani", "2026-12-31T14:10"), "2027-01-01T09:00", "cambio d'anno");
  assert.equal(inferEventTime("dopodomani", "2026-11-30T14:10"), "2026-12-02T09:00", "cambio di mese");
});

test("getWeather deduce l'ora da «stasera» se manca at", async () => {
  mockFetch(rainyTomorrowEvening());
  const w = await getWeather(45.46, 9.19, { text: "cena elegante stasera" });
  assert.equal(w?.event?.source, "testo");
  assert.equal(w?.event?.label, "oggi 20:00–23:00");
  assert.equal(w?.event?.description, "sereno");
});

test("at vince sul testo", () => {
  const w = summarizeForecast(rainyTomorrowEvening(), { at: "2026-11-30T20:00:00+01:00", text: "domani mattina" });
  assert.equal(w.event?.source, "selettore");
  assert.equal(w.event?.start, "2026-11-30T20:00");
});

test("toLocalHourKey: ora legale e fuso non valido", () => {
  assert.equal(toLocalHourKey("2027-03-28T01:30:00Z", "Europe/Rome"), "2027-03-28T03:00");
  assert.equal(toLocalHourKey("2026-12-01T19:00:00Z", "Europe/Rome"), "2026-12-01T20:00");
  assert.equal(toLocalHourKey("2026-12-01T19:00:00Z", "Marte/Olympus", 3600), "2026-12-01T20:00");
  assert.equal(toLocalHourKey("non è una data", "Europe/Rome"), null);
});

test("describeWeather: non disponibile, occasione, prossime ore, nota", () => {
  assert.deepEqual(describeWeather(null), ["Meteo: non disponibile (considera la stagione in base alla data)"]);

  const current = "Meteo: parzialmente nuvoloso, 12°C (percepiti 11°C), min 6°C / max 14°C, probabilità pioggia 20%, vento 8 km/h";
  const event = describeWeather(summarizeForecast(rainyTomorrowEvening(), { at: "2026-12-01T20:00:00+01:00" }));
  assert.deepEqual(event, [
    current,
    "Occasione: domani 20:00–23:00 (ora del luogo, scelta dall'utente)",
    "Meteo previsto per l'occasione: pioggia, percepiti 2–4°C (temperatura 5–6°C), probabilità pioggia 80%, vento fino a 18 km/h",
    "Scegli i capi per il meteo dell'occasione, non per quello di adesso.",
    "Escursione tra uscita e rientro (20:00–23:00): percepiti da 2°C a 9°C (7 gradi)",
  ]);
  const fromText = describeWeather(summarizeForecast(rainyTomorrowEvening(), { text: "domani sera" }));
  assert.equal(fromText[1], "Occasione: domani 20:00–23:00 (ora del luogo, dedotta dal messaggio)");

  const now = describeWeather(summarizeForecast(hourlyFixture()));
  assert.equal(now[0], current);
  assert.equal(now[1], "Prossime 3 ore (14:00–17:00): prevalentemente sereno, percepiti 9°C (temperatura 10°C), probabilità pioggia 10%, vento fino a 5 km/h");
  assert.match(now[2] ?? "", /^Escursione tra uscita e rientro \(14:00–23:00\)/);

  const far = describeWeather(summarizeForecast(hourlyFixture(), { at: "2026-12-05T20:00:00+01:00" }));
  assert.deepEqual(far, [current, "Previsione oraria non disponibile per 5 dicembre 20:00: uso il meteo attuale."]);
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
  assert.equal(weatherForRules(legacy).weatherCode, 0);
  assert.equal(weatherForRules(legacy).rangeC, 10);
});
