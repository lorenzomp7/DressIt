"use client";

import { Pencil, Star, Trash2, TriangleAlert } from "lucide-react";
import Link from "next/link";
import { Suspense, useCallback, useEffect, useState } from "react";
import { Spinner } from "@/components/AuthProvider";
import { api, ApiError } from "@/lib/api";
import type { SavedOutfit } from "@/lib/types";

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
  const [error, setError] = useState<string | null>(null);

  const reload = useCallback(() => {
    api
      .listOutfits()
      .then(setOutfits)
      .catch((err) => setError(errorText(err, "Errore di caricamento")));
  }, []);
  useEffect(reload, [reload]);

  return (
    <>
      <header className="mb-5">
        <h1 className="text-2xl font-bold tracking-tight">I miei look</h1>
        <p className="text-sm text-muted">Salva un look dallo Stylist per ritrovarlo qui.</p>
      </header>

      {error && <p className="mb-3 text-danger">{error}</p>}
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
  onError: (message: string) => void;
}) {
  const [renaming, setRenaming] = useState(false);
  const [title, setTitle] = useState(outfit.title);
  const [busy, setBusy] = useState(false);

  async function run(action: () => Promise<unknown>, fallback: string) {
    setBusy(true);
    try {
      await action();
      onChange();
    } catch (err) {
      onError(errorText(err, fallback));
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
    </article>
  );
}
