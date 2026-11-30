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
  /** Feels-like range from the start of the window until the likely return home. */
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
}

/** What the outfit rules (layering) need to know about the weather. */
export interface WeatherForRules {
  scope: "evento" | "attuale";
  apparentMinC: number;
  apparentMaxC: number;
  precipitationProbability: number;
  weatherCode: number;
  rangeC: number;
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

/** Length of the occasion window and how far ahead the return home is assumed. */
const WINDOW_HOURS = 3;
const SWING_HOURS = 12;

interface OpenMeteoResponse {
  timezone?: string;
  utc_offset_seconds?: number;
  current: {
    time?: string;
    temperature_2m: number;
    apparent_temperature: number;
    weather_code: number;
    wind_speed_10m: number;
  };
  daily: {
    temperature_2m_max: number[];
    temperature_2m_min: number[];
    precipitation_probability_max: (number | null)[];
  };
  hourly?: {
    time: string[];
    temperature_2m: (number | null)[];
    apparent_temperature: (number | null)[];
    precipitation_probability: (number | null)[];
    weather_code: (number | null)[];
    wind_speed_10m: (number | null)[];
  };
}

export interface WeatherOptions {
  /** Moment of the occasion (ISO 8601 with offset), chosen by the user: wins over `text`. */
  at?: string;
  /** User message, scanned for «stasera», «domani mattina»… */
  text?: string;
}

/** The ISO-8601 date-time of the occasion: with a timezone, not in the past (one hour of tolerance). */
export const EventTimeSchema = z.iso
  .datetime({ offset: true })
  .refine((v) => Date.parse(v) >= Date.now() - 3_600_000, "L'ora dell'occasione è già passata");

export async function fetchForecast(lat: number, lon: number): Promise<OpenMeteoResponse | null> {
  const url = new URL("https://api.open-meteo.com/v1/forecast");
  url.search = new URLSearchParams({
    latitude: lat.toFixed(3),
    longitude: lon.toFixed(3),
    current: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m",
    daily: "temperature_2m_max,temperature_2m_min,precipitation_probability_max",
    hourly: "temperature_2m,apparent_temperature,precipitation_probability,weather_code,wind_speed_10m",
    timezone: "auto",
    timeformat: "iso8601",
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

/** Naive local hour arithmetic on "YYYY-MM-DDTHH:MM" strings (UTC used as a plain calendar). */
function parseLocal(key: string): number {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2})(?::(\d{2}))?/.exec(key);
  if (!m) return NaN;
  return Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5] ?? 0));
}

function formatLocalHour(ms: number): string {
  return `${new Date(ms).toISOString().slice(0, 13)}:00`;
}

function addHours(key: string, hours: number): string {
  return formatLocalHour(parseLocal(key) + hours * 3_600_000);
}

const hourOf = (key: string) => `${key.slice(11, 13)}:00`;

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
  try {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      hourCycle: "h23",
    }).formatToParts(new Date(ms));
    const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
    return `${get("year")}-${get("month")}-${get("day")}T${get("hour")}:00`;
  } catch {
    return formatLocalHour(ms + fallbackOffsetSec * 1000);
  }
}

/**
 * Local hour of the occasion deduced from the message («stasera», «domani mattina», «domani alle 18»…),
 * relative to `nowLocal` (the place's current time, "YYYY-MM-DDTHH:MM"). Null when nothing is said.
 */
export function inferEventTime(text: string, nowLocal: string): string | null {
  const t = text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
  const has = (re: RegExp) => re.test(t);
  const partOfDay = (fallback: number) =>
    has(/\bmattina\b/) ? 8 : has(/\bpomeriggio\b/) ? 15 : has(/\bsera\b/) ? 20 : fallback;

  let days: number;
  let hour: number;
  if (has(/\bdopodomani\b/)) {
    days = 2;
    hour = partOfDay(9);
  } else if (has(/\bdomattina\b/)) {
    days = 1;
    hour = 8;
  } else if (has(/\bdomani\b/)) {
    days = 1;
    hour = has(/\bdomani mattina\b/) ? 8 : has(/\bdomani pomeriggio\b/) ? 15 : has(/\bdomani sera\b/) ? 20 : 9;
  } else if (has(/\b(stamattina|stamani)\b/)) {
    days = 0;
    hour = 8;
  } else if (has(/\boggi pomeriggio\b/)) {
    days = 0;
    hour = 15;
  } else if (has(/\b(stasera|questa sera)\b/)) {
    days = 0;
    hour = 20;
  } else if (has(/\bstanotte\b/)) {
    days = 0;
    hour = 22;
  } else {
    return null;
  }

  const at = /\balle (?:ore )?(\d{1,2})(?:[:.]\d{2})?\b/.exec(t);
  if (at && Number(at[1]) <= 23) hour = Number(at[1]);

  const now = parseLocal(nowLocal);
  if (Number.isNaN(now)) return null;
  const d = new Date(now);
  // Today's hour already gone: dress for now.
  if (days === 0 && hour < d.getUTCHours()) hour = d.getUTCHours();
  return formatLocalHour(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + days, hour));
}

const nums = (values: (number | null | undefined)[]) => values.filter((v): v is number => typeof v === "number");
const minOf = (values: number[], fallback: number) => (values.length ? Math.min(...values) : fallback);
const maxOf = (values: number[], fallback: number) => (values.length ? Math.max(...values) : fallback);

/** Pure: Open-Meteo response → summary. Target hour precedence: `at` > hint in `text` > now. */
export function summarizeForecast(data: OpenMeteoResponse, opts: WeatherOptions = {}): WeatherSummary {
  const summary: WeatherSummary = {
    description: WMO_CODES[data.current.weather_code] ?? "variabile",
    temperatureC: Math.round(data.current.temperature_2m),
    feelsLikeC: Math.round(data.current.apparent_temperature),
    minC: Math.round(data.daily.temperature_2m_min[0] ?? data.current.temperature_2m),
    maxC: Math.round(data.daily.temperature_2m_max[0] ?? data.current.temperature_2m),
    precipitationProbability: data.daily.precipitation_probability_max[0] ?? 0,
    windKmh: Math.round(data.current.wind_speed_10m),
    weatherCode: data.current.weather_code,
  };
  if (data.timezone) summary.timezone = data.timezone;

  const hourly = data.hourly;
  const nowLocal = data.current.time;
  if (!hourly?.time?.length || !nowLocal) return summary;

  let start: string | null;
  let source: WeatherWindow["source"];
  const fromText = opts.text ? inferEventTime(opts.text, nowLocal) : null;
  if (opts.at) {
    start = toLocalHourKey(opts.at, data.timezone ?? "UTC", data.utc_offset_seconds ?? 0);
    source = "selettore";
  } else if (fromText) {
    start = fromText;
    source = "testo";
  } else {
    start = `${nowLocal.slice(0, 13)}:00`;
    source = "adesso";
  }

  const first = start ? hourly.time.indexOf(start) : -1;
  if (!start || first < 0) {
    if (source !== "adesso") {
      const when = start ? `${dayLabel(start, nowLocal)} ${hourOf(start)}` : "l'ora indicata";
      summary.note = `Previsione oraria non disponibile per ${when}: uso il meteo attuale.`;
    }
    return summary;
  }

  const last = Math.min(first + WINDOW_HOURS, hourly.time.length) - 1;
  const slice = <T>(values: T[] | undefined, from: number, to: number) => (values ?? []).slice(from, to + 1);
  const temps = nums(slice(hourly.temperature_2m, first, last));
  const apparent = nums(slice(hourly.apparent_temperature, first, last));
  const code = maxOf(nums(slice(hourly.weather_code, first, last)), data.current.weather_code);
  const end = addHours(hourly.time[last] ?? start, 1);

  summary.event = {
    start,
    end,
    label: `${dayLabel(start, nowLocal)} ${hourOf(start)}–${hourOf(end)}`,
    source,
    description: WMO_CODES[code] ?? "variabile",
    weatherCode: code,
    minC: Math.round(minOf(temps, data.current.temperature_2m)),
    maxC: Math.round(maxOf(temps, data.current.temperature_2m)),
    minApparentC: Math.round(minOf(apparent, data.current.apparent_temperature)),
    maxApparentC: Math.round(maxOf(apparent, data.current.apparent_temperature)),
    precipitationProbability: maxOf(slice(hourly.precipitation_probability, first, last).map((p) => p ?? 0), 0),
    windKmh: Math.round(maxOf(nums(slice(hourly.wind_speed_10m, first, last)), data.current.wind_speed_10m)),
  };

  // From going out to coming back: up to 12 hours, not past 23:00 of the same day, but at least the window.
  const sameDayEnd = `${start.slice(0, 10)}T23:00`;
  const twelve = addHours(start, SWING_HOURS);
  const capped = twelve < sameDayEnd ? twelve : sameDayEnd;
  const windowLast = hourly.time[last] ?? start;
  const swingTo = capped > windowLast ? capped : windowLast;
  let swingLast = last;
  while (swingLast + 1 < hourly.time.length && (hourly.time[swingLast + 1] ?? "") <= swingTo) swingLast++;
  const swingApparent = nums(slice(hourly.apparent_temperature, first, swingLast));
  const minApparentC = Math.round(minOf(swingApparent, data.current.apparent_temperature));
  const maxApparentC = Math.round(maxOf(swingApparent, data.current.apparent_temperature));
  summary.swing = {
    from: start,
    to: hourly.time[swingLast] ?? start,
    minApparentC,
    maxApparentC,
    rangeC: maxApparentC - minApparentC,
  };
  return summary;
}

const range = (a: number, b: number) => (a === b ? `${a}°C` : `${a}–${b}°C`);

function describeWindow(w: WeatherWindow): string {
  return (
    `${w.description}, percepiti ${range(w.minApparentC, w.maxApparentC)} (temperatura ${range(w.minC, w.maxC)}), ` +
    `probabilità pioggia ${w.precipitationProbability}%, vento fino a ${w.windKmh} km/h`
  );
}

/** Weather lines for the stylist's context. */
export function describeWeather(weather: WeatherSummary | null): string[] {
  if (!weather) return ["Meteo: non disponibile (considera la stagione in base alla data)"];
  const lines = [
    `Meteo: ${weather.description}, ${weather.temperatureC}°C (percepiti ${weather.feelsLikeC}°C), ` +
      `min ${weather.minC}°C / max ${weather.maxC}°C, probabilità pioggia ${weather.precipitationProbability}%, ` +
      `vento ${weather.windKmh} km/h`,
  ];
  const event = weather.event;
  if (event && event.source !== "adesso") {
    const how = event.source === "selettore" ? "scelta dall'utente" : "dedotta dal messaggio";
    lines.push(`Occasione: ${event.label} (ora del luogo, ${how})`);
    lines.push(`Meteo previsto per l'occasione: ${describeWindow(event)}`);
    lines.push("Scegli i capi per il meteo dell'occasione, non per quello di adesso.");
  } else if (event) {
    lines.push(`Prossime 3 ore (${hourOf(event.start)}–${hourOf(event.end)}): ${describeWindow(event)}`);
  }
  const swing = weather.swing;
  if (swing) {
    lines.push(
      `Escursione tra uscita e rientro (${hourOf(swing.from)}–${hourOf(swing.to)}): ` +
        `percepiti da ${swing.minApparentC}°C a ${swing.maxApparentC}°C (${swing.rangeC} gradi)`,
    );
  }
  if (weather.note) lines.push(weather.note);
  return lines;
}

/** The weather the layering rules should dress for: the occasion if known, otherwise now. */
export function weatherForRules(weather: WeatherSummary): WeatherForRules {
  const event = weather.event;
  if (event) {
    const swing = weather.swing;
    return {
      scope: "evento",
      apparentMinC: swing?.minApparentC ?? event.minApparentC,
      apparentMaxC: swing?.maxApparentC ?? event.maxApparentC,
      precipitationProbability: event.precipitationProbability,
      weatherCode: event.weatherCode,
      rangeC: swing?.rangeC ?? event.maxApparentC - event.minApparentC,
    };
  }
  return {
    scope: "attuale",
    apparentMinC: weather.feelsLikeC,
    apparentMaxC: weather.feelsLikeC,
    precipitationProbability: weather.precipitationProbability,
    weatherCode: weather.weatherCode ?? 0,
    rangeC: weather.maxC - weather.minC,
  };
}
