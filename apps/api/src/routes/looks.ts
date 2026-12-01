// Look salvati (modifica 2) e calendario pianificato/indossato (modifiche 3 e 4). Le rotte statiche
// sotto /outfits (suggest, calendar, wear) hanno la precedenza su /outfits/:id nel router di
// Fastify, e :id deve comunque essere un UUID.
import type { FastifyInstance, FastifyReply } from "fastify";
import { z } from "zod";
import { DaySchema, dayIn, SlotSchema, TimeZoneSchema, wearDayError } from "../domain.js";
import * as calendar from "../repositories/calendar.js";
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
  /** Voce già indossata di una card AI non salvata, con gli stessi capi: conta per il nuovo look. */
  fromEntryId: z.uuid().optional(),
});

const UpdateOutfitSchema = z
  .object({ title: TitleSchema.optional(), favourite: z.boolean().optional(), itemIds: ItemIdsSchema.optional() })
  .refine((p) => Object.values(p).some((v) => v !== undefined), "Nessuna modifica");

const OUTFIT_NOT_FOUND = { error: "Look non trovato" };
const ITEMS_NOT_FOUND = { error: "Uno o più capi non trovati" };

/** Quanto avanti si può pianificare e quanto è largo al massimo un intervallo del calendario. */
const MAX_PLAN_DAYS_AHEAD = 60;
const MAX_CALENDAR_SPAN_DAYS = 62;

const CalendarQuery = z
  .object({ from: DaySchema, to: DaySchema, timezone: TimeZoneSchema })
  .refine(({ from, to }) => from <= to && (Date.parse(to) - Date.parse(from)) / 86_400_000 <= MAX_CALENDAR_SPAN_DAYS);

const PlanSchema = z.object({
  outfitId: z.uuid(),
  plannedOn: DaySchema,
  slot: SlotSchema,
  timezone: TimeZoneSchema,
});

const ConfirmSchema = z.object({ date: DaySchema.optional(), timezone: TimeZoneSchema });

/** Exactly one of: a saved look (outfitId) or the garments of an unsaved AI card (itemIds + title). */
const WearSchema = z
  .object({
    outfitId: z.uuid().optional(),
    itemIds: z.array(z.uuid()).min(1).max(20).optional(),
    title: TitleSchema.optional(),
    date: DaySchema.optional(),
    slot: SlotSchema,
    timezone: TimeZoneSchema,
  })
  .refine((b) => (b.outfitId === undefined) !== (b.itemIds === undefined), "Indica outfitId oppure itemIds");

const CALENDAR_ERRORS: Record<calendar.CalendarError, [number, string]> = {
  entry: [404, "Voce del calendario non trovata"],
  outfit: [404, OUTFIT_NOT_FOUND.error],
  items: [404, ITEMS_NOT_FOUND.error],
  already_worn: [409, "Questo look è già segnato come indossato."],
  same_day: [409, "Questo look è già segnato come indossato quel giorno."],
  no_items: [409, "Il look non ha più capi"],
  not_worn: [409, "Questo look non è segnato come indossato."],
  changed: [409, "Il look o il calendario sono cambiati nel frattempo: riprova."],
};

function sendCalendarError(reply: FastifyReply, error: calendar.CalendarError) {
  const [status, message] = CALENDAR_ERRORS[error];
  return reply.code(status).send({ error: message });
}

const isError = <T>(r: calendar.CalendarResult<T>): r is { error: calendar.CalendarError } =>
  r !== null && typeof r === "object" && "error" in r;

export default async function lookRoutes(app: FastifyInstance) {
  app.addHook("onRequest", app.authenticate);

  app.get("/outfits", async (request) => {
    return { outfits: await outfits.listOutfits(request.user.sub) };
  });

  app.post("/outfits", async (request, reply) => {
    const body = CreateOutfitSchema.safeParse(request.body);
    if (!body.success) return reply.code(400).send({ error: "Dati non validi" });
    const result = await outfits.createOutfit(request.user.sub, body.data);
    if (!result) return reply.code(404).send(ITEMS_NOT_FOUND);
    // A card already saved gives back its look (200) instead of a duplicate.
    return reply.code(result.created ? 201 : 200).send({ outfit: result.outfit });
  });

  // --- Calendario (modifica 3) -------------------------------------------------------------

  /** Planned and worn looks between two days (at most 62 days). */
  app.get("/outfits/calendar", async (request, reply) => {
    const q = CalendarQuery.safeParse(request.query);
    if (!q.success) return reply.code(400).send({ error: "Intervallo di date non valido" });
    const { from, to, timezone } = q.data;
    return { entries: await calendar.listCalendar(request.user.sub, from, to, dayIn(timezone)) };
  });

  /** Plan a saved look from today up to 60 days ahead; replaces the open plan of that day and moment → { entry, replaced }. */
  app.post("/outfits/calendar", async (request, reply) => {
    const body = PlanSchema.safeParse(request.body);
    if (!body.success) return reply.code(400).send({ error: "Dati non validi" });
    const { outfitId, plannedOn, slot, timezone } = body.data;
    const today = dayIn(timezone);
    if (plannedOn < today) return reply.code(400).send({ error: "Non si può pianificare un giorno passato." });
    if (plannedOn > dayIn(timezone, -MAX_PLAN_DAYS_AHEAD)) {
      return reply.code(400).send({ error: `Si può pianificare al massimo ${MAX_PLAN_DAYS_AHEAD} giorni avanti.` });
    }
    const result = await calendar.planOutfit(request.user.sub, { outfitId, plannedOn, slot }, today);
    // replaced: the look of the open plan this one took the place of (for «Annulla» in the PWA), or null.
    return isError(result) ? sendCalendarError(reply, result.error) : reply.code(201).send(result);
  });

  /** Confirm a planned look as worn (today or a past day): only now it enters the memory. */
  app.post("/outfits/calendar/:id/wear", async (request, reply) => {
    const params = IdParams.safeParse(request.params);
    const body = ConfirmSchema.safeParse(request.body ?? {});
    if (!params.success || !body.success) return reply.code(400).send({ error: "Dati non validi" });
    const { timezone } = body.data;
    const date = body.data.date ?? dayIn(timezone);
    const dayError = wearDayError(date, timezone);
    if (dayError) return reply.code(400).send({ error: dayError });
    const result = await calendar.confirmEntry(request.user.sub, params.data.id, date, dayIn(timezone));
    return isError(result) ? sendCalendarError(reply, result.error) : { entry: result };
  });

  /** Undo a confirmation: back to "pianificato" if it was planned, otherwise the entry goes (entry: null). */
  app.delete("/outfits/calendar/:id/wear", async (request, reply) => {
    const params = IdParams.safeParse(request.params);
    const q = z.object({ timezone: TimeZoneSchema }).safeParse(request.query);
    if (!params.success || !q.success) return reply.code(400).send({ error: "Dati non validi" });
    const result = await calendar.unconfirmEntry(request.user.sub, params.data.id, dayIn(q.data.timezone));
    return isError(result) ? sendCalendarError(reply, result.error) : { entry: result };
  });

  app.delete("/outfits/calendar/:id", async (request, reply) => {
    const params = IdParams.safeParse(request.params);
    if (!params.success) return reply.code(400).send({ error: "ID non valido" });
    const deleted = await calendar.deleteEntry(request.user.sub, params.data.id);
    return deleted ? reply.code(204).send() : sendCalendarError(reply, "entry");
  });

  /**
   * "L'ho indossato" / "Indosso questo oggi". A saved look confirms the open plan of that day (200),
   * is idempotent if already worn that day (200), or records a new entry without a plan (201).
   * An unsaved AI card (itemIds) always records a new entry (201): two looks a day are two events.
   */
  app.post("/outfits/wear", async (request, reply) => {
    const body = WearSchema.safeParse(request.body);
    if (!body.success) return reply.code(400).send({ error: "Dati non validi" });
    const { outfitId, itemIds, title, slot, timezone } = body.data;
    const today = dayIn(timezone);
    const day = body.data.date ?? today;
    const dayError = wearDayError(day, timezone);
    if (dayError) return reply.code(400).send({ error: dayError });
    const result = outfitId
      ? await calendar.wearSavedOutfit(request.user.sub, { outfitId, day, slot }, today)
      : await calendar.wearItems(request.user.sub, { itemIds: itemIds!, title, day, slot }, today);
    if (isError(result)) return sendCalendarError(reply, result.error);
    return reply.code(result.outcome === "creato" ? 201 : 200).send(result);
  });

  // --- Look salvati (modifica 2) ------------------------------------------------------------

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
