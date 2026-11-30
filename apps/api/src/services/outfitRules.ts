// Regole dello stylist applicate nel codice, prima e dopo la chiamata a Gemini.
// Modulo puro: solo tipi dal dominio e dal meteo, niente config né database, così si testa da solo.
import type { Category, Item } from "../domain.js";
import type { WeatherSummary } from "./weather.js";

export type OuterwearRule = "obbligatorio" | "facoltativo" | "escluso";
export type Band = "caldo" | "tiepido" | "mite" | "freddo";

/** Soglie in °C (temperatura percepita) e codice WMO da cui si considera pioggia. Modificabili in futuro dall'utente. */
export interface Thresholds {
  /** Da qui in su: caldo. */
  hot: number;
  /** Da qui in su: tiepido. */
  warm: number;
  /** Da qui in su: mite; sotto: freddo. */
  mild: number;
  /** Sotto: servono strati. */
  layers: number;
  /** Sotto: capospalla obbligatorio. */
  coat: number;
  /** Codice meteo WMO da cui c'è pioggia (o neve, rovesci, temporale): capospalla obbligatorio. */
  rainCode: number;
}

export const DEFAULT_THRESHOLDS: Thresholds = { hot: 25, warm: 18, mild: 12, layers: 15, coat: 10, rainCode: 61 };

export interface LayeringRules {
  /** null senza meteo: nessun filtro. */
  band: Band | null;
  temperatureC: number | null;
  warmthMin: number;
  warmthMax: number;
  outerwear: OuterwearRule;
  pioggia: boolean;
  strati: boolean;
}

/**
 * Il meteo ridotto a ciò che serve alle regole. Oggi è il meteo attuale (temperatura percepita e codice WMO);
 * dopo l'unione con la modifica 7 (meteo orario) userà la finestra dell'evento.
 */
export function rulesInput(weather: WeatherSummary | null): { tempC: number; weatherCode: number } | null {
  if (!weather) return null;
  return { tempC: weather.feelsLikeC, weatherCode: weather.weatherCode ?? 0 };
}

/** Fasce di calore, strati e capospalla per il meteo di oggi (riferimento: Shimmer Strip, outfitEngine.js). */
export function layeringRules(weather: WeatherSummary | null, t: Thresholds = DEFAULT_THRESHOLDS): LayeringRules {
  const input = rulesInput(weather);
  if (!input) {
    return {
      band: null,
      temperatureC: null,
      warmthMin: 1,
      warmthMax: 5,
      outerwear: "facoltativo",
      pioggia: false,
      strati: false,
    };
  }

  const temp = input.tempC;
  const strati = temp < t.layers;
  let band: Band;
  let warmthMin = 1;
  let warmthMax = 5;
  let outerwear: OuterwearRule = "facoltativo";
  if (temp >= t.hot) {
    band = "caldo";
    warmthMax = 3;
    outerwear = "escluso";
  } else if (temp >= t.warm) {
    band = "tiepido";
    warmthMax = 4;
  } else if (temp >= t.mild) {
    band = "mite";
    warmthMin = strati ? 2 : 1;
  } else {
    band = "freddo";
    warmthMin = 2;
    if (temp < t.coat) outerwear = "obbligatorio";
  }

  // Con la pioggia il capospalla serve anche col caldo; il limite di calore resta (un impermeabile leggero).
  const pioggia = input.weatherCode >= t.rainCode;
  if (pioggia) outerwear = "obbligatorio";

  return { band, temperatureC: temp, warmthMin, warmthMax, outerwear, pioggia, strati };
}

/** Categorie a cui si applica il calore massimo e minimo. Il top non ha minimo: col freddo si copre con gli strati. */
const WARMTH_MAX: ReadonlySet<Category> = new Set(["top", "bottom", "dress", "outerwear", "shoes"]);
const WARMTH_MIN: ReadonlySet<Category> = new Set(["bottom", "dress", "outerwear", "shoes"]);

/** Se un capo va bene per le regole di oggi. Unico punto di aggancio per i filtri futuri (punto 18). */
export function fitsWeather(item: Item, rules: LayeringRules): boolean {
  if (item.category === "accessory" || item.category === "bag") return true;
  if (item.category === "outerwear" && rules.outerwear === "escluso") return false;
  if (WARMTH_MAX.has(item.category) && item.warmth > rules.warmthMax) return false;
  if (WARMTH_MIN.has(item.category) && item.warmth < rules.warmthMin) return false;
  return true;
}

/** «30 °C» per i messaggi all'utente. */
export function formatTemp(rules: LayeringRules): string {
  return `${rules.temperatureC} °C`;
}

/** Avvisi non bloccanti sul guardaroba già filtrato (capospalla o scarpe che oggi mancano). */
export function weatherWarnings(wardrobe: Item[], eligible: Item[], rules: LayeringRules): string[] {
  const warnings: string[] = [];
  const has = (items: Item[], category: Category) => items.some((i) => i.category === category);

  if (rules.outerwear === "obbligatorio" && !has(eligible, "outerwear")) {
    const reasons: string[] = [];
    if (rules.band === "freddo") reasons.push(formatTemp(rules));
    if (rules.pioggia) reasons.push("pioggia");
    warnings.push(
      `Oggi servirebbe un capospalla (${reasons.join(" e ")}), ma non ne trovo di adatti nel tuo armadio.`,
    );
  }
  if (has(wardrobe, "shoes") && !has(eligible, "shoes")) {
    warnings.push(`Nessuna delle tue scarpe è adatta a ${formatTemp(rules)}: l'outfit sarà senza scarpe.`);
  }
  return warnings;
}
