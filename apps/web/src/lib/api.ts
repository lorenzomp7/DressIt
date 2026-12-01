import type {
  AdminItem,
  AdminStats,
  AdminUser,
  CalendarEntry,
  CategoryRef,
  Item,
  MismatchRule,
  OutfitSuggestion,
  ReplacedPlan,
  SavedOutfit,
  Slot,
  User,
  Weather,
  WearConfirmation,
  WearOutfitResult,
} from "./types";

// Inlined at build time (the GitHub Pages workflow sets it). A bare host gets https:// added.
const RAW_API_URL = process.env.NEXT_PUBLIC_API_URL || "http://localhost:4000";
export const API_URL = (/^https?:\/\//.test(RAW_API_URL) ? RAW_API_URL : `https://${RAW_API_URL}`).replace(
  /\/$/,
  "",
);

const TOKEN_KEY = "dressit.token";

export class ApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message);
  }
}

export const tokenStore = {
  get(): string | null {
    try {
      return localStorage.getItem(TOKEN_KEY);
    } catch {
      return null;
    }
  },
  set(token: string | null) {
    try {
      if (token) localStorage.setItem(TOKEN_KEY, token);
      else localStorage.removeItem(TOKEN_KEY);
    } catch {
      /* private mode: session lasts until reload */
    }
  },
};

/** Called on 401 so the UI can redirect to login. Set by AuthProvider. */
let onUnauthorized: (() => void) | null = null;
export function setUnauthorizedHandler(fn: (() => void) | null) {
  onUnauthorized = fn;
}

/**
 * The API can be briefly unreachable (a deploy restarting its container, a flaky mobile network).
 * The browser then reports a network error: retry with backoff instead of failing on the first try.
 */
const WAKE_UP_DELAYS_MS = [2_000, 4_000, 8_000, 15_000, 15_000, 15_000, 15_000];

async function fetchWithWakeUp(url: string, init: RequestInit): Promise<Response> {
  for (let attempt = 0; ; attempt++) {
    try {
      return await fetch(url, init);
    } catch {
      const delay = WAKE_UP_DELAYS_MS[attempt];
      if (delay === undefined || (typeof navigator !== "undefined" && !navigator.onLine)) {
        throw new ApiError(
          "Impossibile contattare il server. Controlla la connessione e riprova.",
          0,
        );
      }
      await new Promise((resolve) => setTimeout(resolve, delay));
    }
  }
}

/** Fire-and-forget ping so the API starts booting as soon as the app opens. */
export function wakeUpApi(): void {
  fetch(`${API_URL}/health`, { cache: "no-store" }).catch(() => undefined);
}

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const headers = new Headers(init.headers);
  const token = tokenStore.get();
  if (token) headers.set("Authorization", `Bearer ${token}`);
  if (init.body && !(init.body instanceof FormData)) headers.set("Content-Type", "application/json");

  const res = await fetchWithWakeUp(`${API_URL}${path}`, { ...init, headers });

  if (res.status === 204) return undefined as T;
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    if (res.status === 401 && token) onUnauthorized?.();
    throw new ApiError(data.error ?? `Errore ${res.status}`, res.status);
  }
  return data as T;
}

const json = (body: unknown) => JSON.stringify(body);
/** Fuso orario del dispositivo: decide cosa è «oggi» per le conferme e il calendario. */
const timeZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;

/** Giorno YYYY-MM-DD sul dispositivo, spostato di `offsetDays` (negativo = passato). */
export function localDay(offsetDays = 0): string {
  const d = new Date();
  d.setDate(d.getDate() + offsetDays);
  return new Intl.DateTimeFormat("en-CA", { year: "numeric", month: "2-digit", day: "2-digit" }).format(d);
}

export const api = {
  register: (email: string, password: string, displayName?: string) =>
    request<{ token: string; user: User }>("/auth/register", {
      method: "POST",
      body: json({ email, password, displayName }),
    }),
  login: (email: string, password: string) =>
    request<{ token: string; user: User }>("/auth/login", {
      method: "POST",
      body: json({ email, password }),
    }),
  /** "Continua come ospite": a user with no email or password. */
  guest: () => request<{ token: string; user: User }>("/auth/guest", { method: "POST" }),
  /** A guest creates an account and keeps the wardrobe. */
  upgrade: (email: string, password: string, displayName?: string) =>
    request<{ token: string; user: User }>("/auth/upgrade", {
      method: "POST",
      body: json({ email, password, displayName }),
    }),
  /** For guests also returns a renewed token (their access lasts as long as they use the app). */
  me: () => request<{ user: User; token?: string }>("/auth/me"),

  listItems: () => request<{ items: Item[] }>("/items").then((r) => r.items),
  getItem: (id: string) => request<{ item: Item }>(`/items/${id}`).then((r) => r.item),
  uploadItem: (file: Blob, filename = "capo.jpg") => {
    const form = new FormData();
    form.append("image", file, filename);
    return request<{ item: Item }>("/items", { method: "POST", body: form }).then((r) => r.item);
  },
  updateItem: (id: string, patch: Partial<Item>) =>
    request<{ item: Item }>(`/items/${id}`, { method: "PATCH", body: json(patch) }).then((r) => r.item),
  deleteItem: (id: string) => request<void>(`/items/${id}`, { method: "DELETE" }),
  /** Conferma i capi come indossati oggi o in un giorno passato (YYYY-MM-DD, fino a 30 giorni fa). */
  markWorn: (itemIds: string[], date?: string) =>
    request<WearConfirmation>("/items/wear", { method: "POST", body: json({ itemIds, date, timezone: timeZone() }) }),
  /** Annulla le conferme dirette di un giorno: solo questi capi o, senza elenco, tutte. */
  unmarkWorn: (date: string, itemIds?: string[]) =>
    request<{ removed: number }>(
      `/items/wear?date=${date}${itemIds?.length ? `&itemIds=${itemIds.join(",")}` : ""}`,
      { method: "DELETE" },
    ),

  listOutfits: () => request<{ outfits: SavedOutfit[] }>("/outfits").then((r) => r.outfits),
  getOutfit: (id: string) => request<{ outfit: SavedOutfit }>(`/outfits/${id}`).then((r) => r.outfit),
  /** Una card AI già salvata restituisce il look esistente; `fromEntryId` collega il giorno già indossato. */
  createOutfit: (body: {
    title: string;
    itemIds: string[];
    source?: SavedOutfit["source"];
    favourite?: boolean;
    fromEntryId?: string;
  }) =>
    request<{ outfit: SavedOutfit }>("/outfits", { method: "POST", body: json(body) }).then((r) => r.outfit),
  updateOutfit: (id: string, patch: { title?: string; favourite?: boolean; itemIds?: string[] }) =>
    request<{ outfit: SavedOutfit }>(`/outfits/${id}`, { method: "PATCH", body: json(patch) }).then((r) => r.outfit),
  deleteOutfit: (id: string) => request<void>(`/outfits/${id}`, { method: "DELETE" }),

  /** Look pianificati e indossati tra due giorni (al massimo 62). */
  calendar: (from: string, to: string) =>
    request<{ entries: CalendarEntry[] }>(`/outfits/calendar?from=${from}&to=${to}&timezone=${encodeURIComponent(timeZone())}`).then(
      (r) => r.entries,
    ),
  /** Sostituisce il piano aperto dello stesso giorno e momento: `replaced` dice quale look era (o null). */
  planOutfit: (outfitId: string, plannedOn: string, slot: Slot = "giorno") =>
    request<{ entry: CalendarEntry; replaced: ReplacedPlan | null }>("/outfits/calendar", {
      method: "POST",
      body: json({ outfitId, plannedOn, slot, timezone: timeZone() }),
    }),
  /** Conferma un look pianificato come indossato (di base oggi). */
  confirmEntry: (id: string, date?: string) =>
    request<{ entry: CalendarEntry }>(`/outfits/calendar/${id}/wear`, {
      method: "POST",
      body: json({ date, timezone: timeZone() }),
    }).then((r) => r.entry),
  /** Annulla la conferma: torna pianificato o, se non era pianificato, la voce sparisce (null). */
  unconfirmEntry: (id: string) =>
    request<{ entry: CalendarEntry | null }>(`/outfits/calendar/${id}/wear?timezone=${encodeURIComponent(timeZone())}`, {
      method: "DELETE",
    }).then((r) => r.entry),
  deleteEntry: (id: string) => request<void>(`/outfits/calendar/${id}`, { method: "DELETE" }),
  /** «L'ho indossato» per un look salvato (outfitId) o per una card AI non salvata (itemIds + titolo). */
  wearOutfit: (
    body: ({ outfitId: string } | { itemIds: string[]; title?: string }) & { date?: string; slot?: Slot },
  ) =>
    request<WearOutfitResult>("/outfits/wear", { method: "POST", body: json({ ...body, timezone: timeZone() }) }),

  weather: (lat: number, lon: number) =>
    request<{ weather: Weather }>(`/weather?lat=${lat}&lon=${lon}`).then((r) => r.weather),
  suggest: (body: {
    message: string;
    history: { role: "user" | "assistant"; content: string }[];
    location?: { lat: number; lon: number };
    timezone: string;
    /** When the occasion is (ISO 8601): the stylist uses the forecast for that hour. */
    at?: string;
  }) => request<OutfitSuggestion>("/outfits/suggest", { method: "POST", body: json(body) }),

  /** Regole «Non abbinare»: coppie di capi o di tipi di capo che lo stylist non propone mai insieme. */
  mismatchRules: {
    list: () => request<{ rules: MismatchRule[]; limit: number }>("/mismatch-rules"),
    /** Crea la regola, o restituisce quella già presente (anche con i lati invertiti) con created false. */
    create: (
      body: { kind: "capo"; itemIds: [string, string] } | { kind: "categoria"; a: CategoryRef; b: CategoryRef },
    ) => request<{ rule: MismatchRule; created: boolean }>("/mismatch-rules", { method: "POST", body: json(body) }),
    remove: (id: string) => request<void>(`/mismatch-rules/${id}`, { method: "DELETE" }),
  },

  admin: {
    stats: () => request<AdminStats>("/admin/stats"),
    users: () => request<{ users: AdminUser[] }>("/admin/users").then((r) => r.users),
    items: (userId?: string) =>
      request<{ items: AdminItem[] }>(`/admin/items?limit=60${userId ? `&userId=${userId}` : ""}`).then(
        (r) => r.items,
      ),
    deleteUser: (id: string) => request<void>(`/admin/users/${id}`, { method: "DELETE" }),
  },
};
