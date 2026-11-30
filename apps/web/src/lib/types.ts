export type Category = "top" | "bottom" | "dress" | "outerwear" | "shoes" | "accessory" | "bag";
export type Season = "spring" | "summer" | "autumn" | "winter";
export type Formality = "sport" | "casual" | "smart_casual" | "business" | "formal";

export interface Item {
  id: string;
  imageUrl: string;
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
  /** Ultimo giorno indossato (YYYY-MM-DD), dallo storico delle conferme. */
  lastWornAt: string | null;
  createdAt: string;
}

export interface WearConfirmation {
  updated: number;
  /** Giorno registrato (YYYY-MM-DD). */
  date: string;
  /** Capi registrati da questa conferma (non già confermati quel giorno): quelli che «Annulla» toglie. */
  inserted: string[];
}

export interface User {
  id: string;
  /** null for guests (signed in with "Continua come ospite"). */
  email: string | null;
  displayName: string | null;
  isAdmin: boolean;
  isGuest: boolean;
}

export interface Weather {
  description: string;
  temperatureC: number;
  feelsLikeC: number;
  minC: number;
  maxC: number;
  precipitationProbability: number;
  windKmh: number;
}

export interface Outfit {
  title: string;
  explanation: string;
  missingPiece: string | null;
  items: Item[];
}

/** Look salvato e riutilizzabile («I miei look»). */
export interface SavedOutfit {
  id: string;
  title: string;
  source: "ai" | "manuale";
  favourite: boolean;
  createdAt: string;
  /** Capi ancora nell'armadio, nell'ordine del look. */
  items: Item[];
  /** Nomi dei capi eliminati dall'armadio dopo il salvataggio. */
  missingItems: string[];
}

export interface OutfitSuggestion {
  reply: string;
  outfits: Outfit[];
  weather: Weather | null;
}

export const CATEGORY_LABELS: Record<Category, string> = {
  top: "Sopra",
  bottom: "Sotto",
  dress: "Abiti",
  outerwear: "Capispalla",
  shoes: "Scarpe",
  accessory: "Accessori",
  bag: "Borse",
};

export const SEASON_LABELS: Record<Season, string> = {
  spring: "Primavera",
  summer: "Estate",
  autumn: "Autunno",
  winter: "Inverno",
};

export const FORMALITY_LABELS: Record<Formality, string> = {
  sport: "Sportivo",
  casual: "Casual",
  smart_casual: "Smart casual",
  business: "Business",
  formal: "Elegante",
};

export interface AdminStats {
  users: { total: number; last7d: number };
  items: { total: number; last7d: number; byCategory: Record<string, number> };
  ai: {
    kind: "tag" | "outfit";
    calls7d: number;
    errors7d: number;
    avgLatencyMs: number | null;
    p95LatencyMs: number | null;
  }[];
  recentErrors: { kind: string; statusCode: number | null; error: string | null; createdAt: string }[];
}

export interface AdminUser {
  id: string;
  /** null for guests. */
  email: string | null;
  isGuest: boolean;
  displayName: string | null;
  createdAt: string;
  itemCount: number;
  lastItemAt: string | null;
  aiCalls: number;
}

export interface AdminItem {
  id: string;
  /** null for guests. */
  ownerEmail: string | null;
  imageUrl: string;
  name: string;
  category: Category;
  colors: string[];
  material: string;
  formality: Formality;
  warmth: number;
  tags: string[];
  createdAt: string;
}
