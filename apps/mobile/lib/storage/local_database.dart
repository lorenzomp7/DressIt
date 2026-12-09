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
              last_worn_at TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              dominant_color INTEGER
            )
          ''');
          await db.execute('''
            CREATE TABLE wear_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              item_id TEXT NOT NULL,
              worn_on TEXT NOT NULL,
              FOREIGN KEY(item_id) REFERENCES items(id) ON DELETE CASCADE
            )
          ''');
          await db.execute('CREATE INDEX wear_history_item_date ON wear_history(item_id, worn_on)');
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
