// Migrazione alla versione 8 (limiti di temperatura del capo: items.min_temp_c e items.max_temp_c) su un
// file SQLite vero: i dati già sul telefono restano, i limiti sono NULL. Dati sintetici.
import 'dart:io';

import 'package:dressit/storage/local_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'local_database_migration_test.dart' show createV1, schemaOf, withoutV12Columns;

void main() {
  late Directory dir;
  late String path;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('migrazione8_');
    path = p.join(dir.path, 'dressit.db');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> item(String id) => {
        'id': id,
        'image_path': '$id.jpg',
        'name': 'Giacca di prova',
        'category': 'outerwear',
        'subcategory': 'giacca',
        'colors': '["nero"]',
        'pattern': '',
        'material': '',
        'seasons': '[]',
        'formality': 'casual',
        'warmth': 3,
        'tags': '[]',
        'description': '',
        'created_at': '2026-11-09T10:00:00Z',
        'updated_at': '2026-11-09T10:00:00Z',
        'dominant_color': null,
      };

  /// Un file della versione 7 com'è sui telefoni: lo schema 1 più le colonne di items delle versioni 4, 5 e 6
  /// (stesso testo SQL del codice), senza le due colonne nuove.
  Future<void> writeV7File() async {
    final db = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: createV1));
    await db.execute("ALTER TABLE items ADD COLUMN status TEXT NOT NULL DEFAULT 'disponibile' "
        "CHECK (status IN ('disponibile','lavanderia','prestato','archiviato'))");
    await db.execute('ALTER TABLE items ADD COLUMN price_cents INTEGER '
        'CHECK (price_cents IS NULL OR (price_cents BETWEEN 0 AND 100000000))');
    await db.execute("ALTER TABLE items ADD COLUMN currency TEXT NOT NULL DEFAULT 'EUR' "
        'CHECK (length(currency) = 3 AND currency = upper(currency))');
    await db.execute('ALTER TABLE items ADD COLUMN purchased_on TEXT '
        "CHECK (purchased_on IS NULL OR purchased_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]')");
    await db.execute('ALTER TABLE items ADD COLUMN stylist_paused INTEGER NOT NULL DEFAULT 0 '
        'CHECK (stylist_paused IN (0,1))');
    await db.insert('items', {...item('capo-7'), 'status': 'lavanderia', 'price_cents': 5990});
    await db.insert('wear_history', {'item_id': 'capo-7', 'worn_on': '2026-12-08'});
    await db.execute('PRAGMA user_version = 7');
    await db.close();
  }

  test('un file della versione 7 arriva alla 8: dati uguali e limiti NULL', () async {
    await writeV7File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await before.rawQuery('PRAGMA user_version')), 7);
    final rawItems = await before.query('items');
    final rawHistory = await before.query('wear_history');
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(withoutV12Columns(await db.query('items')), [
      for (final row in rawItems) {...row, 'min_temp_c': null, 'max_temp_c': null},
    ]);
    expect(await db.query('wear_history'), rawHistory);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 13);
  });

  test('i vincoli dei limiti: tra -30 e 45 oppure NULL', () async {
    await writeV7File();
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    Future<int> update(Map<String, Object?> values) => db.update('items', values);
    await expectLater(update({'min_temp_c': -31}), throwsA(isA<DatabaseException>()));
    await expectLater(update({'max_temp_c': 46}), throwsA(isA<DatabaseException>()));
    await update({'min_temp_c': -30, 'max_temp_c': 45});
    final row = (await db.query('items')).single;
    expect([row['min_temp_c'], row['max_temp_c']], [-30, 45]);
    await update({'min_temp_c': null, 'max_temp_c': null});
    final cleared = (await db.query('items')).single;
    expect([cleared['min_temp_c'], cleared['max_temp_c']], [null, null]);
  });

  test('il passo non fallisce se le colonne ci sono già e ne tiene i valori', () async {
    final seed = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final first = await seed.instance;
    await first.insert('items', {...item('capo-8'), 'min_temp_c': 8, 'max_temp_c': 16});
    await first.execute('PRAGMA user_version = 7');
    await seed.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    final row = (await db.query('items')).single;
    expect([row['min_temp_c'], row['max_temp_c']], [8, 16]);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 13);
  });

  test('un\'installazione nuova ha lo stesso schema di un file 7 aggiornato', () async {
    await writeV7File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedItems =
        (await schemaOf(await upgraded.instance)).firstWhere((s) => s.startsWith('table|items|'));

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshItems = (await schemaOf(await fresh.instance)).firstWhere((s) => s.startsWith('table|items|'));

    expect(freshItems, upgradedItems);
    expect(freshItems, contains('min_temp_c INTEGER'));
    expect(freshItems, contains('max_temp_c INTEGER'));
  });
}
