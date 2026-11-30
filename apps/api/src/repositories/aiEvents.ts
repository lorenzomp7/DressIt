import { config } from "../config.js";
import { pool } from "../db/pool.js";
import { AiError } from "../services/ai.js";

/** 'outfit_skipped' non è una chiamata: registra una chiamata allo stylist evitata per copertura insufficiente. */
export type AiKind = "tag" | "outfit" | "outfit_skipped";

/**
 * Runs an AI call and records outcome + latency in ai_events for the admin dashboard.
 * Logging never affects the user request: a failed insert is only reported to the console.
 */
export async function trackAi<T>(userId: string, kind: AiKind, fn: () => Promise<T>): Promise<T> {
  const started = performance.now();
  let ok = false;
  let statusCode: number | null = null;
  let error: string | null = null;
  try {
    const result = await fn();
    ok = true;
    return result;
  } catch (err) {
    statusCode = err instanceof AiError ? err.statusCode : 500;
    error = err instanceof Error ? err.message.slice(0, 500) : "unknown";
    throw err;
  } finally {
    pool
      .query(
        `INSERT INTO ai_events (user_id, kind, model, ok, status_code, error, latency_ms)
         VALUES ($1, $2, $3, $4, $5, $6, $7)`,
        [userId, kind, config.GEMINI_MODEL, ok, statusCode, error, Math.round(performance.now() - started)],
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
