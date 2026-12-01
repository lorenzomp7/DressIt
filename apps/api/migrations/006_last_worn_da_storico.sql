-- Modifica 5: l'ultimo utilizzo di un capo si calcola in lettura dallo storico, così annullare una
-- conferma o registrare un giorno passato non lo lascia mai sbagliato. La colonna resta (nessuna
-- migrazione distruttiva) ma l'API non la scrive né la legge più.
-- Rete di sicurezza: un ultimo utilizzo scritto senza riga nello storico (prima della 003 o da
-- un'API vecchia) entra nello storico, così il valore calcolato non lo perde. Qui vale ancora la
-- chiave primaria (item_id, worn_on) della 003.
INSERT INTO item_wear_history (item_id, worn_on, recorded_at)
SELECT id, (last_worn_at AT TIME ZONE 'Europe/Rome')::date, last_worn_at
FROM items WHERE last_worn_at IS NOT NULL
ON CONFLICT DO NOTHING;

COMMENT ON COLUMN items.last_worn_at IS 'deprecata: ultimo utilizzo = MAX(item_wear_history.worn_on)';
