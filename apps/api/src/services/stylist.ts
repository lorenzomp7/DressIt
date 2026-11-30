import type { Category, Item } from "../domain.js";
import { recordAiSkip, trackAi } from "../repositories/aiEvents.js";
import { listItems } from "../repositories/items.js";
import { listWearHistory } from "../repositories/wearHistory.js";
import { AiError, suggestOutfits, type OutfitRequest, type OutfitResponse } from "./ai.js";
import { correctionPrompt, coverage, validateOutfit, type OutfitCheck, type ValidationContext } from "./outfitRules.js";
import { getWeather, type WeatherSummary } from "./weather.js";

export interface StylistRequest {
  message: string;
  history: { role: "user" | "assistant"; content: string }[];
  location?: { lat: number; lon: number };
  timezone: string;
}

export interface SuggestedOutfit {
  title: string;
  explanation: string;
  missingPiece: string | null;
  items: Item[];
  /** false se l'outfit non ha passato il controllo nel codice: niente «Indosso questo oggi». */
  complete: boolean;
  /** Problemi trovati dal controllo, in italiano. */
  problems: string[];
}

export interface StylistResult {
  reply: string;
  outfits: SuggestedOutfit[];
  weather: WeatherSummary | null;
  /** Categorie da aggiungere quando lo stylist non ha potuto proporre nulla (copertura insufficiente). */
  missingCategories: Category[];
}

/**
 * The stylist for one user, shared by POST /outfits/suggest and the MCP tool suggest_outfit:
 * wardrobe, wear memory and weather → rules and coverage in code → Gemini → each outfit checked in code
 * (one corrective retry if some fail) → outfits made only of the user's own garments.
 * AiError from the model propagates to the caller.
 */
export async function suggestForUser(userId: string, req: StylistRequest): Promise<StylistResult> {
  const wardrobe = await listItems(userId);
  if (wardrobe.length === 0) {
    return {
      reply: "Il tuo guardaroba è ancora vuoto! Fotografa qualche capo e poi chiedimi un outfit.",
      outfits: [],
      weather: null,
      missingCategories: [],
    };
  }

  // Keep the most recent turns, and make sure the conversation starts with a user turn.
  let history = req.history.slice(-12);
  while (history[0]?.role === "assistant") history = history.slice(1);

  const weather = req.location ? await getWeather(req.location.lat, req.location.lon) : null;

  // Regole di calore e capospalla nel codice: a Gemini arriva solo il guardaroba adatto a oggi,
  // e se non basta per un outfit si risponde subito, senza pagare una chiamata.
  const cov = coverage(wardrobe, weather);
  if (!cov.ok) {
    await recordAiSkip(userId, cov.missing.join(","));
    return { reply: cov.message!, outfits: [], weather, missingCategories: cov.missing };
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
  };
  const ctx: ValidationContext = { wardrobe, eligible: cov.eligible, rules: cov.rules };

  // Never trust the model: every outfit is checked in code (existing IDs, structure, today's rules).
  const ask = (r: OutfitRequest) => async () => checked(await suggestOutfits(r), ctx);
  let chosen = await trackAi(userId, "outfit", ask(request), metrics);
  const invalid = chosen.response.outfits
    .map((o, i) => ({ title: o.title, problems: chosen.checks[i]!.problems }))
    .filter((_, i) => !chosen.checks[i]!.ok);

  if (invalid.length > 0) {
    // Un solo secondo tentativo, con gli errori spiegati al modello; se fallisce resta il primo.
    try {
      const correction = { previous: chosen.response, text: correctionPrompt(invalid) };
      const second = await trackAi(userId, "outfit", ask({ ...request, correction }), (c) => ({
        retry: true,
        ...metrics(c),
      }));
      if (second.valid >= chosen.valid) chosen = second;
    } catch (err) {
      if (!(err instanceof AiError)) throw err;
    }
  }

  const outfits = chosen.response.outfits
    .map((o, i) => ({
      title: o.title,
      explanation: o.explanation,
      missingPiece: o.missing_piece || null,
      items: chosen.checks[i]!.items,
      complete: chosen.checks[i]!.ok,
      problems: chosen.checks[i]!.problems.map((p) => p.message),
    }))
    .filter((o) => o.items.length > 0)
    .slice(0, 3);

  return { reply: [chosen.response.reply, ...cov.warnings].join(" "), outfits, weather, missingCategories: [] };
}

interface Checked {
  response: OutfitResponse;
  checks: OutfitCheck[];
  /** Outfit che hanno passato il controllo. */
  valid: number;
}

function checked(response: OutfitResponse, ctx: ValidationContext): Checked {
  const checks = response.outfits.map((o) => validateOutfit(o.item_ids, ctx));
  return { response, checks, valid: checks.filter((c) => c.ok).length };
}

/** ID inventati e outfit scartati di una risposta, per ai_events e il pannello admin. */
function metrics(c: Checked | undefined) {
  if (!c) return {};
  return {
    inventedIds: c.checks.reduce((n, check) => n + check.inventedIds, 0),
    rejectedOutfits: c.checks.length - c.valid,
  };
}
