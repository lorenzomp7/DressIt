import type { Pool, PoolClient } from "pg";
import { pool } from "../db/pool.js";
import type { Item } from "../domain.js";
import { ITEM_COLUMNS, toItem, type ItemRow } from "./items.js";

export type OutfitSource = "ai" | "manuale";

/** A saved look: ordered garments still in the wardrobe, plus the names of deleted ones. */
export interface SavedOutfit {
  id: string;
  title: string;
  source: OutfitSource;
  favourite: boolean;
  createdAt: string;
  items: Item[];
  /** Names of garments deleted from the wardrobe after the look was saved. */
  missingItems: string[];
  /** Days on which the look was confirmed as worn, and the last one (YYYY-MM-DD). */
  timesWorn: number;
  lastWornOn: string | null;
}

interface OutfitRow {
  id: string;
  title: string;
  source: OutfitSource;
  favourite: boolean;
  created_at: Date;
  times_worn: number;
  last_worn_on: string | null;
}

type Queryable = Pool | PoolClient;

/**
 * Postgres errors that a race between two requests of the same user can still raise (deadlock,
 * unique, check or foreign key violated by a concurrent change): the API answers 409, never 500.
 */
const RACE_CODES = new Set(["40P01", "23505", "23514", "23503"]);

export class ConflictError extends Error {
  readonly statusCode = 409;
  /** Constraint and detail of the original Postgres error, for the logs (never sent to the client). */
  readonly constraint?: string;
  readonly detail?: string;
  constructor(
    readonly code: string,
    cause?: unknown,
  ) {
    super("Il look o il calendario sono cambiati nel frattempo: riprova.", { cause });
    const pg = (cause ?? {}) as { constraint?: string; detail?: string };
    this.constraint = pg.constraint;
    this.detail = pg.detail;
  }
}

/** Runs `fn` in a transaction; `fn` returns `{ rollback }` to undo without an error. */
export async function withTransaction<T>(fn: (client: PoolClient) => Promise<T | { rollback: T }>): Promise<T> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const result = await fn(client);
    if (result && typeof result === "object" && "rollback" in result) {
      await client.query("ROLLBACK");
      return result.rollback;
    }
    await client.query("COMMIT");
    return result as T;
  } catch (err) {
    await client.query("ROLLBACK");
    const code = (err as { code?: string }).code;
    throw code && RACE_CODES.has(code) ? new ConflictError(code, err) : err;
  } finally {
    client.release();
  }
}

/** Namespaces of the transaction-level advisory locks (two-key form, apart from the migrations' lock). */
const LOCK_WEAR_DAY = 7301;
const LOCK_AI_LOOKS = 7302;

/**
 * Serialise the "wear" requests of one user for one day (and attaching a worn entry to a look), so
 * a repeated tap waits for the first and finds its entry ("già indossato") instead of racing it.
 * Taken before any row lock.
 */
export async function lockWearDay(client: PoolClient, userId: string, day: string) {
  await client.query("SELECT pg_advisory_xact_lock($1, hashtext($2))", [LOCK_WEAR_DAY, `${userId}:${day}`]);
}

/** SQL: the sorted ids of an array parameter, to compare garment sets regardless of order. */
export const SORTED_IDS = (param: string) => `ARRAY(SELECT x FROM unnest(${param}::uuid[]) AS x ORDER BY x)`;

/** The user's looks (or one of them), favourites first, then the newest. */
async function loadOutfits(q: Queryable, userId: string, outfitId?: string): Promise<SavedOutfit[]> {
  const { rows } = await q.query<OutfitRow>(
    `SELECT o.id, o.title, o.source, o.favourite, o.created_at, w.times_worn, w.last_worn_on
     FROM outfits o
     CROSS JOIN LATERAL (
       SELECT count(DISTINCT c.worn_on)::int AS times_worn, max(c.worn_on)::text AS last_worn_on
       FROM outfit_calendar c WHERE c.outfit_id = o.id AND c.worn_on IS NOT NULL
     ) w
     WHERE o.user_id = $1 AND ($2::uuid IS NULL OR o.id = $2)
     ORDER BY o.favourite DESC, o.created_at DESC`,
    [userId, outfitId ?? null],
  );
  if (rows.length === 0) return [];

  const parts = await q.query<ItemRow & { outfit_id: string; item_name: string }>(
    `SELECT oi.outfit_id, oi.item_name, ${ITEM_COLUMNS}
     FROM outfit_items oi LEFT JOIN items i ON i.id = oi.item_id AND i.user_id = $2
     WHERE oi.outfit_id = ANY($1::uuid[]) ORDER BY oi.outfit_id, oi.position`,
    [rows.map((r) => r.id), userId],
  );
  const byOutfit = new Map<string, { items: Item[]; missingItems: string[] }>(
    rows.map((r) => [r.id, { items: [], missingItems: [] }]),
  );
  for (const p of parts.rows) {
    const entry = byOutfit.get(p.outfit_id)!;
    if (p.id) entry.items.push(toItem(p));
    else entry.missingItems.push(p.item_name);
  }
  return rows.map((r) => ({
    id: r.id,
    title: r.title,
    source: r.source,
    favourite: r.favourite,
    createdAt: r.created_at.toISOString(),
    timesWorn: r.times_worn,
    lastWornOn: r.last_worn_on,
    ...byOutfit.get(r.id)!,
  }));
}

export function listOutfits(userId: string): Promise<SavedOutfit[]> {
  return loadOutfits(pool, userId);
}

export async function getOutfit(userId: string, id: string): Promise<SavedOutfit | null> {
  return (await loadOutfits(pool, userId, id))[0] ?? null;
}

/**
 * Replace the garments of a look, in the given order, with a snapshot of their names.
 * False (and nothing written) if any garment is not the user's.
 */
async function setOutfitItems(client: PoolClient, userId: string, outfitId: string, itemIds: string[]): Promise<boolean> {
  const owned = await client.query(
    "SELECT id FROM items WHERE user_id = $1 AND id = ANY($2::uuid[]) ORDER BY id FOR SHARE",
    [userId, itemIds],
  );
  if (owned.rowCount !== new Set(itemIds).size) return false;
  await client.query("DELETE FROM outfit_items WHERE outfit_id = $1", [outfitId]);
  await client.query(
    `INSERT INTO outfit_items (outfit_id, position, item_id, item_name)
     SELECT $1, t.ord - 1, i.id, i.name
     FROM unnest($2::uuid[]) WITH ORDINALITY AS t(id, ord) JOIN items i ON i.id = t.id`,
    [outfitId, itemIds],
  );
  return true;
}

export interface OutfitInput {
  title: string;
  source: OutfitSource;
  favourite: boolean;
  itemIds: string[];
  /** A worn calendar entry of an unsaved AI card with the same garments: it becomes this look's. */
  fromEntryId?: string;
}

/** Attach a worn entry of an unsaved card (same garments, look not yet worn that day) to a look. */
async function adoptEntry(client: PoolClient, userId: string, outfitId: string, entryId: string, itemIds: string[]) {
  await client.query(
    `UPDATE outfit_calendar c SET outfit_id = $3, title = NULL
     WHERE c.id = $2 AND c.user_id = $1 AND c.outfit_id IS NULL AND c.worn_on IS NOT NULL
       AND ARRAY(SELECT h.item_id FROM item_wear_history h WHERE h.entry_id = c.id ORDER BY h.item_id) = ${SORTED_IDS("$4")}
       AND NOT EXISTS (SELECT 1 FROM outfit_calendar d WHERE d.outfit_id = $3 AND d.worn_on = c.worn_on)`,
    [userId, entryId, outfitId, itemIds],
  );
}

/**
 * Null (and no look created) if any garment is not the user's. An AI card saved twice gives back the
 * look already saved with the same garments (created: false). With `fromEntryId` the day the card
 * was already worn counts for the look.
 */
export function createOutfit(
  userId: string,
  input: OutfitInput,
): Promise<{ outfit: SavedOutfit; created: boolean } | null> {
  return withTransaction<{ outfit: SavedOutfit; created: boolean } | null>(async (client) => {
    // Attaching a worn entry changes that day's memory: same queue as the "wear" requests, taken first.
    if (input.fromEntryId) {
      const entry = await client.query<{ worn_on: string | null }>(
        "SELECT worn_on::text AS worn_on FROM outfit_calendar WHERE user_id = $1 AND id = $2",
        [userId, input.fromEntryId],
      );
      const day = entry.rows[0]?.worn_on;
      if (day) await lockWearDay(client, userId, day);
    }
    let id: string | undefined;
    if (input.source === "ai") {
      // Two taps on «Salva look» at once must not create two looks.
      await client.query("SELECT pg_advisory_xact_lock($1, hashtext($2))", [LOCK_AI_LOOKS, userId]);
      const same = await client.query<{ id: string }>(
        `SELECT o.id FROM outfits o
         WHERE o.user_id = $1 AND o.source = 'ai'
           AND ARRAY(SELECT oi.item_id FROM outfit_items oi WHERE oi.outfit_id = o.id ORDER BY oi.item_id) = ${SORTED_IDS("$2")}
         ORDER BY o.created_at LIMIT 1 FOR SHARE`,
        [userId, input.itemIds],
      );
      id = same.rows[0]?.id;
    }
    const created = !id;
    if (!id) {
      const { rows } = await client.query<{ id: string }>(
        "INSERT INTO outfits (user_id, title, source, favourite) VALUES ($1, $2, $3, $4) RETURNING id",
        [userId, input.title, input.source, input.favourite],
      );
      id = rows[0]!.id;
      if (!(await setOutfitItems(client, userId, id, input.itemIds))) return { rollback: null };
    }
    if (input.fromEntryId) await adoptEntry(client, userId, id, input.fromEntryId, input.itemIds);
    return { outfit: (await loadOutfits(client, userId, id))[0]!, created };
  });
}

export type OutfitPatch = Partial<Pick<OutfitInput, "title" | "favourite" | "itemIds">>;

/** "outfit" = look not found, "items" = a garment is not the user's (look unchanged). */
export function updateOutfit(
  userId: string,
  id: string,
  patch: OutfitPatch,
): Promise<SavedOutfit | { notFound: "outfit" | "items" }> {
  return withTransaction<SavedOutfit | { notFound: "outfit" | "items" }>(async (client) => {
    const found = await client.query("SELECT id FROM outfits WHERE user_id = $1 AND id = $2 FOR UPDATE", [userId, id]);
    if (found.rowCount === 0) return { rollback: { notFound: "outfit" } };
    if (patch.itemIds && !(await setOutfitItems(client, userId, id, patch.itemIds))) {
      return { rollback: { notFound: "items" } };
    }
    await client.query(
      `UPDATE outfits SET title = COALESCE($3, title), favourite = COALESCE($4, favourite), updated_at = now()
       WHERE user_id = $1 AND id = $2`,
      [userId, id, patch.title ?? null, patch.favourite ?? null],
    );
    return (await loadOutfits(client, userId, id))[0]!;
  });
}

/**
 * Delete a look. Its open plans go with it; the days it was worn stay in the calendar and in the
 * history, keeping the look's title.
 */
export function deleteOutfit(userId: string, id: string): Promise<boolean> {
  return withTransaction<boolean>(async (client) => {
    // Lock order shared with the calendar: the look first, then its entries.
    const found = await client.query("SELECT id FROM outfits WHERE user_id = $1 AND id = $2 FOR UPDATE", [userId, id]);
    if (found.rowCount === 0) return { rollback: false };
    await client.query("SELECT id FROM outfit_calendar WHERE outfit_id = $1 ORDER BY id FOR UPDATE", [id]);
    await client.query("DELETE FROM outfit_calendar WHERE outfit_id = $1 AND worn_on IS NULL", [id]);
    await client.query(
      `UPDATE outfit_calendar c SET title = COALESCE(c.title, o.title)
       FROM outfits o WHERE o.id = c.outfit_id AND c.outfit_id = $1`,
      [id],
    );
    await client.query("DELETE FROM outfits WHERE id = $1", [id]);
    return true;
  });
}
