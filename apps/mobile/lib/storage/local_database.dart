import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'migrations.dart';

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
  /// un passo in `migrations.dart` (elenco ordinato) che migra i dati senza DROP. Versioni:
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
  /// 13 = tabelle `capsules`, `capsule_items`, `trips` e `trip_packed` (capsule e valigia dei viaggi);
  /// 14 = tabella `mismatch_rules` (coppie di capi o di tipi di capo da non abbinare);
  /// 15 = colonne `items.brand`, `size`, `notes`, `care` (dettagli facoltativi), `ai_attributes` (la proposta
  /// dell'AI dalla foto) ed `edited_fields` (i campi corretti dall'utente).
  static const version = 15;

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
        onCreate: (db, v) async {
          await _createSchemaV1(db);
          await applyMigrations(db, from: 1, to: v);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          // Dentro la transazione di apertura nessuno ha ancora scritto: il file è l'ultimo stato confermato.
          await copyBeforeMigration(db.path);
          await applyMigrations(db, from: oldVersion, to: newVersion);
        },
        // Un archivio più nuovo dell'app (APK più vecchio installato sopra uno più nuovo): senza questo
        // sqflite abbasserebbe in silenzio `user_version`. L'eccezione annulla la transazione di apertura:
        // nessuna scrittura, dati e versione restano quelli dell'app più nuova.
        onDowngrade: (db, oldVersion, newVersion) =>
            throw DatabaseTooNewException(found: oldVersion, supported: newVersion),
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  /// Applica in ordine i passi dopo la versione [from]. Mai DROP né ALTER che perdano dati:
  /// `IF NOT EXISTS`, così ripetere un passo non fa danni.
  /// Lo schema com'era nella versione 1: non si cambia, i cambiamenti stanno in `migrations.dart`.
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
