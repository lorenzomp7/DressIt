// Regole dello stylist applicate nel codice, prima e dopo la chiamata a Gemini.
// Modulo puro: tipi dal dominio e la funzione pura weatherForRules del meteo, niente config né database.
import { FORMALITY, type Category, type Item } from "../domain.js";
import { weatherForRules, type WeatherSummary } from "./weather.js";

export type OuterwearRule = "obbligatorio" | "facoltativo" | "escluso";
export type Band = "caldo" | "tiepido" | "mite" | "freddo";

/** Soglie in °C (temperatura percepita) e di pioggia. Modificabili in futuro dall'utente. */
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
  /** Probabilità di pioggia (%) da cui il capospalla è obbligatorio. */
  rainProbability: number;
  /** Escursione (gradi) da cui serve uno strato da togliere. */
  swingRange: number;
}

export const DEFAULT_THRESHOLDS: Thresholds = {
  hot: 25,
  warm: 18,
  mild: 12,
  layers: 15,
  coat: 10,
  rainCode: 61,
  rainProbability: 50,
  swingRange: 8,
};

/** Codici WMO di neve (nevicata, granelli, rovesci di neve): nei testi si dice «neve», non «pioggia». */
const SNOW_CODES: ReadonlySet<number> = new Set([71, 73, 75, 77, 85, 86]);

export interface LayeringRules {
  /** null senza meteo: nessun filtro. */
  band: Band | null;
  /** Temperatura percepita dell'occasione (media della finestra) da cui viene la fascia. */
  temperatureC: number | null;
  /**
   * Percepita più bassa per decidere il capospalla: tra uscita e rientro con la previsione oraria,
   * quella di adesso senza (la minima del giorno, spesso già passata, vale solo per gli strati).
   */
  minCapospallaC: number | null;
  /** Escursione tra uscita e rientro, in gradi. */
  escursioneC: number | null;
  warmthMin: number;
  warmthMax: number;
  outerwear: OuterwearRule;
  /** Precipitazioni (pioggia, neve, rovesci, temporale): capospalla obbligatorio. */
  pioggia: boolean;
  /** Le precipitazioni sono neve. */
  neve: boolean;
  strati: boolean;
  /** Il capospalla è obbligatorio per la temperatura (sotto la soglia), non solo per le precipitazioni. */
  capospallaPerFreddo: boolean;
  /** Escursione ampia partendo col fresco: serve uno strato da togliere (cardigan, giacca leggera). */
  stratoRimovibile: boolean;
  /** Le regole sono per un'occasione indicata (selettore o testo), non per adesso. */
  perOccasione: boolean;
  /** Etichetta dell'occasione se è in un altro giorno (es. «domani 20:00–23:00»): i testi non dicono «Oggi». */
  occasione: string | null;
}

/**
 * Fasce di calore, strati e capospalla (riferimento: Shimmer Strip, outfitEngine.js) sul meteo che
 * weatherForRules sceglie: la finestra dell'occasione se nota, altrimenti quello di oggi.
 * - fascia di calore dei capi dalla percepita dell'occasione (media tra minima e massima della finestra);
 * - capospalla obbligatorio se la minima tra uscita e rientro è sotto i 10 °C o se piove (codice WMO ≥ 61
 *   o probabilità ≥ 50%); escluso solo se anche la minima è da caldo (≥ 25 °C);
 * - strati se la minima è sotto i 15 °C; uno strato da togliere se in più l'escursione è di almeno 8 gradi.
 * Senza previsione oraria (source "attuale") capospalla ed esclusione guardano solo la percepita di adesso:
 * la minima del giorno è dell'aria e spesso già passata, quindi conta solo per gli strati.
 */
export function layeringRules(weather: WeatherSummary | null, t: Thresholds = DEFAULT_THRESHOLDS): LayeringRules {
  const w = weatherForRules(weather);
  if (!w) {
    return {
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
    };
  }

  const temp = Math.round((w.eventApparentMinC + w.eventApparentMaxC) / 2);
  let band: Band;
  let warmthMin = 1;
  let warmthMax = 5;
  if (temp >= t.hot) {
    band = "caldo";
    warmthMax = 3;
  } else if (temp >= t.warm) {
    band = "tiepido";
    warmthMax = 4;
  } else if (temp >= t.mild) {
    band = "mite";
    warmthMin = temp < t.layers ? 2 : 1;
  } else {
    band = "freddo";
    warmthMin = 2;
  }

  const strati = w.swingMinC < t.layers;
  const minCapospallaC = w.source === "attuale" ? w.eventApparentMinC : w.swingMinC;
  const capospallaPerFreddo = minCapospallaC < t.coat;
  // Con la pioggia il capospalla serve anche col caldo; il limite di calore resta (un impermeabile leggero).
  const pioggia = w.weatherCode >= t.rainCode || w.precipitationProbability >= t.rainProbability;
  const neve = SNOW_CODES.has(w.weatherCode);
  let outerwear: OuterwearRule = "facoltativo";
  if (capospallaPerFreddo || pioggia) outerwear = "obbligatorio";
  else if (minCapospallaC >= t.hot) outerwear = "escluso";

  const perOccasione = w.source === "selettore" || w.source === "testo";
  const label = weather?.event?.label ?? null;
  const occasione = perOccasione && label && !label.startsWith("oggi") ? label : null;

  return {
    band,
    temperatureC: temp,
    minCapospallaC,
    escursioneC: w.rangeC,
    warmthMin,
    warmthMax,
    outerwear,
    pioggia,
    neve,
    strati,
    capospallaPerFreddo,
    stratoRimovibile: strati && w.rangeC >= t.swingRange,
    perOccasione,
    occasione,
  };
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

/** Etichette delle categorie come nella app (lib/types.ts del web). */
export const CATEGORY_LABELS: Record<Category, string> = {
  top: "Sopra",
  bottom: "Sotto",
  dress: "Abiti",
  outerwear: "Capispalla",
  shoes: "Scarpe",
  accessory: "Accessori",
  bag: "Borse",
};

const has = (items: Item[], category: Category) => items.some((i) => i.category === category);

/** Quanto il calore di un capo è fuori dall'intervallo di oggi (0 = dentro). */
function warmthDistance(item: Item, rules: LayeringRules): number {
  if (item.warmth > rules.warmthMax) return item.warmth - rules.warmthMax;
  if (item.warmth < rules.warmthMin) return rules.warmthMin - item.warmth;
  return 0;
}

/** Il capo col calore più vicino all'intervallo di oggi (a parità il più leggero). */
function closestWarmth(items: Item[], rules: LayeringRules): Item {
  return [...items].sort((a, b) => warmthDistance(a, rules) - warmthDistance(b, rules) || a.warmth - b.warmth)[0]!;
}

/** «Oggi» o «Per domani 20:00–23:00», all'inizio di una frase per l'utente. */
function when(rules: LayeringRules): string {
  return rules.occasione ? `Per ${rules.occasione}` : "Oggi";
}

/** «a oggi» o «all'occasione», in fondo a una frase per l'utente. */
function forWhen(rules: LayeringRules): string {
  return rules.occasione ? "all'occasione" : "a oggi";
}

/** Perché serve il capospalla: «6 °C», «pioggia», «neve» o insieme. */
function outerwearReasons(rules: LayeringRules): string {
  const reasons: string[] = [];
  if (rules.capospallaPerFreddo) reasons.push(`${rules.minCapospallaC} °C`);
  if (rules.pioggia) reasons.push(rules.neve ? "neve" : "pioggia");
  return reasons.join(" e ");
}

/** Di quanti livelli di calore un capospalla può uscire dall'intervallo per essere ripescato. */
const MAX_RESCUE_DISTANCE = 1;

export interface Eligibility {
  /** Capi adatti a oggi, ripescati compresi: sono quelli che vanno a Gemini. */
  eligible: Item[];
  /** Avvisi non bloccanti da aggiungere in coda alla reply. */
  warnings: string[];
  /** ID dei capi ammessi in deroga perché nessuno della loro categoria era adatto. */
  rescuedIds: string[];
  /** Le regole di oggi, con il capospalla reso facoltativo se nessuno è ripescabile. */
  rules: LayeringRules;
}

/**
 * I capi adatti a oggi (quelli che vanno a Gemini) e gli avvisi non bloccanti.
 * Se nessuna scarpa è adatta resta quella col calore più vicino: meglio scarpe un po' calde che nessuna.
 * Se serve un capospalla e nessuno è adatto, resta il più vicino solo se esce dall'intervallo di un livello
 * (un trench sotto la pioggia a 28 °C); altrimenti il capospalla diventa facoltativo (niente piumino a 35 °C).
 */
export function selectEligible(wardrobe: Item[], rules: LayeringRules): Eligibility {
  const eligible = wardrobe.filter((i) => fitsWeather(i, rules));
  const warnings: string[] = [];
  const rescuedIds: string[] = [];

  const shoes = wardrobe.filter((i) => i.category === "shoes");
  if (shoes.length > 0 && !has(eligible, "shoes")) {
    const best = closestWarmth(shoes, rules);
    eligible.push(best);
    rescuedIds.push(best.id);
    // Testo neutro: l'avviso resta vero anche se l'outfit finale non usa queste scarpe.
    warnings.push(`Nessuna delle tue scarpe è davvero adatta a ${formatTemp(rules)}: le più vicine sono «${best.name}».`);
  }

  if (rules.outerwear === "obbligatorio" && !has(eligible, "outerwear")) {
    const coats = wardrobe.filter((i) => i.category === "outerwear");
    const best = coats.length > 0 ? closestWarmth(coats, rules) : null;
    if (best && warmthDistance(best, rules) <= MAX_RESCUE_DISTANCE) {
      eligible.push(best);
      rescuedIds.push(best.id);
      // La temperatura è già tra i motivi quando il capospalla serve per il freddo.
      const where = rules.capospallaPerFreddo ? "" : ` a ${formatTemp(rules)}`;
      warnings.push(
        `${when(rules)} serve un capospalla (${outerwearReasons(rules)}) e nessuno dei tuoi è davvero adatto${where}: ` +
          `il più vicino è «${best.name}».`,
      );
    } else if (best) {
      rules = { ...rules, outerwear: "facoltativo" };
      warnings.push(
        rules.neve
          ? `${when(rules)} nevica: nessun tuo capospalla è adatto a ${formatTemp(rules)}, copriti con quello che hai.`
          : rules.pioggia
            ? `${when(rules)} piove: nessun tuo capospalla è adatto a ${formatTemp(rules)}, porta un ombrello.`
            : `${when(rules)} servirebbe un capospalla (${outerwearReasons(rules)}), ma nessuno dei tuoi è adatto.`,
      );
    } else {
      warnings.push(`${when(rules)} servirebbe un capospalla (${outerwearReasons(rules)}), ma non ne trovo nel tuo armadio.`);
    }
  }
  return { eligible, warnings, rescuedIds, rules };
}

// ---------------------------------------------------------------------------
// Copertura: abbastanza capi adatti a oggi per proporre un outfit?
// ---------------------------------------------------------------------------

/** Soglie per chiamare Gemini (riferimento: Pureple sblocca le proposte con 2 top e 2 bottom). */
export const MIN_TOPS = 2;
export const MIN_BOTTOMS = 2;
export const MIN_DRESSES = 1;

export interface Coverage {
  /** Abbastanza capi adatti per chiedere a Gemini (2 top e 2 bottom, oppure un abito). */
  ok: boolean;
  /** Almeno un outfit è possibile (un top e un bottom): sotto la soglia di Gemini lo compone il codice. */
  possible: boolean;
  rules: LayeringRules;
  /** Capi adatti a oggi: sono quelli che vanno a Gemini. */
  eligible: Item[];
  /** Capi adatti per categoria. */
  counts: Record<Category, number>;
  /** Categorie da aggiungere: sotto soglia se l'outfit è possibile, assenti se non lo è; vuoto se ok. */
  missing: Category[];
  /** Risposta all'utente quando non si chiama Gemini, altrimenti null. */
  message: string | null;
  /** Avvisi non bloccanti da aggiungere in coda alla reply. */
  warnings: string[];
  /** ID dei capi ammessi in deroga (vedi selectEligible). */
  rescuedIds: string[];
  /** Senza le regole «Non abbinare» un outfit ci sarebbe: sono le regole a impedirlo (message lo dice). */
  rulesBlocked: boolean;
}

function countByCategory(items: Item[]): Record<Category, number> {
  const counts = { top: 0, bottom: 0, dress: 0, outerwear: 0, shoes: 0, accessory: 0, bag: 0 };
  for (const i of items) counts[i.category]++;
  return counts;
}

type Direction = "pesanti" | "leggeri";

/** Se i capi della categoria esclusi dal meteo erano troppo pesanti o troppo leggeri (null: nessuno escluso). */
function excludedDirection(wardrobe: Item[], category: Category, rules: LayeringRules): Direction | null {
  const excluded = wardrobe.filter((i) => i.category === category && !fitsWeather(i, rules));
  if (excluded.length === 0) return null;
  return excluded.some((i) => i.warmth > rules.warmthMax) ? "pesanti" : "leggeri";
}

/** Glossa ed eventuale aggettivo di una categoria mancante, coerenti con il motivo dell'esclusione. */
function categoryPhrase(category: "top" | "bottom", direction: Direction | null): string {
  const label = `capi «${CATEGORY_LABELS[category]}»`;
  if (category === "top") {
    if (direction === "pesanti") return `${label} leggeri (magliette, canotte o camicie leggere)`;
    return `${label} (magliette, camicie o maglie)`;
  }
  if (direction === "pesanti") return `${label} leggeri (shorts, gonne o pantaloni leggeri)`;
  if (direction === "leggeri") return `${label} più caldi (pantaloni lunghi o gonne pesanti)`;
  return `${label} (pantaloni, gonne o shorts)`;
}

/** Messaggio quando nessun outfit è possibile: nomina le categorie da aggiungere e, se serve, gli abiti fuori meteo. */
function blockingMessage(wardrobe: Item[], missing: ("top" | "bottom")[], rules: LayeringRules): string {
  const directions = missing.map((c) => excludedDirection(wardrobe, c, rules));
  const dressDirection = excludedDirection(wardrobe, "dress", rules);
  const byWeather = rules.band !== null && (directions.some((d) => d !== null) || dressDirection !== null);

  const clauses = missing.map((c, i) => {
    const filtered = directions[i] !== null;
    return `${categoryPhrase(c, directions[i] ?? null)}${filtered ? ": quelli che hai non sono adatti" : ": non ne hai"}`;
  });
  const start = byWeather ? `Per ${formatTemp(rules)} ti mancano` : "Per proporti un outfit ti mancano";
  const add = missing.length === 1 ? "Aggiungine uno" : "Aggiungine almeno uno per tipo";

  let dress = ", oppure un abito.";
  if (dressDirection !== null) {
    const n = wardrobe.filter((i) => i.category === "dress").length;
    const which = n === 1 ? "il tuo abito è troppo" : `i tuoi ${n} abiti sono troppo`;
    dress =
      dressDirection === "pesanti"
        ? `, oppure un abito più leggero: ${which} pesant${n === 1 ? "e" : "i"} per ${formatTemp(rules)}.`
        : `, oppure un abito più caldo: ${which} legger${n === 1 ? "o" : "i"} per ${formatTemp(rules)}.`;
  }
  return `${start} ${clauses.join(" e ")}. ${add}${dress}`;
}

/** Messaggio quando c'è un solo outfit possibile, composto dal codice senza Gemini. */
function fewItemsMessage(missing: Category[], rules: LayeringRules): string {
  const where = missing.length === 1 ? (missing[0] === "top" ? "sopra" : "sotto") : "sopra o sotto";
  const adatti = rules.band !== null ? "adatti al meteo" : "nel tuo armadio";
  return (
    `Con pochi capi ${adatti} ti propongo una combinazione con i capi che non metti da più tempo: ` +
    `aggiungi un altro capo ${where} per avere proposte diverse.`
  );
}

/**
 * Conta i capi che restano dopo le regole di oggi. Con 2 top e 2 bottom (o un abito) si chiama Gemini;
 * con almeno un top e un bottom il codice compone l'unico outfit possibile; altrimenti si risponde
 * subito nominando la categoria da aggiungere. In entrambi i casi senza pagare una chiamata.
 * Con le coppie vietate (regole «Non abbinare») serve anche almeno una combinazione che le rispetti:
 * se non c'è, ma senza regole ci sarebbe, la risposta invita a ricontrollare le regole.
 */
export function coverage(
  wardrobe: Item[],
  weather: WeatherSummary | null,
  baseRules = layeringRules(weather),
  forbidden: [string, string][] = [],
): Coverage {
  const { eligible, warnings, rescuedIds, rules } = selectEligible(wardrobe, baseRules);
  const counts = countByCategory(eligible);
  const combo = findCombination(eligible, rules, forbidden, rescuedIds);
  // Ricerca fermata al tetto: si considera possibile e il resto lo fanno validateOutfit e il secondo tentativo.
  const exists = combo.items !== null || combo.truncated;

  const enough = counts.dress >= MIN_DRESSES || (counts.top >= MIN_TOPS && counts.bottom >= MIN_BOTTOMS);
  const ok = enough && exists;
  const base = { rules, eligible, counts, warnings, rescuedIds, rulesBlocked: false };
  if (ok) return { ok, possible: true, ...base, missing: [], message: null };

  if (!exists && forbidden.length > 0 && findCombination(eligible, rules, [], rescuedIds).items !== null) {
    return {
      ok,
      possible: false,
      ...base,
      rulesBlocked: true,
      missing: [],
      message:
        `${when(rules)} con il meteo e le tue regole «Non abbinare» non resta nessun outfit possibile: ` +
        "ricontrolla le regole (troppe regole possono impedire le proposte).",
    };
  }

  // Senza regole che lo impediscano, una combinazione c'è se ci sono un top e un bottom (l'abito basta già per ok).
  const possible = exists;
  if (possible) {
    const missing = (["top", "bottom"] as const).filter((c) => counts[c] < (c === "top" ? MIN_TOPS : MIN_BOTTOMS));
    return { ok, possible, ...base, missing, message: fewItemsMessage(missing, rules) };
  }
  const missing = (["top", "bottom"] as const).filter((c) => counts[c] === 0);
  return { ok, possible, ...base, missing, message: blockingMessage(wardrobe, missing, rules) };
}

/** I capi dal meno usato di recente (mai indossati prima di tutti); a parità resta l'ordine dato. */
function byLeastRecent(items: Item[]): Item[] {
  return [...items].sort((a, b) => (a.lastWornAt ?? "").localeCompare(b.lastWornAt ?? ""));
}

/** Alternative a un capo: prima il calore più vicino al suo, a parità la meno usata di recente. */
function byClosestWarmth(items: Item[], to: Item): Item[] {
  const distance = (i: Item) => Math.abs(i.warmth - to.warmth);
  // sort è stabile: a parità di distanza resta l'ordine di byLeastRecent.
  return byLeastRecent(items).sort((a, b) => distance(a) - distance(b));
}

/** Tetto ai candidati provati da findCombination: oltre, la ricerca si ferma senza bloccare la richiesta. */
export const MAX_SEARCH_NODES = 20_000;

export interface Combination {
  /** La combinazione trovata, o null. */
  items: Item[] | null;
  /** Ricerca fermata al tetto: un null non dimostra che non ci siano combinazioni. */
  truncated: boolean;
}

/**
 * Una combinazione che passa validateOutfit senza errori: base top + bottom (poi un abito da solo), scarpe
 * obbligatorie se ce n'è una adatta non in deroga (con sole scarpe in deroga prima con, poi senza),
 * capospalla idem quando è obbligatorio, nessuna coppia vietata.
 * Prima si tolgono a ripetizione i candidati senza un compagno compatibile in ognuno degli altri ruoli
 * (arc consistency), poi ricerca a ritroso con potatura e al più `maxNodes` candidati provati. Per ogni
 * ruolo i candidati vanno dal meno usato di recente, quindi senza regole il risultato è il capo meno
 * usato di ogni ruolo.
 */
export function findCombination(
  eligible: Item[],
  rules: LayeringRules,
  forbidden: [string, string][] = [],
  rescuedIds: string[] = [],
  maxNodes = MAX_SEARCH_NODES,
): Combination {
  const banned = bannedPartners(forbidden);
  const rescued = new Set(rescuedIds);
  const pool = (category: Category) => byLeastRecent(eligible.filter((i) => i.category === category));
  /** Ruolo facoltativo, obbligatorio o (con soli capi in deroga) prima con e poi senza. */
  const options = (category: Category, required: boolean): Category[][] => {
    const list = pool(category);
    if (!required || list.length === 0) return [[]];
    return list.every((i) => rescued.has(i.id)) ? [[category], []] : [[category]];
  };

  const budget = { nodes: maxNodes };
  const bases: Category[][] = [["top", "bottom"], ["dress"]];
  for (const base of bases) {
    for (const shoes of options("shoes", true)) {
      for (const coat of options("outerwear", rules.outerwear === "obbligatorio")) {
        const slots = arcConsistent([...base, ...shoes, ...coat].map(pool), banned);
        if (!slots) continue;
        const found = search(slots, banned, budget);
        if (found) return { items: found, truncated: false };
        if (budget.nodes < 0) return { items: null, truncated: true };
      }
    }
  }
  return { items: null, truncated: false };
}

const pairKey = ([a, b]: [string, string]) => (a < b ? `${a}|${b}` : `${b}|${a}`);

/** Per ogni capo, i capi con cui non va abbinato. */
function bannedPartners(forbidden: [string, string][]): Map<string, Set<string>> {
  const map = new Map<string, Set<string>>();
  const add = (a: string, b: string) => {
    if (!map.has(a)) map.set(a, new Set());
    map.get(a)!.add(b);
  };
  for (const [a, b] of forbidden) {
    add(a, b);
    add(b, a);
  }
  return map;
}

/** Toglie a ripetizione i candidati vietati con tutti i capi di un altro ruolo; null se un ruolo resta vuoto. */
function arcConsistent(slots: Item[][], banned: Map<string, Set<string>>): Item[][] | null {
  let current = slots;
  for (let changed = true; changed; ) {
    if (current.some((s) => s.length === 0)) return null;
    changed = false;
    const previous = current;
    current = previous.map((slot, i) => {
      const kept = slot.filter((x) => {
        const partners = banned.get(x.id);
        return !partners || previous.every((other, j) => j === i || other.some((y) => !partners.has(y.id)));
      });
      if (kept.length !== slot.length) changed = true;
      return kept;
    });
  }
  return current.some((s) => s.length === 0) ? null : current;
}

/** Un capo per ruolo, nell'ordine dei ruoli, senza coppie vietate; null anche quando finiscono i nodi. */
function search(slots: Item[][], banned: Map<string, Set<string>>, budget: { nodes: number }): Item[] | null {
  const [first, ...rest] = slots;
  if (!first) return [];
  for (const candidate of first) {
    if (--budget.nodes < 0) return null;
    const partners = banned.get(candidate.id);
    const pruned = partners ? rest.map((s) => s.filter((i) => !partners.has(i.id))) : rest;
    if (pruned.some((s) => s.length === 0)) continue;
    const tail = search(pruned, banned, budget);
    if (tail) return [candidate, ...tail];
    if (budget.nodes < 0) return null;
  }
  return null;
}

/**
 * Il modello ha proposto solo outfit con coppie vietate: «componi» se c'è una combinazione che rispetta le
 * regole, «regole» se la ricerca completa dice che non ce n'è (sono le regole a bloccare), «generico» se si
 * è fermata al tetto senza trovarne (non si può dire che sia colpa delle regole).
 */
export function afterForbiddenOnly(combo: Combination): "componi" | "regole" | "generico" {
  if (combo.items) return "componi";
  return combo.truncated ? "generico" : "regole";
}

/**
 * L'outfit composto dal codice quando i capi adatti sono pochi: un top e un bottom, le scarpe se ci sono,
 * il capospalla se oggi è obbligatorio; per ogni ruolo il capo usato meno di recente che rispetta le regole
 * «Non abbinare» (vedi findCombination). Vuoto se nessuna combinazione le rispetta o se la ricerca si è
 * fermata al tetto senza trovarne.
 */
export function composeOutfit(
  eligible: Item[],
  rules: LayeringRules,
  forbidden: [string, string][] = [],
  rescuedIds: string[] = [],
): Item[] {
  return findCombination(eligible, rules, forbidden, rescuedIds).items ?? [];
}

// ---------------------------------------------------------------------------
// Regole «Non abbinare» (modifica 33, riferimento: Acloset)
// ---------------------------------------------------------------------------

/** Un tipo di capo: categoria più tipo (subcategory, normalizzato); tipo '' = tutta la categoria. */
export interface CategoryRef {
  category: Category;
  subcategory: string;
}

/** Una regola dell'utente: due capi precisi o due tipi di capo da non mettere mai nello stesso outfit. */
export type MismatchRule =
  | { kind: "capo"; items: [{ id: string }, { id: string }] }
  | { kind: "categoria"; categories: [CategoryRef, CategoryRef] };

/** Tipo di capo confrontabile: spazi ai lati tolti, minuscole, spazi singoli («Sandali  Bassi » → «sandali bassi»). */
export function normSub(value: string): string {
  return value.trim().toLocaleLowerCase("it").replace(/\s+/g, " ");
}

/** Lunghezza massima del tipo in una regola: i tipi più lunghi si confrontano sui primi 40 caratteri. */
export const MAX_RULE_SUBCATEGORY = 40;

/** Il tipo come si salva e si confronta nelle regole: normalizzato e al più 40 caratteri. */
export function subcategoryKey(value: string): string {
  return normSub(value).slice(0, MAX_RULE_SUBCATEGORY).trimEnd();
}

function matchesRef(item: Item, ref: CategoryRef): boolean {
  const sub = subcategoryKey(ref.subcategory);
  return item.category === ref.category && (sub === "" || subcategoryKey(item.subcategory) === sub);
}

/** Le coppie di capi di una regola tra i capi dati (ogni coppia ordinata, capi diversi). */
function rulePairs(items: Item[], rule: MismatchRule): [string, string][] {
  const ids = new Set(items.map((i) => i.id));
  if (rule.kind === "capo") {
    const [a, b] = rule.items;
    return ids.has(a.id) && ids.has(b.id) && a.id !== b.id ? [sortPair(a.id, b.id)] : [];
  }
  const [ra, rb] = rule.categories;
  const left = items.filter((i) => matchesRef(i, ra));
  const right = items.filter((i) => matchesRef(i, rb));
  return left.flatMap((x) => right.filter((y) => y.id !== x.id).map((y) => sortPair(x.id, y.id)));
}

const sortPair = (a: string, b: string): [string, string] => (a < b ? [a, b] : [b, a]);

/**
 * Le regole tradotte in coppie di ID del guardaroba, ordinate e senza doppioni: una regola di capo vale se
 * entrambi i capi esistono, una di categoria è il prodotto dei capi dei due tipi.
 */
export function expandForbidden(wardrobe: Item[], rules: MismatchRule[]): [string, string][] {
  const seen = new Map<string, [string, string]>();
  for (const rule of rules) {
    for (const pair of rulePairs(wardrobe, rule)) seen.set(pairKey(pair), pair);
  }
  return [...seen.values()];
}

/**
 * Le regole per il modello, una per riga e compatte: solo quelle che toccano almeno una coppia di capi
 * adatti a oggi. Capi: «idA + idB»; tipi: «shoes «sandali» + outerwear (tutti)».
 */
export function mismatchLines(rules: MismatchRule[], eligible: Item[]): string[] {
  const ref = (r: CategoryRef) => `${r.category} ${normSub(r.subcategory) ? `«${normSub(r.subcategory)}»` : "(tutti)"}`;
  const lines = rules
    .filter((rule) => rulePairs(eligible, rule).length > 0)
    .map((rule) =>
      rule.kind === "capo" ? `${rule.items[0].id} + ${rule.items[1].id}` : `${ref(rule.categories[0])} + ${ref(rule.categories[1])}`,
    );
  return [...new Set(lines)];
}

// ---------------------------------------------------------------------------
// Varietà (modifica 8, riferimenti: Shimmer Strip, Stylebook, Cladwell)
// ---------------------------------------------------------------------------

/** Utilizzi di un capo fino a oggi: giorno dell'ultimo (YYYY-MM-DD, null = mai registrato), giorni d'uso negli ultimi 30 e 90. */
export interface ItemWearStats {
  lastWorn: string | null;
  uses30: number;
  uses90: number;
}

/** Categorie della base dell'outfit, su cui si controllano i capi di ieri e le combinazioni recenti. */
export const VARIETY_CATEGORIES: ReadonlySet<Category> = new Set(["top", "bottom", "dress"]);

/** Giorni indietro in cui una combinazione già indossata viene segnalata. */
export const RECENT_COMBINATION_DAYS = 14;

/** Un giorno della memoria degli utilizzi: tutti i capi del giorno e, se registrati, i look interi (modifica 4). */
export interface VarietyDay {
  date: string;
  itemIds: string[];
  looks?: { itemIds: string[] }[];
}

/**
 * Le combinazioni indossate in un giorno, per le combinazioni recenti (modifica 8 con i look salvati).
 * Senza look è l'insieme dei capi del giorno. Con i look è ogni look intero, più i capi confermati a
 * parte (fuori da ogni look) come un'altra combinazione: così un look di giorno e uno di sera non
 * formano una combinazione mista che non è mai stata indossata. Un capo confermato a parte e anche in
 * un look conta solo nel look (lo storico del giorno non distingue le due conferme).
 */
export function wornCombinations(day: VarietyDay): string[][] {
  const looks = (day.looks ?? []).map((l) => l.itemIds).filter((ids) => ids.length > 0);
  if (looks.length === 0) return [day.itemIds];
  const inLooks = new Set(looks.flat());
  const direct = day.itemIds.filter((id) => !inLooks.has(id));
  return direct.length > 0 ? [...looks, direct] : looks;
}

/** Giorno YYYY-MM-DD più `days` giorni. */
export function addDays(day: string, days: number): string {
  return new Date(Date.parse(`${day}T00:00:00Z`) + days * 86_400_000).toISOString().slice(0, 10);
}

/** Il giorno di calendario (YYYY-MM-DD) di un istante nel fuso indicato; fuso non valido: Europe/Rome. */
export function dayAt(ms: number, timezone: string): string {
  const format = (timeZone: string) =>
    new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date(ms));
  try {
    return format(timezone);
  } catch {
    return format("Europe/Rome");
  }
}

/** Il giorno di calendario (YYYY-MM-DD) di adesso nel fuso indicato, spostato di `offset` giorni. */
export function localDay(timezone: string, offset = 0): string {
  const day = dayAt(Date.now(), timezone);
  return offset ? addDays(day, offset) : day;
}

/**
 * Il giorno dell'occasione, se non è adesso: quello della finestra meteo (ora del luogo) oppure, senza
 * previsione, quello di `at` nel fuso del luogo o dell'utente. null = oggi.
 */
export function occasionDay(weather: WeatherSummary | null, at: string | undefined, timezone: string): string | null {
  const event = weather?.event;
  if (event) return event.source === "adesso" ? null : event.start.slice(0, 10);
  const ms = at ? Date.parse(at) : NaN;
  return Number.isNaN(ms) ? null : dayAt(ms, weather?.timezone ?? timezone);
}

/** «oggi», «ieri» o «il 25 novembre». */
function dayLabel(day: string, today: string): string {
  if (day === today) return "oggi";
  if (day === addDays(today, -1)) return "ieri";
  const date = new Date(`${day}T00:00:00Z`);
  return `il ${date.toLocaleDateString("it-IT", { day: "numeric", month: "long", timeZone: "UTC" })}`;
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
  | "coppia_vietata"
  | "ripetuto_ieri"
  | "ieri_senza_alternativa"
  | "combinazione_recente";

export interface OutfitProblem {
  code: ProblemCode;
  /** Per l'utente: seconda persona, senza ID. */
  message: string;
  /** Per il secondo tentativo del modello: con gli ID. */
  modelMessage: string;
  itemIds?: string[];
  severity: "errore" | "avviso";
}

export interface ValidationContext {
  /** Tutto il guardaroba dell'utente. */
  wardrobe: Item[];
  /** I capi adatti a oggi (quelli passati a Gemini). */
  eligible: Item[];
  rules: LayeringRules;
  /** ID ammessi in deroga: se sono gli unici della categoria, scarpe e capospalla mancanti sono solo avvisi. */
  rescuedIds?: string[];
  /** Coppie di ID da non abbinare, dalle regole «Non abbinare» dell'utente (vedi expandForbidden). */
  forbiddenPairs?: [string, string][];
  /**
   * Memoria degli utilizzi per i controlli di varietà: oggi (giorno locale), il giorno dell'occasione
   * (`day`, se non è oggi: «ieri» diventa il giorno prima dell'occasione) e i giorni registrati.
   */
  variety?: { today: string; day?: string; history: VarietyDay[] };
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

/** Quanti capi della stessa categoria può avere un outfit. */
function categoryLimit(category: Category, rules: LayeringRules): number {
  if (category === "accessory") return Infinity;
  if (category === "top") return rules.strati ? 2 : 1;
  return 1;
}

const named = (items: Item[]) => items.map((i) => `«${i.name}»`).join(", ");
const withIds = (items: Item[]) => items.map((i) => `"${i.name}" [${i.id}]`).join(", ");

/**
 * Struttura dell'outfit (riferimento: Shimmer Strip): abito oppure top + bottom, al massimo un capo per
 * categoria (accessori liberi, 2 top se servono strati), scarpe se l'armadio ne ha di adatte, capospalla
 * quando è obbligatorio e ce n'è uno adatto; ogni capo deve esistere ed essere adatto al meteo di oggi.
 */
export function validateOutfit(itemIds: string[], ctx: ValidationContext): OutfitCheck {
  const byId = new Map(ctx.wardrobe.map((i) => [i.id, i]));
  const eligibleIds = new Set(ctx.eligible.map((i) => i.id));
  const problems: OutfitProblem[] = [];
  const add =
    (severity: OutfitProblem["severity"]) =>
    (code: ProblemCode, message: string, modelMessage: string, itemIds?: string[]) =>
      problems.push({ code, message, modelMessage, severity, ...(itemIds ? { itemIds } : {}) });
  const error = add("errore");
  const warning = add("avviso");
  const rescued = new Set(ctx.rescuedIds ?? []);
  /** Gli unici capi adatti della categoria sono ammessi in deroga: se mancano è solo un avviso. */
  const onlyRescued = (category: Category) =>
    ctx.eligible.filter((i) => i.category === category).every((i) => rescued.has(i.id));

  const items: Item[] = [];
  let inventedIds = 0;
  for (const id of new Set(itemIds)) {
    const item = byId.get(id);
    if (!item) {
      inventedIds++;
      error(
        "id_inventato",
        "Un capo proposto non è nel tuo armadio ed è stato tolto.",
        `L'ID "${id}" non esiste nel guardaroba dell'utente.`,
        [id],
      );
      continue;
    }
    items.push(item);
    if (eligibleIds.has(id)) continue;
    if (item.category === "outerwear" && ctx.rules.outerwear === "escluso") {
      error(
        "capospalla_escluso",
        `«${item.name}» è un capospalla: con ${formatTemp(ctx.rules)} non serve.`,
        `${withIds([item])} è un capospalla: con ${formatTemp(ctx.rules)} va escluso.`,
        [id],
      );
    } else {
      error(
        "capo_non_adatto",
        `«${item.name}» non è adatto al meteo ${ctx.rules.occasione ? "dell'occasione" : "di oggi"}.`,
        `${withIds([item])} (calore ${item.warmth}) non rispetta le regole del contesto ` +
          `(calore tra ${ctx.rules.warmthMin} e ${ctx.rules.warmthMax}).`,
        [id],
      );
    }
  }

  const of = (category: Category) => items.filter((i) => i.category === category);

  if (!has(items, "dress") && !(has(items, "top") && has(items, "bottom"))) {
    error(
      "manca_base",
      "Manca la base: serve un abito oppure un capo sopra e uno sotto.",
      "Manca la base dell'outfit: serve un abito oppure un top e un bottom.",
    );
  }
  if (has(items, "dress") && has(items, "bottom")) {
    error(
      "abito_con_bottom",
      "Un abito non si abbina a pantaloni o gonne.",
      `Un abito non va con un bottom (${withIds(of("bottom"))}): usa l'abito da solo, al più con un top.`,
      of("bottom").map((i) => i.id),
    );
  }
  for (const category of Object.keys(CATEGORY_LABELS) as Category[]) {
    const list = of(category);
    const limit = categoryLimit(category, ctx.rules);
    if (list.length > limit) {
      error(
        "doppione",
        `Troppi capi dello stesso tipo («${CATEGORY_LABELS[category]}»): ${named(list)}.`,
        `Troppi capi della categoria ${category}: ${withIds(list)}; al massimo ${limit}.`,
        list.map((i) => i.id),
      );
    }
  }
  if (!has(items, "shoes") && has(ctx.eligible, "shoes")) {
    if (onlyRescued("shoes")) {
      warning(
        "mancano_scarpe",
        `Senza scarpe: nessuna delle tue è adatta ${forWhen(ctx.rules)}.`,
        "Mancano le scarpe: quelle del guardaroba sono ammesse solo in deroga.",
      );
    } else {
      error("mancano_scarpe", "Mancano le scarpe.", "Mancano le scarpe: nel guardaroba ce ne sono di adatte.");
    }
  }
  if (ctx.rules.outerwear === "obbligatorio" && !has(items, "outerwear") && has(ctx.eligible, "outerwear")) {
    if (onlyRescued("outerwear")) {
      warning(
        "manca_capospalla",
        `Senza capospalla: nessuno dei tuoi è adatto ${forWhen(ctx.rules)}.`,
        "Manca il capospalla: quello del guardaroba è ammesso solo in deroga.",
      );
    } else {
      error(
        "manca_capospalla",
        ctx.rules.occasione ? "Per l'occasione serve un capospalla." : "Oggi serve un capospalla.",
        "Serve un capospalla e nel guardaroba ce n'è uno adatto.",
      );
    }
  }
  const ids = new Set(items.map((i) => i.id));
  for (const [a, b] of ctx.forbiddenPairs ?? []) {
    if (ids.has(a) && ids.has(b)) {
      const pair = [byId.get(a)!, byId.get(b)!];
      error("coppia_vietata", `${named(pair)} non vanno abbinati.`, `${withIds(pair)} non vanno abbinati.`, [a, b]);
    }
  }

  if (ctx.variety) {
    const { today, history } = ctx.variety;
    const day = ctx.variety.day ?? today;
    const banned = new Set((ctx.forbiddenPairs ?? []).map(pairKey));
    const before = addDays(day, -1);
    // «ieri» per un'occasione di oggi, «oggi» per una di domani, altrimenti «il giorno prima».
    const beforeLabel = day === today ? "ieri" : before === today ? "oggi" : "il giorno prima";
    const beforeForModel = day === today ? "ieri" : `il giorno prima dell'occasione (${before})`;
    const wornBefore = new Set(history.filter((d) => d.date === before).flatMap((d) => d.itemIds));
    const level = (i: Item) => FORMALITY.indexOf(i.formality);

    // Un capo della base messo il giorno prima: se c'è un'alternativa adatta della stessa categoria (non
    // messa anch'essa il giorno prima, non in deroga, non già nell'outfit, con formalità entro ±1, senza
    // coppie vietate col resto) si propone quella col calore più vicino e, a parità, la meno usata di
    // recente; altrimenti si spiega perché resta.
    for (const item of items) {
      if (!VARIETY_CATEGORIES.has(item.category) || !wornBefore.has(item.id)) continue;
      const rest = items.filter((i) => i.id !== item.id);
      const others = ctx.eligible.filter((i) => i.category === item.category && !ids.has(i.id) && !rescued.has(i.id));
      const notWorn = others.filter((i) => !wornBefore.has(i.id));
      const similar = notWorn.filter((i) => Math.abs(level(i) - level(item)) <= 1);
      const fitting = similar.filter((alt) => rest.every((r) => !banned.has(pairKey([alt.id, r.id]))));
      const alt = byClosestWarmth(fitting, item)[0];
      const label = `«${CATEGORY_LABELS[item.category]}»`;
      const start = `Hai messo «${item.name}» ${beforeLabel}`;
      if (alt) {
        warning(
          "ripetuto_ieri",
          `${start}: in alternativa c'è «${alt.name}».`,
          `${withIds([item])} è stato indossato ${beforeForModel}: sostituiscilo con un capo della stessa categoria, ` +
            `es. ${withIds([alt])}, salvo richiesta esplicita dell'utente.`,
          [item.id, alt.id],
        );
        continue;
      }
      const why =
        others.length === 0
          ? `è l'unico capo ${label} adatto ${forWhen(ctx.rules)}`
          : notWorn.length === 0
            ? `anche gli altri capi ${label} adatti li hai messi ${beforeLabel}`
            : similar.length === 0
              ? `gli altri capi ${label} adatti ${forWhen(ctx.rules)} hanno uno stile troppo diverso`
              : `è l'unico capo ${label} adatto ${forWhen(ctx.rules)} che si abbina con il resto`;
      warning(
        "ieri_senza_alternativa",
        `${start}, ma ${why}.`,
        `${withIds([item])} è stato indossato ${beforeForModel}, ma non ha alternative adatte nella stessa categoria.`,
        [item.id],
      );
    }

    // La stessa base (almeno 2 capi) già indossata nei 14 giorni fino all'occasione, tutta nello stesso look
    // (o tra i capi del giorno, se quel giorno non ha look): si segnala il giorno più recente.
    const base = items.filter((i) => VARIETY_CATEGORIES.has(i.category));
    if (base.length >= 2) {
      const from = addDays(day, -RECENT_COMBINATION_DAYS);
      const sameBase = (d: VarietyDay) => wornCombinations(d).some((ids) => base.every((i) => ids.includes(i.id)));
      const worn = history
        .filter((d) => d.date >= from && d.date <= day && sameBase(d))
        .sort((a, b) => b.date.localeCompare(a.date))[0];
      if (worn) {
        const when = dayLabel(worn.date, today);
        warning(
          "combinazione_recente",
          `Questa combinazione l'hai già indossata ${when}.`,
          `La combinazione ${withIds(base)} è già stata indossata ${when}.`,
          base.map((i) => i.id),
        );
      }
    }
  }

  return { ok: !problems.some((p) => p.severity === "errore"), items, problems, inventedIds };
}

/**
 * Testo per il secondo tentativo: gli errori di ogni outfit da correggere, più i capi di ieri che hanno
 * un'alternativa (ripetuto_ieri), spiegati al modello con gli ID. Le combinazioni recenti restano solo avvisi.
 */
export function correctionPrompt(invalid: { title: string; problems: OutfitProblem[] }[]): string {
  const toFix = (p: OutfitProblem) => p.severity === "errore" || p.code === "ripetuto_ieri";
  const lines = invalid.map((o) => `- «${o.title}»: ${o.problems.filter(toFix).map((p) => p.modelMessage).join(" ")}`);
  return (
    "Alcuni outfit della tua risposta precedente non rispettano le regole:\n" +
    `${lines.join("\n")}\n\n` +
    "Restituisci di nuovo la risposta completa correggendo questi outfit: usa solo ID presenti nel guardaroba, " +
    "un abito oppure top + bottom, al massimo un capo per categoria (tranne gli accessori; 2 top solo se servono " +
    "strati), le scarpe se ce ne sono e le regole nel contesto, e nessuna coppia vietata dall'utente. " +
    "Scrivi la reply come prima risposta all'utente, senza citare questa correzione."
  );
}
