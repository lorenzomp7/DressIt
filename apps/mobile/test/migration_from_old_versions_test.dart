// Prova indipendente (QA): un file di una versione vecchia dello schema, costruito con le migrazioni vere
// fino alla versione di partenza e riempito di dati sintetici, arriva alla 15 senza perdere nessuna riga
// né colonna; la copia di sicurezza esiste, è una sola e contiene i dati vecchi.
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
    dir = Directory.systemTemp.createTempSync('qa_vecchie_');
    path = p.join(dir.path, 'dressit.db');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String copyPath() => p.join(dir.path, preMigrationCopyName);

  Future<bool> hasTable(Database db, String t) async =>
      (await db.rawQuery("SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?", [t])).isNotEmpty;

  /// Un file alla versione [v] come l'avrebbe lasciato l'app di allora, con dati sintetici in ogni tabella che esiste.
  Future<void> writeVersion(int v, {List<String> extraSql = const []}) async {
    final db = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 1, onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'), onCreate: createV1));
    await applyMigrations(db, from: 1, to: v);
    for (var i = 1; i <= 3; i++) {
      await db.insert('items', {
        'id': 'capo-$i',
        'image_path': 'capo-$i.jpg',
        'name': 'Capo sintetico $i',
        'category': i == 2 ? 'bottom' : 'top',
        'subcategory': 'prova',
        'colors': '["blu"]',
        'pattern': '',
        'material': '',
        'seasons': '[]',
        'formality': 'casual',
        'warmth': 3,
        'tags': '[]',
        'description': '',
        'created_at': '2026-11-0${i}T10:00:00Z',
        'updated_at': '2026-11-0${i}T10:00:00Z',
        'dominant_color': null,
      });
    }
    await db.insert('wear_history', {'item_id': 'capo-1', 'worn_on': '2026-12-01'});
    await db.insert('wear_history', {'item_id': 'capo-1', 'worn_on': '2026-12-02'});
    await db.insert('wear_history', {'item_id': 'capo-2', 'worn_on': '2026-12-02'});
    if (v >= 2) await db.insert('settings', {'key': 'weather.source', 'value': 'citta'});
    if (v >= 3) {
      await db.insert('looks', {
        'id': 'look-1',
        'title': 'Look sintetico',
        'source': 'manuale',
        'favourite': 1,
        'created_at': '2026-12-01T09:00:00Z',
        'updated_at': '2026-12-01T09:00:00Z',
      });
      await db.insert('look_items', {'look_id': 'look-1', 'position': 0, 'item_id': 'capo-1', 'item_name': 'Capo sintetico 1'});
      await db.insert('look_items', {'look_id': 'look-1', 'position': 1, 'item_id': 'capo-2', 'item_name': 'Capo sintetico 2'});
    }
    if (v >= 6) {
      await db.insert('style_votes', {
        'id': 'voto-1',
        'look_id': 'look-1',
        'item_ids': '["capo-1","capo-2"]',
        'liked': 1,
        'voted_on': '2026-12-03',
        'created_at': '2026-12-03T09:00:00Z',
      });
    }
    if (v >= 7) {
      await db.insert('look_plans', {
        'planned_on': '2026-12-20',
        'look_id': 'look-1',
        'confirmed_at': null,
        'created_at': '2026-12-04T09:00:00Z',
        'updated_at': '2026-12-04T09:00:00Z',
      });
    }
    if (v >= 9) {
      await db.insert('wear_weather', {'worn_on': '2026-12-02', 'feels_like_c': 7, 'min_c': 4, 'max_c': 10, 'rain': 1});
    }
    if (v >= 10) {
      await db.insert('stylist_proposals',
          {'id': 'prop-1', 'proposed_on': '2026-12-05', 'created_at': '2026-12-05T09:00:00Z', 'weather_kind': 'nessuno'});
      await db.insert('stylist_proposal_items',
          {'proposal_id': 'prop-1', 'position': 0, 'item_id': 'capo-3', 'item_name': 'Capo sintetico 3'});
    }
    if (v >= 11) {
      await db.insert('wishlist', {
        'category': 'shoes',
        'times_suggested': 3,
        'first_suggested_on': '2026-12-01',
        'last_suggested_on': '2026-12-09',
      });
    }
    if (v >= 13) {
      await db.insert('capsules', {
        'id': 'cap-1',
        'name': 'Ufficio',
        'starts_on': null,
        'ends_on': null,
        'created_at': '2026-12-06T09:00:00Z',
        'updated_at': '2026-12-06T09:00:00Z',
      });
      await db.insert('capsule_items', {'capsule_id': 'cap-1', 'item_id': 'capo-1'});
      await db.insert('trips', {
        'id': 'viaggio-1',
        'city_name': 'Milano',
        'lat': 45.46,
        'lon': 9.19,
        'starts_on': '2026-12-22',
        'days': 3,
        'capsule_id': 'cap-1',
        'created_at': '2026-12-06T09:00:00Z',
      });
      await db.insert('trip_packed', {'trip_id': 'viaggio-1', 'item_id': 'capo-1'});
    }
    for (final sql in extraSql) {
      await db.execute(sql);
    }
    await db.execute('PRAGMA user_version = $v');
    await db.close();
  }

  Future<Map<String, List<Map<String, Object?>>>> snapshot(Database db) async {
    final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'");
    return {
      for (final t in tables) '${t['name']}': await db.query('${t['name']}'),
    };
  }

  Future<Database> readOnly(String file) =>
      databaseFactoryFfi.openDatabase(file, options: OpenDatabaseOptions(readOnly: true));

  for (final from in [1, 2, 5, 9, 11, 12, 13, 14]) {
    test('dalla versione $from alla ${LocalDatabase.version}: nessuna riga né colonna persa, copia sola e vecchia', () async {
      await writeVersion(from);
      final old = await readOnly(path);
      final before = await snapshot(old);
      expect(Sqflite.firstIntValue(await old.rawQuery('PRAGMA user_version')), from);
      await old.close();
      expect(before['items'], hasLength(3));

      final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
      addTearDown(database.close);
      final db = await database.instance;
      expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), LocalDatabase.version);
      for (final entry in before.entries) {
        final columns = entry.value.isEmpty ? null : entry.value.first.keys.toList();
        final after = await db.query(entry.key, columns: columns, orderBy: entry.key == 'settings' ? 'key' : null);
        expect(after, entry.value, reason: 'tabella ${entry.key} dalla versione $from');
      }
      expect(await hasTable(db, 'mismatch_rules'), isTrue);
      expect(await db.query('mismatch_rules'), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.rawQuery('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'}
      ]);

      // La copia c'è, è una sola, ed è il file com'era (versione e dati vecchi, niente tabella 14 né colonne 15).
      final files = dir.listSync().map((e) => p.basename(e.path)).toSet();
      expect(files, {'dressit.db', preMigrationCopyName});
      final copy = await readOnly(copyPath());
      addTearDown(copy.close);
      expect(Sqflite.firstIntValue(await copy.rawQuery('PRAGMA user_version')), from);
      expect(await snapshot(copy), before);
      if (from < 14) expect(await hasTable(copy, 'mismatch_rules'), isFalse);
      final copyColumns = [for (final c in await copy.rawQuery('PRAGMA table_info(items)')) c['name']];
      expect(copyColumns, isNot(contains('ai_attributes')));
      final newColumns = [for (final c in await db.rawQuery('PRAGMA table_info(items)')) c['name']];
      expect(newColumns, containsAll(['brand', 'size', 'notes', 'care', 'ai_attributes', 'edited_fields']));
      expect(await db.rawQuery("SELECT id FROM items WHERE edited_fields != '[]' OR ai_attributes IS NOT NULL OR brand IS NOT NULL"), isEmpty);
    });
  }

  test('una nuova migrazione sostituisce la copia: dopo 12→15 e poi 13→15 resta solo quella più recente', () async {
    await writeVersion(12);
    var database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    await (await database.instance).insert('settings', {'key': 'dopo', 'value': 'si'});
    await database.close();
    // Riporto il file a 13 a mano: ora la copia deve diventare «quella a 13 con la riga nuova».
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('DROP TABLE mismatch_rules');
    await raw.execute('PRAGMA user_version = 13');
    await raw.close();
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    await database.instance;
    final copy = await readOnly(copyPath());
    addTearDown(copy.close);
    expect(Sqflite.firstIntValue(await copy.rawQuery('PRAGMA user_version')), 13);
    expect((await copy.query('settings', where: "key = 'dopo'")), hasLength(1));
    expect(dir.listSync().map((e) => p.basename(e.path)).toSet(), {'dressit.db', preMigrationCopyName});
  });

  test('migrazione che fallisce al passo 14 dopo i passi 12 e 13: niente stato parziale, copia presente, dati intatti', () async {
    // Una tabella con il nome di un indice della 14 fa fallire l'ultimo passo, dopo che 12 e 13 sono già girati.
    await writeVersion(11, extraSql: ['CREATE TABLE mismatch_rules_capo_idx (x INTEGER)']);
    final old = await readOnly(path);
    final before = await snapshot(old);
    await old.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    await expectLater(database.instance, throwsA(anything));

    final after = await readOnly(path);
    addTearDown(after.close);
    expect(Sqflite.firstIntValue(await after.rawQuery('PRAGMA user_version')), 11);
    expect(await snapshot(after), before);
    final cols = await after.rawQuery('PRAGMA table_info(items)');
    expect(cols.map((c) => c['name']), isNot(contains('love')));
    expect(await hasTable(after, 'capsules'), isFalse);
    expect(await hasTable(after, 'mismatch_rules'), isFalse);
    // La copia è stata fatta prima e contiene gli stessi dati vecchi.
    final copy = await readOnly(copyPath());
    addTearDown(copy.close);
    expect(await snapshot(copy), before);
  });

  test('copia impossibile (cartella al posto del .tmp) e migrazione che fallisce: i dati restano e niente copia nuova', () async {
    await writeVersion(11, extraSql: ['CREATE TABLE mismatch_rules_capo_idx (x INTEGER)']);
    Directory('${copyPath()}.tmp').createSync();
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    await expectLater(database.instance, throwsA(anything));
    final after = await readOnly(path);
    addTearDown(after.close);
    expect(Sqflite.firstIntValue(await after.rawQuery('PRAGMA user_version')), 11);
    expect(File(copyPath()).existsSync(), isFalse);
  });

  test('database nuovo di una versione: rifiutato, file identico byte per byte, nessuna copia, nuova apertura rifiuta ancora', () async {
    await writeVersion(13);
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('PRAGMA user_version = 16');
    await raw.close();
    final bytes = File(path).readAsBytesSync();
    for (var i = 0; i < 2; i++) {
      final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
      await expectLater(
          database.instance, throwsA(isA<DatabaseTooNewException>().having((e) => e.found, 'found', 16)));
      await database.close();
    }
    expect(File(path).readAsBytesSync(), bytes);
    expect(File(copyPath()).existsSync(), isFalse);
    expect(dir.listSync().map((e) => p.basename(e.path)).toSet(), {'dressit.db'});
  });
}
