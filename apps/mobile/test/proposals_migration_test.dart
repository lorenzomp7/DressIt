// Migrazione che arriva alla versione attuale (la 10 aggiunge stylist_proposals e stylist_proposal_items: le ultime
// proposte dello stylist; le successive non le toccano) su un file SQLite vero: i dati già sul telefono restano, le tabelle nuove sono vuote. Dati sintetici.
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
    dir = Directory.systemTemp.createTempSync('migrazione10_');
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

  /// Un file della versione 9 com'è sui telefoni: schema 1, le colonne di items delle versioni 4, 5, 6 e 8 e
  /// `wear_weather` (stesso testo SQL del codice), senza le tabelle delle proposte.
  Future<void> writeV9File() async {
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
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wear_weather (
        worn_on TEXT PRIMARY KEY CHECK (worn_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
        feels_like_c INTEGER NOT NULL CHECK (feels_like_c BETWEEN -60 AND 60),
        min_c INTEGER NOT NULL CHECK (min_c BETWEEN -60 AND 60),
        max_c INTEGER NOT NULL CHECK (max_c BETWEEN -60 AND 60),
        rain INTEGER NOT NULL CHECK (rain IN (0,1))
      )
    ''');
    await db.insert('items', {...item('capo-9'), 'min_temp_c': 5, 'max_temp_c': 15});
    await db.insert('wear_history', {'item_id': 'capo-9', 'worn_on': '2026-12-08'});
    await db.insert('wear_weather', {'worn_on': '2026-12-08', 'feels_like_c': 8, 'min_c': 5, 'max_c': 11, 'rain': 0});
    await db.execute('PRAGMA user_version = 9');
    await db.close();
  }

  test('un file della versione 9 arriva alla 11: dati uguali e tabelle delle proposte vuote', () async {
    await writeV9File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await before.rawQuery('PRAGMA user_version')), 9);
    final rawItems = await before.query('items');
    final rawHistory = await before.query('wear_history');
    final rawWeather = await before.query('wear_weather');
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(withoutV12Columns(await db.query('items')), rawItems);
    expect(await db.query('wear_history'), rawHistory);
    expect(await db.query('wear_weather'), rawWeather);
    expect(await db.query('stylist_proposals'), isEmpty);
    expect(await db.query('stylist_proposal_items'), isEmpty);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 13);
  });

  test('una seconda apertura non cambia niente', () async {
    await writeV9File();
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('stylist_proposals', {
      'id': 'p1',
      'proposed_on': '2026-12-12',
      'created_at': '2026-12-12T09:00:00Z',
      'weather_kind': 'reale',
      'feels_like_c': 8,
      'min_c': 5,
      'max_c': 11,
      'rain': 1,
    });
    await db.insert('stylist_proposal_items', {'proposal_id': 'p1', 'position': 0, 'item_id': 'capo-9', 'item_name': 'Maglione'});
    final schema = await schemaOf(db);
    await first.close();

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    final again = await second.instance;
    expect(await schemaOf(again), schema);
    expect((await again.query('stylist_proposals')).length, 1);
    expect((await again.query('stylist_proposal_items')).length, 1);
    expect((await again.query('items')).length, 1);
    expect(Sqflite.firstIntValue(await again.rawQuery('PRAGMA user_version')), 13);
  });

  test('un\'installazione nuova ha lo stesso schema delle proposte di un file 9 aggiornato', () async {
    await writeV9File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshSchema = await schemaOf(await fresh.instance);

    final freshProposals = freshSchema.where((s) => s.contains('stylist_proposal'));
    expect(freshProposals, isNotEmpty);
    expect(freshProposals, upgradedSchema.where((s) => s.contains('stylist_proposal')));
  });

  test('i vincoli: giorno valido, tipo di meteo noto, numeri tutti o nessuno, pioggia 0 o 1, capi in ordine', () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    var n = 0;
    Map<String, Object?> row({
      Object? day = '2026-12-12',
      Object? kind = 'reale',
      Object? feels = 8,
      Object? min = 5,
      Object? max = 11,
      Object? rain = 0,
    }) =>
        {
          'id': 'p${n++}',
          'proposed_on': day,
          'created_at': '2026-12-12T09:00:00Z',
          'weather_kind': kind,
          'feels_like_c': feels,
          'min_c': min,
          'max_c': max,
          'rain': rain,
        };
    await expectLater(db.insert('stylist_proposals', row(day: '12/12/2026')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('stylist_proposals', row(kind: 'satellite')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('stylist_proposals', row(feels: 61)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('stylist_proposals', row(min: -61)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('stylist_proposals', row(rain: 2)), throwsA(isA<DatabaseException>()));
    // I quattro numeri: tutti presenti o tutti assenti.
    await expectLater(db.insert('stylist_proposals', row(max: null)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('stylist_proposals', row(rain: null)), throwsA(isA<DatabaseException>()));
    await db.insert('stylist_proposals', row(feels: 60, min: -60));
    await db.insert('stylist_proposals', row(kind: 'nessuno', feels: null, min: null, max: null, rain: null));
    expect((await db.query('stylist_proposals')).length, 2);

    // I capi: la proposta deve esistere, la posizione non è negativa e non si ripete; l'id del capo non ha chiave esterna.
    await expectLater(
        db.insert('stylist_proposal_items', {'proposal_id': 'nessuna', 'position': 0, 'item_id': 'x', 'item_name': 'X'}),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        db.insert('stylist_proposal_items', {'proposal_id': 'p7', 'position': -1, 'item_id': 'x', 'item_name': 'X'}),
        throwsA(isA<DatabaseException>()));
    await db.insert('stylist_proposal_items', {'proposal_id': 'p7', 'position': 0, 'item_id': 'capo-che-non-c-e', 'item_name': 'X'});
    await expectLater(
        db.insert('stylist_proposal_items', {'proposal_id': 'p7', 'position': 0, 'item_id': 'y', 'item_name': 'Y'}),
        throwsA(isA<DatabaseException>()));

    // La cascata: cancellata la proposta spariscono i suoi capi.
    await db.delete('stylist_proposals', where: 'id = ?', whereArgs: ['p7']);
    expect(await db.query('stylist_proposal_items'), isEmpty);
  });
}
