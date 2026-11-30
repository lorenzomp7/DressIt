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

// ---------------------------------------------------------------------------
// Copertura: abbastanza capi adatti a oggi per proporre un outfit?
// ---------------------------------------------------------------------------

/** Soglie minime (riferimento: Pureple sblocca le proposte con 2 top e 2 bottom). */
export const MIN_TOPS = 2;
export const MIN_BOTTOMS = 2;
export const MIN_DRESSES = 1;

export interface Coverage {
  ok: boolean;
  rules: LayeringRules;
  /** Capi adatti a oggi: sono quelli che vanno a Gemini. */
  eligible: Item[];
  /** Capi adatti per categoria. */
  counts: Record<Category, number>;
  /** Categorie sotto soglia (top e/o bottom), vuoto se ok. */
  missing: Category[];
  /** Risposta all'utente quando non c'è copertura, altrimenti null. */
  message: string | null;
  /** Avvisi non bloccanti da aggiungere in coda alla reply. */
  warnings: string[];
}

const GLOSS: Partial<Record<Category, string>> = {
  top: "magliette, camicie o maglie",
  bottom: "pantaloni, gonne o shorts",
};

const BAND_ADJECTIVE: Record<Band, string> = {
  caldo: "leggeri",
  tiepido: "non troppo pesanti",
  mite: "di mezza stagione",
  freddo: "pesanti",
};

function countByCategory(items: Item[]): Record<Category, number> {
  const counts = { top: 0, bottom: 0, dress: 0, outerwear: 0, shoes: 0, accessory: 0, bag: 0 };
  for (const i of items) counts[i.category]++;
  return counts;
}

/**
 * Conta i capi che restano dopo i filtri di oggi. Sotto soglia (meno di 2 top o di 2 bottom, e nessun abito)
 * lo stylist risponde subito senza chiamare Gemini, nominando la categoria da aggiungere.
 */
export function coverage(wardrobe: Item[], weather: WeatherSummary | null, rules = layeringRules(weather)): Coverage {
  const eligible = wardrobe.filter((i) => fitsWeather(i, rules));
  const counts = countByCategory(eligible);
  const total = countByCategory(wardrobe);
  const warnings = weatherWarnings(wardrobe, eligible, rules);

  const ok = counts.dress >= MIN_DRESSES || (counts.top >= MIN_TOPS && counts.bottom >= MIN_BOTTOMS);
  if (ok) return { ok, rules, eligible, counts, missing: [], message: null, warnings };

  const mins: [Category, number][] = [
    ["top", MIN_TOPS],
    ["bottom", MIN_BOTTOMS],
  ];
  const short = mins.filter(([c, min]) => counts[c] < min);
  const missing = short.map(([c]) => c);
  // Il meteo è la causa se ha escluso capi di una categoria mancante.
  const byWeather = rules.band !== null && short.some(([c]) => total[c] > counts[c]);

  const clauses = short.map(([c, min]) => {
    const adjective = rules.band !== null && total[c] > counts[c] ? ` ${BAND_ADJECTIVE[rules.band]}` : "";
    const n = counts[c];
    const owned = byWeather ? `ne hai ${n} ${n === 1 ? "adatto" : "adatti"}` : `ne hai ${n}`;
    return `${c}${adjective} (${GLOSS[c]}): ${owned}, ne servono almeno ${min}`;
  });
  const need = short.length === 1 ? short[0]![1] - counts[short[0]![0]] : 2;
  const add = need === 1 ? "Aggiungine uno" : short.length === 1 ? `Aggiungine almeno ${need}` : "Aggiungine qualcuno";
  const message = byWeather
    ? `Per ${formatTemp(rules)} ti mancano ${clauses.join("; e ")}. ${add}, oppure un abito adatto.`
    : `Per proporti un outfit servono almeno ${MIN_TOPS} top e ${MIN_BOTTOMS} bottom (oppure un abito): ti mancano ${clauses.join("; e ")}. ${add}, oppure un abito.`;

  return { ok, rules, eligible, counts, missing, message, warnings };
}

// ---------------------------------------------------------------------------
// Controllo di ogni outfit restituito dall'AI
// ---------------------------------------------------------------------------

export type ProblemCode =
  | "id_inventato"
  | "capo_non_adatto"
  | "capospalla_escluso"
  | "manca_base"
  | "abito_con_bottom"
  | "doppione"
  | "mancano_scarpe"
  | "manca_capospalla"
  | "coppia_vietata";

export interface OutfitProblem {
  code: ProblemCode;
  message: string;
  itemIds?: string[];
  severity: "errore" | "avviso";
}

export interface ValidationContext {
  /** Tutto il guardaroba dell'utente. */
  wardrobe: Item[];
  /** I capi adatti a oggi (quelli passati a Gemini). */
  eligible: Item[];
  rules: LayeringRules;
  /** Coppie di ID da non abbinare (riservato al punto 33). */
  forbiddenPairs?: [string, string][];
}

export interface OutfitCheck {
  /** Nessun problema di gravità «errore». */
  ok: boolean;
  /** Solo capi dell'utente, senza doppioni, nell'ordine proposto. */
  items: Item[];
  problems: OutfitProblem[];
  /** Quanti ID non appartengono al guardaroba dell'utente. */
  inventedIds: number;
}

const CATEGORY_NAMES: Record<Category, string> = {
  top: "top",
  bottom: "bottom",
  dress: "abiti",
  outerwear: "capispalla",
  shoes: "scarpe",
  accessory: "accessori",
  bag: "borse",
};

/** Quanti capi della stessa categoria può avere un outfit. */
function categoryLimit(category: Category, rules: LayeringRules): number {
  if (category === "accessory") return Infinity;
  if (category === "top") return rules.strati ? 2 : 1;
  return 1;
}

/**
 * Struttura dell'outfit (riferimento: Shimmer Strip): abito oppure top + bottom, al massimo un capo per
 * categoria (accessori liberi, 2 top se servono strati), scarpe se l'armadio ne ha di adatte, capospalla
 * quando è obbligatorio e ce n'è uno adatto; ogni capo deve esistere ed essere adatto al meteo di oggi.
 */
export function validateOutfit(itemIds: string[], ctx: ValidationContext): OutfitCheck {
  const byId = new Map(ctx.wardrobe.map((i) => [i.id, i]));
  const eligibleIds = new Set(ctx.eligible.map((i) => i.id));
  const problems: OutfitProblem[] = [];
  const error = (code: ProblemCode, message: string, itemIds?: string[]) =>
    problems.push({ code, message, severity: "errore", ...(itemIds ? { itemIds } : {}) });

  const items: Item[] = [];
  let inventedIds = 0;
  for (const id of new Set(itemIds)) {
    const item = byId.get(id);
    if (!item) {
      inventedIds++;
      error("id_inventato", `L'ID "${id}" non esiste nel guardaroba dell'utente.`, [id]);
      continue;
    }
    items.push(item);
    if (eligibleIds.has(id)) continue;
    if (item.category === "outerwear" && ctx.rules.outerwear === "escluso") {
      error("capospalla_escluso", `"${item.name}" è un capospalla: oggi con ${formatTemp(ctx.rules)} va escluso.`, [id]);
    } else {
      error("capo_non_adatto", `"${item.name}" (calore ${item.warmth}) non è adatto al meteo di oggi.`, [id]);
    }
  }

  const of = (category: Category) => items.filter((i) => i.category === category);
  const has = (list: Item[], category: Category) => list.some((i) => i.category === category);

  if (!has(items, "dress") && !(has(items, "top") && has(items, "bottom"))) {
    error("manca_base", "Manca la base dell'outfit: serve un abito oppure un top e un bottom.");
  }
  if (has(items, "dress") && has(items, "bottom")) {
    error("abito_con_bottom", "Un abito non va con un bottom: usa l'abito da solo (al più con un top).", of("bottom").map((i) => i.id));
  }
  for (const category of Object.keys(CATEGORY_NAMES) as Category[]) {
    const list = of(category);
    const limit = categoryLimit(category, ctx.rules);
    if (list.length > limit) {
      error(
        "doppione",
        `Troppi capi della stessa categoria (${CATEGORY_NAMES[category]}): ${list.map((i) => `"${i.name}"`).join(", ")}; ` +
          `al massimo ${limit}.`,
        list.map((i) => i.id),
      );
    }
  }
  if (!has(items, "shoes") && has(ctx.eligible, "shoes")) {
    error("mancano_scarpe", "Mancano le scarpe: nel guardaroba ce ne sono di adatte.");
  }
  if (ctx.rules.outerwear === "obbligatorio" && !has(items, "outerwear") && has(ctx.eligible, "outerwear")) {
    error("manca_capospalla", "Oggi serve un capospalla e nel guardaroba ce n'è uno adatto.");
  }
  const ids = new Set(items.map((i) => i.id));
  for (const [a, b] of ctx.forbiddenPairs ?? []) {
    if (ids.has(a) && ids.has(b)) {
      error("coppia_vietata", `"${byId.get(a)?.name}" e "${byId.get(b)?.name}" non vanno abbinati.`, [a, b]);
    }
  }

  return { ok: !problems.some((p) => p.severity === "errore"), items, problems, inventedIds };
}

/** Testo per il secondo tentativo: gli errori di ogni outfit da correggere, spiegati al modello. */
export function correctionPrompt(invalid: { title: string; problems: OutfitProblem[] }[]): string {
  const lines = invalid.map(
    (o) => `- «${o.title}»: ${o.problems.filter((p) => p.severity === "errore").map((p) => p.message).join(" ")}`,
  );
  return (
    "Alcuni outfit della tua risposta precedente non rispettano le regole:\n" +
    `${lines.join("\n")}\n\n` +
    "Restituisci di nuovo la risposta completa correggendo questi outfit: usa solo ID presenti nel guardaroba, " +
    "un abito oppure top + bottom, al massimo un capo per categoria (tranne gli accessori; 2 top solo se servono " +
    "strati), le scarpe se ce ne sono e le regole di oggi nel contesto."
  );
}
