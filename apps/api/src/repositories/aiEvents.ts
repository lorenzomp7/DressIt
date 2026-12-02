import { config } from "../config.js";
import { pool } from "../db/pool.js";
import { AiError } from "../services/ai.js";

/** 'outfit_skipped' non è una chiamata: registra una chiamata allo stylist evitata per copertura insufficiente. */
export type AiKind = "tag" | "outfit" | "outfit_skipped";

/** Dati in più di una chiamata allo stylist (modifica 1). */
export interface AiEventExtra {
  inventedIds?: number;
  rejectedOutfits?: number;
  retry?: boolean;
  detail?: string | null;
}

/**
 * Runs an AI call and records outcome + latency in ai_events for the admin dashboard.
 * `extra` is computed from the result after the call; on error it gets undefined and only `retry` and `detail`
 * (why the call was made, e.g. the second attempt's "errori" or "varieta") are kept.
 * Logging never affects the user request: a failed insert is only reported to the console.
 */
export async function trackAi<T>(
  userId: string,
  kind: AiKind,
  fn: () => Promise<T>,
  extra?: (result: T | undefined) => AiEventExtra,
): Promise<T> {
  const started = performance.now();
  let ok = false;
  let statusCode: number | null = null;
  let error: string | null = null;
  let result: T | undefined;
  try {
    result = await fn();
    ok = true;
    return result;
  } catch (err) {
    statusCode = err instanceof AiError ? err.statusCode : 500;
    error = err instanceof Error ? err.message.slice(0, 500) : "unknown";
    throw err;
  } finally {
    let more: AiEventExtra = {};
    try {
      more = extra?.(result) ?? {};
    } catch (err) {
      console.error("ai_events extra failed", err);
    }
    if (!ok) more = { retry: more.retry, detail: more.detail };
    pool
      .query(
        `INSERT INTO ai_events (user_id, kind, model, ok, status_code, error, latency_ms,
                                invented_ids, rejected_outfits, retry, detail)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
        [
          userId,
          kind,
          config.GEMINI_MODEL,
          ok,
          statusCode,
          error,
          Math.round(performance.now() - started),
          more.inventedIds ?? 0,
          more.rejectedOutfits ?? 0,
          more.retry ?? false,
          more.detail ?? null,
        ],
      )
      .catch((err) => console.error("ai_events insert failed", err));
  }
}

/**
 * Registra una chiamata allo stylist saltata perché mancano capi adatti (detail = categorie mancanti).
 * Atteso dal chiamante, ma un errore di scrittura finisce solo in console.
 */
export async function recordAiSkip(userId: string, detail: string): Promise<void> {
  try {
    await pool.query(
      `INSERT INTO ai_events (user_id, kind, model, ok, latency_ms, detail)
       VALUES ($1, 'outfit_skipped', $2, true, 0, $3)`,
      [userId, config.GEMINI_MODEL, detail],
    );
  } catch (err) {
    console.error("ai_events insert failed", err);
  }
}
