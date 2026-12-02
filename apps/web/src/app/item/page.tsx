"use client";

import { ArrowLeft, Ban, Trash2, X } from "lucide-react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useEffect, useState } from "react";
import { Spinner } from "@/components/AuthProvider";
import { api, ApiError } from "@/lib/api";
import {
  CATEGORY_LABELS,
  FORMALITY_LABELS,
  SEASON_LABELS,
  subcategoryKey,
  type Category,
  type Formality,
  type Item,
  type MismatchRule,
  type Season,
} from "@/lib/types";

const splitList = (v: string) =>
  v
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);

// Static export: the item id travels in the query string (/item?id=...) instead of a dynamic segment.
export default function ItemPage() {
  return (
    <Suspense>
      <ItemEditor />
    </Suspense>
  );
}

function ItemEditor() {
  const id = useSearchParams().get("id") ?? "";
  const router = useRouter();
  const [item, setItem] = useState<Item | null>(null);
  const [draft, setDraft] = useState<Item | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);

  useEffect(() => {
    if (!id) {
      setError("Capo non trovato");
      return;
    }
    api
      .getItem(id)
      .then((i) => {
        setItem(i);
        setDraft(i);
      })
      .catch((err) => setError(err instanceof ApiError ? err.message : "Capo non trovato"));
  }, [id]);

  if (error) return <p className="text-danger">{error}</p>;
  if (!item || !draft) {
    return (
      <div className="flex justify-center py-12">
        <Spinner />
      </div>
    );
  }

  const set = <K extends keyof Item>(key: K, value: Item[K]) => {
    setSaved(false);
    setDraft({ ...draft, [key]: value });
  };

  async function save() {
    if (!draft) return;
    setSaving(true);
    setError(null);
    try {
      const updated = await api.updateItem(id, {
        name: draft.name,
        category: draft.category,
        subcategory: draft.subcategory,
        colors: draft.colors,
        pattern: draft.pattern,
        material: draft.material,
        seasons: draft.seasons,
        formality: draft.formality,
        warmth: draft.warmth,
        tags: draft.tags,
        description: draft.description,
      });
      setItem(updated);
      setDraft(updated);
      setSaved(true);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Salvataggio non riuscito");
    } finally {
      setSaving(false);
    }
  }

  async function remove() {
    if (!confirm(`Eliminare "${item?.name}" dal tuo armadio?`)) return;
    try {
      await api.deleteItem(id);
      router.replace("/");
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Eliminazione non riuscita");
    }
  }

  return (
    <>
      <div className="mb-4 flex items-center justify-between">
        <Link href="/" className="flex items-center gap-1 text-sm text-muted">
          <ArrowLeft className="size-4" aria-hidden /> Armadio
        </Link>
        <button type="button" onClick={remove} className="flex items-center gap-1 text-sm text-danger">
          <Trash2 className="size-4" aria-hidden /> Elimina
        </button>
      </div>

      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src={item.imageUrl} alt={item.name} className="mb-4 max-h-[50dvh] w-full rounded-2xl bg-subtle object-contain" />
      <p className="mb-5 text-sm text-muted">{item.description}</p>

      <div className="space-y-4">
        <Field label="Nome">
          <input className="input" value={draft.name} onChange={(e) => set("name", e.target.value)} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Categoria">
            <select
              className="input"
              value={draft.category}
              onChange={(e) => set("category", e.target.value as Category)}
            >
              {Object.entries(CATEGORY_LABELS).map(([v, l]) => (
                <option key={v} value={v}>
                  {l}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Tipo">
            <input className="input" value={draft.subcategory} onChange={(e) => set("subcategory", e.target.value)} />
          </Field>
        </div>
        <Field label="Colori (separati da virgola)">
          <input
            className="input"
            defaultValue={draft.colors.join(", ")}
            onChange={(e) => set("colors", splitList(e.target.value))}
          />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Materiale">
            <input className="input" value={draft.material} onChange={(e) => set("material", e.target.value)} />
          </Field>
          <Field label="Fantasia">
            <input className="input" value={draft.pattern} onChange={(e) => set("pattern", e.target.value)} />
          </Field>
        </div>
        <Field label="Stile">
          <select
            className="input"
            value={draft.formality}
            onChange={(e) => set("formality", e.target.value as Formality)}
          >
            {Object.entries(FORMALITY_LABELS).map(([v, l]) => (
              <option key={v} value={v}>
                {l}
              </option>
            ))}
          </select>
        </Field>
        <Field label={`Calore: ${draft.warmth}/5`}>
          <input
            type="range"
            min={1}
            max={5}
            value={draft.warmth}
            onChange={(e) => set("warmth", Number(e.target.value))}
            className="w-full accent-[var(--accent)]"
          />
        </Field>
        <Field label="Stagioni">
          <div className="flex flex-wrap gap-2">
            {(Object.keys(SEASON_LABELS) as Season[]).map((s) => {
              const on = draft.seasons.includes(s);
              return (
                <button
                  key={s}
                  type="button"
                  onClick={() => set("seasons", on ? draft.seasons.filter((x) => x !== s) : [...draft.seasons, s])}
                  className={`rounded-full px-3 py-1.5 text-sm ring-1 ${
                    on ? "bg-accent text-on-accent ring-accent" : "bg-surface ring-line"
                  }`}
                >
                  {SEASON_LABELS[s]}
                </button>
              );
            })}
          </div>
        </Field>
        <Field label="Tag (separati da virgola)">
          <input
            className="input"
            defaultValue={draft.tags.join(", ")}
            onChange={(e) => set("tags", splitList(e.target.value))}
          />
        </Field>

        <button
          type="button"
          onClick={save}
          disabled={saving}
          className="flex w-full items-center justify-center rounded-xl bg-accent py-3 font-semibold text-on-accent disabled:opacity-70"
        >
          {saving ? <Spinner className="size-5 text-on-accent" /> : saved ? "Salvato ✓" : "Salva modifiche"}
        </button>
      </div>

      <MismatchSection item={item} />
    </>
  );
}

/**
 * «Non abbinare con…» (modifica 33): le coppie di questo capo da non proporre mai, eliminabili, più le regole
 * per tipo di capo che lo riguardano (in sola lettura: si gestiscono in /rules).
 */
function MismatchSection({ item }: { item: Item }) {
  const [rules, setRules] = useState<MismatchRule[] | null>(null);
  const [limit, setLimit] = useState(100);
  const [others, setOthers] = useState<Item[] | null>(null);
  const [picking, setPicking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  /** Regole in eliminazione: niente doppio tocco (il secondo risponderebbe «Regola non trovata»). */
  const [removing, setRemoving] = useState<Set<string>>(new Set());

  useEffect(() => {
    api.mismatchRules
      .list()
      .then((r) => {
        setRules(r.rules);
        setLimit(r.limit);
      })
      .catch((err) => setError(err instanceof ApiError ? err.message : "Regole non disponibili"));
  }, [item.id]);

  if (!rules) {
    return error ? (
      <p role="alert" className="mt-8 text-sm text-danger">
        {error}
      </p>
    ) : null;
  }

  /** Per ogni regola di capo che lo coinvolge, l'altro capo. */
  const pairs = rules.flatMap((r) => {
    if (r.kind !== "capo") return [];
    const other = r.items.find((i) => i.id !== item.id);
    return r.items.some((i) => i.id === item.id) && other ? [{ rule: r, other }] : [];
  });
  const sub = subcategoryKey(item.subcategory);
  const byType = rules.filter(
    (r) =>
      r.kind === "categoria" &&
      r.categories.some((c) => c.category === item.category && (c.subcategory === "" || c.subcategory === sub)),
  );
  const full = rules.length >= limit;
  const excluded = new Set([item.id, ...pairs.map((p) => p.other.id)]);
  const candidates = (others ?? []).filter((i) => !excluded.has(i.id));
  const byCategory = (Object.keys(CATEGORY_LABELS) as Category[])
    .map((c) => ({ category: c, items: candidates.filter((i) => i.category === c) }))
    .filter((g) => g.items.length > 0);

  async function openPicker() {
    setPicking(true);
    if (others) return;
    try {
      setOthers(await api.listItems());
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Errore di caricamento");
    }
  }

  async function add(other: Item) {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const { rule, created } = await api.mismatchRules.create({ kind: "capo", itemIds: [item.id, other.id] });
      if (!created) setNotice("C'è già questa regola.");
      setRules((prev) => (prev?.some((r) => r.id === rule.id) ? prev : [rule, ...(prev ?? [])]));
      setPicking(false);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Salvataggio non riuscito");
    } finally {
      setBusy(false);
    }
  }

  async function remove(rule: MismatchRule) {
    if (removing.has(rule.id)) return;
    setError(null);
    setNotice(null);
    setRemoving((prev) => new Set(prev).add(rule.id));
    try {
      await api.mismatchRules.remove(rule.id);
      setRules((prev) => prev?.filter((r) => r.id !== rule.id) ?? null);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Eliminazione non riuscita");
    } finally {
      setRemoving((prev) => {
        const next = new Set(prev);
        next.delete(rule.id);
        return next;
      });
    }
  }

  return (
    <section className="mt-8 border-t border-line pt-6">
      <h2 className="mb-1 flex items-center gap-2 font-semibold">
        <Ban className="size-4 text-accent" aria-hidden /> Non abbinare con…
      </h2>
      <p className="mb-3 text-sm text-muted">Lo stylist non proporrà mai questo capo insieme a questi.</p>

      {pairs.length > 0 && (
        <ul className="mb-3 flex flex-wrap gap-2">
          {pairs.map(({ rule, other }) => (
            <li key={rule.id} className="flex min-h-10 items-center gap-1 rounded-full bg-subtle pl-3 text-sm">
              <span className="max-w-[12rem] truncate">{other.name}</span>
              <button
                type="button"
                onClick={() => remove(rule)}
                disabled={removing.has(rule.id)}
                aria-busy={removing.has(rule.id)}
                aria-label={`Togli la regola con ${other.name}`}
                className="flex size-10 items-center justify-center rounded-full text-muted disabled:opacity-50"
              >
                {removing.has(rule.id) ? <Spinner className="size-4" decorative /> : <X className="size-4" aria-hidden />}
              </button>
            </li>
          ))}
        </ul>
      )}

      {byType.length > 0 && (
        <div className="mb-3 text-sm text-muted">
          <p>Valgono anche le regole per tipo di capo:</p>
          <ul className="mt-1 list-inside list-disc">
            {byType.map((r) =>
              r.kind === "categoria" ? (
                <li key={r.id}>
                  {r.categories
                    .map((c) => `${CATEGORY_LABELS[c.category]} · ${c.subcategory || "tutti"}`)
                    .join(" + ")}
                </li>
              ) : null,
            )}
          </ul>
        </div>
      )}

      {error && (
        <p role="alert" className="mb-3 text-sm text-danger">
          {error}
        </p>
      )}
      <p role="status" className={notice ? "mb-3 text-sm text-muted" : "sr-only"}>
        {notice}
      </p>

      {!picking ? (
        <button
          type="button"
          onClick={openPicker}
          disabled={full}
          className="min-h-10 rounded-xl px-4 py-2 text-sm font-medium ring-1 ring-line disabled:opacity-60"
        >
          Non abbinare con…
        </button>
      ) : (
        <div className="rounded-2xl bg-surface p-3 ring-1 ring-line">
          <div className="mb-2 flex items-center justify-between">
            <p className="text-sm font-medium">Scegli il capo da non abbinare</p>
            <button type="button" onClick={() => setPicking(false)} className="min-h-10 px-2 text-sm text-muted">
              Chiudi
            </button>
          </div>
          {!others && !error && <Spinner className="mx-auto my-4 size-5" />}
          {others && byCategory.length === 0 && <p className="text-sm text-muted">Nessun altro capo da scegliere.</p>}
          {byCategory.map((g) => (
            <div key={g.category} className="mb-3">
              <p className="mb-1 text-xs font-medium uppercase tracking-wide text-muted">{CATEGORY_LABELS[g.category]}</p>
              <div className="flex flex-wrap gap-2">
                {g.items.map((i) => (
                  <button
                    key={i.id}
                    type="button"
                    disabled={busy}
                    onClick={() => add(i)}
                    className="flex min-h-10 max-w-full items-center gap-2 rounded-xl bg-subtle py-1 pl-1 pr-3 text-sm disabled:opacity-60"
                  >
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img src={i.imageUrl} alt="" className="size-8 shrink-0 rounded-lg object-cover" />
                    <span className="truncate">{i.name}</span>
                  </button>
                ))}
              </div>
            </div>
          ))}
        </div>
      )}
      {full && <p className="mt-2 text-xs text-danger">Hai raggiunto il limite di {limit} regole.</p>}

      <Link href="/rules" className="mt-3 flex min-h-10 items-center text-sm font-medium text-accent">
        Gestisci le regole
      </Link>
    </section>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-xs font-medium uppercase tracking-wide text-muted">{label}</span>
      {children}
    </label>
  );
}
