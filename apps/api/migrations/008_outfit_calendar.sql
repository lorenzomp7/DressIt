-- Modifiche 3 e 4: calendario dei look. Una riga = un look in un giorno.
-- planned_on: giorno pianificato (NULL per un look registrato senza piano);
-- worn_on: giorno in cui è stato indossato, NULL finché l'utente non conferma.
-- Solo le righe confermate scrivono in item_wear_history (e quindi nella memoria dello stylist).
CREATE TABLE outfit_calendar (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  -- Eliminare il look lascia le voci indossate (con il titolo copiato); i piani aperti li
  -- cancella prima il codice, in transazione.
  outfit_id        UUID REFERENCES outfits(id) ON DELETE SET NULL,
  -- Titolo della voce: quello della card AI per un look non salvato, o del look eliminato.
  title            TEXT CHECK (char_length(title) BETWEEN 1 AND 80),
  planned_on       DATE,
  worn_on          DATE,
  slot             TEXT NOT NULL DEFAULT 'giorno' CHECK (slot IN ('giorno', 'sera', 'altro')),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  worn_recorded_at TIMESTAMPTZ,
  CHECK (planned_on IS NOT NULL OR worn_on IS NOT NULL),
  -- Un piano non confermato deve sapere quale look proporre.
  CHECK (worn_on IS NOT NULL OR outfit_id IS NOT NULL),
  CHECK ((worn_on IS NULL) = (worn_recorded_at IS NULL)),
  -- Bersaglio della FK dello storico: le copie dei capi hanno sempre il giorno della voce.
  UNIQUE (id, worn_on)
);

-- Un solo piano aperto per giorno e momento; lo stesso look salvato indossato una volta al giorno.
CREATE UNIQUE INDEX outfit_calendar_open_plan_idx ON outfit_calendar (user_id, planned_on, slot) WHERE worn_on IS NULL;
CREATE UNIQUE INDEX outfit_calendar_outfit_day_idx ON outfit_calendar (outfit_id, worn_on) WHERE worn_on IS NOT NULL;
CREATE INDEX outfit_calendar_user_planned_idx ON outfit_calendar (user_id, planned_on);
CREATE INDEX outfit_calendar_user_worn_idx ON outfit_calendar (user_id, worn_on);
CREATE INDEX outfit_calendar_outfit_idx ON outfit_calendar (outfit_id);

-- Storico: resta «capo indossato in un giorno», con entry_id = la voce del calendario da cui è
-- copiato (NULL = conferma diretta da POST /items/wear o log_wear MCP). Un capo conta un giorno
-- una sola volta: i conteggi usano DISTINCT (item_id, worn_on). Annullare un look cancella solo
-- le righe con il suo entry_id; le conferme dirette restano.
ALTER TABLE item_wear_history ADD COLUMN entry_id UUID;
ALTER TABLE item_wear_history ADD CONSTRAINT item_wear_history_entry_fk
  FOREIGN KEY (entry_id, worn_on) REFERENCES outfit_calendar (id, worn_on) ON DELETE CASCADE;
ALTER TABLE item_wear_history DROP CONSTRAINT item_wear_history_pkey;
ALTER TABLE item_wear_history ADD COLUMN id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY;
CREATE UNIQUE INDEX item_wear_history_direct_idx ON item_wear_history (item_id, worn_on) WHERE entry_id IS NULL;
CREATE UNIQUE INDEX item_wear_history_entry_idx ON item_wear_history (entry_id, item_id) WHERE entry_id IS NOT NULL;
CREATE INDEX item_wear_history_item_day_idx ON item_wear_history (item_id, worn_on DESC);
