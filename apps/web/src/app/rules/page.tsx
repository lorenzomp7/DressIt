"use client";

import { ArrowLeft, Ban, X } from "lucide-react";
import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import { Spinner } from "@/components/AuthProvider";
import { api, ApiError } from "@/lib/api";
import {
  CATEGORY_LABELS,
  subcategoryKey,
  type Category,
  type CategoryRef,
  type Item,
  type MismatchRule,
} from "@/lib/types";

/** Da qui in su il contatore si fa notare: molte regole rischiano di bloccare le proposte. */
const MANY_RULES = 20;

/** «Scarpe · sandali» o «Capispalla · tutti». */
const refLabel = (r: CategoryRef) => `${CATEGORY_LABELS[r.category]} · ${r.subcategory || "tutti"}`;

const CATEGORIES = Object.keys(CATEGORY_LABELS) as Category[];

/** Regole «Non abbinare» (modifica 33): coppie di capi o di tipi di capo che lo stylist non propone mai insieme. */
export default function RulesPage() {
  const [rules, setRules] = useState<MismatchRule[] | null>(null);
  const [limit, setLimit] = useState(100);
  const [items, setItems] = useState<Item[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  /** Regole in eliminazione: niente doppio tocco (il secondo risponderebbe «Regola non trovata»). */
  const [removing, setRemoving] = useState<Set<string>>(new Set());
  const [notice, setNotice] = useState<string | null>(null);
  const [a, setA] = useState<CategoryRef>({ category: "shoes", subcategory: "" });
  const [b, setB] = useState<CategoryRef>({ category: "outerwear", subcategory: "" });

  useEffect(() => {
    Promise.all([api.mismatchRules.list(), api.listItems()])
      .then(([r, i]) => {
        setRules(r.rules);
        setLimit(r.limit);
        setItems(i);
      })
      .catch((err) => setError(err instanceof ApiError ? err.message : "Errore di caricamento"));
  }, []);

  /** Per ogni categoria i tipi già presenti nell'armadio. */
  const types = useMemo(() => {
    const byCategory = new Map<Category, Set<string>>();
    for (const i of items) {
      // Al più 40 caratteri, come le regole: un tipo più lungo non darebbe un errore alla creazione.
      const sub = subcategoryKey(i.subcategory);
      if (!sub) continue;
      if (!byCategory.has(i.category)) byCategory.set(i.category, new Set());
      byCategory.get(i.category)!.add(sub);
    }
    return (c: Category) => [...(byCategory.get(c) ?? [])].sort((x, y) => x.localeCompare(y, "it"));
  }, [items]);

  if (!rules) {
    return error ? (
      <p role="alert" className="text-danger">
        {error}
      </p>
    ) : (
      <div className="flex justify-center py-12">
        <Spinner />
      </div>
    );
  }

  const itemRules = rules.filter((r) => r.kind === "capo");
  const typeRules = rules.filter((r) => r.kind === "categoria");
  const full = rules.length >= limit;
  const sameSides = a.category === b.category && a.subcategory === b.subcategory;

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

  async function addTypeRule(e: React.FormEvent) {
    e.preventDefault();
    if (sameSides || full) return;
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      const { rule, created } = await api.mismatchRules.create({ kind: "categoria", a, b });
      if (!created) setNotice("C'è già questa regola.");
      setRules((prev) => (prev?.some((r) => r.id === rule.id) ? prev : [rule, ...(prev ?? [])]));
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Salvataggio non riuscito");
    } finally {
      setBusy(false);
    }
  }

  return (
    <>
      <header className="mb-4 flex items-center gap-2">
        <Link href="/" aria-label="Torna all'armadio" className="-ml-2 rounded-full p-2 text-muted">
          <ArrowLeft className="size-5" />
        </Link>
        <h1 className="flex items-center gap-2 text-2xl font-bold tracking-tight">
          <Ban className="size-6 text-accent" aria-hidden /> Non abbinare
        </h1>
      </header>

      <div className="mb-6 flex items-start justify-between gap-3 rounded-2xl bg-surface p-4 ring-1 ring-line">
        <p className="text-sm text-muted">
          Troppe regole possono impedire le proposte: se lo stylist non trova outfit, ricontrolla questo elenco.
        </p>
        <p
          className={`shrink-0 rounded-full px-2.5 py-1 text-xs font-semibold ${
            rules.length >= MANY_RULES ? "bg-danger/10 text-danger" : "bg-subtle text-muted"
          }`}
        >
          <span aria-hidden>
            {rules.length}/{limit}
          </span>
          <span className="sr-only">
            {rules.length === 1 ? "1 regola" : `${rules.length} regole`} su {limit}
          </span>
        </p>
      </div>

      {error && (
        <p role="alert" className="mb-4 text-sm text-danger">
          {error}
        </p>
      )}
      <p role="status" className={notice ? "mb-4 text-sm text-muted" : "sr-only"}>
        {notice}
      </p>

      {rules.length === 0 && (
        <p className="mb-6 text-sm text-muted">
          Nessuna regola. Qui scegli i tipi di capo da non mettere mai insieme (es. sandali e cappotto); per due capi
          precisi apri un capo e usa «Non abbinare con…».
        </p>
      )}

      <section className="mb-8">
        <h2 className="mb-2 text-sm font-semibold uppercase tracking-wide text-muted">Capi</h2>
        {itemRules.length === 0 ? (
          <p className="text-sm text-muted">Nessuna coppia di capi. Aggiungile dalla pagina di un capo.</p>
        ) : (
          <ul className="space-y-2">
            {itemRules.map((r) =>
              r.kind === "capo" ? (
                <li key={r.id} className="flex items-center gap-3 rounded-2xl bg-surface p-2 ring-1 ring-line">
                  {r.items.map((i, k) => (
                    <Link key={i.id} href={`/item?id=${i.id}`} className="flex min-h-10 min-w-0 flex-1 items-center gap-2">
                      {k === 1 && <span className="shrink-0 text-muted" aria-hidden>+</span>}
                      {/* eslint-disable-next-line @next/next/no-img-element */}
                      <img src={i.imageUrl} alt="" className="size-10 shrink-0 rounded-lg bg-subtle object-cover" />
                      <span className="truncate text-sm">{i.name}</span>
                    </Link>
                  ))}
                  <RemoveButton
                    label={`Elimina la regola ${r.items[0].name} + ${r.items[1].name}`}
                    busy={removing.has(r.id)}
                    onClick={() => remove(r)}
                  />
                </li>
              ) : null,
            )}
          </ul>
        )}
      </section>

      <section>
        <h2 className="mb-2 text-sm font-semibold uppercase tracking-wide text-muted">Tipi di capo</h2>
        {typeRules.length > 0 && (
          <ul className="mb-4 space-y-2">
            {typeRules.map((r) =>
              r.kind === "categoria" ? (
                <li key={r.id} className="flex items-center gap-3 rounded-2xl bg-surface py-1 pl-3 pr-1 ring-1 ring-line">
                  <span className="min-w-0 flex-1 text-sm">
                    {refLabel(r.categories[0])} <span className="text-muted">+</span> {refLabel(r.categories[1])}
                  </span>
                  <RemoveButton
                    label={`Elimina la regola ${refLabel(r.categories[0])} + ${refLabel(r.categories[1])}`}
                    busy={removing.has(r.id)}
                    onClick={() => remove(r)}
                  />
                </li>
              ) : null,
            )}
          </ul>
        )}

        <form onSubmit={addTypeRule} className="space-y-3 rounded-2xl bg-surface p-4 ring-1 ring-line">
          <SidePicker label="Primo tipo" value={a} onChange={setA} types={types} />
          <SidePicker label="Secondo tipo" value={b} onChange={setB} types={types} />
          {sameSides && <p className="text-xs text-muted">Scegli due tipi di capo diversi.</p>}
          {full && <p className="text-xs text-danger">Hai raggiunto il limite: elimina qualche regola per aggiungerne altre.</p>}
          <button
            type="submit"
            disabled={busy || sameSides || full}
            className="flex w-full items-center justify-center rounded-xl bg-accent py-2.5 font-semibold text-on-accent disabled:opacity-60"
          >
            {busy ? <Spinner className="size-5 text-on-accent" /> : "Aggiungi"}
          </button>
        </form>
      </section>
    </>
  );
}

/** «×» per eliminare una regola: area di tocco di 40 px, disattivato mentre l'eliminazione è in corso. */
function RemoveButton({ label, busy, onClick }: { label: string; busy: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={busy}
      aria-label={label}
      aria-busy={busy}
      className="flex size-10 shrink-0 items-center justify-center rounded-full text-muted disabled:opacity-50"
    >
      {busy ? <Spinner className="size-4" decorative /> : <X className="size-4" aria-hidden />}
    </button>
  );
}

function SidePicker({
  label,
  value,
  onChange,
  types,
}: {
  label: string;
  value: CategoryRef;
  onChange: (v: CategoryRef) => void;
  types: (c: Category) => string[];
}) {
  const options = types(value.category);
  return (
    <fieldset className="grid grid-cols-2 gap-2">
      <legend className="mb-1.5 text-xs font-medium uppercase tracking-wide text-muted">{label}</legend>
      <select
        aria-label={`${label}: categoria`}
        className="input"
        value={value.category}
        onChange={(e) => onChange({ category: e.target.value as Category, subcategory: "" })}
      >
        {CATEGORIES.map((c) => (
          <option key={c} value={c}>
            {CATEGORY_LABELS[c]}
          </option>
        ))}
      </select>
      <select
        aria-label={`${label}: tipo`}
        className="input"
        value={value.subcategory}
        onChange={(e) => onChange({ ...value, subcategory: e.target.value })}
      >
        <option value="">Tutti</option>
        {options.map((t) => (
          <option key={t} value={t}>
            {t}
          </option>
        ))}
      </select>
    </fieldset>
  );
}
