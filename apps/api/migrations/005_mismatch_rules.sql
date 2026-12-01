-- Coppie da non proporre (modifica 33, riferimento: Acloset): due elenchi di abbinamenti vietati,
-- tra due capi precisi ('capo') e tra due tipi di capo ('categoria': categoria più tipo, '' = tutta la categoria).
-- Il tipo (subcategory) è testo libero dei capi: qui è salvato normalizzato (minuscole, spazi singoli).

-- Per le chiavi esterne (user_id, item): una regola di capo può citare solo capi dello stesso utente.
ALTER TABLE items ADD CONSTRAINT items_user_id_id_key UNIQUE (user_id, id);

CREATE TABLE mismatch_rules (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind          TEXT NOT NULL CHECK (kind IN ('capo', 'categoria')),
  item_a        UUID,
  item_b        UUID,
  category_a    TEXT CHECK (category_a IN ('top', 'bottom', 'dress', 'outerwear', 'shoes', 'accessory', 'bag')),
  category_b    TEXT CHECK (category_b IN ('top', 'bottom', 'dress', 'outerwear', 'shoes', 'accessory', 'bag')),
  subcategory_a TEXT NOT NULL DEFAULT '' CHECK (char_length(subcategory_a) <= 40),
  subcategory_b TEXT NOT NULL DEFAULT '' CHECK (char_length(subcategory_b) <= 40),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- Eliminare un capo elimina le sue regole.
  FOREIGN KEY (user_id, item_a) REFERENCES items (user_id, id) ON DELETE CASCADE,
  FOREIGN KEY (user_id, item_b) REFERENCES items (user_id, id) ON DELETE CASCADE,
  CONSTRAINT mismatch_rules_shape CHECK (
    (kind = 'capo' AND item_a IS NOT NULL AND item_b IS NOT NULL AND item_a <> item_b
      AND category_a IS NULL AND category_b IS NULL AND subcategory_a = '' AND subcategory_b = '')
    OR
    (kind = 'categoria' AND item_a IS NULL AND item_b IS NULL
      AND category_a IS NOT NULL AND category_b IS NOT NULL
      AND (category_a, subcategory_a) <> (category_b, subcategory_b))
  )
);

-- Una regola per coppia, in qualunque ordine (A+B è la stessa regola di B+A).
CREATE UNIQUE INDEX mismatch_rules_capo_key
  ON mismatch_rules (user_id, LEAST(item_a, item_b), GREATEST(item_a, item_b))
  WHERE kind = 'capo';
CREATE UNIQUE INDEX mismatch_rules_categoria_key
  ON mismatch_rules (
    user_id,
    LEAST(category_a || ':' || subcategory_a, category_b || ':' || subcategory_b),
    GREATEST(category_a || ':' || subcategory_a, category_b || ':' || subcategory_b)
  )
  WHERE kind = 'categoria';
CREATE INDEX mismatch_rules_user_idx ON mismatch_rules (user_id, created_at);
-- Per la cancellazione a cascata dei capi.
CREATE INDEX mismatch_rules_item_a_idx ON mismatch_rules (item_a);
CREATE INDEX mismatch_rules_item_b_idx ON mismatch_rules (item_b);
