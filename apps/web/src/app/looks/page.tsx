"use client";

import { CalendarCheck, CalendarPlus, Check, Pencil, Star, Trash2, TriangleAlert } from "lucide-react";
import Link from "next/link";
import { Suspense, useCallback, useEffect, useState } from "react";
import { Spinner } from "@/components/AuthProvider";
import { api, ApiError, localDay } from "@/lib/api";
import { SLOT_LABELS, type CalendarEntry, type Item, type SavedOutfit, type Slot } from "@/lib/types";

/** Finestra della sezione «In programma» e limiti delle date (come l'API). */
const AGENDA_DAYS = 7;
const MAX_PLAN_DAYS_AHEAD = 60;
const MAX_WEAR_DAYS_BACK = 30;

/** "2026-11-30" → "lun 30 nov". */
function dayLabel(day: string): string {
  if (day === localDay()) return "Oggi";
  if (day === localDay(-1)) return "Ieri";
  if (day === localDay(1)) return "Domani";
  return new Date(`${day}T12:00:00`).toLocaleDateString("it-IT", { weekday: "short", day: "numeric", month: "short" });
}

const errorText = (err: unknown, fallback: string) => (err instanceof ApiError ? err.message : fallback);

// Pagina statica (export di Next): nessun segmento dinamico, tutto in /looks.
export default function LooksPage() {
  return (
    <Suspense>
      <Looks />
    </Suspense>
  );
}

function Looks() {
  const [outfits, setOutfits] = useState<SavedOutfit[] | null>(null);
  const [agenda, setAgenda] = useState<CalendarEntry[]>([]);
  const [error, setError] = useState<string | null>(null);

  const reload = useCallback(() => {
    api
      .listOutfits()
      .then(setOutfits)
      .catch((err) => setError(errorText(err, "Errore di caricamento")));
    api
      .calendar(localDay(-AGENDA_DAYS), localDay(AGENDA_DAYS))
      // Da oggi ai prossimi 7 giorni, più i piani passati mai confermati (non gli indossati passati).
      .then((entries) => setAgenda(entries.filter((e) => (e.wornOn ?? e.plannedOn)! >= localDay() || e.status === "non indossato")))
      .catch((err) => setError(errorText(err, "Errore di caricamento del calendario")));
  }, []);
  useEffect(reload, [reload]);

  return (
    <>
      <header className="mb-5">
        <h1 className="text-2xl font-bold tracking-tight">I miei look</h1>
        <p className="text-sm text-muted">Salva un look dallo Stylist per ritrovarlo qui.</p>
      </header>

      {error && (
        <p role="alert" className="mb-3 text-danger">
          {error}
        </p>
      )}
      {agenda.length > 0 && (
        <section className="mb-6">
          <h2 className="mb-2 text-sm font-semibold uppercase tracking-wide text-muted">In programma</h2>
          <div className="space-y-2">
            {agenda.map((e) => (
              <AgendaRow key={e.id} entry={e} onChange={reload} onError={setError} />
            ))}
          </div>
        </section>
      )}
      {!outfits && !error && (
        <div className="flex justify-center py-12">
          <Spinner />
        </div>
      )}
      {outfits && outfits.length === 0 && (
        <div className="rounded-2xl border-2 border-dashed border-line p-8 text-center">
          <p className="font-medium">Nessun look salvato</p>
          <p className="mt-1 text-sm text-muted">Chiedi un outfit allo Stylist e tocca «Salva look».</p>
          <Link href="/assistant" className="mt-4 inline-block rounded-xl bg-accent px-5 py-2.5 font-semibold text-on-accent">
            Apri lo Stylist
          </Link>
        </div>
      )}
      <div className="space-y-3">
        {outfits?.map((o) => (
          <LookCard key={o.id} outfit={o} onChange={reload} onError={setError} />
        ))}
      </div>
    </>
  );
}

function LookCard({
  outfit,
  onChange,
  onError,
}: {
  outfit: SavedOutfit;
  onChange: () => void;
  onError: (message: string | null) => void;
}) {
  const [renaming, setRenaming] = useState(false);
  const [title, setTitle] = useState(outfit.title);
  const [busy, setBusy] = useState(false);
  /** Modulo aperto sotto il look: pianificare un giorno o segnare quando è stato indossato. */
  const [form, setForm] = useState<"plan" | "wear" | null>(null);

  /** True se l'azione è riuscita; un successo azzera l'errore mostrato dalla pagina. */
  async function run(action: () => Promise<unknown>, fallback: string): Promise<boolean> {
    setBusy(true);
    try {
      await action();
      onError(null);
      onChange();
      return true;
    } catch (err) {
      onError(errorText(err, fallback));
      // La voce o il look possono essere cambiati altrove (es. 404 su «Togli»): si ricarica la lista.
      onChange();
      return false;
    } finally {
      setBusy(false);
    }
  }

  async function rename() {
    const next = title.trim();
    if (!next || next === outfit.title) {
      setTitle(outfit.title);
      setRenaming(false);
      return;
    }
    await run(() => api.updateOutfit(outfit.id, { title: next }), "Rinomina non riuscita");
    setRenaming(false);
  }

  async function remove() {
    if (!confirm(`Eliminare il look "${outfit.title}"? I capi restano nell'armadio.`)) return;
    await run(() => api.deleteOutfit(outfit.id), "Eliminazione non riuscita");
  }

  return (
    <article className="rounded-2xl bg-surface p-3 shadow-sm ring-1 ring-line">
      <div className="mb-2 flex items-center gap-2">
        {renaming ? (
          <input
            className="input py-1.5"
            value={title}
            maxLength={80}
            autoFocus
            aria-label="Nome del look"
            onChange={(e) => setTitle(e.target.value)}
            onBlur={rename}
            onKeyDown={(e) => e.key === "Enter" && rename()}
          />
        ) : (
          <h2 className="min-w-0 flex-1 truncate font-semibold">{outfit.title}</h2>
        )}
        <button
          type="button"
          disabled={busy}
          onClick={() => run(() => api.updateOutfit(outfit.id, { favourite: !outfit.favourite }), "Modifica non riuscita")}
          aria-label={outfit.favourite ? "Togli dai preferiti" : "Aggiungi ai preferiti"}
          aria-pressed={outfit.favourite}
          className="rounded-full p-1.5 text-accent"
        >
          <Star className="size-5" fill={outfit.favourite ? "currentColor" : "none"} aria-hidden />
        </button>
        <button type="button" disabled={busy} onClick={() => setRenaming(true)} aria-label="Rinomina" className="rounded-full p-1.5 text-muted">
          <Pencil className="size-4" aria-hidden />
        </button>
        <button type="button" disabled={busy} onClick={remove} aria-label="Elimina look" className="rounded-full p-1.5 text-danger">
          <Trash2 className="size-4" aria-hidden />
        </button>
      </div>

      <div className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
        {outfit.items.map((item) => (
          <Link key={item.id} href={`/item?id=${item.id}`} className="w-20 shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={item.imageUrl} alt={item.name} className="aspect-[3/4] w-full rounded-xl bg-subtle object-cover" />
            <p className="mt-1 line-clamp-2 text-[11px] leading-tight text-muted">{item.name}</p>
          </Link>
        ))}
      </div>
      {outfit.missingItems.length > 0 && (
        <p className="mt-2 flex items-start gap-1.5 text-xs text-muted">
          <TriangleAlert className="mt-0.5 size-3.5 shrink-0" aria-hidden />
          Capo eliminato: {outfit.missingItems.join(", ")}
        </p>
      )}
      <p className="mt-2 text-xs text-muted">
        {outfit.timesWorn === 0
          ? "Mai indossato"
          : `Indossato ${outfit.timesWorn === 1 ? "1 volta" : `${outfit.timesWorn} volte`} · l'ultima: ${dayLabel(outfit.lastWornOn!)}`}
      </p>

      {/* Sotto i 360 px i due pulsanti vanno uno sotto l'altro: «L'ho indossato» resta su una riga. */}
      <div className="mt-3 grid grid-cols-1 gap-2 min-[360px]:grid-cols-2">
        <button
          type="button"
          onClick={() => setForm(form === "plan" ? null : "plan")}
          aria-expanded={form === "plan"}
          className="flex items-center justify-center gap-1.5 whitespace-nowrap rounded-xl px-3 py-2 text-sm font-medium ring-1 ring-line"
        >
          <CalendarPlus className="size-4" aria-hidden /> Pianifica
        </button>
        <button
          type="button"
          onClick={() => setForm(form === "wear" ? null : "wear")}
          aria-expanded={form === "wear"}
          className="flex items-center justify-center gap-1.5 whitespace-nowrap rounded-xl px-3 py-2 text-sm font-medium ring-1 ring-line"
        >
          <CalendarCheck className="size-4" aria-hidden /> L&apos;ho indossato
        </button>
      </div>
      {form && (
        <DayForm
          key={form}
          kind={form}
          busy={busy}
          onSubmit={async (day, slot) => {
            const ok = await run(
              () => (form === "plan" ? api.planOutfit(outfit.id, day, slot) : api.wearOutfit({ outfitId: outfit.id, date: day, slot })),
              form === "plan" ? "Pianificazione non riuscita" : "Registrazione non riuscita",
            );
            // Se fallisce il modulo resta aperto con i dati inseriti.
            if (ok) setForm(null);
          }}
        />
      )}
    </article>
  );
}

/** Giorno e momento: per pianificare (da oggi a +60) o per «L'ho indossato» (da oggi−30 a oggi). */
function DayForm({
  kind,
  busy,
  onSubmit,
}: {
  kind: "plan" | "wear";
  busy: boolean;
  onSubmit: (day: string, slot: Slot) => void | Promise<void>;
}) {
  const [day, setDay] = useState(localDay());
  const [slot, setSlot] = useState<Slot>(new Date().getHours() >= 17 ? "sera" : "giorno");
  const [min, max] = kind === "plan" ? [localDay(), localDay(MAX_PLAN_DAYS_AHEAD)] : [localDay(-MAX_WEAR_DAYS_BACK), localDay()];
  const [rangeError, setRangeError] = useState<string | null>(null);

  return (
    <form
      className="mt-3 flex flex-wrap items-end gap-2 rounded-xl bg-subtle p-3"
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        if (!day || day < min || day > max) {
          setRangeError(
            kind === "plan"
              ? `Scegli un giorno da oggi a ${MAX_PLAN_DAYS_AHEAD} giorni avanti.`
              : `Scegli un giorno tra oggi e ${MAX_WEAR_DAYS_BACK} giorni fa.`,
          );
          return;
        }
        setRangeError(null);
        onSubmit(day, slot);
      }}
    >
      <label className="min-w-0 flex-1">
        <span className="mb-1 block text-xs text-muted">{kind === "plan" ? "Giorno" : "Quando"}</span>
        <input
          type="date"
          className="input py-1.5"
          value={day}
          min={min}
          max={max}
          required
          aria-invalid={rangeError ? true : undefined}
          onChange={(e) => setDay(e.target.value)}
        />
      </label>
      <label>
        <span className="mb-1 block text-xs text-muted">Momento</span>
        <select className="input py-1.5" value={slot} onChange={(e) => setSlot(e.target.value as Slot)}>
          {(Object.keys(SLOT_LABELS) as Slot[]).map((s) => (
            <option key={s} value={s}>
              {SLOT_LABELS[s]}
            </option>
          ))}
        </select>
      </label>
      <button type="submit" disabled={busy} className="rounded-xl bg-accent px-4 py-2 text-sm font-semibold text-on-accent disabled:opacity-70">
        {kind === "plan" ? "Pianifica" : "Segna"}
      </button>
      {rangeError && (
        <p role="alert" className="w-full text-xs text-danger">
          {rangeError}
        </p>
      )}
    </form>
  );
}

/** Una voce di «In programma»: conferma, togli o annulla la conferma. */
function AgendaRow({
  entry,
  onChange,
  onError,
}: {
  entry: CalendarEntry;
  onChange: () => void;
  onError: (message: string | null) => void;
}) {
  const [busy, setBusy] = useState(false);
  const day = entry.wornOn ?? entry.plannedOn!;

  /** True se l'azione è riuscita; un successo azzera l'errore mostrato dalla pagina. */
  async function run(action: () => Promise<unknown>, fallback: string): Promise<boolean> {
    setBusy(true);
    try {
      await action();
      onError(null);
      onChange();
      return true;
    } catch (err) {
      onError(errorText(err, fallback));
      // La voce o il look possono essere cambiati altrove (es. 404 su «Togli»): si ricarica la lista.
      onChange();
      return false;
    } finally {
      setBusy(false);
    }
  }

  // Un piano passato si conferma sul suo giorno; quello di oggi vale per oggi.
  const confirmDay = entry.plannedOn && entry.plannedOn < localDay() ? entry.plannedOn : undefined;
  const button = "rounded-lg px-2.5 py-1 text-xs font-medium ring-1 ring-line disabled:opacity-60";

  return (
    <div className="flex items-center gap-3 rounded-xl bg-surface p-2.5 ring-1 ring-line">
      <Thumbs items={entry.items} />
      <div className="min-w-0 flex-1">
        <p className="truncate text-sm font-medium">{entry.title}</p>
        <p className="text-xs text-muted">
          {dayLabel(day)} · {SLOT_LABELS[entry.slot]}
          {entry.status === "non indossato" && " · non indossato"}
        </p>
        <div className="mt-1.5 flex flex-wrap gap-1.5">
          {entry.status === "indossato" ? (
            <>
              <span className="flex items-center gap-1 text-xs font-medium text-accent">
                <Check className="size-3.5" aria-hidden /> Indossato
              </span>
              <button type="button" disabled={busy} className={button} onClick={() => run(() => api.unconfirmEntry(entry.id), "Annullamento non riuscito")}>
                Annulla conferma
              </button>
            </>
          ) : (
            <>
              {/* Un piano futuro non si conferma: si può solo togliere. */}
              {entry.plannedOn! <= localDay() && (
                <button
                  type="button"
                  disabled={busy}
                  className={`${button} bg-accent text-on-accent ring-accent`}
                  onClick={() => run(() => api.confirmEntry(entry.id, confirmDay), "Conferma non riuscita")}
                >
                  {entry.status === "non indossato" ? "L'ho indossato" : "Confermo"}
                </button>
              )}
              <button type="button" disabled={busy} className={button} onClick={() => run(() => api.deleteEntry(entry.id), "Non riuscito")}>
                Togli
              </button>
            </>
          )}
        </div>
      </div>
    </div>
  );
}

function Thumbs({ items }: { items: Item[] }) {
  return (
    <div className="flex shrink-0 -space-x-3">
      {items.slice(0, 3).map((item) => (
        // eslint-disable-next-line @next/next/no-img-element
        <img key={item.id} src={item.imageUrl} alt={item.name} className="size-11 rounded-lg bg-subtle object-cover ring-2 ring-surface" />
      ))}
    </div>
  );
}
