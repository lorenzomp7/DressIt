-- Modifica 2: look salvati, riutilizzabili. Un look è un elenco ordinato di capi dell'utente.
CREATE TABLE outfits (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title      TEXT NOT NULL CHECK (char_length(title) BETWEEN 1 AND 80),
  source     TEXT NOT NULL DEFAULT 'manuale' CHECK (source IN ('ai', 'manuale')),
  favourite  BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX outfits_user_list_idx ON outfits (user_id, favourite DESC, created_at DESC);

-- Eliminare un capo non elimina il look: la riga resta con item_id NULL e il nome del capo, così
-- la PWA può dire «Capo eliminato: …». La proprietà dei capi è verificata nel codice, in transazione.
CREATE TABLE outfit_items (
  outfit_id UUID NOT NULL REFERENCES outfits(id) ON DELETE CASCADE,
  position  SMALLINT NOT NULL CHECK (position >= 0),
  item_id   UUID REFERENCES items(id) ON DELETE SET NULL,
  item_name TEXT NOT NULL,
  PRIMARY KEY (outfit_id, position)
);

CREATE UNIQUE INDEX outfit_items_unique_item_idx ON outfit_items (outfit_id, item_id) WHERE item_id IS NOT NULL;
CREATE INDEX outfit_items_item_idx ON outfit_items (item_id);
