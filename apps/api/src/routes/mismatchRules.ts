// Regole «Non abbinare» (modifica 33): coppie di capi o di tipi di capo che lo stylist non propone mai insieme.
import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { CATEGORIES } from "../domain.js";
import * as rules from "../repositories/mismatchRules.js";
import { subcategoryKey } from "../services/outfitRules.js";

const IdParams = z.object({ id: z.uuid() });

/** Un tipo di capo: categoria e tipo (vuoto = tutta la categoria), normalizzato come nei confronti. */
const Side = z.object({
  category: z.enum(CATEGORIES),
  subcategory: z.string().max(40).default("").transform(subcategoryKey),
});

const CreateSchema = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("capo"), itemIds: z.tuple([z.uuid(), z.uuid()]) }),
  z.object({ kind: z.literal("categoria"), a: Side, b: Side }),
]);

export default async function mismatchRuleRoutes(app: FastifyInstance) {
  app.addHook("onRequest", app.authenticate);

  app.get("/mismatch-rules", async (request) => {
    return { rules: await rules.listRules(request.user.sub), limit: rules.MAX_MISMATCH_RULES };
  });

  /** 201 se la regola è nuova, 200 se c'era già (anche con i lati invertiti); `created` lo dice anche nel corpo. */
  app.post("/mismatch-rules", async (request, reply) => {
    const body = CreateSchema.safeParse(request.body);
    if (!body.success) return reply.code(400).send({ error: "Dati non validi" });
    const userId = request.user.sub;
    let result: rules.CreateResult;
    if (body.data.kind === "capo") {
      const [a, b] = body.data.itemIds;
      if (a.toLowerCase() === b.toLowerCase()) return reply.code(400).send({ error: "Scegli due capi diversi." });
      result = await rules.createItemRule(userId, a, b);
    } else {
      const { a, b } = body.data;
      if (a.category === b.category && a.subcategory === b.subcategory) {
        return reply.code(400).send({ error: "Scegli due tipi di capo diversi." });
      }
      result = await rules.createCategoryRule(userId, a, b);
    }
    if (result === "not_found") return reply.code(404).send({ error: "Capo non trovato" });
    if (result === "limit") {
      return reply
        .code(409)
        .send({ error: `Hai già ${rules.MAX_MISMATCH_RULES} regole: eliminane qualcuna prima di aggiungerne altre.` });
    }
    return reply.code(result.created ? 201 : 200).send({ rule: result.rule, created: result.created });
  });

  app.delete("/mismatch-rules/:id", async (request, reply) => {
    const params = IdParams.safeParse(request.params);
    if (!params.success) return reply.code(400).send({ error: "ID non valido" });
    const deleted = await rules.deleteRule(request.user.sub, params.data.id);
    return deleted ? reply.code(204).send() : reply.code(404).send({ error: "Regola non trovata" });
  });
}
