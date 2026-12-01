import { z } from "zod";

export const CATEGORIES = [
  "top",
  "bottom",
  "dress",
  "outerwear",
  "shoes",
  "accessory",
  "bag",
] as const;
export type Category = (typeof CATEGORIES)[number];
export const SEASONS = ["spring", "summer", "autumn", "winter"] as const;
export const FORMALITY = ["sport", "casual", "smart_casual", "business", "formal"] as const;

/** Attributes the AI extracts from a photo and the user can later edit. */
export const GarmentAttributesSchema = z.object({
  name: z.string().describe("Nome breve in italiano, es. 'Camicia azzurra di lino'"),
  category: z.enum(CATEGORIES),
  subcategory: z.string().describe("es. camicia, jeans, sneakers, blazer"),
  colors: z.array(z.string()).describe("Colori principali in italiano, dal dominante"),
  pattern: z.string().describe("es. tinta unita, righe, quadri, floreale"),
  material: z.string().describe("Materiale stimato, es. lino, denim, lana"),
  seasons: z.array(z.enum(SEASONS)),
  formality: z.enum(FORMALITY),
  // Range is enforced in code (clampWarmth): structured outputs ignore min/max.
  warmth: z.number().int().describe("Da 1 (molto leggero) a 5 (molto caldo)"),
  tags: z.array(z.string()).describe("3-6 parole chiave di stile, es. minimal, estivo"),
  description: z.string().describe("Una frase che descrive il capo e come abbinarlo"),
});
export type GarmentAttributes = z.infer<typeof GarmentAttributesSchema>;

export function clampWarmth(value: number): number {
  return Math.min(5, Math.max(1, Math.round(value)));
}

export interface Item extends GarmentAttributes {
  id: string;
  userId: string;
  imageUrl: string;
  imageKey: string;
  /** Ultimo giorno indossato (YYYY-MM-DD), ricavato dallo storico: MAX(item_wear_history.worn_on). */
  lastWornAt: string | null;
  createdAt: string;
  updatedAt: string;
}

/** Fields a user may edit by hand after AI tagging. */
export const ItemUpdateSchema = GarmentAttributesSchema.partial().extend({
  warmth: z.number().int().min(1).max(5).optional(),
});
export type ItemUpdate = z.infer<typeof ItemUpdateSchema>;

// ---------------------------------------------------------------------------
// Giorni e fusi orari degli utilizzi (POST /items/wear, look, calendario, log_wear MCP)
// ---------------------------------------------------------------------------

/** Quanto indietro si può segnare un utilizzo: lo stylist ricorda solo gli ultimi 30 giorni. */
export const MAX_WEAR_DAYS_BACK = 30;

export const TimeZoneSchema = z
  .string()
  .max(64)
  .refine((value) => {
    try {
      new Intl.DateTimeFormat("it-IT", { timeZone: value });
      return true;
    } catch {
      return false;
    }
  }, "Fuso orario non valido")
  .default("Europe/Rome")
  .describe("Fuso orario IANA dell'utente, di base Europe/Rome");

/** Giorno di calendario YYYY-MM-DD. */
export const DaySchema = z.iso.date();

/** Momento della giornata di un look: più look nello stesso giorno (es. ufficio e cena). */
export const SLOTS = ["giorno", "sera", "altro"] as const;
export const SlotSchema = z.enum(SLOTS).default("giorno");
export type Slot = (typeof SLOTS)[number];

/** Calendar day (YYYY-MM-DD) in a timezone, `daysBack` days ago (negative = in the future). */
export function dayIn(timezone: string, daysBack = 0): string {
  const d = new Date(Date.now() - daysBack * 86_400_000);
  return new Intl.DateTimeFormat("en-CA", { timeZone: timezone, year: "numeric", month: "2-digit", day: "2-digit" }).format(d);
}

/** Why `day` cannot be recorded as worn in `timezone`, or null if it can (today or up to 30 days ago). */
export function wearDayError(day: string, timezone: string): string | null {
  if (day > dayIn(timezone)) return "Non si può segnare un giorno futuro.";
  if (day < dayIn(timezone, MAX_WEAR_DAYS_BACK)) {
    return `Si possono segnare solo gli ultimi ${MAX_WEAR_DAYS_BACK} giorni.`;
  }
  return null;
}
