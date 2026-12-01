-- Modifica 5: l'ultimo utilizzo di un capo si calcola in lettura dallo storico, così annullare una
-- conferma o registrare un giorno passato non lo lascia mai sbagliato. La colonna resta (nessuna
-- migrazione distruttiva) ma l'API non la scrive né la legge più.
-- Nessuna copia da last_worn_at: la 003 ha già portato nello storico gli utilizzi noti e da allora
-- markWorn ha sempre scritto storico e colonna insieme.
COMMENT ON COLUMN items.last_worn_at IS 'deprecata: ultimo utilizzo = MAX(item_wear_history.worn_on)';
