import type { PoolClient } from "pg";
import { pool } from "../db/pool.js";
import type { Category } from "../domain.js";
import type { CategoryRef } from "../services/outfitRules.js";

/** Regole «Non abbinare» per utente: oltre, le proposte rischiano di sparire (e la pagina lo dice). */
export const MAX_MISMATCH_RULES = 100;

/** Un capo di una regola, quanto basta alla pagina: nome, tipo e foto. */
export interface RuleItem {
  id: string;
  name: string;
  category: Category;
  subcategory: string;
  imageUrl: string;
}

export type MismatchRuleDto = { id: string; createdAt: string } & (
  | { kind: "capo"; items: [RuleItem, RuleItem] }
  | { kind: "categoria"; categories: [CategoryRef, CategoryRef] }
);

export type CreateResult = { rule: MismatchRuleDto; created: boolean } | "not_found" | "limit";

interface RuleRow {
  id: string;
  kind: "capo" | "categoria";
  created_at: Date;
  category_a: Category | null;
  subcategory_a: string;
  category_b: Category | null;
  subcategory_b: string;
  a_id: string | null;
  a_name: string | null;
  a_category: Category | null;
  a_subcategory: string | null;
  a_image_url: string | null;
  b_id: string | null;
  b_name: string | null;
  b_category: Category | null;
  b_subcategory: string | null;
  b_image_url: string | null;
}

const SELECT_RULES = `
  SELECT r.id, r.kind, r.created_at, r.category_a, r.subcategory_a, r.category_b, r.subcategory_b,
         a.id AS a_id, a.name AS a_name, a.category AS a_category, a.subcategory AS a_subcategory, a.image_url AS a_image_url,
         b.id AS b_id, b.name AS b_name, b.category AS b_category, b.subcategory AS b_subcategory, b.image_url AS b_image_url
  FROM mismatch_rules r
  LEFT JOIN items a ON a.id = r.item_a
  LEFT JOIN items b ON b.id = r.item_b`;

function toDto(r: RuleRow): MismatchRuleDto {
  const base = { id: r.id, createdAt: r.created_at.toISOString() };
  if (r.kind === "capo") {
    const item = (side: "a" | "b"): RuleItem => ({
      id: r[`${side}_id`]!,
      name: r[`${side}_name`]!,
      category: r[`${side}_category`]!,
      subcategory: r[`${side}_subcategory`]!,
      imageUrl: r[`${side}_image_url`]!,
    });
    return { ...base, kind: "capo", items: [item("a"), item("b")] };
  }
  return {
    ...base,
    kind: "categoria",
    categories: [
      { category: r.category_a!, subcategory: r.subcategory_a },
      { category: r.category_b!, subcategory: r.subcategory_b },
    ],
  };
}

/** Le regole dell'utente, dalla più recente, con nome e foto dei capi. */
export async function listRules(userId: string): Promise<MismatchRuleDto[]> {
  const { rows } = await pool.query<RuleRow>(
    `${SELECT_RULES} WHERE r.user_id = $1 ORDER BY r.created_at DESC, r.id`,
    [userId],
  );
  return rows.map(toDto);
}

async function getRule(userId: string, id: string): Promise<MismatchRuleDto | null> {
  const { rows } = await pool.query<RuleRow>(`${SELECT_RULES} WHERE r.user_id = $1 AND r.id = $2`, [userId, id]);
  return rows[0] ? toDto(rows[0]) : null;
}

/**
 * Crea una regola in una transazione che blocca la riga dell'utente: due richieste insieme non superano il
 * limite. Ordine: regola già presente (anche con i lati invertiti) → limite → INSERT. Con un conflitto
 * imprevisto (ON CONFLICT) si rilegge quella esistente.
 */
async function createRule(
  userId: string,
  find: (client: PoolClient) => Promise<string | null>,
  check: (client: PoolClient) => Promise<boolean>,
  insert: (client: PoolClient) => Promise<string | null>,
): Promise<CreateResult> {
  const client = await pool.connect();
  let id: string | null;
  let created = false;
  try {
    await client.query("BEGIN");
    await client.query("SELECT 1 FROM users WHERE id = $1 FOR NO KEY UPDATE", [userId]);
    if (!(await check(client))) {
      await client.query("ROLLBACK");
      return "not_found";
    }
    id = await find(client);
    if (!id) {
      const { rows } = await client.query<{ n: number }>(
        "SELECT count(*)::int AS n FROM mismatch_rules WHERE user_id = $1",
        [userId],
      );
      if (rows[0]!.n >= MAX_MISMATCH_RULES) {
        await client.query("ROLLBACK");
        return "limit";
      }
      id = await insert(client);
      created = id !== null;
      id ??= await find(client);
    }
    await client.query("COMMIT");
  } catch (err) {
    await client.query("ROLLBACK");
    throw err;
  } finally {
    client.release();
  }
  const rule = id ? await getRule(userId, id) : null;
  if (!rule) throw new Error("regola appena salvata non trovata");
  return { rule, created };
}

/** Regola tra due capi dell'utente; "not_found" se uno dei due non è suo (o non esiste). */
export function createItemRule(userId: string, itemA: string, itemB: string): Promise<CreateResult> {
  const [a, b] = [itemA.toLowerCase(), itemB.toLowerCase()];
  return createRule(
    userId,
    async (client) =>
      (
        await client.query<{ id: string }>(
          `SELECT id FROM mismatch_rules
           WHERE user_id = $1 AND kind = 'capo'
             AND LEAST(item_a, item_b) = LEAST($2::uuid, $3::uuid)
             AND GREATEST(item_a, item_b) = GREATEST($2::uuid, $3::uuid)`,
          [userId, a, b],
        )
      ).rows[0]?.id ?? null,
    async (client) =>
      (
        await client.query("SELECT id FROM items WHERE user_id = $1 AND id = ANY($2::uuid[]) FOR SHARE", [
          userId,
          [a, b],
        ])
      ).rowCount === 2,
    async (client) =>
      (
        await client.query<{ id: string }>(
          `INSERT INTO mismatch_rules (user_id, kind, item_a, item_b) VALUES ($1, 'capo', $2, $3)
           ON CONFLICT DO NOTHING RETURNING id`,
          [userId, a, b],
        )
      ).rows[0]?.id ?? null,
  );
}

/** Regola tra due tipi di capo (tipi già normalizzati dal chiamante). */
export async function createCategoryRule(userId: string, a: CategoryRef, b: CategoryRef): Promise<CreateResult> {
  return createRule(
    userId,
    async (client) =>
      (
        await client.query<{ id: string }>(
          `SELECT id FROM mismatch_rules
           WHERE user_id = $1 AND kind = 'categoria'
             AND ((category_a, subcategory_a, category_b, subcategory_b) = ($2, $3, $4, $5)
               OR (category_a, subcategory_a, category_b, subcategory_b) = ($4, $5, $2, $3))`,
          [userId, a.category, a.subcategory, b.category, b.subcategory],
        )
      ).rows[0]?.id ?? null,
    async () => true,
    async (client) =>
      (
        await client.query<{ id: string }>(
          `INSERT INTO mismatch_rules (user_id, kind, category_a, subcategory_a, category_b, subcategory_b)
           VALUES ($1, 'categoria', $2, $3, $4, $5)
           ON CONFLICT DO NOTHING RETURNING id`,
          [userId, a.category, a.subcategory, b.category, b.subcategory],
        )
      ).rows[0]?.id ?? null,
  );
}

/** true se la regola era dell'utente ed è stata eliminata. */
export async function deleteRule(userId: string, id: string): Promise<boolean> {
  const { rowCount } = await pool.query("DELETE FROM mismatch_rules WHERE user_id = $1 AND id = $2", [userId, id]);
  return (rowCount ?? 0) > 0;
}
