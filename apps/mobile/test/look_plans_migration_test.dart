// Migrazione alla versione 7 (tabella look_plans) su un file SQLite vero: i dati già sul telefono restano
// e i vincoli dei piani valgono. Dati sintetici.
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
    dir = Directory.systemTemp.createTempSync('migrazione7_');
    path = p.join(dir.path, 'dressit.db');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  /// Un file della versione 6: lo schema attuale senza `look_plans`, con un capo, lo storico e un look.
  /// (La v7 aggiunge solo quella tabella e il suo indice: togliendoli si ottiene la v6 com'è sui telefoni.)
  Future<void> writeV6File() async {
    final seed = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await seed.instance;
    await db.insert('items', {
      'id': 'capo-6',
      'image_path': 'capo-6.jpg',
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
    });
    await db.insert('wear_history', {'item_id': 'capo-6', 'worn_on': '2026-12-07'});
    await db.insert('looks', {'id': 'l6', 'title': 'Look di prova', 'created_at': 'x', 'updated_at': 'x'});
    await db.insert('look_items', {'look_id': 'l6', 'position': 0, 'item_id': 'capo-6', 'item_name': 'Giacca di prova'});
    await db.execute('DROP INDEX look_plans_look_idx');
    await db.execute('DROP TABLE look_plans');
    await db.execute('PRAGMA user_version = 6');
    await seed.close();
  }

  test('un file della versione 6 arriva alla 7: dati uguali e look_plans vuota', () async {
    await writeV6File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await before.rawQuery('PRAGMA user_version')), 6);
    final raw = {
      for (final table in ['items', 'wear_history', 'looks', 'look_items']) table: await before.query(table),
    };
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    for (final table in raw.keys) {
      expect(await db.query(table), raw[table], reason: table);
    }
    expect(await db.query('look_plans'), isEmpty);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 10);
  });

  test('un\'installazione nuova ha lo stesso schema di un file 6 aggiornato', () async {
    await writeV6File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshSchema = await schemaOf(await fresh.instance);

    expect(freshSchema, upgradedSchema);
    expect(freshSchema, contains(startsWith('table|look_plans|look_plans|')));
    expect(freshSchema, contains(startsWith('index|look_plans_look_idx|look_plans|')));
  });

  test('una seconda riapertura non tocca i piani già salvati', () async {
    await writeV6File();
    var database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    var db = await database.instance;
    await db.insert('look_plans', {
      'planned_on': '2026-12-12',
      'look_id': 'l6',
      'created_at': 'x',
      'updated_at': 'x',
    });
    await database.close();

    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    db = await database.instance;
    expect((await db.query('look_plans')).single['planned_on'], '2026-12-12');
  });

  test('vincoli: formato del giorno, un piano per giorno, look esistente, cascade con il look', () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    await db.insert('looks', {'id': 'l1', 'title': 'Look', 'created_at': 'x', 'updated_at': 'x'});
    Map<String, Object?> plan(String day, String lookId) =>
        {'planned_on': day, 'look_id': lookId, 'created_at': 'x', 'updated_at': 'x'};

    await expectLater(db.insert('look_plans', plan('11/12/2026', 'l1')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('look_plans', plan('2026-12-1', 'l1')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('look_plans', plan('2026-12-12', 'non-esiste')), throwsA(isA<DatabaseException>()));
    await db.insert('look_plans', plan('2026-12-12', 'l1'));
    await expectLater(db.insert('look_plans', plan('2026-12-12', 'l1')), throwsA(isA<DatabaseException>()));

    await db.delete('looks', where: 'id = ?', whereArgs: ['l1']);
    expect(await db.query('look_plans'), isEmpty);
  });
}
