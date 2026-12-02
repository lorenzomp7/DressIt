"use client";

import { Bookmark, CalendarPlus, Check, ShoppingBag, TriangleAlert } from "lucide-react";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { api } from "@/lib/api";
import type { FutureOccasion } from "@/lib/occasion";
import type { Outfit } from "@/lib/types";

/** Per quanto resta visibile «Annulla» dopo una conferma. */
const UNDO_MS = 6_000;

/**
 * `occasion`: l'outfit è per un altro giorno (modifiche 3/7). Al posto di «Indosso questo oggi» la card
 * propone «Pianifica per <giorno>», che salva il look (se non lo è già) e lo mette nel calendario.
 */
export function OutfitCard({ outfit, occasion }: { outfit: Outfit; occasion?: FutureOccasion | null }) {
  const [state, setState] = useState<"idle" | "saving" | "done" | "error">("idle");
  /** Cosa annullare finché il pulsante è visibile (null = niente da annullare). */
  const [undo, setUndo] = useState<(() => Promise<unknown>) | null>(null);
  const undoTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const [saveState, setSaveState] = useState<"idle" | "saving" | "error">("idle");
  /** Id del look salvato da questa card. */
  const [savedId, setSavedId] = useState<string | null>(null);
  /** Voce del calendario registrata da questa card prima di salvarla: conta per il look salvato. */
  const [wornEntryId, setWornEntryId] = useState<string | null>(null);
  /** Look del piano sostituito da «Pianifica per…» (titolo e quando), mostrato accanto al pulsante. */
  const [replaced, setReplaced] = useState<{ title: string; when: string } | null>(null);
  /** Messaggio letto dagli screen reader (regione aria-live) e mostrato sotto i pulsanti. */
  const [notice, setNotice] = useState<{ text: string; visible: boolean } | null>(null);
  const noticeTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  /**
   * Esiti già visibili sul pulsante restano solo per gli screen reader; errori e annullamenti si vedono.
   * La regione si svuota e si riscrive dopo un attimo, così anche un messaggio identico viene riletto.
   */
  const say = (text: string, visible = true) => {
    if (noticeTimer.current) clearTimeout(noticeTimer.current);
    setNotice(null);
    noticeTimer.current = setTimeout(() => setNotice({ text, visible }), 100);
  };

  const clearUndo = () => {
    if (undoTimer.current) clearTimeout(undoTimer.current);
    undoTimer.current = null;
    setUndo(null);
  };
  // Timer pulito se la card sparisce (nuova risposta dello stylist, cambio pagina).
  useEffect(() => () => {
    if (undoTimer.current) clearTimeout(undoTimer.current);
    if (noticeTimer.current) clearTimeout(noticeTimer.current);
  }, []);

  function offerUndo(action: () => Promise<unknown>) {
    clearUndo();
    setUndo(() => action);
    undoTimer.current = setTimeout(() => {
      undoTimer.current = null;
      setUndo(null);
    }, UNDO_MS);
  }

  async function wear() {
    setState("saving");
    try {
      // Un evento per look: se la sera cambi abito, i due look restano distinti nella memoria.
      const slot = new Date().getHours() >= 17 ? "sera" : "giorno";
      const title = outfit.title.trim().slice(0, 80) || undefined;
      const res = await api.wearOutfit(
        savedId ? { outfitId: savedId, slot } : { itemIds: outfit.items.map((i) => i.id), title, slot },
      );
      setState("done");
      if (!res.entry.outfitId) setWornEntryId(res.entry.id);
      // «Annulla» disfa solo ciò che ha fatto questo tocco.
      if (res.outcome === "creato") {
        offerUndo(() => api.deleteEntry(res.entry.id).then(() => setWornEntryId(null)));
      } else if (res.outcome === "confermato") {
        offerUndo(() => api.unconfirmEntry(res.entry.id));
      }
      say(
        res.outcome === "già indossato"
          ? "Era già nella memoria di oggi."
          : `Salvato nella memoria di oggi. Puoi annullare per ${UNDO_MS / 1000} secondi.`,
        res.outcome === "già indossato",
      );
    } catch {
      setState("error");
      say("Registrazione non riuscita: riprova.");
    }
  }

  async function plan(when: FutureOccasion) {
    setState("saving");
    setReplaced(null);
    try {
      let outfitId = savedId;
      if (!outfitId) {
        const saved = await api.createOutfit({
          title: outfit.title.trim().slice(0, 80) || "Look",
          source: "ai",
          itemIds: outfit.items.map((i) => i.id),
        });
        outfitId = saved.id;
        setSavedId(outfitId);
      }
      const ours = outfitId;
      const { entry, replaced: previous } = await api.planOutfit(ours, when.day, when.slot);
      const whenText = `${when.label}${when.slot === "sera" ? " sera" : ""}`;
      setState("done");
      if (previous) setReplaced({ title: previous.title, when: whenText });
      // «Annulla» disfa solo il piano (il look resta salvato): rimette il look sostituito o toglie la voce,
      // ma solo se il piano è ancora questo look (un'altra scheda può averlo cambiato nel frattempo).
      offerUndo(async () => {
        const current = (await api.calendar(when.day, when.day)).find((e) => e.id === entry.id);
        if (current?.status !== "pianificato" || current.outfitId !== ours) {
          return `Il piano per ${whenText} è cambiato nel frattempo: non ho annullato nulla.`;
        }
        if (previous) {
          await api.planOutfit(previous.outfitId, when.day, when.slot);
          return `Annullato: per ${whenText} torna «${previous.title}».`;
        }
        await api.deleteEntry(entry.id);
        return "Annullato: tolto dal calendario.";
      });
      say(
        `Pianificato per ${whenText} in «I miei look»${previous ? `, al posto di «${previous.title}»` : ""}. ` +
          `Puoi annullare per ${UNDO_MS / 1000} secondi.`,
        false,
      );
    } catch {
      setState("error");
      say("Pianificazione non riuscita: riprova.");
    }
  }

  async function saveLook() {
    setSaveState("saving");
    try {
      const saved = await api.createOutfit({
        title: outfit.title.slice(0, 80) || "Look",
        source: "ai",
        itemIds: outfit.items.map((i) => i.id),
        fromEntryId: wornEntryId ?? undefined,
      });
      setSavedId(saved.id);
      setSaveState("idle");
      say("Look salvato in «I miei look».", false);
    } catch {
      setSaveState("error");
      say("Salvataggio del look non riuscito: riprova.");
    }
  }

  async function runUndo() {
    if (!undo) return;
    const action = undo;
    clearUndo();
    setState("saving");
    try {
      const result = await action();
      setState("idle");
      setReplaced(null);
      // Le azioni di «Pianifica» dicono loro com'è andata.
      say(typeof result === "string" ? result : "Annullato: tolto dalla memoria di oggi.");
    } catch {
      setState("done");
      say(
        occasion
          ? "Annullamento non riuscito: il look resta nel calendario."
          : "Annullamento non riuscito: il look resta nella memoria di oggi.",
      );
    }
  }

  return (
    <article className="rounded-2xl bg-surface p-3 shadow-sm ring-1 ring-line">
      <h3 className="mb-2 font-semibold">{outfit.title}</h3>
      <div className="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1">
        {outfit.items.map((item) => (
          <Link key={item.id} href={`/item?id=${item.id}`} className="w-24 shrink-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={item.imageUrl}
              alt={item.name}
              className="aspect-[3/4] w-full rounded-xl bg-subtle object-cover"
            />
            <p className="mt-1 line-clamp-2 text-[11px] leading-tight text-muted">{item.name}</p>
          </Link>
        ))}
      </div>
      <p className="mt-2 text-sm leading-relaxed">{outfit.explanation}</p>
      {outfit.missingPiece && (
        <p className="mt-2 flex items-start gap-1.5 text-xs text-muted">
          <ShoppingBag className="mt-0.5 size-3.5 shrink-0" aria-hidden />
          Per completarlo: {outfit.missingPiece}
        </p>
      )}
      {outfit.warnings?.map((w, i) => (
        <p key={i} className="mt-2 flex items-start gap-1.5 text-xs text-fg">
          <TriangleAlert className="mt-0.5 size-3.5 shrink-0" aria-hidden />
          {w}
        </p>
      ))}
      {outfit.complete === false ? (
        <div className="mt-3 rounded-xl bg-subtle p-3 text-sm">
          <p className="flex items-center gap-1.5 font-semibold text-danger">
            <TriangleAlert className="size-4 shrink-0" aria-hidden /> Outfit incompleto
          </p>
          {outfit.problems && outfit.problems.length > 0 && (
            <ul className="mt-1 list-disc space-y-0.5 pl-5 text-xs text-fg">
              {outfit.problems.map((p, i) => (
                <li key={i}>{p}</li>
              ))}
            </ul>
          )}
        </div>
      ) : (
        <>
          {occasion ? (
            <>
              <button
                type="button"
                onClick={() => plan(occasion)}
                disabled={state === "saving" || state === "done"}
                className="mt-3 flex w-full items-center justify-center gap-2 rounded-xl bg-accent px-4 py-2.5 text-sm font-semibold text-on-accent disabled:opacity-70"
              >
                {state === "done" ? (
                  <>
                    <Check className="size-4" aria-hidden /> Pianificato per {occasion.label}
                  </>
                ) : state === "error" ? (
                  "Riprova"
                ) : (
                  <>
                    <CalendarPlus className="size-4" aria-hidden /> Pianifica per {occasion.label}
                  </>
                )}
              </button>
              {state === "done" && replaced && (
                <p className="mt-1.5 text-balance text-center text-xs text-muted">
                  Sostituisce «{replaced.title}» per {replaced.when}
                </p>
              )}
            </>
          ) : (
            <button
              type="button"
              onClick={wear}
              disabled={state === "saving" || state === "done"}
              className="mt-3 flex w-full items-center justify-center gap-2 rounded-xl bg-accent px-4 py-2.5 text-sm font-semibold text-on-accent disabled:opacity-70"
            >
              {state === "done" ? (
                <>
                  <Check className="size-4" aria-hidden /> Salvato nella memoria di oggi
                </>
              ) : state === "error" ? (
                "Riprova"
              ) : (
                "Indosso questo oggi"
              )}
            </button>
          )}
          {savedId ? (
            <p className="mt-2 flex items-center justify-center gap-1.5 py-2 text-sm text-muted">
              <Check className="size-4" aria-hidden /> Salvato ·{" "}
              <Link href="/looks" className="font-medium text-accent">
                I miei look
              </Link>
            </p>
          ) : (
            <button
              type="button"
              onClick={saveLook}
              disabled={saveState === "saving"}
              className="mt-2 flex w-full items-center justify-center gap-2 rounded-xl px-4 py-2 text-sm font-medium ring-1 ring-line disabled:opacity-70"
            >
              <Bookmark className="size-4" aria-hidden />
              {saveState === "error" ? "Riprova a salvare" : "Salva look"}
            </button>
          )}
        </>
      )}
      {undo && (
        <button
          type="button"
          onClick={runUndo}
          className="mt-2 w-full rounded-xl px-4 py-2 text-sm font-medium text-accent ring-1 ring-line"
        >
          Annulla
        </button>
      )}
      <p role="status" aria-live="polite" className={notice?.visible ? "mt-2 text-center text-xs text-muted" : "sr-only"}>
        {notice?.text}
      </p>
    </article>
  );
}
