import { z } from "zod";

/** Weather via Open-Meteo (free, no API key): current values plus the hourly forecast for the occasion. */
export interface WeatherSummary {
  description: string;
  temperatureC: number;
  feelsLikeC: number;
  minC: number;
  maxC: number;
  precipitationProbability: number;
  windKmh: number;
  /** WMO code of the current weather. */
  weatherCode?: number;
  /** IANA timezone of the place (Open-Meteo, timezone=auto). */
  timezone?: string;
  /** Three-hour window of the occasion, from the hourly forecast. */
  event?: WeatherWindow;
  /** From the start of the window until the likely return home. */
  swing?: WeatherSwing;
  /** Why the hourly forecast was not used. */
  note?: string;
}

/** Hours are local to the place, "YYYY-MM-DDTHH:00"; `end` is exclusive. */
export interface WeatherWindow {
  start: string;
  end: string;
  /** E.g. "domani 20:00–23:00". */
  label: string;
  source: "selettore" | "testo" | "adesso";
  description: string;
  /** Highest WMO code in the window (the worst weather). */
  weatherCode: number;
  minC: number;
  maxC: number;
  minApparentC: number;
  maxApparentC: number;
  precipitationProbability: number;
  windKmh: number;
}

/** `from` and `to` are local hours, both included. */
export interface WeatherSwing {
  from: string;
  to: string;
  minApparentC: number;
  maxApparentC: number;
  rangeC: number;
  /** Highest over the whole outing. */
  precipitationProbability: number;
  weatherCode: number;
}

/**
 * The weather the outfit rules (layeringRules) dress for. Suggested use:
 * - warmth band of the garments from eventApparentMinC/eventApparentMaxC (the occasion itself);
 * - outerwear required if swingMinC < 10, or rain (weatherCode >= 61 or precipitationProbability >= 50);
 *   outerwear excluded only if swingMinC >= 25;
 * - a removable layer (cardigan, light jacket) if rangeC >= 8 and swingMinC < 15.
 * `source` is "attuale" when no hourly forecast covers the occasion: the values are then today's.
 */
export interface WeatherForRules {
  source: "selettore" | "testo" | "adesso" | "attuale";
  eventApparentMinC: number;
  eventApparentMaxC: number;
  swingMinC: number;
  swingMaxC: number;
  /** swingMaxC − swingMinC. */
  rangeC: number;
  precipitationProbability: number;
  weatherCode: number;
}

const WMO_CODES: Record<number, string> = {
  0: "sereno",
  1: "prevalentemente sereno",
  2: "parzialmente nuvoloso",
  3: "coperto",
  45: "nebbia",
  48: "nebbia con brina",
  51: "pioviggine leggera",
  53: "pioviggine",
  55: "pioviggine intensa",
  61: "pioggia leggera",
  63: "pioggia",
  65: "pioggia forte",
  71: "neve leggera",
  73: "neve",
  75: "neve forte",
  80: "rovesci leggeri",
  81: "rovesci",
  82: "rovesci violenti",
  95: "temporale",
  96: "temporale con grandine",
  99: "temporale forte con grandine",
};

const MONTHS = [
  "gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno",
  "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre",
];

const HOUR_MS = 3_600_000;
/** Length of the occasion window and how far ahead the return home is assumed. */
const WINDOW_HOURS = 3;
const SWING_HOURS = 12;
/** How far ahead `at` is accepted (the forecast itself covers 3 days: beyond, the current weather is used). */
const MAX_DAYS_AHEAD = 7;

/**
 * Open-Meteo answer with timeformat=unixtime (times in seconds, UTC). Typed loosely on purpose:
 * every field is checked before use, and a malformed field is ignored instead of dropping the weather.
 */
export interface OpenMeteoResponse {
  timezone?: unknown;
  utc_offset_seconds?: unknown;
  current?: {
    time?: unknown;
    temperature_2m?: unknown;
    apparent_temperature?: unknown;
    weather_code?: unknown;
    wind_speed_10m?: unknown;
  };
  daily?: {
    temperature_2m_max?: unknown;
    temperature_2m_min?: unknown;
    precipitation_probability_max?: unknown;
  };
  hourly?: {
    time?: unknown;
    temperature_2m?: unknown;
    apparent_temperature?: unknown;
    precipitation_probability?: unknown;
    weather_code?: unknown;
    wind_speed_10m?: unknown;
  };
}

export interface WeatherOptions {
  /**
   * Moment of the occasion (ISO 8601 with offset), chosen by the user: wins over the text.
   * Within one hour of now it means «adesso» (source "adesso", no «scelta dall'utente»).
   */
  at?: string;
  /** User message, scanned for «stasera», «domani mattina»… */
  text?: string;
  /** Previous user message, used when `text` gives no hint at all. */
  previousText?: string;
}

const ISO_WITH_ZONE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,9})?)?(Z|[+-]\d{2}:\d{2})$/;

/** Date-time of the occasion: ISO 8601 with a timezone, from one hour ago up to 7 days ahead. */
export const EventTimeSchema = z
  .string({ error: "Ora dell'occasione non valida: serve data e ora ISO 8601 con fuso orario" })
  .superRefine((value, ctx) => {
  const ms = Date.parse(value);
  if (!ISO_WITH_ZONE.test(value) || Number.isNaN(ms)) {
    ctx.addIssue({ code: "custom", message: "Ora dell'occasione non valida: serve data e ora ISO 8601 con fuso orario" });
  } else if (ms < Date.now() - HOUR_MS) {
    ctx.addIssue({ code: "custom", message: "L'ora dell'occasione è già passata" });
  } else if (ms > Date.now() + MAX_DAYS_AHEAD * 24 * HOUR_MS) {
    ctx.addIssue({ code: "custom", message: `L'ora dell'occasione è troppo lontana: al massimo ${MAX_DAYS_AHEAD} giorni da adesso` });
  }
});

export async function fetchForecast(lat: number, lon: number): Promise<OpenMeteoResponse | null> {
  const url = new URL("https://api.open-meteo.com/v1/forecast");
  url.search = new URLSearchParams({
    latitude: lat.toFixed(3),
    longitude: lon.toFixed(3),
    current: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m",
    daily: "temperature_2m_max,temperature_2m_min,precipitation_probability_max",
    hourly: "temperature_2m,apparent_temperature,precipitation_probability,weather_code,wind_speed_10m",
    timezone: "auto",
    // Instants, not local clock strings: hours repeated or skipped by daylight saving stay distinct.
    timeformat: "unixtime",
    forecast_days: "3",
  }).toString();
  const res = await fetch(url, { signal: AbortSignal.timeout(5_000) });
  if (!res.ok) return null;
  return (await res.json()) as OpenMeteoResponse;
}

export async function getWeather(lat: number, lon: number, opts: WeatherOptions = {}): Promise<WeatherSummary | null> {
  try {
    const data = await fetchForecast(lat, lon);
    return data ? summarizeForecast(data, opts) : null;
  } catch {
    // Weather is a nice-to-have: never fail the outfit request because of it.
    return null;
  }
}

const num = (v: unknown): number | null => (typeof v === "number" && Number.isFinite(v) ? v : null);
const firstNum = (v: unknown): number | null => (Array.isArray(v) ? num(v[0]) : null);

/** Naive local calendar arithmetic on "YYYY-MM-DDTHH[:MM]" strings (UTC used as a plain calendar). */
function parseLocal(key: string): number {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2})(?::(\d{2}))?/.exec(key);
  if (!m) return NaN;
  return Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5] ?? 0));
}

function formatLocalHour(ms: number): string {
  return `${new Date(ms).toISOString().slice(0, 13)}:00`;
}

const hourOf = (key: string) => `${key.slice(11, 13)}:00`;

interface Zone {
  timeZone?: string;
  offsetSec: number;
}

const formatters = new Map<string, Intl.DateTimeFormat>();

/** Local "YYYY-MM-DDTHH:MM" of an instant: Intl with the place's timezone, else the fixed UTC offset. */
function localKey(ms: number, zone: Zone): string {
  if (zone.timeZone) {
    try {
      let f = formatters.get(zone.timeZone);
      if (!f) {
        f = new Intl.DateTimeFormat("en-CA", {
          timeZone: zone.timeZone,
          year: "numeric",
          month: "2-digit",
          day: "2-digit",
          hour: "2-digit",
          minute: "2-digit",
          hourCycle: "h23",
        });
        formatters.set(zone.timeZone, f);
      }
      const parts = f.formatToParts(new Date(ms));
      const get = (type: string) => (parts.find((p) => p.type === type)?.value ?? "").padStart(2, "0");
      return `${get("year")}-${get("month")}-${get("day")}T${get("hour")}:${get("minute")}`;
    } catch {
      // Timezone unknown to this runtime: use the offset Open-Meteo gave.
    }
  }
  return new Date(ms + zone.offsetSec * 1000).toISOString().slice(0, 16);
}

const localHour = (ms: number, zone: Zone) => `${localKey(ms, zone).slice(0, 13)}:00`;

/** "oggi", "domani", "dopodomani" or "5 dicembre", counted from the local now. */
function dayLabel(key: string, nowLocal: string): string {
  const days = Math.round((parseLocal(`${key.slice(0, 10)}T00`) - parseLocal(`${nowLocal.slice(0, 10)}T00`)) / 86_400_000);
  if (days === 0) return "oggi";
  if (days === 1) return "domani";
  if (days === 2) return "dopodomani";
  return `${Number(key.slice(8, 10))} ${MONTHS[Number(key.slice(5, 7)) - 1] ?? ""}`;
}

/**
 * Local hour ("YYYY-MM-DDTHH:00") of an instant in a timezone. If the timezone is unknown to Intl,
 * falls back to the fixed offset from Open-Meteo. Null for an invalid date.
 */
export function toLocalHourKey(iso: string, timeZone: string, fallbackOffsetSec = 0): string | null {
  const ms = Date.parse(iso);
  if (Number.isNaN(ms)) return null;
  return localHour(ms, { timeZone, offsetSec: fallbackOffsetSec });
}

/** Words that may follow «alle N» when N is a time: otherwise «stasera alle 3 amiche» would mean 03:00. */
const AFTER_CLOCK = new Set([
  "di", "del", "della", "dell", "e", "in", "circa", "precise", "precisa", "con", "per", "a", "al", "alla",
  "o", "ma", "poi", "che", "ho", "devo", "c", "ci", "mi", "ti", "si", "da", "dal", "dalla", "fuori", "cosa", "come",
]);

/**
 * Hour said with «alle N[:MM]» (also «dalle N», «verso le N», «ore N»). From 13 to 23 it is always a
 * time; up to 12 it counts only when followed by minutes, the end of the sentence, punctuation or a
 * linking word («alle 8 con…», «alle 8 di sera»): a noun after it («alle 3 amiche») makes it a quantity,
 * and then it is ignored (limit: «domani alle 9 colloquio» is ignored too).
 */
function readClock(t: string): { hour: number; evening: boolean; night: boolean } | null {
  const m = /\b(?:alle|dalle|verso le|ore) (?:ore )?(\d{1,2})(?:[:.](\d{2}))?(?!\d)/.exec(t);
  if (!m) return null;
  const hour = Number(m[1]);
  if (hour > 23) return null;
  const rest = t.slice(m.index + m[0].length);
  const next = /^\s*([a-z]+)/.exec(rest)?.[1];
  const plausible =
    hour >= 13 || m[2] !== undefined || !next || /^\s*[^\sa-z]/.test(rest) || AFTER_CLOCK.has(next);
  if (!plausible) return null;
  return {
    hour,
    evening: /^\s*(?:di|della) sera\b|^\s*del pomeriggio\b/.test(rest),
    night: /^\s*(?:di|della) notte\b/.test(rest),
  };
}

/** «ora» that is not «now»: «un'ora», «all'ora di pranzo», «per ora», «quest'ora», «ora di», «che ora»… */
const ORA_NOT_NOW = /\b(?:un|all|quest|l|dell)['’]ora\b|\b(?:per|che) ora\b|\bora di\b/g;

/**
 * Like inferEventTime, but tells apart «now» from «no hint». Another day (domani, domattina,
 * dopodomani) always wins; «adesso», «ora», «subito» win over the hints for today.
 */
function readEventTime(text: string, nowLocal: string): string | "adesso" | null {
  const t = text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
  const has = (re: RegExp) => re.test(t);
  const now = parseLocal(nowLocal);
  if (Number.isNaN(now)) return null;
  const d = new Date(now);
  const nowHour = d.getUTCHours();

  const partOfDay = (): number | null =>
    has(/\b(mattina|mattino|mattinata)\b/)
      ? 8
      : has(/\bpranzo\b/)
        ? 13
        : has(/\bpomeriggio\b/)
          ? 15
          : has(/\b(sera|serata|cena)\b/)
            ? 20
            : has(/\bnotte\b/)
              ? 22
              : null;
  // «domani a quest'ora»: same hour as now.
  const otherDayHour = () => partOfDay() ?? (has(/\bquest['’]ora\b/) ? nowHour : 9);

  let days = 0;
  let hour: number | null;
  let dayWord = true;
  if (has(/\bdopo ?domani\b/)) {
    days = 2;
    hour = otherDayHour();
  } else if (has(/\bdomattina\b/)) {
    days = 1;
    hour = 8;
  } else if (has(/\bdomani\b/)) {
    days = 1;
    hour = otherDayHour();
  } else if (/\b(adesso|ora|subito)\b/.test(t.replace(ORA_NOT_NOW, " "))) {
    return "adesso";
  } else if (has(/\b(stamattina|stamani)\b/)) {
    hour = 8;
  } else if (has(/\b(stasera|questa sera)\b/)) {
    hour = 20;
  } else if (has(/\bstanotte\b/)) {
    hour = 22;
  } else if (has(/\boggi\b/)) {
    hour = partOfDay(); // «oggi» alone: no hint, unless «oggi pomeriggio», «oggi alle 21»…
  } else {
    hour = null;
    dayWord = false;
  }

  const clock = readClock(t);
  if (hour === null && !clock) return null;

  if (clock) {
    const night = clock.night || hour === 22;
    const evening = clock.evening || hour === 15 || hour === 20;
    let h = clock.hour;
    if (night && h < 6) {
      // «stanotte alle 2»: after midnight, unless it is already past midnight.
      if (nowHour >= 6) days += 1;
    } else if ((night || evening) && h <= 11) {
      h += 12; // «stasera alle 7» = 19:00
    }
    if (!dayWord && h < nowHour) days = 1; // «alle 9» said at 14:00 = tomorrow
    hour = h;
  }
  hour ??= nowHour;
  // Today's hour already gone: dress for now.
  if (days === 0 && hour < nowHour) hour = nowHour;
  return formatLocalHour(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + days, hour));
}

/**
 * Local hour of the occasion deduced from the message («stasera», «domani mattina», «domani alle 18»…),
 * relative to `nowLocal` (the place's current time, "YYYY-MM-DDTHH:MM"). Null when nothing is said
 * or when the message speaks of now («adesso», «ora», «subito») and of no other day.
 */
export function inferEventTime(text: string, nowLocal: string): string | null {
  const r = readEventTime(text, nowLocal);
  return r === "adesso" ? null : r;
}

const minOf = (values: number[], fallback: number) => (values.length ? Math.min(...values) : fallback);
const maxOf = (values: number[], fallback: number) => (values.length ? Math.max(...values) : fallback);

/** Pure: Open-Meteo response → summary; null if even the current weather is missing. */
export function summarizeForecast(data: OpenMeteoResponse, opts: WeatherOptions = {}): WeatherSummary | null {
  const current = data.current ?? {};
  const temperature = num(current.temperature_2m);
  const apparent = num(current.apparent_temperature);
  if (temperature === null || apparent === null) return null;
  const currentCode = num(current.weather_code);
  const currentWind = num(current.wind_speed_10m) ?? 0;

  const summary: WeatherSummary = {
    description: (currentCode !== null && WMO_CODES[currentCode]) || "variabile",
    temperatureC: Math.round(temperature),
    feelsLikeC: Math.round(apparent),
    minC: Math.round(firstNum(data.daily?.temperature_2m_min) ?? temperature),
    maxC: Math.round(firstNum(data.daily?.temperature_2m_max) ?? temperature),
    precipitationProbability: firstNum(data.daily?.precipitation_probability_max) ?? 0,
    windKmh: Math.round(currentWind),
  };
  if (currentCode !== null) summary.weatherCode = currentCode;
  const timeZone = typeof data.timezone === "string" && data.timezone ? data.timezone : undefined;
  if (timeZone) summary.timezone = timeZone;
  const zone: Zone = { timeZone, offsetSec: num(data.utc_offset_seconds) ?? 0 };

  const nowSec = num(current.time);
  const times = data.hourly?.time;
  if (!Array.isArray(times) || times.length === 0 || nowSec === null) return summary;
  const nowMs = nowSec * 1000;
  const nowLocal = localKey(nowMs, zone);

  // Target: `at` > hint in the message > hint in the previous message > now.
  let source: WeatherWindow["source"];
  let targetMs = NaN;
  let targetKey: string | null = null;
  if (opts.at) {
    // An `at` within an hour of now (the PWA's «Adesso») is the next hours, not a chosen occasion.
    targetMs = Date.parse(opts.at);
    source = Math.abs(targetMs - nowMs) < HOUR_MS ? "adesso" : "selettore";
  } else {
    const hint = readEventTime(opts.text ?? "", nowLocal) ?? readEventTime(opts.previousText ?? "", nowLocal);
    if (hint && hint !== "adesso") {
      source = "testo";
      targetKey = hint;
    } else {
      source = "adesso";
      targetMs = nowMs;
    }
  }
  const requested = targetKey ?? (Number.isNaN(targetMs) ? null : localHour(targetMs, zone));
  const unavailable = () => {
    const when = requested ? `${dayLabel(requested, nowLocal)} ${hourOf(requested)}` : "l'ora indicata";
    summary.note = `Previsione oraria non disponibile per ${when}: uso il meteo attuale.`;
    return summary;
  };

  const epochs = times.map((t) => (num(t) ?? NaN) * 1000);
  const n = epochs.length;
  if (epochs.some(Number.isNaN)) return unavailable();
  // A field of the wrong type is ignored; a series shorter than the hours means a broken answer.
  const series = (v: unknown): (number | null)[] | null => (Array.isArray(v) ? v.map(num) : null);
  const temps = series(data.hourly?.temperature_2m);
  const apparents = series(data.hourly?.apparent_temperature);
  const precips = series(data.hourly?.precipitation_probability);
  const codes = series(data.hourly?.weather_code);
  const winds = series(data.hourly?.wind_speed_10m);
  if ([temps, apparents, precips, codes, winds].some((s) => s !== null && s.length < n)) return unavailable();

  // Hours are compared as instants; a hint from the text as the hours' own local clock (computed with Intl).
  let first = -1;
  if (targetKey !== null) {
    first = epochs.findIndex((ms) => localHour(ms, zone) >= targetKey);
  } else {
    first = epochs.findLastIndex((ms) => ms <= targetMs && targetMs < ms + HOUR_MS);
  }
  if (first < 0) return unavailable();

  const last = Math.min(first + WINDOW_HOURS, n) - 1;
  const pick = (s: (number | null)[] | null, to: number) =>
    (s ?? []).slice(first, to + 1).filter((v): v is number => v !== null);
  const windowTemps = pick(temps, last);
  const windowApparent = pick(apparents, last);
  if (!windowTemps.length || !windowApparent.length) return unavailable();

  const code = maxOf(pick(codes, last), currentCode ?? 0);
  const startKey = localHour(epochs[first]!, zone);
  const endKey = localHour(epochs[last]! + HOUR_MS, zone);
  summary.event = {
    start: startKey,
    end: endKey,
    label: `${dayLabel(startKey, nowLocal)} ${hourOf(startKey)}–${hourOf(endKey)}`,
    source,
    description: WMO_CODES[code] ?? "variabile",
    weatherCode: code,
    minC: Math.round(Math.min(...windowTemps)),
    maxC: Math.round(Math.max(...windowTemps)),
    minApparentC: Math.round(Math.min(...windowApparent)),
    maxApparentC: Math.round(Math.max(...windowApparent)),
    precipitationProbability: maxOf(pick(precips, last), 0),
    windKmh: Math.round(maxOf(pick(winds, last), currentWind)),
  };

  // From going out to coming back: up to 12 hours, not past 02:00 of the next day, at least the window.
  const latest = formatLocalHour(parseLocal(`${startKey.slice(0, 10)}T02`) + 24 * HOUR_MS);
  let swingLast = last;
  while (
    swingLast + 1 < n &&
    epochs[swingLast + 1]! <= epochs[first]! + SWING_HOURS * HOUR_MS &&
    localHour(epochs[swingLast + 1]!, zone) <= latest
  ) {
    swingLast++;
  }
  const swingApparent = pick(apparents, swingLast);
  const minApparentC = Math.round(Math.min(...swingApparent));
  const maxApparentC = Math.round(Math.max(...swingApparent));
  summary.swing = {
    from: startKey,
    to: localHour(epochs[swingLast]!, zone),
    minApparentC,
    maxApparentC,
    rangeC: maxApparentC - minApparentC,
    precipitationProbability: maxOf(pick(precips, swingLast), 0),
    weatherCode: maxOf(pick(codes, swingLast), code),
  };
  return summary;
}

/** "9°C", "2–4°C", "da -4 a -2°C". */
function range(a: number, b: number): string {
  if (a === b) return `${a}°C`;
  return a < 0 || b < 0 ? `da ${a} a ${b}°C` : `${a}–${b}°C`;
}

function describeWindow(w: WeatherWindow): string {
  return (
    `${w.description}, percepiti ${range(w.minApparentC, w.maxApparentC)} (temperatura ${range(w.minC, w.maxC)}), ` +
    `probabilità pioggia ${w.precipitationProbability}%, vento fino a ${w.windKmh} km/h`
  );
}

/** Weather lines for the stylist's context. */
export function describeWeather(weather: WeatherSummary | null): string[] {
  if (!weather) return ["Meteo: non disponibile (considera la stagione in base alla data)"];
  const event = weather.event;
  const occasion = event && event.source !== "adesso";
  const lines = [
    `${occasion ? "Meteo adesso" : "Meteo"}: ${weather.description}, ${weather.temperatureC}°C (percepiti ${weather.feelsLikeC}°C), ` +
      `min ${weather.minC}°C / max ${weather.maxC}°C, probabilità pioggia ${weather.precipitationProbability}%, ` +
      `vento ${weather.windKmh} km/h`,
  ];
  if (event && occasion) {
    const how = event.source === "selettore" ? "scelta dall'utente" : "dedotta dal messaggio";
    lines.push(`Occasione: ${event.label} (ora del luogo, ${how})`);
    lines.push(`Meteo previsto per l'occasione: ${describeWindow(event)}`);
    lines.push("Scegli i capi per il meteo dell'occasione, non per quello di adesso.");
  } else if (event) {
    lines.push(`Prossime 3 ore (${hourOf(event.start)}–${hourOf(event.end)}): ${describeWindow(event)}`);
  }
  const swing = weather.swing;
  if (swing && swing.from !== swing.to) {
    lines.push(
      `Escursione tra uscita e rientro (${hourOf(swing.from)}–${hourOf(swing.to)}): ` +
        `percepiti da ${swing.minApparentC}°C a ${swing.maxApparentC}°C ` +
        `(${swing.rangeC} ${swing.rangeC === 1 ? "grado" : "gradi"})`,
    );
  }
  if (weather.note) lines.push(weather.note);
  return lines;
}

/** The weather the layering rules should dress for: the occasion if known, otherwise today's. */
export function weatherForRules(weather: WeatherSummary | null): WeatherForRules | null {
  if (!weather) return null;
  const event = weather.event;
  if (event) {
    const swing = weather.swing;
    const swingMinC = swing?.minApparentC ?? event.minApparentC;
    const swingMaxC = swing?.maxApparentC ?? event.maxApparentC;
    return {
      source: event.source,
      eventApparentMinC: event.minApparentC,
      eventApparentMaxC: event.maxApparentC,
      swingMinC,
      swingMaxC,
      rangeC: swingMaxC - swingMinC,
      precipitationProbability: swing?.precipitationProbability ?? event.precipitationProbability,
      weatherCode: swing?.weatherCode ?? event.weatherCode,
    };
  }
  const swingMinC = Math.min(weather.feelsLikeC, weather.minC);
  const swingMaxC = Math.max(weather.feelsLikeC, weather.maxC);
  return {
    source: "attuale",
    eventApparentMinC: weather.feelsLikeC,
    eventApparentMaxC: weather.feelsLikeC,
    swingMinC,
    swingMaxC,
    rangeC: swingMaxC - swingMinC,
    precipitationProbability: weather.precipitationProbability,
    weatherCode: weather.weatherCode ?? 0,
  };
}
