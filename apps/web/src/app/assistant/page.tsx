"use client";

import { Ban, Camera, CloudSun, MapPin, Send, Sparkles } from "lucide-react";
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Suspense, useEffect, useRef, useState } from "react";
import { Spinner } from "@/components/AuthProvider";
import { OutfitCard } from "@/components/OutfitCard";
import { api, ApiError } from "@/lib/api";
import { getLocation, type Coords } from "@/lib/location";
import { futureOccasion, type FutureOccasion } from "@/lib/occasion";
import type { Category, Outfit, Weather } from "@/lib/types";

interface Message {
  role: "user" | "assistant";
  content: string;
  outfits?: Outfit[];
  /** Categorie da aggiungere quando i capi adatti sono pochi. */
  missingCategories?: Category[];
  /** Le regole «Non abbinare» hanno impedito ogni proposta. */
  rulesBlocked?: boolean;
  /** Occasione di un altro giorno: le card propongono di pianificare il look invece di «Indosso questo oggi». */
  occasion?: FutureOccasion | null;
  error?: boolean;
}

const SUGGESTIONS = [
  "Cosa mi metto oggi per l'ufficio?",
  "Outfit casual per il weekend",
  "Ho una cena elegante stasera",
  "Look comodo per viaggiare",
];

type When = "auto" | "adesso" | "stasera" | "domattina" | "domanisera" | "scegli";

const WHEN_LABELS: Record<When, string> = {
  auto: "Automatico",
  adesso: "Adesso",
  stasera: "Stasera",
  domattina: "Domani mattina",
  domanisera: "Domani sera",
  scegli: "Scegli…",
};

/** "YYYY-MM-DDTHH:MM" in the device's local time, as <input type="datetime-local"> wants it. */
function toLocalInput(d: Date): string {
  const p = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
}

/** Last moment the forecast covers: the day after tomorrow at 23:00, local time. */
function latestPickable(): Date {
  const d = new Date();
  d.setDate(d.getDate() + 2);
  d.setHours(23, 0, 0, 0);
  return d;
}

/** "9°C", "2–4°C", "da -4 a -2°C". */
function tempRange(min: number, max: number): string {
  if (min === max) return `${min}°C`;
  return min < 0 || max < 0 ? `da ${min} a ${max}°C` : `${min}–${max}°C`;
}

/** Pieces of the weather chip: the occasion's forecast if there is one, else the current weather. */
function weatherChip(w: Weather): string[] {
  const e = w.event;
  if (!e || e.source === "adesso") return [`${w.temperatureC}°C`, w.description];
  const parts = [e.label, tempRange(e.minApparentC, e.maxApparentC)];
  if (e.weatherCode >= 51 || e.precipitationProbability >= 50) parts.push(`${e.description} ${e.precipitationProbability}%`);
  return parts;
}

/** When the occasion is, for the API; undefined lets the stylist deduce it from the message. */
function eventTime(when: When, custom: string): string | undefined {
  const now = new Date();
  const day = (days: number, hour: number) => {
    const d = new Date(now);
    d.setDate(d.getDate() + days);
    d.setHours(hour, 0, 0, 0);
    return d;
  };
  const notPast = (d: Date) => (d < now ? now : d).toISOString();
  switch (when) {
    case "auto":
      return undefined;
    case "adesso":
      return now.toISOString();
    case "stasera":
      return notPast(day(0, 20));
    case "domattina":
      return day(1, 8).toISOString();
    case "domanisera":
      return day(1, 20).toISOString();
    case "scegli": {
      const d = new Date(custom);
      return custom && !Number.isNaN(d.getTime()) ? notPast(d) : undefined;
    }
  }
}

/** What the model sees of its own past turns: the reply plus the outfits it proposed. */
function toHistoryContent(m: Message): string {
  if (!m.outfits?.length) return m.content;
  const outfits = m.outfits
    .map(
      (o) =>
        `- ${o.title}${o.complete === false ? " (incompleto)" : ""}: ${o.items.map((i) => `${i.name} [${i.id}]`).join(", ")}`,
    )
    .join("\n");
  return `${m.content}\n\nOutfit proposti:\n${outfits}`;
}

function Assistant() {
  const params = useSearchParams();
  const [messages, setMessages] = useState<Message[]>([]);
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);
  const [useWeather, setUseWeather] = useState(true);
  const [coords, setCoords] = useState<Coords | null>(null);
  const [weather, setWeather] = useState<Weather | null>(null);
  const [when, setWhen] = useState<When>("auto");
  const [customWhen, setCustomWhen] = useState("");
  const [whenError, setWhenError] = useState<string | null>(null);
  const bottom = useRef<HTMLDivElement>(null);
  const autoSent = useRef(false);

  useEffect(() => {
    bottom.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, busy]);

  async function send(text: string) {
    const message = text.trim();
    if (!message || busy) return;
    if (useWeather && when === "scegli" && customWhen) {
      // The browser does not enforce min/max on typed values: check before sending.
      const problem =
        customWhen < toLocalInput(new Date())
          ? "L'ora scelta è già passata: scegline un'altra."
          : customWhen > toLocalInput(latestPickable())
            ? "Si può scegliere al massimo fino a dopodomani alle 23:00."
            : null;
      setWhenError(problem);
      if (problem) return;
    }
    const history = messages.filter((m) => !m.error).map((m) => ({ role: m.role, content: toHistoryContent(m) }));
    setMessages((prev) => [...prev, { role: "user", content: message }]);
    setInput("");
    setBusy(true);

    try {
      let location = coords;
      if (useWeather && !location) {
        location = await getLocation();
        setCoords(location);
        if (!location) setUseWeather(false);
      }
      const res = await api.suggest({
        message,
        history,
        location: useWeather && location ? location : undefined,
        timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
        at: useWeather && location ? eventTime(when, customWhen) : undefined,
      });
      if (res.weather) setWeather(res.weather);
      setMessages((prev) => [
        ...prev,
        {
          role: "assistant",
          content: res.reply,
          outfits: res.outfits,
          missingCategories: res.missingCategories,
          rulesBlocked: res.rulesBlocked,
          occasion: futureOccasion(res.weather),
        },
      ]);
    } catch (err) {
      setMessages((prev) => [
        ...prev,
        {
          role: "assistant",
          content: err instanceof ApiError ? err.message : "Qualcosa è andato storto, riprova.",
          error: true,
        },
      ]);
    } finally {
      setBusy(false);
    }
  }

  // Deep link from the home card: /assistant?q=...
  useEffect(() => {
    const q = params.get("q");
    if (q && !autoSent.current) {
      autoSent.current = true;
      void send(q);
    }
  }, [params]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div className="flex min-h-[calc(100dvh-8rem)] flex-col">
      <header className="mb-4 flex items-center justify-between gap-2">
        <h1 className="flex items-center gap-2 text-2xl font-bold tracking-tight">
          <Sparkles className="size-6 text-accent" aria-hidden /> Stylist
        </h1>
        <button
          type="button"
          onClick={() => setUseWeather(!useWeather)}
          className={`max-w-[65%] rounded-full px-3 py-1.5 text-right text-xs font-medium ring-1 ${
            useWeather ? "bg-accent/10 text-accent ring-accent/40" : "text-muted ring-line"
          }`}
          aria-pressed={useWeather}
          aria-label={weather && useWeather ? `Meteo: ${weatherChip(weather).join(", ")}` : undefined}
        >
          {weather && useWeather ? (
            // Each chunk is unbreakable and a piece carries its own trailing «·», so a line never starts
            // with it; the first piece («dopodomani 20:00–23:00») may wrap after the day, and the icon
            // travels with the first chunk.
            weatherChip(weather)
              .flatMap((part, i, all) => {
                const text = i < all.length - 1 ? `${part} ·` : part;
                const chunks = i === 0 ? text.split(/ (.*)/s).filter(Boolean) : [text];
                return chunks.map((chunk, j) => ({ chunk, icon: i === 0 && j === 0 }));
              })
              .map(({ chunk, icon }, k) => (
                <span key={k}>
                  {k > 0 && " "}
                  <span className="inline-flex items-center gap-1.5 whitespace-nowrap align-middle">
                    {icon && <CloudSun className="size-4 shrink-0" aria-hidden />}
                    {chunk}
                  </span>
                </span>
              ))
          ) : (
            <span className="inline-flex items-center gap-1.5">
              <MapPin className="size-4" aria-hidden /> Meteo {useWeather ? "attivo" : "spento"}
            </span>
          )}
        </button>
      </header>
      {useWeather && weather?.note && <p className="-mt-2 mb-4 text-right text-xs text-muted">{weather.note}</p>}

      {useWeather && (
        <div className="mb-4 space-y-2">
          <label className="flex items-center gap-2 text-sm text-muted">
            <span className="shrink-0">Quando</span>
            <select
              aria-label="Quando ti serve l'outfit"
              className="input"
              value={when}
              onChange={(e) => {
                setWhen(e.target.value as When);
                setWhenError(null);
              }}
            >
              {Object.entries(WHEN_LABELS).map(([v, l]) => (
                <option key={v} value={v}>
                  {l}
                </option>
              ))}
            </select>
          </label>
          {when === "scegli" && (
            <input
              type="datetime-local"
              aria-label="Data e ora dell'occasione"
              className="input"
              value={customWhen}
              min={toLocalInput(new Date())}
              max={toLocalInput(latestPickable())}
              onChange={(e) => {
                setCustomWhen(e.target.value);
                setWhenError(null);
              }}
            />
          )}
          {when === "scegli" && whenError && (
            <p role="alert" className="text-xs text-danger">
              {whenError}
            </p>
          )}
          {when === "scegli" && !customWhen && (
            <p className="text-xs text-muted">
              Scegli data e ora, fino a dopodomani alle 23:00. Finché il campo è vuoto lo stylist ricava l&apos;ora dal
              messaggio.
            </p>
          )}
        </div>
      )}

      <div className="flex-1 space-y-4">
        {messages.length === 0 && (
          <div className="rounded-2xl bg-surface p-5 ring-1 ring-line">
            <p className="font-medium">Ciao! Sono il tuo stylist personale.</p>
            <p className="mt-1 text-sm text-muted">
              Dimmi dove devi andare e ti preparo l&apos;outfit con i capi del tuo armadio, tenendo conto del
              meteo e di quello che hai indossato nei giorni precedenti. Conferma «Indosso questo oggi»
              per aggiornare la memoria.
            </p>
            <div className="mt-4 flex flex-wrap gap-2">
              {SUGGESTIONS.map((s) => (
                <button
                  key={s}
                  type="button"
                  onClick={() => send(s)}
                  className="rounded-full bg-subtle px-3 py-1.5 text-left text-sm"
                >
                  {s}
                </button>
              ))}
            </div>
          </div>
        )}

        {messages.map((m, i) =>
          m.role === "user" ? (
            <p key={i} className="ml-auto w-fit max-w-[85%] rounded-2xl rounded-br-md bg-accent px-4 py-2.5 text-on-accent">
              {m.content}
            </p>
          ) : (
            <div key={i} className="space-y-3">
              <p
                className={`w-fit max-w-[90%] rounded-2xl rounded-bl-md px-4 py-2.5 ring-1 ring-line ${
                  m.error ? "bg-surface text-danger" : "bg-surface"
                }`}
              >
                {m.content}
              </p>
              {m.missingCategories && m.missingCategories.length > 0 && (
                <Link
                  href="/add"
                  className="flex w-fit items-center gap-2 rounded-xl bg-accent px-4 py-2.5 text-sm font-semibold text-on-accent"
                >
                  <Camera className="size-4" aria-hidden /> Aggiungi un capo
                </Link>
              )}
              {m.rulesBlocked && (
                <Link
                  href="/rules"
                  className="flex w-fit items-center gap-2 rounded-xl px-4 py-2.5 text-sm font-semibold text-accent ring-1 ring-accent/40"
                >
                  <Ban className="size-4" aria-hidden /> Controlla le regole
                </Link>
              )}
              {m.outfits?.map((o, j) => <OutfitCard key={j} outfit={o} occasion={m.occasion} />)}
            </div>
          ),
        )}

        {busy && (
          <p className="flex items-center gap-2 text-sm text-muted">
            <Spinner className="size-4" /> Sto scegliendo tra i tuoi capi…
          </p>
        )}
        <div ref={bottom} />
      </div>

      <form
        onSubmit={(e) => {
          e.preventDefault();
          void send(input);
        }}
        className="sticky bottom-24 mt-4 flex gap-2 rounded-2xl bg-surface p-2 shadow-lg ring-1 ring-line"
      >
        <input
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Es. cosa mi metto per un colloquio?"
          className="min-w-0 flex-1 bg-transparent px-2 text-base outline-none"
          maxLength={1000}
          enterKeyHint="send"
        />
        <button
          type="submit"
          disabled={busy || !input.trim()}
          aria-label="Invia"
          className="flex size-10 items-center justify-center rounded-xl bg-accent text-on-accent disabled:opacity-50"
        >
          <Send className="size-5" aria-hidden />
        </button>
      </form>
    </div>
  );
}

export default function AssistantPage() {
  return (
    <Suspense>
      <Assistant />
    </Suspense>
  );
}
