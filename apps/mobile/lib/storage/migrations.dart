import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Un passo dello schema: porta il database dalla versione `version - 1` alla `version`.
/// Regole (AGENTS.md): solo passi in coda all'elenco, mai modificare un passo già distribuito,
/// mai DROP o ALTER che perdano dati, `IF NOT EXISTS`, niente UPSERT né RETURNING (SQLite 3.18).
class Migration {
  const Migration(this.version, this.description, this.apply);

  /// La versione dello schema a cui porta.
  final int version;
  final String description;
  final Future<void> Function(Database db) apply;
}

/// Le migrazioni in ordine, dalla 2 all'ultima versione ([LocalDatabase.version]). La 1 è lo schema
/// iniziale (`LocalDatabase._createSchemaV1`).
final List<Migration> migrations = [
  Migration(2, "tabella settings", _v2),
  Migration(3, "look salvati (looks, look_items)", _v3),
  Migration(4, "colonna items.status", _v4),
  Migration(5, "prezzo, valuta e data d'acquisto", _v5),
  Migration(6, "stylist_paused e voti di stile", _v6),
  Migration(7, "look_plans (piano della settimana)", _v7),
  Migration(8, "temperature percepite minima e massima", _v8),
  Migration(9, "wear_weather (meteo dei giorni indossati)", _v9),
  Migration(10, "ultime proposte dello stylist", _v10),
  Migration(11, "wishlist (lista dei desideri)", _v11),
  Migration(12, "love e stored_until", _v12),
  Migration(13, "capsule e viaggi (valigia)", _v13),
  Migration(14, "mismatch_rules (coppie da non abbinare)", _v14),
  Migration(15, "marca, taglia, note, cura e provenienza AI", _v15),
];

/// Applica in ordine i passi da `from + 1` a `to`. [list] serve solo ai test.
Future<void> applyMigrations(
  Database db, {
  required int from,
  required int to,
  List<Migration>? list,
}) async {
  for (final m in list ?? migrations) {
    if (m.version > from && m.version <= to) await m.apply(db);
  }
}

Future<void> _v2(Database db) async {
  // Chiave e valore di testo. Niente coordinate GPS né meteo: solo scelte (fonte del meteo, città).
  await db.execute('''
        CREATE TABLE IF NOT EXISTS settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
}

Future<void> _v3(Database db) async {
  // Solo tabelle e indici nuovi. Un look tiene il nome del capo (item_name): se il capo viene cancellato
  // item_id diventa NULL (ON DELETE SET NULL) e il look mostra ancora «Capo eliminato: <nome>».
  await db.execute('''
        CREATE TABLE IF NOT EXISTS looks (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 80),
          source TEXT NOT NULL DEFAULT 'manuale' CHECK (source IN ('stylist','manuale')),
          favourite INTEGER NOT NULL DEFAULT 0 CHECK (favourite IN (0,1)),
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS looks_list_idx ON looks (favourite DESC, created_at DESC)',
  );
  await db.execute('''
        CREATE TABLE IF NOT EXISTS look_items (
          look_id TEXT NOT NULL REFERENCES looks(id) ON DELETE CASCADE,
          position INTEGER NOT NULL CHECK (position >= 0),
          item_id TEXT REFERENCES items(id) ON DELETE SET NULL,
          item_name TEXT NOT NULL,
          PRIMARY KEY (look_id, position)
        )
      ''');
  await db.execute(
    'CREATE UNIQUE INDEX IF NOT EXISTS look_items_unique_item_idx ON look_items (look_id, item_id) WHERE item_id IS NOT NULL',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS look_items_item_idx ON look_items (item_id)',
  );
}

Future<void> _v4(Database db) async {
  // Solo una colonna nuova: i capi già salvati diventano «disponibile». Si controlla prima che non ci sia
  // già, perché ALTER TABLE ADD COLUMN non ha IF NOT EXISTS.
  final cols = await db.rawQuery('PRAGMA table_info(items)');
  if (!cols.any((c) => c['name'] == 'status')) {
    await db.execute(
      "ALTER TABLE items ADD COLUMN status TEXT NOT NULL DEFAULT 'disponibile' "
      "CHECK (status IN ('disponibile','lavanderia','prestato','archiviato'))",
    );
  }
}

Future<void> _v5(Database db) async {
  // Tre colonne nuove, tutte facoltative: i capi già salvati restano senza prezzo (NULL), valuta EUR.
  // Come per `status` si controlla prima quali ci sono già (PRAGMA letto una volta sola).
  final cols = await db.rawQuery('PRAGMA table_info(items)');
  final names = {for (final c in cols) c['name']};
  if (!names.contains('price_cents')) {
    await db.execute(
      'ALTER TABLE items ADD COLUMN price_cents INTEGER '
      'CHECK (price_cents IS NULL OR (price_cents BETWEEN 0 AND 100000000))',
    );
  }
  if (!names.contains('currency')) {
    await db.execute(
      "ALTER TABLE items ADD COLUMN currency TEXT NOT NULL DEFAULT 'EUR' "
      'CHECK (length(currency) = 3 AND currency = upper(currency))',
    );
  }
  if (!names.contains('purchased_on')) {
    await db.execute(
      'ALTER TABLE items ADD COLUMN purchased_on TEXT '
      "CHECK (purchased_on IS NULL OR purchased_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]')",
    );
  }
}

Future<void> _v6(Database db) async {
  // Una colonna nuova (i capi già salvati restano proponibili) e due tabelle nuove: nessun DROP.
  final cols = await db.rawQuery('PRAGMA table_info(items)');
  if (!cols.any((c) => c['name'] == 'stylist_paused')) {
    await db.execute(
      'ALTER TABLE items ADD COLUMN stylist_paused INTEGER NOT NULL DEFAULT 0 '
      'CHECK (stylist_paused IN (0,1))',
    );
  }
  // Il voto tiene gli id dei capi come JSON: resta anche se un capo viene cancellato. Se il look viene
  // cancellato look_id diventa NULL e il voto resta.
  await db.execute('''
        CREATE TABLE IF NOT EXISTS style_votes (
          id TEXT PRIMARY KEY,
          look_id TEXT REFERENCES looks(id) ON DELETE SET NULL,
          item_ids TEXT NOT NULL,
          liked INTEGER NOT NULL CHECK (liked IN (0,1)),
          voted_on TEXT NOT NULL CHECK (voted_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
          created_at TEXT NOT NULL
        )
      ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS style_votes_day_idx ON style_votes (voted_on)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS style_votes_look_idx ON style_votes (look_id)',
  );
  await db.execute('''
        CREATE TABLE IF NOT EXISTS style_vote_reasons (
          vote_id TEXT NOT NULL REFERENCES style_votes(id) ON DELETE CASCADE,
          reason TEXT NOT NULL CHECK (reason IN
            ('troppo_caldo','troppo_freddo','colori','troppo_formale','troppo_informale','non_mio_stile')),
          PRIMARY KEY (vote_id, reason)
        )
      ''');
}

Future<void> _v7(Database db) async {
  // Solo una tabella e un indice nuovi. Un look per giorno (la chiave è il giorno); se il look viene
  // cancellato il piano sparisce con lui. Gli utilizzi restano solo in `wear_history`: un piano non
  // confermato non è un utilizzo.
  await db.execute('''
        CREATE TABLE IF NOT EXISTS look_plans (
          planned_on TEXT PRIMARY KEY CHECK (planned_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
          look_id TEXT NOT NULL REFERENCES looks(id) ON DELETE CASCADE,
          confirmed_at TEXT,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS look_plans_look_idx ON look_plans (look_id)',
  );
}

Future<void> _v8(Database db) async {
  // Due colonne nuove, facoltative: i capi già salvati restano senza limiti (NULL) e lo stylist usa la
  // regola del calore di sempre. Nessun vincolo min <= max in SQL: lo controlla l'app.
  final cols = await db.rawQuery('PRAGMA table_info(items)');
  final names = {for (final c in cols) c['name']};
  if (!names.contains('min_temp_c')) {
    await db.execute(
      'ALTER TABLE items ADD COLUMN min_temp_c INTEGER '
      'CHECK (min_temp_c IS NULL OR min_temp_c BETWEEN -30 AND 45)',
    );
  }
  if (!names.contains('max_temp_c')) {
    await db.execute(
      'ALTER TABLE items ADD COLUMN max_temp_c INTEGER '
      'CHECK (max_temp_c IS NULL OR max_temp_c BETWEEN -30 AND 45)',
    );
  }
}

Future<void> _v9(Database db) async {
  // Solo una tabella nuova, vuota: gli utilizzi già registrati restano senza meteo. Una riga per giorno
  // (le temperature in gradi interi, la pioggia 0 o 1); niente luogo né coordinate.
  await db.execute('''
        CREATE TABLE IF NOT EXISTS wear_weather (
          worn_on TEXT PRIMARY KEY CHECK (worn_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
          feels_like_c INTEGER NOT NULL CHECK (feels_like_c BETWEEN -60 AND 60),
          min_c INTEGER NOT NULL CHECK (min_c BETWEEN -60 AND 60),
          max_c INTEGER NOT NULL CHECK (max_c BETWEEN -60 AND 60),
          rain INTEGER NOT NULL CHECK (rain IN (0,1))
        )
      ''');
}

Future<void> _v10(Database db) async {
  // Solo tabelle nuove, vuote. Una proposta tiene il nome dei capi (item_name) e il loro id SENZA chiave
  // esterna: se il capo viene cancellato la proposta resta e mostra «Capo eliminato: <nome>»; se il capo
  // torna (Annulla) la proposta torna valida. Il meteo sono solo quattro numeri, mai il luogo.
  await db.execute('''
        CREATE TABLE IF NOT EXISTS stylist_proposals (
          id TEXT PRIMARY KEY,
          proposed_on TEXT NOT NULL CHECK (proposed_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
          created_at TEXT NOT NULL,
          weather_kind TEXT NOT NULL CHECK (weather_kind IN ('reale','manuale','nessuno')),
          feels_like_c INTEGER CHECK (feels_like_c IS NULL OR feels_like_c BETWEEN -60 AND 60),
          min_c INTEGER CHECK (min_c IS NULL OR min_c BETWEEN -60 AND 60),
          max_c INTEGER CHECK (max_c IS NULL OR max_c BETWEEN -60 AND 60),
          rain INTEGER CHECK (rain IS NULL OR rain IN (0,1)),
          CHECK ((feels_like_c IS NULL AND min_c IS NULL AND max_c IS NULL AND rain IS NULL)
              OR (feels_like_c IS NOT NULL AND min_c IS NOT NULL AND max_c IS NOT NULL AND rain IS NOT NULL))
        )
      ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS stylist_proposals_created_idx ON stylist_proposals (created_at)',
  );
  await db.execute('''
        CREATE TABLE IF NOT EXISTS stylist_proposal_items (
          proposal_id TEXT NOT NULL REFERENCES stylist_proposals(id) ON DELETE CASCADE,
          position INTEGER NOT NULL CHECK (position >= 0),
          item_id TEXT NOT NULL,
          item_name TEXT NOT NULL,
          PRIMARY KEY (proposal_id, position)
        )
      ''');
}

Future<void> _v11(Database db) async {
  // Solo una tabella nuova, vuota. Una riga per categoria mancante (la chiave è la categoria): quante volte
  // lo stylist l'ha segnalata e i giorni della prima e dell'ultima volta. Niente meteo, luogo o capi.
  await db.execute('''
        CREATE TABLE IF NOT EXISTS wishlist (
          category TEXT PRIMARY KEY CHECK (category IN
            ('top','bottom','dress','outerwear','shoes','accessory','bag')),
          times_suggested INTEGER NOT NULL CHECK (times_suggested >= 1),
          first_suggested_on TEXT NOT NULL
            CHECK (first_suggested_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
          last_suggested_on TEXT NOT NULL
            CHECK (last_suggested_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]')
        )
      ''');
}

Future<void> _v12(Database db) async {
  // Due colonne nuove, facoltative: i capi già salvati restano senza valore (NULL), quindi lo stylist
  // si comporta come prima. PRAGMA letto una volta sola.
  final cols = await db.rawQuery('PRAGMA table_info(items)');
  final names = {for (final c in cols) c['name']};
  if (!names.contains('love')) {
    await db.execute(
      'ALTER TABLE items ADD COLUMN love INTEGER CHECK (love IS NULL OR love BETWEEN 1 AND 3)',
    );
  }
  if (!names.contains('stored_until')) {
    await db.execute(
      'ALTER TABLE items ADD COLUMN stored_until TEXT '
      "CHECK (stored_until IS NULL OR stored_until GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]')",
    );
  }
}

Future<void> _v13(Database db) async {
  // Solo tabelle nuove, vuote (capsule e viaggi). Una capsula è un gruppo di capi con nome e date
  // facoltative; se un capo viene cancellato esce dalla capsula (e dalla valigia) con ON DELETE CASCADE.
  // Un viaggio tiene la città (nome e coordinate approssimate a 2 decimali, come l'elenco interno),
  // la partenza e i giorni; la lista della valigia si calcola in lettura: qui stanno solo le spunte.
  // Se la capsula viene cancellata il viaggio resta, senza capsula.
  const day = "'[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'";
  await db.execute('''
        CREATE TABLE IF NOT EXISTS capsules (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 40),
          starts_on TEXT CHECK (starts_on IS NULL OR starts_on GLOB $day),
          ends_on TEXT CHECK (ends_on IS NULL OR ends_on GLOB $day),
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          CHECK (starts_on IS NULL OR ends_on IS NULL OR starts_on <= ends_on)
        )
      ''');
  await db.execute('''
        CREATE TABLE IF NOT EXISTS capsule_items (
          capsule_id TEXT NOT NULL REFERENCES capsules(id) ON DELETE CASCADE,
          item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
          PRIMARY KEY (capsule_id, item_id)
        )
      ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS capsule_items_item_idx ON capsule_items (item_id)',
  );
  await db.execute('''
        CREATE TABLE IF NOT EXISTS trips (
          id TEXT PRIMARY KEY,
          city_name TEXT NOT NULL,
          lat REAL NOT NULL CHECK (lat BETWEEN -90 AND 90),
          lon REAL NOT NULL CHECK (lon BETWEEN -180 AND 180),
          starts_on TEXT NOT NULL CHECK (starts_on GLOB $day),
          days INTEGER NOT NULL CHECK (days BETWEEN 1 AND 14),
          capsule_id TEXT REFERENCES capsules(id) ON DELETE SET NULL,
          created_at TEXT NOT NULL
        )
      ''');
  await db.execute('''
        CREATE TABLE IF NOT EXISTS trip_packed (
          trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
          item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
          PRIMARY KEY (trip_id, item_id)
        )
      ''');
}

Future<void> _v14(Database db) async {
  // Solo una tabella e indici nuovi, vuoti: nessun dato esistente cambia. Una regola dice che due capi
  // (kind 'capo') o due tipi di capo (kind 'categoria': categoria + tipo, '' = tutta la categoria) non vanno
  // abbinati. L'app salva sempre i lati in ordine (capo con id minore a sinistra; a sinistra la chiave
  // «categoria:tipo» minore), così A+B e B+A sono la stessa regola e basta un indice unico. Se un capo viene
  // cancellato le sue regole spariscono (ON DELETE CASCADE). Niente UPSERT né RETURNING (SQLite 3.18).
  const categories = "('top','bottom','dress','outerwear','shoes','accessory','bag')";
  await db.execute('''
    CREATE TABLE IF NOT EXISTS mismatch_rules (
      id TEXT PRIMARY KEY,
      kind TEXT NOT NULL CHECK (kind IN ('capo','categoria')),
      item_a TEXT REFERENCES items(id) ON DELETE CASCADE,
      item_b TEXT REFERENCES items(id) ON DELETE CASCADE,
      category_a TEXT CHECK (category_a IS NULL OR category_a IN $categories),
      subcategory_a TEXT NOT NULL DEFAULT '' CHECK (length(subcategory_a) <= 40),
      category_b TEXT CHECK (category_b IS NULL OR category_b IN $categories),
      subcategory_b TEXT NOT NULL DEFAULT '' CHECK (length(subcategory_b) <= 40),
      created_at TEXT NOT NULL,
      CHECK (
        (kind = 'capo' AND item_a IS NOT NULL AND item_b IS NOT NULL AND item_a < item_b
          AND category_a IS NULL AND category_b IS NULL AND subcategory_a = '' AND subcategory_b = '')
        OR
        (kind = 'categoria' AND item_a IS NULL AND item_b IS NULL
          AND category_a IS NOT NULL AND category_b IS NOT NULL
          AND (category_a || ':' || subcategory_a) < (category_b || ':' || subcategory_b))
      )
    )
  ''');
  await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS mismatch_rules_capo_idx '
      "ON mismatch_rules (item_a, item_b) WHERE kind = 'capo'");
  await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS mismatch_rules_categoria_idx '
      'ON mismatch_rules (category_a, subcategory_a, category_b, subcategory_b) '
      "WHERE kind = 'categoria'");
  // Per la cancellazione a cascata dei capi (gli indici parziali non servono a «WHERE item_a = ?»).
  await db.execute('CREATE INDEX IF NOT EXISTS mismatch_rules_item_a_idx ON mismatch_rules (item_a)');
  await db.execute('CREATE INDEX IF NOT EXISTS mismatch_rules_item_b_idx ON mismatch_rules (item_b)');
}

Future<void> _v15(Database db) async {
  // Sei colonne nuove su items, solo ALTER TABLE ADD COLUMN (niente DROP, UPSERT, RETURNING né JSON1): i capi
  // già salvati restano com'erano, con NULL (e '[]' per edited_fields). brand, size, notes e care sono i
  // dettagli facoltativi del capo. ai_attributes è la proposta fatta dalla foto in «Aggiungi» (JSON), scritta
  // una volta sola alla creazione del capo; edited_fields è l'elenco dei campi che l'utente ha poi corretto.
  // Si controlla quali colonne esistono già, così ripetere il passo non fa danni.
  final cols = await db.rawQuery('PRAGMA table_info(items)');
  final names = {for (final c in cols) c['name']};
  Future<void> add(String name, String definition) async {
    if (!names.contains(name)) await db.execute('ALTER TABLE items ADD COLUMN $name $definition');
  }

  await add('brand', 'TEXT CHECK (brand IS NULL OR length(brand) <= 60)');
  await add('size', 'TEXT CHECK (size IS NULL OR length(size) <= 20)');
  await add('notes', 'TEXT CHECK (notes IS NULL OR length(notes) <= 500)');
  await add('care', 'TEXT CHECK (care IS NULL OR length(care) <= 200)');
  await add('ai_attributes', 'TEXT CHECK (ai_attributes IS NULL OR length(ai_attributes) <= 4000)');
  await add('edited_fields', "TEXT NOT NULL DEFAULT '[]'");
}

/// Il database sul telefono è stato scritto da una versione di DressIt più recente di questa
/// (la sua versione dello schema [found] è maggiore di quella che l'app conosce, [supported]).
/// Non si apre e non si modifica nulla: l'utente deve reinstallare la versione più nuova.
class DatabaseTooNewException implements Exception {
  const DatabaseTooNewException({required this.found, required this.supported});

  final int found;
  final int supported;

  @override
  String toString() => "DatabaseTooNewException: archivio versione $found, l'app arriva alla $supported";
}

/// Nome fisso della copia di sicurezza: si tiene solo l'ultima, nella stessa cartella del database
/// (la memoria privata dell'app; il backup automatico di Android è spento).
const preMigrationCopyName = 'dressit_prima_della_migrazione.db';

/// Copia il file del database (e il suo `-wal`, se c'è) accanto a sé con il nome [preMigrationCopyName],
/// da chiamare prima di aggiornare lo schema. Si scrive prima in file `.tmp` e la copia precedente si
/// sostituisce solo a copia finita. Restituisce true se è riuscita; non lancia mai: se la copia non riesce
/// (spazio finito, permessi) si scrive nel log e la migrazione va avanti, perché è una sola transazione.
Future<bool> copyBeforeMigration(String databasePath) async {
  if (databasePath == inMemoryDatabasePath) return false;
  final target = p.join(p.dirname(databasePath), preMigrationCopyName);
  final tmp = '$target.tmp';
  final source = File(databasePath);
  final sourceWal = File('$databasePath-wal');
  try {
    if (!await source.exists()) return false;
    await source.copy(tmp);
    final hasWal = await sourceWal.exists();
    if (hasWal) await sourceWal.copy('$tmp-wal');
    final oldWal = File('$target-wal');
    if (await oldWal.exists()) await oldWal.delete();
    await File(tmp).rename(target);
    if (hasWal) await File('$tmp-wal').rename('$target-wal');
    return true;
  } on FileSystemException catch (e) {
    for (final leftover in [tmp, '$tmp-wal']) {
      try {
        await File(leftover).delete();
      } catch (_) {
        // Niente da togliere o non si può: pazienza.
      }
    }
    debugPrint('DressIt: copia del database prima della migrazione non riuscita: $e');
    return false;
  }
}
