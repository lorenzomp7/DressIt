// Migrazione alla versione 13 (tabelle capsules, capsule_items, trips, trip_packed) su un file SQLite vero:
// i dati già sul telefono restano, le quattro tabelle nuove sono vuote. Dati sintetici.
import 'dart:io';

import 'package:dressit/storage/local_database.dart';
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
    dir = Directory.systemTemp.createTempSync('migrazione13_');
    path = p.join(dir.path, 'dressit.db');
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

  const newTables = ['capsules', 'capsule_items', 'trips', 'trip_packed'];

  /// Un file della versione 12 com'è sui telefoni: capi, look, piani e lista dei desideri, senza le tabelle nuove.
  Future<void> writeV12File() async {
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('items', item('capo-12'));
    await db.insert('wear_history', {'item_id': 'capo-12', 'worn_on': '2026-12-08'});
    await db.insert('looks', {
      'id': 'l1',
      'title': 'Look di prova',
      'source': 'manuale',
      'favourite': 0,
      'created_at': '2026-12-10T09:00:00Z',
      'updated_at': '2026-12-10T09:00:00Z',
    });
    await db.insert('look_items', {'look_id': 'l1', 'position': 0, 'item_id': 'capo-12', 'item_name': 'Maglione di prova'});
    await db.insert('look_plans', {
      'planned_on': '2026-12-14',
      'look_id': 'l1',
      'confirmed_at': null,
      'created_at': '2026-12-10T09:00:00Z',
      'updated_at': '2026-12-10T09:00:00Z',
    });
    await db.insert('wishlist', {
      'category': 'shoes',
      'times_suggested': 2,
      'first_suggested_on': '2026-12-01',
      'last_suggested_on': '2026-12-12',
    });
    await db.insert('settings', {'key': 'stylist.sensitivity', 'value': '2'});
    await first.close();
    final raw = await databaseFactoryFfi.openDatabase(path);
    for (final table in ['trip_packed', 'trips', 'capsule_items', 'capsules']) {
      await raw.execute('DROP TABLE $table');
    }
    await raw.execute('PRAGMA user_version = 12');
    await raw.close();
  }

  Future<Map<String, Object?>> snapshot(Database db) async => {
        for (final table in ['items', 'wear_history', 'looks', 'look_items', 'look_plans', 'wishlist', 'settings'])
          table: await db.query(table),
      };

  test('un file della versione 12 arriva alla 13: dati uguali e quattro tabelle vuote', () async {
    await writeV12File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await before.rawQuery('PRAGMA user_version')), 12);
    final expected = await snapshot(before);
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(await snapshot(db), expected);
    for (final table in newTables) {
      expect(await db.query(table), isEmpty, reason: table);
    }
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 13);
  });

  test('una seconda apertura non cambia niente e non perde le righe nuove', () async {
    await writeV12File();
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('capsules', {
      'id': 'c1',
      'name': 'Ufficio',
      'starts_on': '2026-12-01',
      'ends_on': '2026-12-31',
      'created_at': '2026-12-12T09:00:00Z',
      'updated_at': '2026-12-12T09:00:00Z',
    });
    await db.insert('capsule_items', {'capsule_id': 'c1', 'item_id': 'capo-12'});
    final schema = await schemaOf(db);
    await first.close();

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    final again = await second.instance;
    expect(await schemaOf(again), schema);
    expect((await again.query('capsules')).single['name'], 'Ufficio');
    expect((await again.query('capsule_items')).length, 1);
    expect((await again.query('items')).length, 1);
    expect(Sqflite.firstIntValue(await again.rawQuery('PRAGMA user_version')), 13);
  });

  test('un\'installazione nuova ha lo stesso schema delle tabelle nuove di un file 12 aggiornato', () async {
    await writeV12File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshSchema = await schemaOf(await fresh.instance);

    bool mine(String s) => newTables.any(s.contains) || s.contains('capsule_items_item_idx');
    expect(freshSchema.where(mine), isNotEmpty);
    expect(freshSchema.where(mine), upgradedSchema.where(mine));
  });

  test('i vincoli: nome da 1 a 40 caratteri, date valide e in ordine, capi che esistono, viaggio da 1 a 14 giorni',
      () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    await db.insert('items', item('a'));
    Map<String, Object?> capsule(String id, {Object? name = 'Mare', Object? from, Object? to}) => {
          'id': id,
          'name': name,
          'starts_on': from,
          'ends_on': to,
          'created_at': '2026-12-12T09:00:00Z',
          'updated_at': '2026-12-12T09:00:00Z',
        };
    await expectLater(db.insert('capsules', capsule('c0', name: '')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('capsules', capsule('c0', name: 'x' * 41)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('capsules', capsule('c0', from: '1/12/2026')), throwsA(isA<DatabaseException>()));
    await expectLater(
        db.insert('capsules', capsule('c0', from: '2026-12-10', to: '2026-12-01')), throwsA(isA<DatabaseException>()));
    await db.insert('capsules', capsule('c1', name: 'x' * 40, from: '2026-12-01', to: '2026-12-01'));
    await db.insert('capsules', capsule('c2', from: '2026-12-01'));
    await expectLater(
        db.insert('capsule_items', {'capsule_id': 'c1', 'item_id': 'non-esiste'}), throwsA(isA<DatabaseException>()));
    await db.insert('capsule_items', {'capsule_id': 'c1', 'item_id': 'a'});
    await expectLater(
        db.insert('capsule_items', {'capsule_id': 'c1', 'item_id': 'a'}), throwsA(isA<DatabaseException>()));

    Map<String, Object?> trip(String id, {Object? days = 3, Object? lat = 43.77, Object? capsuleId}) => {
          'id': id,
          'city_name': 'Firenze',
          'lat': lat,
          'lon': 11.26,
          'starts_on': '2026-12-14',
          'days': days,
          'capsule_id': capsuleId,
          'created_at': '2026-12-12T09:00:00Z',
        };
    await expectLater(db.insert('trips', trip('t0', days: 0)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('trips', trip('t0', days: 15)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('trips', trip('t0', lat: 91)), throwsA(isA<DatabaseException>()));
    await db.insert('trips', trip('t1', days: 14, capsuleId: 'c1'));
    await db.insert('trip_packed', {'trip_id': 't1', 'item_id': 'a'});

    // Togliendo la capsula il viaggio resta; togliendo il capo spariscono capsula e spunta.
    await db.delete('capsules', where: 'id = ?', whereArgs: ['c1']);
    expect((await db.query('trips')).single['capsule_id'], isNull);
    expect(await db.query('capsule_items'), isEmpty);
    await db.delete('items', where: 'id = ?', whereArgs: ['a']);
    expect(await db.query('trip_packed'), isEmpty);
  });
}
