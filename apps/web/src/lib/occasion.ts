import type { Slot, Weather } from "./types";

/** Occasione di un altro giorno, per pianificare il look invece di segnarlo come indossato oggi. */
export interface FutureOccasion {
  /** Giorno YYYY-MM-DD dell'occasione (ora locale del luogo). */
  day: string;
  /** Sera dalle 17, altrimenti giorno, come «Indosso questo oggi». */
  slot: Slot;
  /** «domani», «dopodomani» o «lun 7 dic». */
  label: string;
}

/** Il giorno di calendario di adesso in un fuso (quello del dispositivo se manca o non è valido). */
function todayIn(timeZone?: string): string {
  const format = (tz?: string) =>
    new Intl.DateTimeFormat("en-CA", { timeZone: tz, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date());
  try {
    return format(timeZone);
  } catch {
    return format();
  }
}

/**
 * L'occasione della risposta dello stylist se è in un giorno diverso da oggi: viene dalla finestra
 * meteo dell'occasione (`weather.event`, ore locali del luogo). Senza meteo non si sa: null.
 */
export function futureOccasion(weather: Weather | null | undefined): FutureOccasion | null {
  const start = weather?.event?.start;
  const match = start ? /^(\d{4}-\d{2}-\d{2})T(\d{2})/.exec(start) : null;
  if (!match) return null;
  const [, day, hour] = match as unknown as [string, string, string];
  const today = todayIn(weather?.timezone);
  if (day <= today) return null;
  const days = Math.round((Date.parse(`${day}T00:00:00Z`) - Date.parse(`${today}T00:00:00Z`)) / 86_400_000);
  const label =
    days === 1
      ? "domani"
      : days === 2
        ? "dopodomani"
        : new Date(`${day}T00:00:00Z`).toLocaleDateString("it-IT", {
            weekday: "short",
            day: "numeric",
            month: "short",
            timeZone: "UTC",
          });
  return { day, slot: Number(hour) >= 17 ? "sera" : "giorno", label };
}
