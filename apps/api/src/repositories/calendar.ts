import type { Pool, PoolClient } from "pg";
import { pool } from "../db/pool.js";
import type { Item, Slot } from "../domain.js";
import { ITEM_COLUMNS, lockOwnedItems, toItem, type ItemRow } from "./items.js";
import { ConflictError, lockWearDay, SORTED_IDS, withTransaction } from "./outfits.js";

export type EntryStatus = "pianificato" | "indossato" | "non indossato";

/** One look on one day: planned, worn, or planned in the past and never confirmed. */
export interface CalendarEntry {
  id: string;
  /** Null for a look that was never saved (AI card) or whose saved look was deleted. */
  outfitId: string | null;
  title: string;
  plannedOn: string | null;
  wornOn: string | null;
  slot: Slot;
  status: EntryStatus;
  /** Worn: the garments recorded that day. Planned: the look's garments still in the wardrobe. */
  items: Item[];
}

/** What went wrong, mapped to 404/409 by the routes. */
export type CalendarError =
  | "entry" // voce non trovata
  | "outfit" // look non trovato
  | "items" // capi non dell'utente
  | "already_worn" // voce già confermata
  | "same_day" // stesso look già indossato quel giorno
  | "no_items" // il look non ha più capi
  | "not_worn" // voce non confermata
  | "changed"; // la voce è cambiata mentre si aspettava il look

export type CalendarResult<T> = T | { error: CalendarError };

/** How a "wear" request ended: the PWA picks the matching "Annulla". */
export type WearOutcome = "creato" | "confermato" | "già indossato";

interface EntryRow {
  id: string;
  outfit_id: string | null;
  title: string | null;
  planned_on: string | null;
  worn_on: string | null;
  slot: Slot;
}

type Queryable = Pool | PoolClient;

const SLOT_ORDER = `CASE c.slot WHEN 'giorno' THEN 0 WHEN 'sera' THEN 1 ELSE 2 END`;

/** Entries by id, or those planned or worn between `from` and `to` (YYYY-MM-DD). */
async function loadEntries(
  q: Queryable,
  userId: string,
  today: string,
  filter: { id: string } | { from: string; to: string },
): Promise<CalendarEntry[]> {
  const byId = "id" in filter;
  const { rows } = await q.query<EntryRow>(
    `SELECT c.id, c.outfit_id, COALESCE(c.title, o.title) AS title, c.planned_on::text AS planned_on,
            c.worn_on::text AS worn_on, c.slot
     FROM outfit_calendar c LEFT JOIN outfits o ON o.id = c.outfit_id
     WHERE c.user_id = $1 AND ${byId ? "c.id = $2" : "(c.planned_on BETWEEN $2 AND $3 OR c.worn_on BETWEEN $2 AND $3)"}
     ORDER BY COALESCE(c.worn_on, c.planned_on), ${SLOT_ORDER}, COALESCE(c.worn_recorded_at, c.created_at)`,
    byId ? [userId, filter.id] : [userId, filter.from, filter.to],
  );
  if (rows.length === 0) return [];

  // Worn: copies in the history (insertion order). Planned: the look's garments, in its order.
  const parts = await q.query<ItemRow & { entry_id: string }>(
    `SELECT x.entry_id, ${ITEM_COLUMNS}
     FROM (
       SELECT h.entry_id, h.item_id, h.id AS ord FROM item_wear_history h WHERE h.entry_id = ANY($1::uuid[])
       UNION ALL
       SELECT c.id, oi.item_id, oi.position FROM outfit_calendar c JOIN outfit_items oi ON oi.outfit_id = c.outfit_id
       WHERE c.id = ANY($1::uuid[]) AND c.worn_on IS NULL AND oi.item_id IS NOT NULL
     ) x JOIN items i ON i.id = x.item_id AND i.user_id = $2
     ORDER BY x.entry_id, x.ord`,
    [rows.map((r) => r.id), userId],
  );
  const items = new Map<string, Item[]>(rows.map((r) => [r.id, []]));
  for (const p of parts.rows) items.get(p.entry_id)!.push(toItem(p));

  return rows.map((r) => ({
    id: r.id,
    outfitId: r.outfit_id,
    title: r.title ?? "Look",
    plannedOn: r.planned_on,
    wornOn: r.worn_on,
    slot: r.slot,
    status: r.worn_on ? "indossato" : r.planned_on! < today ? "non indossato" : "pianificato",
    items: items.get(r.id)!,
  }));
}

async function loadEntry(q: Queryable, userId: string, id: string, today: string): Promise<CalendarEntry> {
  return (await loadEntries(q, userId, today, { id }))[0]!;
}

export function listCalendar(userId: string, from: string, to: string, today: string): Promise<CalendarEntry[]> {
  return loadEntries(pool, userId, today, { from, to });
}

/** Lock the user's look for the transaction (a concurrent delete waits), or false if not found. */
async function lockOutfit(client: PoolClient, userId: string, outfitId: string): Promise<boolean> {
  const { rowCount } = await client.query("SELECT 1 FROM outfits WHERE user_id = $1 AND id = $2 FOR SHARE", [
    userId,
    outfitId,
  ]);
  return rowCount === 1;
}

/** Copy the look's garments (still the user's) into the history of a confirmed entry. */
async function copyLookItems(client: PoolClient, userId: string, entryId: string, outfitId: string, day: string) {
  // The garments stay until the copy is committed (a concurrent delete waits).
  await client.query(
    `SELECT i.id FROM outfit_items oi JOIN items i ON i.id = oi.item_id AND i.user_id = $1
     WHERE oi.outfit_id = $2 ORDER BY i.id FOR SHARE OF i`,
    [userId, outfitId],
  );
  const { rowCount } = await client.query(
    `INSERT INTO item_wear_history (item_id, worn_on, entry_id)
     SELECT oi.item_id, $3::date, $4 FROM outfit_items oi JOIN items i ON i.id = oi.item_id AND i.user_id = $1
     WHERE oi.outfit_id = $2 ORDER BY oi.position`,
    [userId, outfitId, day, entryId],
  );
  return rowCount ?? 0;
}

/** Mark an entry as worn on `day` (the row must be locked and not yet worn). */
async function setWorn(client: PoolClient, entryId: string, day: string) {
  await client.query("UPDATE outfit_calendar SET worn_on = $2, worn_recorded_at = now() WHERE id = $1", [entryId, day]);
}

/** A concurrent request may win the unique index on (outfit_id, worn_on): same answer as the check. */
async function sameDayOnConflict<T>(run: () => Promise<CalendarResult<T>>): Promise<CalendarResult<T>> {
  try {
    return await run();
  } catch (err) {
    // withTransaction wraps the unique violation of (outfit_id, worn_on) in a ConflictError.
    if (err instanceof ConflictError && err.code === "23505") return { error: "same_day" };
    throw err;
  }
}

/** The look whose open plan was replaced by a new plan of the same day and moment. */
export interface ReplacedPlan {
  outfitId: string;
  title: string;
}

/**
 * Plan a saved look for a day and moment; replaces the open plan already there and says which look it
 * was (`replaced`, null if there was none or it was the same look), so the PWA can undo by planning it again.
 */
export function planOutfit(
  userId: string,
  input: { outfitId: string; plannedOn: string; slot: Slot },
  today: string,
): Promise<CalendarResult<{ entry: CalendarEntry; replaced: ReplacedPlan | null }>> {
  return withTransaction<CalendarResult<{ entry: CalendarEntry; replaced: ReplacedPlan | null }>>(async (client) => {
    // Two plans of the same day at once: the second waits and reads the first as the one it replaces.
    // Lock order shared with confirmEntry: the day first, then the look.
    await lockWearDay(client, userId, input.plannedOn);
    if (!(await lockOutfit(client, userId, input.outfitId))) return { rollback: { error: "outfit" } };
    const previous = await client.query<{ outfit_id: string | null; title: string }>(
      `SELECT c.outfit_id, COALESCE(c.title, o.title, 'Look') AS title
       FROM outfit_calendar c LEFT JOIN outfits o ON o.id = c.outfit_id
       WHERE c.user_id = $1 AND c.planned_on = $2 AND c.slot = $3 AND c.worn_on IS NULL
       FOR UPDATE OF c`,
      [userId, input.plannedOn, input.slot],
    );
    const old = previous.rows[0];
    const replaced =
      old?.outfit_id && old.outfit_id !== input.outfitId ? { outfitId: old.outfit_id, title: old.title } : null;
    const { rows } = await client.query<{ id: string }>(
      `INSERT INTO outfit_calendar (user_id, outfit_id, planned_on, slot) VALUES ($1, $2, $3, $4)
       ON CONFLICT (user_id, planned_on, slot) WHERE worn_on IS NULL DO UPDATE SET outfit_id = EXCLUDED.outfit_id
       RETURNING id`,
      [userId, input.outfitId, input.plannedOn, input.slot],
    );
    return { entry: await loadEntry(client, userId, rows[0]!.id, today), replaced };
  });
}

/** Confirm a planned entry as worn on `day`: its garments enter the history (and the stylist's memory). */
export function confirmEntry(
  userId: string,
  entryId: string,
  day: string,
  today: string,
): Promise<CalendarResult<CalendarEntry>> {
  return sameDayOnConflict(() =>
    withTransaction<CalendarResult<CalendarEntry>>(async (client) => {
      await lockWearDay(client, userId, day);
      // Lock order shared with deleteOutfit: the look first, then the entry (read once unlocked).
      const peek = await client.query<{ outfit_id: string | null }>(
        "SELECT outfit_id FROM outfit_calendar WHERE user_id = $1 AND id = $2",
        [userId, entryId],
      );
      if (!peek.rows[0]) return { rollback: { error: "entry" } };
      const outfitId = peek.rows[0].outfit_id;
      if (!outfitId) return { rollback: { error: "already_worn" } }; // only worn entries have no look
      await lockOutfit(client, userId, outfitId);

      const { rows } = await client.query<{ outfit_id: string | null; worn_on: string | null }>(
        "SELECT outfit_id, worn_on::text AS worn_on FROM outfit_calendar WHERE user_id = $1 AND id = $2 FOR UPDATE",
        [userId, entryId],
      );
      const entry = rows[0];
      if (!entry) return { rollback: { error: "entry" } }; // plan removed with its look meanwhile
      if (entry.worn_on) return { rollback: { error: "already_worn" } };
      if (entry.outfit_id !== outfitId) return { rollback: { error: "changed" } };
      const dup = await client.query("SELECT 1 FROM outfit_calendar WHERE outfit_id = $1 AND worn_on = $2", [
        outfitId,
        day,
      ]);
      if (dup.rowCount) return { rollback: { error: "same_day" } };
      await setWorn(client, entryId, day);
      if ((await copyLookItems(client, userId, entryId, outfitId, day)) === 0) {
        return { rollback: { error: "no_items" } };
      }
      return loadEntry(client, userId, entryId, today);
    }),
  );
}

/**
 * Undo a worn entry: only its copies leave the history (direct confirmations stay). A planned entry
 * goes back to "pianificato"; an entry with no plan (or whose look or slot is gone) is deleted (null).
 */
export function unconfirmEntry(
  userId: string,
  entryId: string,
  today: string,
): Promise<CalendarResult<CalendarEntry | null>> {
  return withTransaction<CalendarResult<CalendarEntry | null>>(async (client) => {
    // Look first (FOR SHARE: deleting it waits, so the entry can go back to a plan safely), then entry.
    const peek = await client.query<{ outfit_id: string | null }>(
      "SELECT outfit_id FROM outfit_calendar WHERE user_id = $1 AND id = $2",
      [userId, entryId],
    );
    if (!peek.rows[0]) return { rollback: { error: "entry" } };
    const lockedOutfit = peek.rows[0].outfit_id;
    // If the look was deleted meanwhile, the entry now has no look and is simply removed below.
    if (lockedOutfit) await lockOutfit(client, userId, lockedOutfit);

    const { rows } = await client.query<{ outfit_id: string | null; planned_on: string | null; worn_on: string | null; slot: Slot }>(
      `SELECT outfit_id, planned_on::text AS planned_on, worn_on::text AS worn_on, slot
       FROM outfit_calendar WHERE user_id = $1 AND id = $2 FOR UPDATE`,
      [userId, entryId],
    );
    const entry = rows[0];
    if (!entry) return { rollback: { error: "entry" } };
    if (!entry.worn_on) return { rollback: { error: "not_worn" } };
    if (entry.outfit_id && entry.outfit_id !== lockedOutfit) return { rollback: { error: "changed" } };
    await client.query("DELETE FROM item_wear_history WHERE entry_id = $1", [entryId]);

    const slotTaken =
      entry.planned_on &&
      (
        await client.query(
          "SELECT 1 FROM outfit_calendar WHERE user_id = $1 AND planned_on = $2 AND slot = $3 AND worn_on IS NULL",
          [userId, entry.planned_on, entry.slot],
        )
      ).rowCount;
    if (!entry.planned_on || !entry.outfit_id || slotTaken) {
      await client.query("DELETE FROM outfit_calendar WHERE id = $1", [entryId]);
      return null;
    }
    await client.query("UPDATE outfit_calendar SET worn_on = NULL, worn_recorded_at = NULL WHERE id = $1", [entryId]);
    return loadEntry(client, userId, entryId, today);
  });
}

/** Remove an entry; if it was worn, its copies leave the history (cascade). */
export async function deleteEntry(userId: string, entryId: string): Promise<boolean> {
  const { rowCount } = await pool.query("DELETE FROM outfit_calendar WHERE user_id = $1 AND id = $2", [userId, entryId]);
  return (rowCount ?? 0) > 0;
}

/**
 * "L'ho indossato" for a saved look: confirms its open plan for that day, or does nothing if the
 * look is already worn that day (idempotent), or records a new entry without a plan.
 */
export function wearSavedOutfit(
  userId: string,
  input: { outfitId: string; day: string; slot: Slot },
  today: string,
): Promise<CalendarResult<{ entry: CalendarEntry; outcome: WearOutcome }>> {
  type R = CalendarResult<{ entry: CalendarEntry; outcome: WearOutcome }>;
  return sameDayOnConflict(() =>
    withTransaction<R>(async (client) => {
      const { outfitId, day, slot } = input;
      await lockWearDay(client, userId, day);
      if (!(await lockOutfit(client, userId, outfitId))) return { rollback: { error: "outfit" } };

      const worn = await client.query<{ id: string }>(
        "SELECT id FROM outfit_calendar WHERE outfit_id = $1 AND worn_on = $2",
        [outfitId, day],
      );
      if (worn.rows[0]) {
        return { rollback: { entry: await loadEntry(client, userId, worn.rows[0].id, today), outcome: "già indossato" } };
      }

      // An open plan for that day (the same moment first) becomes the worn entry.
      const plan = await client.query<{ id: string }>(
        `SELECT id FROM outfit_calendar WHERE user_id = $1 AND outfit_id = $2 AND planned_on = $3 AND worn_on IS NULL
         ORDER BY (slot = $4) DESC LIMIT 1 FOR UPDATE`,
        [userId, outfitId, day, slot],
      );
      let entryId = plan.rows[0]?.id;
      const outcome: WearOutcome = entryId ? "confermato" : "creato";
      if (entryId) {
        await setWorn(client, entryId, day);
      } else {
        const created = await client.query<{ id: string }>(
          `INSERT INTO outfit_calendar (user_id, outfit_id, worn_on, slot, worn_recorded_at)
           VALUES ($1, $2, $3, $4, now()) RETURNING id`,
          [userId, outfitId, day, slot],
        );
        entryId = created.rows[0]!.id;
      }
      if ((await copyLookItems(client, userId, entryId, outfitId, day)) === 0) {
        return { rollback: { error: "no_items" } };
      }
      return { entry: await loadEntry(client, userId, entryId, today), outcome };
    }),
  );
}

/**
 * "Indosso questo oggi" for a look that was never saved (an AI card): a new worn entry with the
 * card's title. Two different cards on the same day are two entries (each garment still counts once
 * that day); the same garments again that day give back the existing worn entry ("già indossato"),
 * even if it has since been saved as a look.
 */
export function wearItems(
  userId: string,
  input: { itemIds: string[]; title?: string; day: string; slot: Slot },
  today: string,
): Promise<CalendarResult<{ entry: CalendarEntry; outcome: WearOutcome }>> {
  return withTransaction<CalendarResult<{ entry: CalendarEntry; outcome: WearOutcome }>>(async (client) => {
    await lockWearDay(client, userId, input.day);
    const owned = await lockOwnedItems(client, userId, input.itemIds);
    if (!owned) return { rollback: { error: "items" } };
    const same = await client.query<{ id: string }>(
      `SELECT c.id FROM outfit_calendar c
       WHERE c.user_id = $1 AND c.worn_on = $2
         AND ARRAY(SELECT h.item_id FROM item_wear_history h WHERE h.entry_id = c.id ORDER BY h.item_id) = ${SORTED_IDS("$3")}
       ORDER BY c.worn_recorded_at LIMIT 1`,
      [userId, input.day, owned],
    );
    if (same.rows[0]) {
      return { rollback: { entry: await loadEntry(client, userId, same.rows[0].id, today), outcome: "già indossato" } };
    }
    const { rows } = await client.query<{ id: string }>(
      `INSERT INTO outfit_calendar (user_id, title, worn_on, slot, worn_recorded_at)
       VALUES ($1, $2, $3, $4, now()) RETURNING id`,
      [userId, input.title ?? null, input.day, input.slot],
    );
    const entryId = rows[0]!.id;
    await client.query(
      `INSERT INTO item_wear_history (item_id, worn_on, entry_id)
       SELECT t.id, $2::date, $3 FROM unnest($1::uuid[]) WITH ORDINALITY AS t(id, ord) ORDER BY t.ord`,
      [owned, input.day, entryId],
    );
    return { entry: await loadEntry(client, userId, entryId, today), outcome: "creato" };
  });
}
