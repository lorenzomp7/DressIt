// Migrazione alla versione 15 (marca, taglia, note, cura, proposta dell'AI e campi corretti) su un file SQLite
// vero della versione 14, con dati sintetici: nessun dato si perde, le colonne nuove partono vuote.
import 'dart:io';

import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/migrations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'local_database_migration_test.dart' show createV1;

void main() {
  late Directory dir;
  late String path;

  setUpAll(sqfliteFfiInit);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('migrazione15_');
    path = p.join(dir.path, 'dressit.db');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> item(String id) => {
        'id': id,
        'image_path': '$id.jpg',
        'name': 'Capo $id',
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

  Future<void> writeV14() async {
    final db = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 1, onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'), onCreate: createV1));
    await applyMigrations(db, from: 1, to: 14);
    await db.insert('items', item('capo-a'));
    await db.insert('items', {...item('capo-b'), 'love': 3, 'price_cents': 4500, 'stylist_paused': 1});
    await db.insert('wear_history', {'item_id': 'capo-a', 'worn_on': '2026-12-08'});
    await db.insert('looks', {
      'id': 'l1',
      'title': 'Look di prova',
      'source': 'manuale',
      'favourite': 0,
      'created_at': '2026-12-01T09:00:00Z',
      'updated_at': '2026-12-01T09:00:00Z',
    });
    await db.insert('look_items', {'look_id': 'l1', 'position': 0, 'item_id': 'capo-a', 'item_name': 'Capo capo-a'});
    await db.insert('settings', {'key': 'weather.source', 'value': 'nessuna'});
    await db.execute('PRAGMA user_version = 14');
    await db.close();
  }

  test('un file 14 con dati arriva alla 15: righe uguali, colonne nuove NULL e \'[]\', copia con lo schema vecchio', () async {
    await writeV14();
    final raw = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    final before = {
      for (final t in ['items', 'wear_history', 'looks', 'look_items', 'settings']) t: await raw.query(t),
    };
    await raw.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 15);
    for (final e in before.entries) {
      final columns = e.value.first.keys.toList();
      expect(await db.query(e.key, columns: columns), e.value, reason: e.key);
    }
    final rows = await db.query('items', orderBy: 'id');
    for (final r in rows) {
      for (final c in ['brand', 'size', 'notes', 'care', 'ai_attributes']) {
        expect(r[c], isNull, reason: c);
      }
      expect(r['edited_fields'], '[]');
    }
    expect(await db.rawQuery('PRAGMA integrity_check'), [
      {'integrity_check': 'ok'}
    ]);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

    final copy = await databaseFactoryFfi.openDatabase(p.join(dir.path, preMigrationCopyName),
        options: OpenDatabaseOptions(readOnly: true));
    addTearDown(copy.close);
    expect(Sqflite.firstIntValue(await copy.rawQuery('PRAGMA user_version')), 14);
    expect([for (final c in await copy.rawQuery('PRAGMA table_info(items)')) c['name']], isNot(contains('brand')));
  });

  test('i vincoli delle colonne nuove e un secondo giro della migrazione che non cambia niente', () async {
    await writeV14();
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    await db.update('items', {'brand': 'Marca', 'size': 'M', 'notes': 'n', 'care': 'c', 'ai_attributes': '{"v":1}'},
        where: "id = 'capo-a'");
    for (final bad in [
      {'brand': 'a' * 61},
      {'size': 'a' * 21},
      {'notes': 'a' * 501},
      {'care': 'a' * 201},
      {'ai_attributes': 'a' * 4001},
    ]) {
      await expectLater(db.update('items', bad, where: "id = 'capo-a'"), throwsA(anything), reason: '$bad');
    }
    final before = await db.query('items', orderBy: 'id');
    await applyMigrations(db, from: 14, to: 15);
    expect(await db.query('items', orderBy: 'id'), before);
    await database.close();
    final again = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(again.close);
    expect(await (await again.instance).query('items', orderBy: 'id'), before);
  });

  test('un\'installazione nuova ha le stesse sei colonne', () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    addTearDown(database.close);
    final db = await database.instance;
    final names = [for (final c in await db.rawQuery('PRAGMA table_info(items)')) c['name']];
    expect(names, containsAll(['brand', 'size', 'notes', 'care', 'ai_attributes', 'edited_fields']));
  });
}
