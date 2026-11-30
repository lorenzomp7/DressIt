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
    throw err;
  } finally {
    client.release();
  }
}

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
}

/** Null (and no look created) if any garment is not the user's. */
export function createOutfit(userId: string, input: OutfitInput): Promise<SavedOutfit | null> {
  return withTransaction<SavedOutfit | null>(async (client) => {
    const { rows } = await client.query<{ id: string }>(
      "INSERT INTO outfits (user_id, title, source, favourite) VALUES ($1, $2, $3, $4) RETURNING id",
      [userId, input.title, input.source, input.favourite],
    );
    const id = rows[0]!.id;
    if (!(await setOutfitItems(client, userId, id, input.itemIds))) return { rollback: null };
    return (await loadOutfits(client, userId, id))[0]!;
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
    const found = await client.query("SELECT id FROM outfits WHERE user_id = $1 AND id = $2 FOR UPDATE", [userId, id]);
    if (found.rowCount === 0) return { rollback: false };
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
