import type { Category, Item } from "../domain.js";
import { recordAiSkip, trackAi } from "../repositories/aiEvents.js";
import { listItems } from "../repositories/items.js";
import { listRules } from "../repositories/mismatchRules.js";
import { listWearHistory } from "../repositories/wearHistory.js";
import { suggestOutfits, type OutfitRequest, type OutfitResponse } from "./ai.js";
import {
  composeOutfit,
  correctionPrompt,
  coverage,
  expandForbidden,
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

const RULES_BLOCKED_REPLY =
  "Non sono riuscito a comporre un outfit che rispetti le tue regole «Non abbinare»: " +
  "ricontrollale o descrivi l'occasione in un altro modo.";

/**
 * The stylist for one user, shared by POST /outfits/suggest and the MCP tool suggest_outfit:
 * wardrobe, wear memory and weather → rules and coverage in code → Gemini → each outfit checked in code
 * (one corrective retry if some fail) → outfits made only of the user's own garments.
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
  const weather = req.location
    ? await getWeather(req.location.lat, req.location.lon, { at: req.at, text: req.message, previousText })
    : null;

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
    const composed = composeOutfit(cov.eligible, cov.rules, forbidden, cov.rescuedIds);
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

  const wearHistory = await listWearHistory(userId);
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
  };

  // Never trust the model: every outfit is checked in code (existing IDs, structure, today's rules).
  const ask = (r: OutfitRequest) => async () => checked(await suggestOutfits(r), ctx);
  let chosen = await trackAi(userId, "outfit", ask(request), metrics);
  const invalid = chosen.response.outfits
    .map((o, i) => ({ title: o.title, problems: chosen.checks[i]!.problems }))
    .filter((_, i) => !chosen.checks[i]!.ok);

  if (invalid.length > 0) {
    // Un solo secondo tentativo, con gli errori spiegati al modello; se fallisce, per qualunque motivo,
    // resta il primo. Vince chi ha più outfit validi, poi più outfit mostrabili; a parità il secondo.
    try {
      const correction = { previous: chosen.response, text: correctionPrompt(invalid) };
      const second = await trackAi(userId, "outfit", ask({ ...request, correction }), (c) => ({
        retry: true,
        ...metrics(c),
      }));
      if (second.valid > chosen.valid || (second.valid === chosen.valid && second.shown >= chosen.shown)) {
        chosen = second;
      }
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
    }))
    .sort((a, b) => Number(b.complete) - Number(a.complete))
    .slice(0, 3);

  // Il modello aveva proposto outfit ma nessuno è rimasto: la sua reply li annuncerebbe a vuoto.
  const emptied = chosen.response.outfits.length > 0 && outfits.length === 0;
  const rulesBlocked = emptied && forbiddenOutfits > 0;
  const reply = rulesBlocked
    ? RULES_BLOCKED_REPLY
    : emptied
      ? "Non sono riuscito a comporre un outfit con i capi del tuo armadio: riprova descrivendo l'occasione in un altro modo."
      : chosen.response.reply;

  return { reply: [reply, ...cov.warnings].join(" "), outfits, weather, missingCategories: [], rulesBlocked };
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
  /** Outfit con almeno un capo dell'armadio e senza coppie vietate (quelli che si possono mostrare). */
  shown: number;
}

function checked(response: OutfitResponse, ctx: ValidationContext): Checked {
  const checks = response.outfits.map((o) => validateOutfit(o.item_ids, ctx));
  return {
    response,
    checks,
    valid: checks.filter((c) => c.ok).length,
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
