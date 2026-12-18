// Migrazione alla versione 12 (colonne items.love e items.stored_until) su un file SQLite vero: i capi e lo
// storico già sul telefono restano uguali, le colonne nuove sono NULL, ripetere il passo non fa danni.
// Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'local_database_migration_test.dart' show schemaOf;

void main() {
  late Directory dir;
  late String path;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('migrazione12_');
    path = p.join(dir.path, 'dressit.db');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  /// Un file della versione 11 scritto a mano: la tabella `items` com'era (senza `love` e `stored_until`),
  /// lo storico e le impostazioni.
  Future<void> writeV11File() async {
    final db = await databaseFactoryFfi.openDatabase(path);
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
        dominant_color INTEGER,
        status TEXT NOT NULL DEFAULT 'disponibile'
          CHECK (status IN ('disponibile','lavanderia','prestato','archiviato')),
        price_cents INTEGER CHECK (price_cents IS NULL OR (price_cents BETWEEN 0 AND 100000000)),
        currency TEXT NOT NULL DEFAULT 'EUR' CHECK (length(currency) = 3 AND currency = upper(currency)),
        purchased_on TEXT CHECK (purchased_on IS NULL OR purchased_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
        stylist_paused INTEGER NOT NULL DEFAULT 0 CHECK (stylist_paused IN (0,1)),
        min_temp_c INTEGER CHECK (min_temp_c IS NULL OR min_temp_c BETWEEN -30 AND 45),
        max_temp_c INTEGER CHECK (max_temp_c IS NULL OR max_temp_c BETWEEN -30 AND 45)
      )
    ''');
    await db.execute('''
      CREATE TABLE wear_history (
        item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
        worn_on TEXT NOT NULL,
        PRIMARY KEY (item_id, worn_on)
      )
    ''');
    await db.insert('items', {
      'id': 'capo-11',
      'image_path': 'capo-11.jpg',
      'name': 'Maglione di prova',
      'category': 'top',
      'subcategory': 'maglione',
      'colors': '["blu"]',
      'pattern': '',
      'material': 'lana',
      'seasons': '["winter"]',
      'formality': 'casual',
      'warmth': 4,
      'tags': '[]',
      'description': '',
      'created_at': '2026-11-09T10:00:00Z',
      'updated_at': '2026-11-09T10:00:00Z',
      'dominant_color': 42,
      'status': 'lavanderia',
      'price_cents': 5990,
      'currency': 'EUR',
      'purchased_on': '2026-10-01',
      'stylist_paused': 1,
      'min_temp_c': 2,
      'max_temp_c': 12,
    });
    await db.insert('wear_history', {'item_id': 'capo-11', 'worn_on': '2026-12-08'});
    await db.execute('PRAGMA user_version = 11');
    await db.close();
  }

  test('un file della versione 11 arriva alla 12: dati uguali, colonne nuove NULL', () async {
    await writeV11File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await before.rawQuery('PRAGMA user_version')), 11);
    final expectedItems = await before.query('items');
    final expectedWear = await before.query('wear_history');
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 15);
    expect(await db.query('wear_history'), expectedWear);

    final rows = await db.query('items');
    expect(rows.length, 1);
    final row = Map<String, Object?>.of(rows.single);
    expect(row.remove('love'), isNull);
    expect(row.remove('stored_until'), isNull);
    // Le colonne della 15 (ai_fields_migration_test.dart) partono vuote.
    for (final c in ['brand', 'size', 'notes', 'care', 'ai_attributes']) {
      expect(row.remove(c), isNull, reason: c);
    }
    expect(row.remove('edited_fields'), '[]');
    expect(row, expectedItems.single);

    // L'app legge il capo come prima, senza valori nuovi.
    final repository = LocalWardrobeRepository(database, photosDirectory: () async => dir.path);
    final item = (await repository.getItem('capo-11'))!;
    expect(item.love, isNull);
    expect(item.storedUntil, isNull);
    expect(item.status, 'lavanderia');
    expect(item.priceCents, 5990);
    expect(item.minTempC, 2);
    expect(item.wearCount, 1);
  });

  test('una seconda apertura non cambia niente e i valori nuovi restano', () async {
    await writeV11File();
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.update('items', {'love': 3, 'stored_until': '2027-01-13'});
    final schema = await schemaOf(db);
    await first.close();

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    final again = await second.instance;
    expect(await schemaOf(again), schema);
    final row = (await again.query('items')).single;
    expect(row['love'], 3);
    expect(row['stored_until'], '2027-01-13');
  });

  test('il passo è ripetibile: con le colonne già presenti e user_version ancora 11 non fallisce', () async {
    await writeV11File();
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('ALTER TABLE items ADD COLUMN love INTEGER CHECK (love IS NULL OR love BETWEEN 1 AND 3)');
    await raw.execute('ALTER TABLE items ADD COLUMN stored_until TEXT');
    await raw.update('items', {'love': 2});
    await raw.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 15);
    expect((await db.query('items')).single['love'], 2);
  });

  test('un\'installazione nuova ha lo stesso schema di items di un file 11 aggiornato', () async {
    await writeV11File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedDb = await upgraded.instance;
    final columns = {
      for (final c in await upgradedDb.rawQuery('PRAGMA table_info(items)')) c['name']: c['type'],
    };

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshColumns = {
      for (final c in await (await fresh.instance).rawQuery('PRAGMA table_info(items)')) c['name']: c['type'],
    };
    expect(freshColumns, columns);
    expect(freshColumns['love'], 'INTEGER');
    expect(freshColumns['stored_until'], 'TEXT');
  });

  test('i vincoli: «Quanto lo ami» da 1 a 3 e il magazzino solo con un giorno YYYY-MM-DD', () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final repository = LocalWardrobeRepository(database, photosDirectory: () async => dir.path);
    await repository.saveItem(Item.fromJson({'id': 'x', 'name': 'X', 'createdAt': '2026-12-01T10:00:00Z'}));
    final db = await database.instance;
    for (final bad in [0, 4, -1]) {
      await expectLater(db.update('items', {'love': bad}), throwsA(isA<DatabaseException>()));
    }
    for (final bad in ['13/01/2027', 'domani', '2027-1-3']) {
      await expectLater(db.update('items', {'stored_until': bad}), throwsA(isA<DatabaseException>()));
    }
    await db.update('items', {'love': 1, 'stored_until': '2027-01-13'});
    await db.update('items', {'love': null, 'stored_until': null});
  });
}
