// Migrazione alla versione 9 (tabella wear_weather: il meteo del giorno indossato) su un file SQLite vero:
// i dati già sul telefono restano, la tabella nuova è vuota. Dati sintetici.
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
    dir = Directory.systemTemp.createTempSync('migrazione9_');
    path = p.join(dir.path, 'dressit.db');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> item(String id) => {
        'id': id,
        'image_path': '$id.jpg',
        'name': 'Maglione di prova',
        'category': 'tops',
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

  /// Un file della versione 8 com'è sui telefoni: schema 1 più le colonne di items delle versioni 4, 5, 6 e 8
  /// (stesso testo SQL del codice), senza `wear_weather`.
  Future<void> writeV8File() async {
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
    await db.execute('ALTER TABLE items ADD COLUMN min_temp_c INTEGER '
        'CHECK (min_temp_c IS NULL OR min_temp_c BETWEEN -30 AND 45)');
    await db.execute('ALTER TABLE items ADD COLUMN max_temp_c INTEGER '
        'CHECK (max_temp_c IS NULL OR max_temp_c BETWEEN -30 AND 45)');
    await db.insert('items', {...item('capo-8'), 'min_temp_c': 5, 'max_temp_c': 15});
    await db.insert('wear_history', {'item_id': 'capo-8', 'worn_on': '2026-12-08'});
    await db.insert('wear_history', {'item_id': 'capo-8', 'worn_on': '2026-12-09'});
    await db.execute('PRAGMA user_version = 8');
    await db.close();
  }

  test('un file della versione 8 arriva alla 9: dati uguali e wear_weather vuota', () async {
    await writeV8File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await before.rawQuery('PRAGMA user_version')), 8);
    final rawItems = await before.query('items');
    final rawHistory = await before.query('wear_history', orderBy: 'worn_on');
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(withoutV12Columns(await db.query('items')), rawItems);
    expect(await db.query('wear_history', orderBy: 'worn_on'), rawHistory);
    expect(await db.query('wear_weather'), isEmpty);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 15);
  });

  test('una seconda apertura non cambia niente', () async {
    await writeV8File();
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('wear_weather', {'worn_on': '2026-12-09', 'feels_like_c': 8, 'min_c': 5, 'max_c': 11, 'rain': 1});
    final schema = await schemaOf(db);
    await first.close();

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    final again = await second.instance;
    expect(await schemaOf(again), schema);
    expect(await again.query('wear_weather'), [
      {'worn_on': '2026-12-09', 'feels_like_c': 8, 'min_c': 5, 'max_c': 11, 'rain': 1},
    ]);
    expect((await again.query('items')).length, 1);
    expect((await again.query('wear_history')).length, 2);
    expect(Sqflite.firstIntValue(await again.rawQuery('PRAGMA user_version')), 15);
  });

  test('un\'installazione nuova ha lo stesso schema di un file 8 aggiornato', () async {
    await writeV8File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshSchema = await schemaOf(await fresh.instance);

    expect(freshSchema.where((s) => s.contains('wear_weather')), upgradedSchema.where((s) => s.contains('wear_weather')));
    expect(freshSchema.where((s) => s.contains('wear_weather')), isNotEmpty);
    expect(freshSchema.firstWhere((s) => s.startsWith('table|items|')),
        upgradedSchema.firstWhere((s) => s.startsWith('table|items|')));
  });

  test('i vincoli: giorno valido, gradi tra -60 e 60, pioggia 0 o 1, un solo meteo per giorno', () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    Map<String, Object?> row({Object? day = '2026-12-10', Object? feels = 8, Object? rain = 0}) =>
        {'worn_on': day, 'feels_like_c': feels, 'min_c': 5, 'max_c': 11, 'rain': rain};
    await expectLater(db.insert('wear_weather', row(feels: 61)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('wear_weather', row(feels: -61)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('wear_weather', row(rain: 2)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('wear_weather', row(day: '10/12/2026')), throwsA(isA<DatabaseException>()));
    await db.insert('wear_weather', row(feels: 60));
    await db.insert('wear_weather', row(day: '2026-12-11', feels: -60, rain: 1));
    await expectLater(db.insert('wear_weather', row()), throwsA(isA<DatabaseException>()));
    expect((await db.query('wear_weather')).length, 2);
  });
}
