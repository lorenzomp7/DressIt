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
  lastWornAt: string | null;
  createdAt: string;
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
  weatherCode?: number;
  timezone?: string;
  /** Three-hour window of the occasion (local hours of the place). */
  event?: {
    start: string;
    end: string;
    label: string;
    source: "selettore" | "testo" | "adesso";
    description: string;
    weatherCode: number;
    minC: number;
    maxC: number;
    minApparentC: number;
    maxApparentC: number;
    precipitationProbability: number;
    windKmh: number;
  };
  swing?: { from: string; to: string; minApparentC: number; maxApparentC: number; rangeC: number };
  note?: string;
}

export interface Outfit {
  title: string;
  explanation: string;
  missingPiece: string | null;
  items: Item[];
  /** false se l'outfit non ha passato il controllo dell'API: niente «Indosso questo oggi». */
  complete?: boolean;
  /** Errori trovati dal controllo, in italiano (outfit incompleto). */
  problems?: string[];
  /** Avvisi che non bloccano l'outfit (es. senza scarpe perché nessuna è adatta al meteo). */
  warnings?: string[];
}

export interface OutfitSuggestion {
  reply: string;
  outfits: Outfit[];
  weather: Weather | null;
  /** Categorie da aggiungere quando i capi adatti sono pochi. */
  missingCategories?: Category[];
  /** Le regole «Non abbinare» hanno impedito ogni proposta: la reply invita a ricontrollarle. */
  rulesBlocked?: boolean;
}

/**
 * Il tipo di un capo come lo salvano e confrontano le regole (come subcategoryKey nell'API): spazi singoli,
 * minuscole, al più 40 caratteri.
 */
export const subcategoryKey = (v: string) => v.trim().toLocaleLowerCase("it").replace(/\s+/g, " ").slice(0, 40).trimEnd();

/** Un tipo di capo: categoria e tipo (minuscolo); tipo vuoto = tutta la categoria. */
export interface CategoryRef {
  category: Category;
  subcategory: string;
}

/** Un capo citato da una regola, con quanto serve per mostrarlo. */
export interface RuleItem {
  id: string;
  name: string;
  category: Category;
  subcategory: string;
  imageUrl: string;
}

/** Regola «Non abbinare»: due capi precisi o due tipi di capo mai nello stesso outfit. */
export type MismatchRule = { id: string; createdAt: string } & (
  | { kind: "capo"; items: [RuleItem, RuleItem] }
  | { kind: "categoria"; categories: [CategoryRef, CategoryRef] }
);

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
  /** Regole dello stylist nel codice, ultimi 7 giorni. */
  stylist: { skipped7d: number; inventedIds7d: number; rejectedOutfits7d: number; retries7d: number };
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
