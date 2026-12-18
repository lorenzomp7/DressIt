// Prima di aggiornare lo schema l'app copia il file del database (solo l'ultima copia, nella cartella dell'app).
// File temporanei e dati sintetici.
import 'dart:io';

import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/migrations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late String path;
  late String copyPath;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('copia_');
    path = p.join(dir.path, 'dressit.db');
    copyPath = p.join(dir.path, preMigrationCopyName);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> item(String id) => {
        'id': id,
        'image_path': '$id.jpg',
        'name': 'Maglione di prova',
        'category': 'top',
        'subcategory': 'maglione',
        'colors': '["blu"]',
        'pattern': '',
        'material': '',
        'seasons': '[]',
        'formality': 'casual',
        'warmth': 4,
        'tags': '[]',
        'description': '',
        'created_at': '2026-11-09T10:00:00Z',
        'updated_at': '2026-11-09T10:00:00Z',
        'dominant_color': null,
      };

  /// Un file della versione 12: capi e storico sintetici, senza le tabelle della 13 (e della 14, se già c'è).
  Future<void> writeV12File() async {
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('items', item('capo-12'));
    await db.insert('wear_history', {'item_id': 'capo-12', 'worn_on': '2026-12-08'});
    await db.insert('settings', {'key': 'stylist.sensitivity', 'value': '2'});
    await first.close();
    final raw = await databaseFactoryFfi.openDatabase(path);
    for (final table in ['mismatch_rules', 'trip_packed', 'trips', 'capsule_items', 'capsules']) {
      await raw.execute('DROP TABLE IF EXISTS $table');
    }
    await raw.execute('PRAGMA user_version = 12');
    await raw.close();
  }

  Future<List<String>> tablesOf(String file) async {
    final db = await databaseFactoryFfi.openDatabase(file, options: OpenDatabaseOptions(readOnly: true));
    final rows = await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'");
    await db.close();
    return [for (final r in rows) '${r['name']}'];
  }

  test('aggiornando un file 12 la copia è il file com\'era prima', () async {
    await writeV12File();
    final bytes = File(path).readAsBytesSync();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), LocalDatabase.version);

    expect(File(copyPath).existsSync(), isTrue);
    expect(File(copyPath).readAsBytesSync(), bytes);
    final copy = await databaseFactoryFfi.openDatabase(copyPath, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await copy.rawQuery('PRAGMA user_version')), 12);
    expect((await copy.query('items')).single['id'], 'capo-12');
    expect(await copy.query('wear_history'), hasLength(1));
    await copy.close();
    final tables = await tablesOf(copyPath);
    expect(tables, isNot(contains('capsules')));
    expect(tables, isNot(contains('mismatch_rules')));
  });

  test('installazione nuova e apertura senza aggiornamento: nessuna copia', () async {
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    await first.instance;
    await first.close();
    expect(File(copyPath).existsSync(), isFalse);

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    await second.instance;
    expect(File(copyPath).existsSync(), isFalse);
  });

  test('un file più nuovo dell\'app è rifiutato e non lascia nessuna copia', () async {
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    await first.instance;
    await first.close();
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('PRAGMA user_version = ${LocalDatabase.version + 1}');
    await raw.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    await expectLater(database.instance, throwsA(isA<DatabaseTooNewException>()));
    expect(File(copyPath).existsSync(), isFalse);
  });

  test('si tiene solo l\'ultima copia', () async {
    File(path).writeAsStringSync('A');
    expect(await copyBeforeMigration(path), isTrue);
    expect(File(copyPath).readAsStringSync(), 'A');

    File(path).writeAsStringSync('B');
    expect(await copyBeforeMigration(path), isTrue);
    expect(File(copyPath).readAsStringSync(), 'B');
    expect(dir.listSync().map((e) => p.basename(e.path)).toSet(), {'dressit.db', preMigrationCopyName});
  });

  test('il -wal viene copiato accanto; senza -wal il vecchio -wal della copia sparisce', () async {
    File(path).writeAsStringSync('db');
    File('$path-wal').writeAsStringSync('wal');
    expect(await copyBeforeMigration(path), isTrue);
    expect(File('$copyPath-wal').readAsStringSync(), 'wal');

    File('$path-wal').deleteSync();
    expect(await copyBeforeMigration(path), isTrue);
    expect(File(copyPath).readAsStringSync(), 'db');
    expect(File('$copyPath-wal').existsSync(), isFalse);
  });

  test('un file che non c\'è o il database in memoria: false e niente da fare', () async {
    expect(await copyBeforeMigration(path), isFalse);
    expect(await copyBeforeMigration(inMemoryDatabasePath), isFalse);
    expect(dir.listSync(), isEmpty);
  });

  test('se la copia non riesce la migrazione va avanti e la copia precedente resta', () async {
    await writeV12File();
    File(copyPath).writeAsStringSync('OLD');
    // Una cartella al posto del file temporaneo: la copia non può riuscire.
    Directory('$copyPath.tmp').createSync();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), LocalDatabase.version);
    expect((await db.query('items')).single['id'], 'capo-12');
    expect(File(copyPath).readAsStringSync(), 'OLD');
  });
}
