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
  /// `onUpgrade` che migra i dati senza DROP.
  static const version = 1;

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
        onCreate: (db, _) async {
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
        },
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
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
