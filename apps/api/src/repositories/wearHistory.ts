import { pool } from "../db/pool.js";
import type { Slot } from "../domain.js";

/** A whole look worn that day (a confirmed calendar entry), for the stylist's memory. */
export interface WornLook {
  title: string;
  slot: Slot;
  itemIds: string[];
}

export interface WearDay {
  date: string;
  /** Every garment worn that day, once, from looks and direct confirmations. */
  itemIds: string[];
  /** Looks worn that day (giorno, sera, altro, then in recording order); omitted when none. */
  looks?: WornLook[];
}

/**
 * Bounded recent history, isolated to the authenticated user's wardrobe. A garment counts once per
 * day even when it was in two looks or also confirmed directly; only confirmed uses are here.
 */
export async function listWearHistory(userId: string): Promise<WearDay[]> {
  const { rows } = await pool.query<{ date: string; item_ids: string[]; looks: WornLook[] | null }>(
    `WITH days AS (
       SELECT h.worn_on, array_agg(DISTINCT h.item_id ORDER BY h.item_id) AS item_ids
       FROM item_wear_history h JOIN items i ON i.id = h.item_id
       WHERE i.user_id = $1
       GROUP BY h.worn_on ORDER BY h.worn_on DESC LIMIT 30
     )
     SELECT d.worn_on::text AS date, d.item_ids,
       (SELECT json_agg(json_build_object(
                  'title', COALESCE(c.title, o.title, 'Look'),
                  'slot', c.slot,
                  'itemIds', (SELECT array_agg(h.item_id ORDER BY h.id) FROM item_wear_history h WHERE h.entry_id = c.id))
                ORDER BY CASE c.slot WHEN 'giorno' THEN 0 WHEN 'sera' THEN 1 ELSE 2 END, c.worn_recorded_at)
        FROM outfit_calendar c LEFT JOIN outfits o ON o.id = c.outfit_id
        WHERE c.user_id = $1 AND c.worn_on = d.worn_on
          AND EXISTS (SELECT 1 FROM item_wear_history h WHERE h.entry_id = c.id)) AS looks
     FROM days d ORDER BY d.worn_on DESC`,
    [userId],
  );
  return rows.map((r) => ({ date: r.date, itemIds: r.item_ids, ...(r.looks ? { looks: r.looks } : {}) }));
}
