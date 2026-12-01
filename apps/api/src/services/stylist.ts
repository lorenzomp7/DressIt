import type { Category, Item } from "../domain.js";
import { recordAiSkip, trackAi } from "../repositories/aiEvents.js";
import { listItems } from "../repositories/items.js";
import { listRules } from "../repositories/mismatchRules.js";
import { listWearHistory } from "../repositories/wearHistory.js";
import { listWearStats } from "../repositories/wearStats.js";
import { suggestOutfits, type OutfitRequest, type OutfitResponse } from "./ai.js";
import {
  addDays,
  composeOutfit,
  correctionPrompt,
  coverage,
  afterForbiddenOnly,
  expandForbidden,
  findCombination,
  localDay,
  occasionDay,
  mismatchLines,
  validateOutfit,
  type OutfitCheck,
  type OutfitProblem,
  type ValidationContext,
} from "./outfitRules.js";
import { getWeather, type WeatherSummary } from "./weather.js";

export interface StylistRequest {
  message: string;
  history: { role: "user" | "assistant"; content: string }[];
  location?: { lat: number; lon: number };
  timezone: string;
  at?: string;
}

export interface SuggestedOutfit {
  title: string;
  explanation: string;
  missingPiece: string | null;
  items: Item[];
  /** false se l'outfit non ha passato il controllo nel codice: niente «Indosso questo oggi». */
  complete: boolean;
  /** Errori trovati dal controllo, in italiano (solo se l'outfit è incompleto). */
  problems: string[];
  /** Avvisi non bloccanti sull'outfit (es. senza scarpe perché nessuna è adatta). */
  warnings: string[];
}

export interface StylistResult {
  reply: string;
  outfits: SuggestedOutfit[];
  weather: WeatherSummary | null;
  /** Categorie da aggiungere quando i capi adatti sono pochi (proposta composta nel codice o nessuna). */
  missingCategories: Category[];
  /** Le regole «Non abbinare» dell'utente hanno impedito ogni proposta: la reply invita a ricontrollarle. */
  rulesBlocked: boolean;
}

/** Reply quando non resta nessun outfit e non si può dire che sia colpa delle regole. */
const GENERIC_EMPTY_REPLY =
  "Non sono riuscito a comporre un outfit con i capi del tuo armadio: riprova descrivendo l'occasione in un altro modo.";

/** Reply quando le proposte del modello sono state scartate e l'outfit lo compone il codice. */
const COMPOSED_REPLY = "Ti propongo una combinazione con i capi adatti che non metti da più tempo.";

const RULES_BLOCKED_REPLY =
  "Non sono riuscito a comporre un outfit che rispetti le tue regole «Non abbinare»: " +
  "ricontrollale o descrivi l'occasione in un altro modo.";

/**
 * The stylist for one user, shared by POST /outfits/suggest and the MCP tool suggest_outfit:
 * wardrobe, wear memory and weather → rules and coverage in code → Gemini → each outfit checked in code
 * (one corrective retry if some fail, or if every complete outfit repeats a garment worn yesterday that has
 * an alternative) → outfits made only of the user's own garments, never with a pair the user forbade.
 * With too few suitable garments there is no Gemini call (see coverage()).
 * AiError from the model propagates to the caller.
 */
export async function suggestForUser(userId: string, req: StylistRequest): Promise<StylistResult> {
  const [wardrobe, mismatchRules] = await Promise.all([listItems(userId), listRules(userId)]);
  if (wardrobe.length === 0) {
    return {
      reply: "Il tuo guardaroba è ancora vuoto! Fotografa qualche capo e poi chiedimi un outfit.",
      outfits: [],
      weather: null,
      missingCategories: [],
      rulesBlocked: false,
    };
  }

  // Keep the most recent turns, and make sure the conversation starts with a user turn.
  let history = req.history.slice(-12);
  while (history[0]?.role === "assistant") history = history.slice(1);

  const previousText = req.history.findLast((m) => m.role === "user")?.content;
  // «Oggi» per la varietà nel fuso dell'utente (non validato dalla rotta: ripiego su Europe/Rome).
  const today = localDay(req.timezone);
  const [weather, wearHistory, wearStats] = await Promise.all([
    req.location
      ? getWeather(req.location.lat, req.location.lon, { at: req.at, text: req.message, previousText })
      : Promise.resolve(null),
    listWearHistory(userId),
    listWearStats(userId, today),
  ]);
  const day = occasionDay(weather, req.at, req.timezone) ?? today;

  // Regole di calore e capospalla nel codice: a Gemini arriva solo il guardaroba adatto a oggi.
  // Sotto 2 top e 2 bottom (e nessun abito) non si paga una chiamata: con almeno un top e un bottom
  // il codice compone l'unico outfit possibile, altrimenti si dice cosa aggiungere.
  // Le regole «Non abbinare» diventano coppie di ID: valgono nella copertura, nell'outfit composto e nel controllo.
  const forbidden = expandForbidden(wardrobe, mismatchRules);
  const cov = coverage(wardrobe, weather, undefined, forbidden);
  const ctx: ValidationContext = {
    wardrobe,
    eligible: cov.eligible,
    rules: cov.rules,
    rescuedIds: cov.rescuedIds,
    forbiddenPairs: forbidden,
    // Varietà nel codice (modifica 8): capi del giorno prima con un'alternativa e combinazioni dei 14 giorni
    // prima; con un'occasione futura si conta dal suo giorno («ieri» = il giorno prima dell'occasione).
    variety: { today, day, history: wearHistory },
  };
  if (!cov.ok) {
    await recordAiSkip(userId, cov.rulesBlocked ? "regole" : cov.missing.join(","));
    if (!cov.possible) {
      return {
        reply: [cov.message!, ...cov.warnings].join(" "),
        outfits: [],
        weather,
        missingCategories: cov.missing,
        rulesBlocked: cov.rulesBlocked,
      };
    }
    // Sceglie già i capi meno usati di recente: se resta un capo di ieri, l'avviso lo spiega.
    const composed = composeOutfit(cov.eligible, cov.rules, forbidden, cov.rescuedIds);
    if (composed.length === 0) {
      // Ricerca fermata al tetto senza una combinazione: meglio nessuna proposta che una che viola le regole.
      return { reply: [cov.message!, ...cov.warnings].join(" "), outfits: [], weather, missingCategories: cov.missing, rulesBlocked: false };
    }
    const check = validateOutfit(composed.map((i) => i.id), ctx);
    const outfit: SuggestedOutfit = {
      title: "Proposta con pochi capi",
      explanation: `Tra i capi adatti ho scelto quelli che non metti da più tempo: ${check.items.map((i) => i.name).join(", ")}.`,
      // Cosa aggiungere lo dice già la reply: l'outfit in sé è completo.
      missingPiece: null,
      items: check.items,
      complete: check.ok,
      problems: userMessages(check, "errore"),
      warnings: userMessages(check, "avviso"),
    };
    return {
      reply: [cov.message!, ...cov.warnings].join(" "),
      outfits: [outfit],
      weather,
      missingCategories: cov.missing,
      rulesBlocked: false,
    };
  }

  const eligibleIds = new Set(cov.eligible.map((i) => i.id));
  const before = addDays(day, -1);
  const request: OutfitRequest = {
    message: req.message,
    history,
    wardrobe: cov.eligible,
    weather,
    timezone: req.timezone,
    wearHistory,
    rules: cov.rules,
    rescuedIds: cov.rescuedIds,
    mismatch: mismatchLines(mismatchRules, cov.eligible),
    wearStats,
    dayBefore: {
      text: day === today ? "Capi indossati ieri" : `Capi indossati il giorno prima dell'occasione (${before === today ? "oggi" : before})`,
      itemIds: wearHistory.find((d) => d.date === before)?.itemIds.filter((id) => eligibleIds.has(id)) ?? [],
    },
  };

  // Never trust the model: every outfit is checked in code (existing IDs, structure, today's rules).
  const ask = (r: OutfitRequest) => async () => checked(await suggestOutfits(r), ctx);
  let chosen = await trackAi(userId, "outfit", ask(request), metrics);
  const first = chosen;
  const hasErrors = first.checks.some((c) => !c.ok);
  // Varietà: si chiede un'alternativa solo se nessun outfit completo è «fresco» (senza capi di ieri
  // sostituibili) ma ce n'è uno completo con un capo di ieri; altrimenti bastano gli avvisi.
  const needsVariety = first.fresh === 0 && first.checks.some((c) => c.ok && repeatsYesterday(c));

  if (hasErrors || needsVariety) {
    // Un solo secondo tentativo, con errori e capi di ieri spiegati al modello; se fallisce, per qualunque
    // motivo, resta il primo. Vince chi ha più outfit validi, poi più freschi, poi più mostrabili; a parità il secondo.
    const toFix = first.response.outfits
      .map((o, i) => ({ title: o.title, problems: first.checks[i]!.problems, check: first.checks[i]! }))
      .filter(({ check }) => !check.ok || repeatsYesterday(check));
    const detail = [
      toFix.some(({ check }) => !check.ok) && "errori",
      toFix.some(({ check }) => repeatsYesterday(check)) && "varieta",
    ]
      .filter(Boolean)
      .join("+");
    try {
      const correction = { previous: first.response, text: correctionPrompt(toFix) };
      const second = await trackAi(userId, "outfit", ask({ ...request, correction }), (c) => ({
        retry: true,
        detail,
        ...metrics(c),
      }));
      const score = (c: Checked) => [c.valid, c.fresh, c.shown];
      if (compareScores(score(second), score(first)) >= 0) chosen = second;
    } catch (err) {
      console.error("secondo tentativo dello stylist non riuscito, resta il primo", err);
    }
  }

  // Un outfit con una coppia vietata dall'utente non si mostra nemmeno come incompleto.
  const forbiddenOutfits = chosen.checks.filter(violatesRules).length;
  const outfits = chosen.response.outfits
    .map((o, i) => ({ o, check: chosen.checks[i]! }))
    .filter(({ check }) => check.items.length > 0 && !violatesRules(check))
    .map(({ o, check }) => ({
      title: o.title,
      explanation: o.explanation,
      missingPiece: o.missing_piece || null,
      items: check.items,
      complete: check.ok,
      problems: userMessages(check, "errore"),
      warnings: userMessages(check, "avviso"),
      repeated: repeatsYesterday(check),
    }))
    // Prima i completi, poi quelli senza capi di ieri sostituibili.
    .sort((a, b) => Number(b.complete) - Number(a.complete) || Number(a.repeated) - Number(b.repeated))
    .slice(0, 3)
    .map(({ repeated: _, ...o }) => o);

  // Il modello aveva proposto outfit ma nessuno è rimasto: la sua reply li annuncerebbe a vuoto.
  const emptied = chosen.response.outfits.length > 0 && outfits.length === 0;
  if (emptied && forbiddenOutfits > 0) {
    // Solo coppie vietate, ma la copertura dice che le regole lasciano combinazioni: la compone il codice,
    // senza altre chiamate. rulesBlocked solo se la ricerca completa non ne trova nessuna; se si ferma al
    // tetto, messaggio generico.
    const combo = findCombination(cov.eligible, cov.rules, forbidden, cov.rescuedIds);
    const outcome = afterForbiddenOnly(combo);
    if (outcome !== "componi") {
      const rulesBlocked = outcome === "regole";
      const reply = rulesBlocked ? RULES_BLOCKED_REPLY : GENERIC_EMPTY_REPLY;
      return { reply: [reply, ...cov.warnings].join(" "), outfits: [], weather, missingCategories: [], rulesBlocked };
    }
    const check = validateOutfit(combo.items!.map((i) => i.id), ctx);
    const outfit: SuggestedOutfit = {
      title: "Proposta con i capi meno usati",
      explanation: `Tra i capi adatti ho scelto quelli che non metti da più tempo: ${check.items.map((i) => i.name).join(", ")}.`,
      missingPiece: null,
      items: check.items,
      complete: check.ok,
      problems: userMessages(check, "errore"),
      warnings: userMessages(check, "avviso"),
    };
    return { reply: [COMPOSED_REPLY, ...cov.warnings].join(" "), outfits: [outfit], weather, missingCategories: [], rulesBlocked: false };
  }
  const reply = emptied ? GENERIC_EMPTY_REPLY : chosen.response.reply;

  return { reply: [reply, ...cov.warnings].join(" "), outfits, weather, missingCategories: [], rulesBlocked: false };
}

/** L'outfit ha un capo di ieri che ha un'alternativa adatta (modifica 8). */
function repeatsYesterday(check: OutfitCheck): boolean {
  return check.problems.some((p) => p.code === "ripetuto_ieri");
}

/** Confronto lessicografico di due punteggi: positivo se il primo è migliore. */
function compareScores(a: number[], b: number[]): number {
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return a[i]! - b[i]!;
  return 0;
}

/** L'outfit mette insieme una coppia vietata dalle regole «Non abbinare». */
function violatesRules(check: OutfitCheck): boolean {
  return check.problems.some((p) => p.code === "coppia_vietata");
}

/** I testi per l'utente di una gravità, senza ripetizioni (es. più ID inventati). */
function userMessages(check: OutfitCheck, severity: OutfitProblem["severity"]): string[] {
  return [...new Set(check.problems.filter((p) => p.severity === severity).map((p) => p.message))];
}

interface Checked {
  response: OutfitResponse;
  checks: OutfitCheck[];
  /** Outfit che hanno passato il controllo. */
  valid: number;
  /** Outfit validi senza capi di ieri sostituibili. */
  fresh: number;
  /** Outfit con almeno un capo dell'armadio e senza coppie vietate (quelli che si possono mostrare). */
  shown: number;
}

function checked(response: OutfitResponse, ctx: ValidationContext): Checked {
  const checks = response.outfits.map((o) => validateOutfit(o.item_ids, ctx));
  return {
    response,
    checks,
    valid: checks.filter((c) => c.ok).length,
    fresh: checks.filter((c) => c.ok && !repeatsYesterday(c)).length,
    shown: checks.filter((c) => c.items.length > 0 && !violatesRules(c)).length,
  };
}

/** ID inventati e outfit scartati di una risposta, per ai_events e il pannello admin. */
function metrics(c: Checked | undefined) {
  if (!c) return {};
  return {
    inventedIds: c.checks.reduce((n, check) => n + check.inventedIds, 0),
    rejectedOutfits: c.checks.length - c.valid,
  };
}
