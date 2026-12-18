// Migrazione alla versione 14 (tabella mismatch_rules: coppie di capi o di tipi di capo da non abbinare) su un
// file SQLite vero: i dati già sul telefono restano, la tabella nuova è vuota. Dati sintetici.
import 'dart:io';

import 'package:dressit/storage/local_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'local_database_migration_test.dart' show createV1, schemaOf;

void main() {
  late Directory dir;
  late String path;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('migrazione14_');
    path = p.join(dir.path, 'dressit.db');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> item(String id) => {
        'id': id,
        'image_path': '$id.jpg',
        'name': 'Maglione $id',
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

  const dataTables = [
    'items',
    'wear_history',
    'wear_weather',
    'looks',
    'look_items',
    'look_plans',
    'style_votes',
    'stylist_proposals',
    'stylist_proposal_items',
    'wishlist',
    'settings',
    'capsules',
    'capsule_items',
    'trips',
    'trip_packed',
  ];

  /// Tutte le righe delle tabelle dei dati, per confrontare un file prima e dopo l'aggiornamento.
  Future<Map<String, Object?>> snapshot(Database db) async => {
        for (final table in dataTables) table: await db.query(table, orderBy: table == 'settings' ? 'key' : null),
      };

  /// Un file della versione 13 com'è sui telefoni: dati in tutte le tabelle, senza `mismatch_rules`.
  Future<void> writeV13File({List<String> extraSql = const []}) async {
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('items', item('capo-a'));
    await db.insert('items', item('capo-b'));
    await db.insert('wear_history', {'item_id': 'capo-a', 'worn_on': '2026-12-08'});
    await db.insert('wear_weather', {'worn_on': '2026-12-08', 'feels_like_c': 8, 'min_c': 5, 'max_c': 11, 'rain': 0});
    await db.insert('looks', {
      'id': 'l1',
      'title': 'Look di prova',
      'source': 'manuale',
      'favourite': 0,
      'created_at': '2026-12-10T09:00:00Z',
      'updated_at': '2026-12-10T09:00:00Z',
    });
    await db.insert('look_items', {'look_id': 'l1', 'position': 0, 'item_id': 'capo-a', 'item_name': 'Maglione capo-a'});
    await db.insert('look_plans', {
      'planned_on': '2026-12-14',
      'look_id': 'l1',
      'confirmed_at': null,
      'created_at': '2026-12-10T09:00:00Z',
      'updated_at': '2026-12-10T09:00:00Z',
    });
    await db.insert('style_votes', {
      'id': 'v1',
      'look_id': 'l1',
      'item_ids': '["capo-a"]',
      'liked': 1,
      'voted_on': '2026-12-11',
      'created_at': '2026-12-11T09:00:00Z',
    });
    await db.insert('stylist_proposals', {
      'id': 'p1',
      'proposed_on': '2026-12-12',
      'created_at': '2026-12-12T09:00:00Z',
      'weather_kind': 'nessuno',
    });
    await db.insert('stylist_proposal_items', {
      'proposal_id': 'p1',
      'position': 0,
      'item_id': 'capo-a',
      'item_name': 'Maglione capo-a',
    });
    await db.insert('wishlist', {
      'category': 'shoes',
      'times_suggested': 2,
      'first_suggested_on': '2026-12-01',
      'last_suggested_on': '2026-12-12',
    });
    await db.insert('settings', {'key': 'stylist.sensitivity', 'value': '2'});
    await db.insert('capsules', {
      'id': 'c1',
      'name': 'Ufficio',
      'starts_on': '2026-12-01',
      'ends_on': '2026-12-31',
      'created_at': '2026-12-12T09:00:00Z',
      'updated_at': '2026-12-12T09:00:00Z',
    });
    await db.insert('capsule_items', {'capsule_id': 'c1', 'item_id': 'capo-a'});
    await db.insert('trips', {
      'id': 't1',
      'city_name': 'Milano',
      'lat': 45.46,
      'lon': 9.19,
      'starts_on': '2026-12-20',
      'days': 3,
      'capsule_id': 'c1',
      'created_at': '2026-12-12T09:00:00Z',
    });
    await db.insert('trip_packed', {'trip_id': 't1', 'item_id': 'capo-a'});
    await first.close();
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('DROP TABLE mismatch_rules');
    for (final sql in extraSql) {
      await raw.execute(sql);
    }
    await raw.execute('PRAGMA user_version = 13');
    await raw.close();
  }

  Future<Database> openReadOnly() => databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));

  Future<int?> userVersion(Database db) async => Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version'));

  Future<Set<String>> tableNames(Database db) async {
    final rows = await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'");
    return {for (final r in rows) '${r['name']}'};
  }

  test('un file 13 con dati arriva alla 14: tutto uguale e mismatch_rules vuota', () async {
    await writeV13File();
    final before = await openReadOnly();
    expect(await userVersion(before), 13);
    expect(await tableNames(before), isNot(contains('mismatch_rules')));
    final expected = await snapshot(before);
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(await snapshot(db), expected);
    expect(await db.query('mismatch_rules'), isEmpty);
    expect(await userVersion(db), 14);
  });

  test('un file 12 arriva alla 14 (13 e 14 in fila): dati uguali, capsule e regole vuote', () async {
    await writeV13File();
    final raw = await databaseFactoryFfi.openDatabase(path);
    for (final table in ['trip_packed', 'trips', 'capsule_items', 'capsules']) {
      await raw.execute('DROP TABLE $table');
    }
    await raw.execute('PRAGMA user_version = 12');
    await raw.close();
    final before = await openReadOnly();
    final expected = {
      for (final table in dataTables.where((t) => !['capsules', 'capsule_items', 'trips', 'trip_packed'].contains(t)))
        table: await before.query(table, orderBy: table == 'settings' ? 'key' : null),
    };
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    for (final entry in expected.entries) {
      expect(await db.query(entry.key, orderBy: entry.key == 'settings' ? 'key' : null), entry.value, reason: entry.key);
    }
    for (final table in ['capsules', 'capsule_items', 'trips', 'trip_packed', 'mismatch_rules']) {
      expect(await db.query(table), isEmpty, reason: table);
    }
    expect(await userVersion(db), 14);
  });

  test('un file 1 scritto a mano arriva alla 14: capi e storico uguali, tutte le tabelle nuove ci sono', () async {
    final v1 = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: createV1));
    await v1.insert('items', item('capo-1'));
    await v1.insert('wear_history', {'item_id': 'capo-1', 'worn_on': '2026-11-20'});
    await v1.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    final v1Columns = item('capo-1').keys.toList();
    expect(await db.query('items', columns: v1Columns), [item('capo-1')]);
    expect((await db.query('items')).single['status'], 'disponibile');
    expect(await db.query('wear_history'), [
      {'item_id': 'capo-1', 'worn_on': '2026-11-20'},
    ]);
    expect(await tableNames(db), containsAll(['settings', 'looks', 'look_plans', 'capsules', 'trips', 'mismatch_rules']));
    expect(await db.query('mismatch_rules'), isEmpty);
    expect(await userVersion(db), 14);
  });

  test('installazione nuova: stesso testo SQL di mismatch_rules e dei suoi indici di un file 13 aggiornato', () async {
    await writeV13File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshSchema = await schemaOf(await fresh.instance);
    expect(freshSchema, upgradedSchema);
    expect(freshSchema.where((s) => s.contains('mismatch_rules')), hasLength(greaterThanOrEqualTo(5)));
  });

  test('una seconda apertura non cambia lo schema e tiene le regole già salvate', () async {
    await writeV13File();
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('mismatch_rules', {
      'id': 'r1',
      'kind': 'capo',
      'item_a': 'capo-a',
      'item_b': 'capo-b',
      'created_at': '2026-12-12T09:00:00Z',
    });
    final schema = await schemaOf(db);
    await first.close();

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    final again = await second.instance;
    expect(await schemaOf(again), schema);
    expect((await again.query('mismatch_rules')).single['id'], 'r1');
    expect(await userVersion(again), 14);
  });

  group('vincoli di mismatch_rules', () {
    late LocalDatabase database;
    late Database db;

    setUp(() async {
      database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
      db = await database.instance;
      await db.insert('items', item('capo-a'));
      await db.insert('items', item('capo-b'));
      await db.insert('items', item('capo-c'));
    });

    tearDown(() => database.close());

    Map<String, Object?> pair(String id, {String a = 'capo-a', String b = 'capo-b', Map<String, Object?> extra = const {}}) => {
          'id': id,
          'kind': 'capo',
          'item_a': a,
          'item_b': b,
          'created_at': '2026-12-12T09:00:00Z',
          ...extra,
        };

    Map<String, Object?> types(String id, {Map<String, Object?> extra = const {}}) => {
          'id': id,
          'kind': 'categoria',
          'category_a': 'outerwear',
          'subcategory_a': '',
          'category_b': 'shoes',
          'subcategory_b': 'sandali',
          'created_at': '2026-12-12T09:00:00Z',
          ...extra,
        };

    Future<void> rejected(Map<String, Object?> row, String why) async {
      await expectLater(db.insert('mismatch_rules', row), throwsA(isA<DatabaseException>()), reason: why);
      expect(await db.query('mismatch_rules'), isEmpty, reason: why);
    }

    test('righe valide: una coppia di capi e una di tipi', () async {
      await db.insert('mismatch_rules', pair('r1'));
      await db.insert('mismatch_rules', types('r2'));
      expect(await db.query('mismatch_rules'), hasLength(2));
    });

    test('kind sconosciuto, capi uguali o in ordine sbagliato, capo inesistente', () async {
      await rejected(pair('x', extra: {'kind': 'altro'}), 'kind');
      await rejected(pair('x', a: 'capo-a', b: 'capo-a'), 'stesso capo');
      await rejected(pair('x', a: 'capo-b', b: 'capo-a'), 'ordine dei capi');
      await rejected(pair('x', b: 'capo-non-esiste'), 'capo inesistente');
    });

    test('categoria fuori elenco, tipo troppo lungo, lati uguali o in ordine sbagliato', () async {
      await rejected(types('x', extra: {'category_a': 'cappelli'}), 'categoria fuori elenco');
      await rejected(types('x', extra: {'subcategory_b': 'a' * 41}), 'tipo di 41 caratteri');
      await rejected(types('x', extra: {'category_a': 'shoes', 'category_b': 'shoes', 'subcategory_a': 's', 'subcategory_b': 's'}), 'lati uguali');
      await rejected(types('x', extra: {'category_a': 'shoes', 'category_b': 'outerwear', 'subcategory_a': 'sandali', 'subcategory_b': ''}), 'ordine dei tipi');
    });

    test('una regola capo con categorie, o una regola categoria con capi, è rifiutata', () async {
      await rejected(pair('x', extra: {'category_a': 'top'}), 'capo con categoria');
      await rejected(pair('x', extra: {'subcategory_a': 'maglione'}), 'capo con tipo');
      await rejected(types('x', extra: {'item_a': 'capo-a'}), 'categoria con capo');
    });

    test('la stessa coppia due volte è rifiutata', () async {
      await db.insert('mismatch_rules', pair('r1'));
      await expectLater(db.insert('mismatch_rules', pair('r2')), throwsA(isA<DatabaseException>()));
      await db.insert('mismatch_rules', types('r3'));
      await expectLater(db.insert('mismatch_rules', types('r4')), throwsA(isA<DatabaseException>()));
      expect(await db.query('mismatch_rules'), hasLength(2));
    });

    test('cancellando un capo le sue regole spariscono', () async {
      await db.insert('mismatch_rules', pair('r1'));
      await db.insert('mismatch_rules', pair('r2', a: 'capo-b', b: 'capo-c'));
      await db.insert('mismatch_rules', types('r3'));
      await db.delete('items', where: 'id = ?', whereArgs: ['capo-b']);
      expect([for (final r in await db.query('mismatch_rules')) r['id']], ['r3']);
    });
  });

  test('se la migrazione 14 fallisce non resta niente a metà', () async {
    // Una tabella con il nome di uno degli indici nuovi: CREATE UNIQUE INDEX fallisce dopo CREATE TABLE.
    await writeV13File(extraSql: ['CREATE TABLE mismatch_rules_capo_idx (x INTEGER)']);
    final before = await openReadOnly();
    final expected = await snapshot(before);
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    await expectLater(database.instance, throwsA(isA<DatabaseException>()));

    final after = await openReadOnly();
    expect(await userVersion(after), 13);
    expect(await tableNames(after), isNot(contains('mismatch_rules')));
    expect(await snapshot(after), expected);
    await after.close();
  });
}
