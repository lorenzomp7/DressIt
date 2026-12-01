import { pool } from "../db/pool.js";
import type { ItemWearStats } from "../services/outfitRules.js";

/**
 * Per ogni capo dell'utente: giorni dall'ultimo utilizzo fino a `today` (null = mai registrato) e giorni
 * di utilizzo negli ultimi 30 e 90 giorni, oggi compreso (modifica 8). `today` è il giorno locale YYYY-MM-DD.
 */
export async function listWearStats(userId: string, today: string): Promise<Map<string, ItemWearStats>> {
  const { rows } = await pool.query<{ id: string; days_since: number | null; uses30: number; uses90: number }>(
    `SELECT i.id,
            ($2::date - MAX(h.worn_on))::int AS days_since,
            COUNT(DISTINCT h.worn_on) FILTER (WHERE h.worn_on > $2::date - 30)::int AS uses30,
            COUNT(DISTINCT h.worn_on) FILTER (WHERE h.worn_on > $2::date - 90)::int AS uses90
     FROM items i
     LEFT JOIN item_wear_history h ON h.item_id = i.id AND h.worn_on <= $2::date
     WHERE i.user_id = $1
     GROUP BY i.id`,
    [userId, today],
  );
  return new Map(rows.map((r) => [r.id, { daysSince: r.days_since, uses30: r.uses30, uses90: r.uses90 }]));
}
