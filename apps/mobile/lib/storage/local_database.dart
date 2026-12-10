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
  Database? _database;

  /// Resta 1 finché il database non è in uso: lo schema si cambia qui senza migrazioni
  /// (dominant_color è stato aggiunto così). Dal primo rilascio che lo usa ogni modifica alza la versione.
  static const version = 1;

  /// Le query devono funzionare con la SQLite di sistema del telefono più vecchio supportato:
  /// il minSdk dell'APK è 26 (tool/min_sdk.py, controllato dal workflow «App Android»): Android 8.0
  /// ha SQLite 3.18 di sistema. Niente UPSERT (`ON CONFLICT … DO`, dalla 3.24)
  /// e niente `RETURNING` (dalla 3.35); vanno bene `INSERT OR IGNORE`, le sottoquery e le chiavi composte.
  /// I test con sqflite_common_ffi usano una SQLite recente e questi errori non li vedrebbero.
  Future<Database> get instance async {
    final existing = _database;
    if (existing != null && existing.isOpen) return existing;
    final path = _databasePath ?? await _defaultPath();
    _database = await _factory.openDatabase(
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
    return _database!;
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  static Future<String> _defaultPath() async {
    final directory = await getApplicationDocumentsDirectory();
    return p.join(directory.path, 'dressit.db');
  }
}
