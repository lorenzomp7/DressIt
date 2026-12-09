export type Category = "top" | "bottom" | "dress" | "outerwear" | "shoes" | "accessory" | "bag";
export type Season = "spring" | "summer" | "autumn" | "winter";
export type Formality = "sport" | "casual" | "smart_casual" | "business" | "formal";

export interface Item {
  id: string;
  imageUrl: string;
  /** Hex color derived from the image's dominant pixel, used as the loading placeholder. */
  dominantColor: string | null;
  name: string;
  category: Category;
  subcategory: string;
  colors: string[];
  pattern: string;
  material: string;
  seasons: Season[];
  formality: Formality;
  warmth: number;
  tags: string[];
  description: string;
  lastWornAt: string | null;
  createdAt: string;
}

export interface WearConfirmation { updated: number; date: string; inserted: string[]; }
export interface User { id: string; email: string | null; displayName: string | null; isAdmin: boolean; isGuest: boolean; }
export interface Weather {
  description: string; temperatureC: number; feelsLikeC: number; minC: number; maxC: number;
  precipitationProbability: number; windKmh: number; weatherCode?: number; timezone?: string;
  event?: { start: string; end: string; label: string; source: "selettore" | "testo" | "adesso"; description: string; weatherCode: number; minC: number; maxC: number; minApparentC: number; maxApparentC: number; precipitationProbability: number; windKmh: number };
  swing?: { from: string; to: string; minApparentC: number; maxApparentC: number; rangeC: number }; note?: string;
}
export interface Outfit { title: string; explanation: string; missingPiece: string | null; items: Item[]; complete?: boolean; problems?: string[]; warnings?: string[]; }
export type Slot = "giorno" | "sera" | "altro";
export const SLOT_LABELS: Record<Slot, string> = { giorno: "Giorno", sera: "Sera", altro: "Altro" };
export interface ReplacedPlan { outfitId: string; title: string; }
export interface CalendarEntry { id: string; outfitId: string | null; title: string; plannedOn: string | null; wornOn: string | null; slot: Slot; status: "pianificato" | "indossato" | "non indossato"; items: Item[]; }
export interface WearOutfitResult { entry: CalendarEntry; outcome: "creato" | "confermato" | "già indossato"; }
export interface SavedOutfit { id: string; title: string; source: "ai" | "manuale"; favourite: boolean; createdAt: string; items: Item[]; missingItems: string[]; timesWorn: number; lastWornOn: string | null; }
export interface OutfitSuggestion { reply: string; outfits: Outfit[]; weather: Weather | null; missingCategories?: Category[]; rulesBlocked?: boolean; }
export const subcategoryKey = (v: string) => v.trim().toLocaleLowerCase("it").replace(/\s+/g, " ").slice(0, 40).trimEnd();
export interface CategoryRef { category: Category; subcategory: string; }
export interface RuleItem { id: string; name: string; category: Category; subcategory: string; imageUrl: string; }
export type MismatchRule = { id: string; createdAt: string } & ({ kind: "capo"; items: [RuleItem, RuleItem] } | { kind: "categoria"; categories: [CategoryRef, CategoryRef] });
export const CATEGORY_LABELS: Record<Category, string> = { top: "Sopra", bottom: "Sotto", dress: "Abiti", outerwear: "Capispalla", shoes: "Scarpe", accessory: "Accessori", bag: "Borse" };
export const SEASON_LABELS: Record<Season, string> = { spring: "Primavera", summer: "Estate", autumn: "Autunno", winter: "Inverno" };
export const FORMALITY_LABELS: Record<Formality, string> = { sport: "Sportivo", casual: "Casual", smart_casual: "Smart casual", business: "Business", formal: "Elegante" };
export interface AdminStats { users: { total: number; last7d: number }; items: { total: number; last7d: number; byCategory: Record<string, number> }; ai: { kind: "tag" | "outfit"; calls7d: number; errors7d: number; avgLatencyMs: number | null; p95LatencyMs: number | null }[]; stylist: { skipped7d: number; inventedIds7d: number; rejectedOutfits7d: number; retries7d: number }; recentErrors: { kind: string; statusCode: number | null; error: string | null; createdAt: string }[]; }
export interface AdminUser { id: string; email: string | null; isGuest: boolean; displayName: string | null; createdAt: string; itemCount: number; lastItemAt: string | null; aiCalls: number; }
export interface AdminItem { id: string; ownerEmail: string | null; imageUrl: string; name: string; category: Category; colors: string[]; material: string; formality: Formality; warmth: number; tags: string[]; createdAt: string; }
