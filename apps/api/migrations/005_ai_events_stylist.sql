-- Stylist con regole nel codice (modifiche 1 e 34):
-- - 'outfit_skipped': chiamata a Gemini evitata perché mancano capi adatti (detail = categorie mancanti);
-- - per ogni chiamata 'outfit': ID inventati dal modello, outfit scartati dal controllo e se era il secondo tentativo.
ALTER TABLE ai_events DROP CONSTRAINT IF EXISTS ai_events_kind_check;
ALTER TABLE ai_events ADD CONSTRAINT ai_events_kind_check CHECK (kind IN ('tag', 'outfit', 'outfit_skipped'));

ALTER TABLE ai_events
  ADD COLUMN IF NOT EXISTS invented_ids     INT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS rejected_outfits INT NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS retry            BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS detail           TEXT;
