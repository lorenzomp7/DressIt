// Genera l'oracolo del meteo usando summarizeForecast e layeringRules dell'API (apps/api/src/services).
// Le risposte di Open-Meteo sono finte e sintetiche: nessuna rete, nessun database, nessuna foto.
// Le date sono dicembre 2026, lontane dai cambi d'ora: la versione Dart usa l'utc_offset_seconds fisso
// della risposta mentre questa usa il fuso IANA, e in queste date i due danno le stesse ore locali.
import { layeringRules } from "../../api/src/services/outfitRules.js";
import { summarizeForecast, type OpenMeteoResponse } from "../../api/src/services/weather.js";

/** Secondi UTC di un istante «aaaa-mm-ggThh:mm» dato in UTC. */
const utc = (iso: string): number => Date.parse(`${iso}:00Z`) / 1000;

/** Ora per ora dal primo istante: i valori dipendono solo dall'ora locale del giorno (h = 0..23). */
interface Shape {
  temp: (h: number) => number;
  apparent: (h: number) => number;
  precip: (h: number) => number;
  code: (h: number) => number;
  wind: (h: number) => number;
}

/** Sera di pioggia: caldo di giorno, 6,5 gradi percepiti dalle 18 alle 23, pioggia dalle 18 alle 21. */
const eveningRain: Shape = {
  temp: (h) => (h <= 6 ? 5 : h <= 11 ? 8 : h <= 17 ? 12 : 9),
  apparent: (h) => (h <= 6 ? 3 : h <= 11 ? 6 : h <= 17 ? 10 : 6.5),
  precip: (h) => (h >= 18 && h <= 21 ? 60 : 10),
  code: (h) => (h >= 18 && h <= 21 ? 61 : 3),
  wind: (h) => 10 + h,
};
/** Neve, sotto zero, con metà esatte (-2,5, -4,5, -1,5) per provare l'arrotondamento di Math.round. */
const snow: Shape = {
  temp: (h) => (h < 12 ? -2.5 : h <= 17 ? 0.5 : -1.5),
  apparent: (h) => (h < 12 ? -4.5 : h <= 17 ? -1.5 : -3.5),
  precip: (h) => (h < 12 ? 80 : 20),
  code: (h) => (h < 12 ? 73 : 3),
  wind: (h) => 10 + h,
};

/** `n` ore da `startUtc` (la mezzanotte locale del luogo), come le restituisce Open-Meteo con timeformat=unixtime. */
function hourly(startUtc: string, n: number, shape: Shape) {
  const start = utc(startUtc);
  const hours = Array.from({ length: n }, (_, i) => i % 24);
  return {
    time: Array.from({ length: n }, (_, i) => start + i * 3600),
    temperature_2m: hours.map(shape.temp),
    apparent_temperature: hours.map(shape.apparent),
    precipitation_probability: hours.map(shape.precip),
    weather_code: hours.map(shape.code),
    wind_speed_10m: hours.map(shape.wind),
  };
}

const rome = { timezone: "Europe/Rome", utc_offset_seconds: 3600 };
const romeMidnight = "2026-12-09T23:00"; // 2026-12-10 00:00 a Roma

interface Spec {
  name: string;
  data: OpenMeteoResponse;
}

const specs: Spec[] = [
  {
    name: "rome_winter_evening",
    data: {
      ...rome,
      current: { time: utc("2026-12-10T17:30"), temperature_2m: 9.4, apparent_temperature: 7.6, weather_code: 61, wind_speed_10m: 17.5 },
      daily: { temperature_2m_max: [12.4], temperature_2m_min: [4.6], precipitation_probability_max: [60] },
      hourly: hourly(romeMidnight, 72, eveningRain),
    },
  },
  // La finestra di 3 ore scavalca la mezzanotte: «oggi 23:00–02:00».
  {
    name: "window_crosses_midnight",
    data: {
      ...rome,
      current: { time: utc("2026-12-10T22:15"), temperature_2m: 7.2, apparent_temperature: 5.1, weather_code: 3, wind_speed_10m: 5.4 },
      daily: { temperature_2m_max: [12.5], temperature_2m_min: [4.5], precipitation_probability_max: [10] },
      hourly: hourly(romeMidnight, 72, eveningRain),
    },
  },
  // Previsione che finisce alle 19:59: la finestra e l'escursione si fermano all'ultima ora disponibile.
  {
    name: "series_ends_early_new_york",
    data: {
      timezone: "America/New_York",
      utc_offset_seconds: -18000,
      current: { time: utc("2026-12-10T23:10"), temperature_2m: 9, apparent_temperature: 6.5, weather_code: 61, wind_speed_10m: 20 },
      daily: { temperature_2m_max: [12], temperature_2m_min: [4], precipitation_probability_max: [60] },
      hourly: hourly("2026-12-10T05:00", 20, eveningRain),
    },
  },
  {
    name: "negative_half_rounding_oslo",
    data: {
      timezone: "Europe/Oslo",
      utc_offset_seconds: 3600,
      current: { time: utc("2026-12-10T07:20"), temperature_2m: -1.5, apparent_temperature: -4.5, weather_code: 71, wind_speed_10m: 12.5 },
      daily: { temperature_2m_max: [-1.5], temperature_2m_min: [-6.5], precipitation_probability_max: [80] },
      hourly: hourly(romeMidnight, 72, snow),
    },
  },
  // Solo il meteo attuale: niente giornaliero, niente orario, niente fuso, niente codice.
  {
    name: "only_current_values",
    data: { current: { time: utc("2026-12-10T17:30"), temperature_2m: 18.4, apparent_temperature: 17.6 } },
  },
  // Una serie oraria più corta dell'elenco delle ore: risposta rotta, si usa il meteo attuale con una nota.
  {
    name: "hourly_series_too_short",
    data: {
      ...rome,
      current: { time: utc("2026-12-10T17:30"), temperature_2m: 12, apparent_temperature: 10.5, weather_code: 3, wind_speed_10m: 8 },
      daily: { temperature_2m_max: [13.9], temperature_2m_min: [8.2], precipitation_probability_max: [30] },
      hourly: { ...hourly(romeMidnight, 24, eveningRain), temperature_2m: Array.from({ length: 10 }, () => 8) },
    },
  },
  // Adesso è dopo l'ultima ora della previsione: nessuna ora contiene adesso.
  {
    name: "now_after_the_series",
    data: {
      ...rome,
      current: { time: utc("2026-12-11T09:00"), temperature_2m: 3.4, apparent_temperature: 1.2, weather_code: 71, wind_speed_10m: 22.6 },
      daily: { temperature_2m_max: [3.8], temperature_2m_min: [0.2], precipitation_probability_max: [70] },
      hourly: hourly(romeMidnight, 24, eveningRain),
    },
  },
  { name: "no_current", data: {} },
  { name: "missing_apparent_temperature", data: { current: { time: utc("2026-12-10T17:30"), temperature_2m: 5 } } },
  // Un istante della previsione che non è un numero: risposta rotta, nota e meteo attuale.
  {
    name: "bad_time_entry",
    data: {
      ...rome,
      current: { time: utc("2026-12-10T17:30"), temperature_2m: 21.6, apparent_temperature: 22.4, weather_code: 1, wind_speed_10m: 3.2 },
      daily: { temperature_2m_max: [23], temperature_2m_min: [14], precipitation_probability_max: [0] },
      hourly: (() => {
        const h = hourly(romeMidnight, 24, eveningRain);
        return { ...h, time: h.time.map((t, i) => (i === 5 ? "x" : t)) };
      })(),
    },
  },
];

const result = specs.map((spec) => {
  const summary = summarizeForecast(spec.data);
  return {
    name: spec.name,
    input: { data: spec.data },
    expected: { summary, rules: summary ? layeringRules(summary) : null },
  };
});

process.stdout.write(`${JSON.stringify({ version: 1, cases: result }, null, 2)}\n`);
