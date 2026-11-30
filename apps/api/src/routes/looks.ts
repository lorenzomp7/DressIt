// Look salvati (modifica 2). Le rotte statiche sotto /outfits (suggest) hanno la precedenza su
// /outfits/:id nel router di Fastify, e :id deve comunque essere un UUID.
import type { FastifyInstance } from "fastify";
import { z } from "zod";
import * as outfits from "../repositories/outfits.js";

const IdParams = z.object({ id: z.uuid() });

const ItemIdsSchema = z
  .array(z.uuid())
  .min(1)
  .max(20)
  .refine((ids) => new Set(ids).size === ids.length, "Capi ripetuti");
const TitleSchema = z.string().trim().min(1).max(80);

const CreateOutfitSchema = z.object({
  title: TitleSchema,
  source: z.enum(["ai", "manuale"]).default("manuale"),
  favourite: z.boolean().default(false),
  itemIds: ItemIdsSchema,
});

const UpdateOutfitSchema = z
  .object({ title: TitleSchema.optional(), favourite: z.boolean().optional(), itemIds: ItemIdsSchema.optional() })
  .refine((p) => Object.values(p).some((v) => v !== undefined), "Nessuna modifica");

const OUTFIT_NOT_FOUND = { error: "Look non trovato" };
const ITEMS_NOT_FOUND = { error: "Uno o più capi non trovati" };

export default async function lookRoutes(app: FastifyInstance) {
  app.addHook("onRequest", app.authenticate);

  app.get("/outfits", async (request) => {
    return { outfits: await outfits.listOutfits(request.user.sub) };
  });

  app.post("/outfits", async (request, reply) => {
    const body = CreateOutfitSchema.safeParse(request.body);
    if (!body.success) return reply.code(400).send({ error: "Dati non validi" });
    const outfit = await outfits.createOutfit(request.user.sub, body.data);
    return outfit ? reply.code(201).send({ outfit }) : reply.code(404).send(ITEMS_NOT_FOUND);
  });

  app.get("/outfits/:id", async (request, reply) => {
    const params = IdParams.safeParse(request.params);
    if (!params.success) return reply.code(400).send({ error: "ID non valido" });
    const outfit = await outfits.getOutfit(request.user.sub, params.data.id);
    return outfit ? { outfit } : reply.code(404).send(OUTFIT_NOT_FOUND);
  });

  /** Rename, (un)mark as favourite or replace the garments (in the new order). */
  app.patch("/outfits/:id", async (request, reply) => {
    const params = IdParams.safeParse(request.params);
    const body = UpdateOutfitSchema.safeParse(request.body);
    if (!params.success || !body.success) return reply.code(400).send({ error: "Dati non validi" });
    const result = await outfits.updateOutfit(request.user.sub, params.data.id, body.data);
    if ("notFound" in result) {
      return reply.code(404).send(result.notFound === "outfit" ? OUTFIT_NOT_FOUND : ITEMS_NOT_FOUND);
    }
    return { outfit: result };
  });

  app.delete("/outfits/:id", async (request, reply) => {
    const params = IdParams.safeParse(request.params);
    if (!params.success) return reply.code(400).send({ error: "ID non valido" });
    const deleted = await outfits.deleteOutfit(request.user.sub, params.data.id);
    return deleted ? reply.code(204).send() : reply.code(404).send(OUTFIT_NOT_FOUND);
  });
}
