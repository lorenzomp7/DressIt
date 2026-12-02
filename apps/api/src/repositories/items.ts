import type { PoolClient } from "pg";
import { pool } from "../db/pool.js";
import type { GarmentAttributes, Item, ItemUpdate } from "../domain.js";

export interface ItemRow {
  id: string;
  user_id: string;
  image_url: string;
  image_key: string;
  name: string;
  category: Item["category"];
  subcategory: string;
  colors: string[];
  pattern: string;
  material: string;
  seasons: Item["seasons"];
  formality: Item["formality"];
  warmth: number;
  tags: string[];
  description: string;
  /** MAX(worn_on) dallo storico, già come testo YYYY-MM-DD (la colonna last_worn_at è deprecata). */
  last_worn_on?: string | null;
  created_at: Date;
  updated_at: Date;
}

/**
 * Columns of an item row `i` plus its last day of use from the history. Every reading of a garment
 * goes through here: the stored last_worn_at is no longer read.
 */
export const ITEM_COLUMNS = `i.*, (SELECT MAX(h.worn_on)::text FROM item_wear_history h WHERE h.item_id = i.id) AS last_worn_on`;

export function toItem(r: ItemRow): Item {
  return {
    id: r.id,
    userId: r.user_id,
    imageUrl: r.image_url,
    imageKey: r.image_key,
    name: r.name,
    category: r.category,
    subcategory: r.subcategory,
    colors: r.colors,
    pattern: r.pattern,
    material: r.material,
    seasons: r.seasons,
    formality: r.formality,
    warmth: r.warmth,
    tags: r.tags,
    description: r.description,
    lastWornAt: r.last_worn_on ?? null,
    createdAt: r.created_at.toISOString(),
    updatedAt: r.updated_at.toISOString(),
  };
}

export async function listItems(userId: string): Promise<Item[]> {
  const { rows } = await pool.query<ItemRow>(
    `SELECT ${ITEM_COLUMNS} FROM items i WHERE i.user_id = $1 ORDER BY i.created_at DESC`,
    [userId],
  );
  return rows.map(toItem);
}

export async function getItem(userId: string, id: string): Promise<Item | null> {
  const { rows } = await pool.query<ItemRow>(
    `SELECT ${ITEM_COLUMNS} FROM items i WHERE i.user_id = $1 AND i.id = $2`,
    [userId, id],
  );
  return rows[0] ? toItem(rows[0]) : null;
}

export async function createItem(
  userId: string,
  image: { url: string; key: string },
  a: GarmentAttributes,
): Promise<Item> {
  const { rows } = await pool.query<ItemRow>(
    `INSERT INTO items (user_id, image_url, image_key, name, category, subcategory, colors,
                        pattern, material, seasons, formality, warmth, tags, description)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)
     RETURNING *`,
    [
      userId,
      image.url,
      image.key,
      a.name,
      a.category,
      a.subcategory,
      a.colors,
      a.pattern,
      a.material,
      a.seasons,
      a.formality,
      a.warmth,
      a.tags,
      a.description,
    ],
  );
  return toItem(rows[0]!);
}

const COLUMN_BY_FIELD: Record<keyof ItemUpdate, string> = {
  name: "name",
  category: "category",
  subcategory: "subcategory",
  colors: "colors",
  pattern: "pattern",
  material: "material",
  seasons: "seasons",
  formality: "formality",
  warmth: "warmth",
  tags: "tags",
  description: "description",
};

export async function updateItem(
  userId: string,
  id: string,
  patch: ItemUpdate,
): Promise<Item | null> {
  const sets: string[] = [];
  const values: unknown[] = [userId, id];
  for (const [field, column] of Object.entries(COLUMN_BY_FIELD)) {
    const value = patch[field as keyof ItemUpdate];
    if (value === undefined) continue;
    values.push(value);
    sets.push(`${column} = $${values.length}`);
  }
  if (sets.length === 0) return getItem(userId, id);

  const { rows } = await pool.query<ItemRow>(
    `WITH i AS (UPDATE items SET ${sets.join(", ")}, updated_at = now()
                WHERE user_id = $1 AND id = $2 RETURNING *)
     SELECT ${ITEM_COLUMNS} FROM i`,
    values,
  );
  return rows[0] ? toItem(rows[0]) : null;
}

export async function deleteItem(userId: string, id: string): Promise<Item | null> {
  const { rows } = await pool.query<ItemRow>(
    // The history subquery reads the snapshot taken before the delete: lastWornAt is still there.
    `WITH i AS (DELETE FROM items WHERE user_id = $1 AND id = $2 RETURNING *) SELECT ${ITEM_COLUMNS} FROM i`,
    [userId, id],
  );
  return rows[0] ? toItem(rows[0]) : null;
}

/** Owned ids among `ids` (locked for the transaction), or null if any garment is not the user's. */
export async function lockOwnedItems(client: PoolClient, userId: string, ids: string[]): Promise<string[] | null> {
  const uniqueIds = [...new Set(ids)];
  const owned = await client.query<{ id: string }>(
    "SELECT id FROM items WHERE user_id = $1 AND id = ANY($2::uuid[]) ORDER BY id FOR SHARE",
    [userId, uniqueIds],
  );
  return owned.rowCount === uniqueIds.length ? uniqueIds : null;
}

export interface WearResult {
  /** Distinct garments of the request. */
  count: number;
  /** Garments not yet confirmed directly that day: the ones an "Annulla" must remove. */
  inserted: string[];
}

/**
 * Direct confirmation (POST /items/wear, log_wear MCP): all owned garments or none, idempotent per
 * garment and day. `wornOn` (YYYY-MM-DD, already validated by the caller) records a past day;
 * without it, today in `timezone`. The last day of use is computed from the history when read.
 */
export async function markWorn(
  userId: string,
  ids: string[],
  timezone = "Europe/Rome",
  wornOn?: string,
): Promise<WearResult | null> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const owned = await lockOwnedItems(client, userId, ids);
    if (!owned) {
      await client.query("ROLLBACK");
      return null;
    }
    // $4 NULL = today in the user's timezone (the app's "indossato oggi").
    const { rows } = await client.query<{ item_id: string }>(
      `INSERT INTO item_wear_history (item_id, worn_on)
       SELECT id, COALESCE($4::date, (now() AT TIME ZONE $3)::date) FROM items
       WHERE user_id = $1 AND id = ANY($2::uuid[])
       ON CONFLICT (item_id, worn_on) WHERE entry_id IS NULL DO NOTHING
       RETURNING item_id`,
      [userId, owned, timezone, wornOn ?? null],
    );
    await client.query("COMMIT");
    return { count: owned.length, inserted: rows.map((r) => r.item_id).sort() };
  } catch (err) {
    await client.query("ROLLBACK");
    throw err;
  } finally {
    client.release();
  }
}

/**
 * Undo direct confirmations of one day (looks confirmed from the calendar are untouched): only the given garments (all must be the user's, otherwise
 * nothing is removed and the result is null) or, without ids, all the day's direct confirmations.
 */
export async function unmarkWorn(userId: string, wornOn: string, ids?: string[]): Promise<number | null> {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const owned = ids ? await lockOwnedItems(client, userId, ids) : null;
    if (ids && !owned) {
      await client.query("ROLLBACK");
      return null;
    }
    const { rowCount } = await client.query(
      `DELETE FROM item_wear_history h USING items i
       WHERE i.id = h.item_id AND i.user_id = $1 AND h.worn_on = $2::date AND h.entry_id IS NULL
         AND ($3::uuid[] IS NULL OR h.item_id = ANY($3::uuid[]))`,
      [userId, wornOn, owned],
    );
    await client.query("COMMIT");
    return rowCount ?? 0;
  } catch (err) {
    await client.query("ROLLBACK");
    throw err;
  } finally {
    client.release();
  }
}
