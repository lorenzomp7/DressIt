import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Schema locale dell'app 2.0. Il database non contiene account o token.
class LocalDatabase {
  LocalDatabase({DatabaseFactory? factory, String? databasePath})
      : _factory = factory ?? databaseFactory,
        _databasePath = databasePath;

  final DatabaseFactory _factory;
  final String? _databasePath;

  /// L'apertura in corso o già riuscita: chi chiama `instance` insieme aspetta lo stesso Future,
  /// così il database non si apre due volte.
  Future<Database>? _opening;

  /// Dal 6a il database è in uso sui telefoni: ogni modifica allo schema alza la versione e aggiunge
  /// un passo a [_migrate] che migra i dati senza DROP. Versioni:
  /// 1 = capi e storico (6a); 2 = tabella `settings` (7e, scelte dell'utente come la fonte del meteo);
  /// 3 = tabelle `looks` e `look_items` (passo 8, look salvati);
  /// 4 = colonna `items.status` (stato del capo: disponibile, lavanderia, prestato, archiviato);
  /// 5 = colonne `items.price_cents`, `items.currency`, `items.purchased_on` (prezzo e data d'acquisto);
  /// 6 = colonna `items.stylist_paused` («Non propormelo per ora») e tabelle `style_votes` e
  /// `style_vote_reasons` (voto di stile delle proposte e dei look, con i motivi);
  /// 7 = tabella `look_plans` (il look pianificato per un giorno della settimana);
  /// 8 = colonne `items.min_temp_c` e `items.max_temp_c` (temperature percepite minima e massima del capo).
  /// 9 = tabella `wear_weather` (il meteo del giorno in cui si è segnato cosa si è indossato);
  /// 10 = tabelle `stylist_proposals` e `stylist_proposal_items` (le ultime 20 proposte dello stylist);
  /// 11 = tabella `wishlist` (la lista dei desideri: le categorie che lo stylist ha detto mancare);
  /// 12 = colonne `items.love` («Quanto lo ami», 1-3) e `items.stored_until` (in magazzino fino a un giorno);
  /// 13 = tabelle `capsules`, `capsule_items`, `trips` e `trip_packed` (capsule e valigia dei viaggi).
  static const version = 13;

  /// Le query devono funzionare con la SQLite di sistema del telefono più vecchio supportato:
  /// il minSdk dell'APK è 26 (tool/min_sdk.py, controllato dal workflow «App Android»): Android 8.0
  /// ha SQLite 3.18 di sistema. Niente UPSERT (`ON CONFLICT … DO`, dalla 3.24)
  /// e niente `RETURNING` (dalla 3.35); vanno bene `INSERT OR IGNORE`, le sottoquery e le chiavi composte.
  /// I test con sqflite_common_ffi usano una SQLite recente e questi errori non li vedrebbero.
  Future<Database> get instance {
    final existing = _opening;
    if (existing != null) return existing;
    // Se l'apertura fallisce il Future non resta in memoria (la chiamata dopo riprova), ma solo se è
    // ancora il suo: dopo un close() potrebbe esserci già un'apertura più nuova da non cancellare.
    late final Future<Database> attempt;
    attempt = _open().catchError((Object e, StackTrace s) {
      if (identical(_opening, attempt)) _opening = null;
      Error.throwWithStackTrace(e, s);
    });
    return _opening = attempt;
  }

  Future<Database> _open() async {
    final path = _databasePath ?? await _defaultPath();
    return _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: version,
        // Un'installazione nuova crea lo schema della versione 1 e applica le migrazioni in ordine, come
        // un telefono aggiornato: così i due schemi restano identici (lo controlla un test).
        onCreate: (db, _) async {
          await _createSchemaV1(db);
          await _migrate(db, from: 1);
        },
        onUpgrade: (db, oldVersion, _) => _migrate(db, from: oldVersion),
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  /// Applica in ordine i passi dopo la versione [from]. Mai DROP né ALTER che perdano dati:
  /// `IF NOT EXISTS`, così ripetere un passo non fa danni.
  static Future<void> _migrate(Database db, {required int from}) async {
    if (from < 2) {
      // Chiave e valore di testo. Niente coordinate GPS né meteo: solo scelte (fonte del meteo, città).
      await db.execute('''
        CREATE TABLE IF NOT EXISTS settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
    }
    if (from < 3) {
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
      await db.execute('CREATE INDEX IF NOT EXISTS looks_list_idx ON looks (favourite DESC, created_at DESC)');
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
          'CREATE UNIQUE INDEX IF NOT EXISTS look_items_unique_item_idx ON look_items (look_id, item_id) WHERE item_id IS NOT NULL');
      await db.execute('CREATE INDEX IF NOT EXISTS look_items_item_idx ON look_items (item_id)');
    }
    if (from < 4) {
      // Solo una colonna nuova: i capi già salvati diventano «disponibile». Si controlla prima che non ci sia
      // già, perché ALTER TABLE ADD COLUMN non ha IF NOT EXISTS.
      final cols = await db.rawQuery('PRAGMA table_info(items)');
      if (!cols.any((c) => c['name'] == 'status')) {
        await db.execute("ALTER TABLE items ADD COLUMN status TEXT NOT NULL DEFAULT 'disponibile' "
            "CHECK (status IN ('disponibile','lavanderia','prestato','archiviato'))");
      }
    }
    if (from < 5) {
      // Tre colonne nuove, tutte facoltative: i capi già salvati restano senza prezzo (NULL), valuta EUR.
      // Come per `status` si controlla prima quali ci sono già (PRAGMA letto una volta sola).
      final cols = await db.rawQuery('PRAGMA table_info(items)');
      final names = {for (final c in cols) c['name']};
      if (!names.contains('price_cents')) {
        await db.execute('ALTER TABLE items ADD COLUMN price_cents INTEGER '
            'CHECK (price_cents IS NULL OR (price_cents BETWEEN 0 AND 100000000))');
      }
      if (!names.contains('currency')) {
        await db.execute("ALTER TABLE items ADD COLUMN currency TEXT NOT NULL DEFAULT 'EUR' "
            'CHECK (length(currency) = 3 AND currency = upper(currency))');
      }
      if (!names.contains('purchased_on')) {
        await db.execute('ALTER TABLE items ADD COLUMN purchased_on TEXT '
            "CHECK (purchased_on IS NULL OR purchased_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]')");
      }
    }
    if (from < 6) {
      // Una colonna nuova (i capi già salvati restano proponibili) e due tabelle nuove: nessun DROP.
      final cols = await db.rawQuery('PRAGMA table_info(items)');
      if (!cols.any((c) => c['name'] == 'stylist_paused')) {
        await db.execute('ALTER TABLE items ADD COLUMN stylist_paused INTEGER NOT NULL DEFAULT 0 '
            'CHECK (stylist_paused IN (0,1))');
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
      await db.execute('CREATE INDEX IF NOT EXISTS style_votes_day_idx ON style_votes (voted_on)');
      await db.execute('CREATE INDEX IF NOT EXISTS style_votes_look_idx ON style_votes (look_id)');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS style_vote_reasons (
          vote_id TEXT NOT NULL REFERENCES style_votes(id) ON DELETE CASCADE,
          reason TEXT NOT NULL CHECK (reason IN
            ('troppo_caldo','troppo_freddo','colori','troppo_formale','troppo_informale','non_mio_stile')),
          PRIMARY KEY (vote_id, reason)
        )
      ''');
    }
    if (from < 7) {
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
      await db.execute('CREATE INDEX IF NOT EXISTS look_plans_look_idx ON look_plans (look_id)');
    }
    if (from < 8) {
      // Due colonne nuove, facoltative: i capi già salvati restano senza limiti (NULL) e lo stylist usa la
      // regola del calore di sempre. Nessun vincolo min <= max in SQL: lo controlla l'app.
      final cols = await db.rawQuery('PRAGMA table_info(items)');
      final names = {for (final c in cols) c['name']};
      if (!names.contains('min_temp_c')) {
        await db.execute('ALTER TABLE items ADD COLUMN min_temp_c INTEGER '
            'CHECK (min_temp_c IS NULL OR min_temp_c BETWEEN -30 AND 45)');
      }
      if (!names.contains('max_temp_c')) {
        await db.execute('ALTER TABLE items ADD COLUMN max_temp_c INTEGER '
            'CHECK (max_temp_c IS NULL OR max_temp_c BETWEEN -30 AND 45)');
      }
    }
    if (from < 9) {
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
    if (from < 10) {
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
      await db.execute('CREATE INDEX IF NOT EXISTS stylist_proposals_created_idx ON stylist_proposals (created_at)');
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
    if (from < 11) {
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
    if (from < 12) {
      // Due colonne nuove, facoltative: i capi già salvati restano senza valore (NULL), quindi lo stylist
      // si comporta come prima. PRAGMA letto una volta sola.
      final cols = await db.rawQuery('PRAGMA table_info(items)');
      final names = {for (final c in cols) c['name']};
      if (!names.contains('love')) {
        await db.execute('ALTER TABLE items ADD COLUMN love INTEGER CHECK (love IS NULL OR love BETWEEN 1 AND 3)');
      }
      if (!names.contains('stored_until')) {
        await db.execute('ALTER TABLE items ADD COLUMN stored_until TEXT '
            "CHECK (stored_until IS NULL OR stored_until GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]')");
      }
    }
    if (from < 13) {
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
      await db.execute('CREATE INDEX IF NOT EXISTS capsule_items_item_idx ON capsule_items (item_id)');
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
  }

  /// Lo schema com'era nella versione 1: non si cambia, i cambiamenti stanno in [_migrate].
  static Future<void> _createSchemaV1(Database db) async {
    await db.execute('''
      CREATE TABLE items (
        id TEXT PRIMARY KEY,
        image_path TEXT NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        subcategory TEXT NOT NULL,
        colors TEXT NOT NULL,
        pattern TEXT NOT NULL,
        material TEXT NOT NULL,
        seasons TEXT NOT NULL,
        formality TEXT NOT NULL,
        warmth INTEGER NOT NULL,
        tags TEXT NOT NULL,
        description TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        dominant_color INTEGER
      )
    ''');
    // L'ultimo giorno indossato non è una colonna di items: si calcola in lettura con MAX(worn_on),
    // come fa il server (apps/api/src/repositories/items.ts, migrazione 006).
    // Un giorno per capo al più una volta: la chiave composta fa anche da indice.
    await db.execute('''
      CREATE TABLE wear_history (
        item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
        worn_on TEXT NOT NULL, -- YYYY-MM-DD
        PRIMARY KEY (item_id, worn_on)
      )
    ''');
  }

  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening == null) return;
    try {
      await (await opening).close();
    } catch (_) {
      // Apertura non riuscita: non c'è niente da chiudere.
    }
  }

  static Future<String> _defaultPath() async {
    final directory = await getApplicationDocumentsDirectory();
    return p.join(directory.path, 'dressit.db');
  }
}
