// Migrazioni dello schema (1 → 2 settings, 2 → 3 look, 3 → 4 stato del capo) su un file SQLite vero: i dati già sul telefono non si perdono.
import 'dart:io';

import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Lo schema 1 come lo creava l'app 2.0.0-dev (passo 6a), scritto a mano e non preso dal codice:
/// è il file che c'è già sui telefoni.
Future<void> createV1(Database db, int version) async {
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
      dominant_color INTEGER
    )
  ''');
  await db.execute('''
    CREATE TABLE wear_history (
      item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
      worn_on TEXT NOT NULL, -- YYYY-MM-DD
      PRIMARY KEY (item_id, worn_on)
    )
  ''');
}

String collapse(String sql) => sql.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Tutti gli oggetti dello schema (tabelle e indici), con il testo SQL.
Future<List<String>> schemaOf(Database db) async {
  final rows = await db.rawQuery(
      "SELECT type, name, tbl_name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name");
  return [for (final r in rows) '${r['type']}|${r['name']}|${r['tbl_name']}|${collapse('${r['sql']}')}'];
}

void main() {
  late Directory dir;
  late String path;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('migrazione_');
    path = p.join(dir.path, 'dressit.db');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  /// Un file della versione 1 con un capo e due giorni di storico.
  Future<void> writeV1File() async {
    final db = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: createV1));
    await db.insert('items', {
      'id': 'capo-1',
      'image_path': 'capo-1.jpg',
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
      'created_at': '2026-11-01T10:00:00Z',
      'updated_at': '2026-11-02T10:00:00Z',
      'dominant_color': 4281545523,
    });
    await db.insert('wear_history', {'item_id': 'capo-1', 'worn_on': '2026-11-20'});
    await db.insert('wear_history', {'item_id': 'capo-1', 'worn_on': '2026-12-02'});
    await db.close();
  }

  Future<Map<String, Object?>> snapshot(Database db) async => {
        'items': await db.query('items', orderBy: 'id'),
        'history': await db.query('wear_history', orderBy: 'item_id, worn_on'),
      };

  /// Un file della versione 2 (passo 7: c'è `settings`) con un capo, lo storico e una scelta salvata.
  Future<void> writeV2File() async {
    final db = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, v) async {
            await createV1(db, v);
            // Come lo creava il passo 7 (stesso testo SQL, spazi compresi nel confronto dello schema).
            await db.execute('''
              CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
              )
            ''');
          },
        ));
    await db.insert('items', {
      'id': 'capo-2',
      'image_path': 'capo-2.jpg',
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
      'created_at': '2026-11-05T10:00:00Z',
      'updated_at': '2026-11-05T10:00:00Z',
      'dominant_color': null,
    });
    await db.insert('wear_history', {'item_id': 'capo-2', 'worn_on': '2026-12-01'});
    await db.insert('settings', {'key': 'weather.source', 'value': 'citta'});
    await db.close();
  }

  Future<Map<String, Object?>> snapshotWithSettings(Database db) async =>
      {...await snapshot(db), 'settings': await db.query('settings', orderBy: 'key')};

  /// Lo snapshot di un file vecchio come deve risultare dopo la migrazione alla 5: stessi dati, più
  /// `status` = 'disponibile' (v4) e prezzo NULL, valuta EUR, data d'acquisto NULL (v5) su ogni capo.
  Map<String, Object?> withStatus(Map<String, Object?> before) => {
        ...before,
        'items': [
          for (final row in before['items']! as List<Map<String, Object?>>)
            {...row, 'status': 'disponibile', 'price_cents': null, 'currency': 'EUR', 'purchased_on': null},
        ],
      };

  /// Un file della versione 4 scritto a mano (schema v3 + `status`), con un capo e due giorni indossati.
  Future<void> writeV4File() async {
    final db = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, v) async {
            await createV1(db, v);
            await db.execute("ALTER TABLE items ADD COLUMN status TEXT NOT NULL DEFAULT 'disponibile' "
                "CHECK (status IN ('disponibile','lavanderia','prestato','archiviato'))");
          },
        ));
    await db.insert('items', {
      'id': 'capo-4',
      'image_path': 'capo-4.jpg',
      'name': 'Camicia di prova',
      'category': 'top',
      'subcategory': 'camicia',
      'colors': '["bianco"]',
      'pattern': '',
      'material': 'cotone',
      'seasons': '[]',
      'formality': 'casual',
      'warmth': 2,
      'tags': '[]',
      'description': '',
      'created_at': '2026-11-07T10:00:00Z',
      'updated_at': '2026-11-07T10:00:00Z',
      'dominant_color': null,
      'status': 'prestato',
    });
    await db.insert('wear_history', {'item_id': 'capo-4', 'worn_on': '2026-12-04'});
    await db.insert('wear_history', {'item_id': 'capo-4', 'worn_on': '2026-12-05'});
    await db.close();
  }

  test('un file della versione 4 arriva alla 5: dati uguali, prezzo NULL, valuta EUR, data NULL', () async {
    await writeV4File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    final raw = await snapshot(before);
    await before.close();
    final expected = {
      ...raw,
      'items': [
        for (final row in raw['items']! as List<Map<String, Object?>>)
          {...row, 'price_cents': null, 'currency': 'EUR', 'purchased_on': null},
      ],
    };

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(await snapshot(db), expected);
    expect((await db.query('items')).single['status'], 'prestato');
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
  });

  test('i vincoli di prezzo, valuta e data d\'acquisto', () async {
    await writeV4File();
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    Future<int> update(Map<String, Object?> values) => db.update('items', values);
    await expectLater(update({'price_cents': -1}), throwsA(isA<DatabaseException>()));
    await expectLater(update({'price_cents': 100000001}), throwsA(isA<DatabaseException>()));
    await expectLater(update({'currency': 'eu'}), throwsA(isA<DatabaseException>()));
    await expectLater(update({'currency': 'EURO'}), throwsA(isA<DatabaseException>()));
    await expectLater(update({'purchased_on': '2026/01/01'}), throwsA(isA<DatabaseException>()));
    await update({'price_cents': 0, 'currency': 'USD', 'purchased_on': '2026-01-01'});
    final row = (await db.query('items')).single;
    expect([row['price_cents'], row['currency'], row['purchased_on']], [0, 'USD', '2026-01-01']);
  });

  test('la migrazione alla 5 non fallisce se c\'è già solo price_cents o se ci sono tutte e tre', () async {
    await writeV4File();
    var raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('ALTER TABLE items ADD COLUMN price_cents INTEGER '
        'CHECK (price_cents IS NULL OR (price_cents BETWEEN 0 AND 100000000))');
    await raw.update('items', {'price_cents': 4200});
    await raw.close();
    var database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    var db = await database.instance;
    var row = (await db.query('items')).single;
    expect([row['price_cents'], row['currency'], row['purchased_on']], [4200, 'EUR', null]);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
    await database.close();

    // Tutte e tre già presenti ma user_version ancora 4.
    raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('PRAGMA user_version = 4');
    await raw.close();
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    db = await database.instance;
    row = (await db.query('items')).single;
    expect(row['price_cents'], 4200);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
  });

  /// Un file della versione 3 (look compresi) con un capo, lo storico, una scelta e un look.
  Future<void> writeV3File() async {
    final db = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 3,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, v) async {
            await createV1(db, v);
            await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
            await db.execute('''
              CREATE TABLE looks (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 80),
                source TEXT NOT NULL DEFAULT 'manuale' CHECK (source IN ('stylist','manuale')),
                favourite INTEGER NOT NULL DEFAULT 0 CHECK (favourite IN (0,1)),
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE look_items (
                look_id TEXT NOT NULL REFERENCES looks(id) ON DELETE CASCADE,
                position INTEGER NOT NULL CHECK (position >= 0),
                item_id TEXT REFERENCES items(id) ON DELETE SET NULL,
                item_name TEXT NOT NULL,
                PRIMARY KEY (look_id, position)
              )
            ''');
          },
        ));
    await db.insert('items', {
      'id': 'capo-3',
      'image_path': 'capo-3.jpg',
      'name': 'Pantalone di prova',
      'category': 'bottom',
      'subcategory': 'jeans',
      'colors': '["blu"]',
      'pattern': '',
      'material': 'cotone',
      'seasons': '[]',
      'formality': 'casual',
      'warmth': 3,
      'tags': '[]',
      'description': '',
      'created_at': '2026-11-06T10:00:00Z',
      'updated_at': '2026-11-06T10:00:00Z',
      'dominant_color': null,
    });
    await db.insert('wear_history', {'item_id': 'capo-3', 'worn_on': '2026-12-03'});
    await db.insert('settings', {'key': 'weather.source', 'value': 'nessuna'});
    await db.insert('looks', {'id': 'l1', 'title': 'Look di prova', 'created_at': 'x', 'updated_at': 'x'});
    await db.insert('look_items', {'look_id': 'l1', 'position': 0, 'item_id': 'capo-3', 'item_name': 'Pantalone di prova'});
    await db.close();
  }

  Future<Map<String, Object?>> snapshotAll(Database db) async => {
        ...await snapshotWithSettings(db),
        'looks': await db.query('looks', orderBy: 'id'),
        'look_items': await db.query('look_items', orderBy: 'look_id, position'),
      };

  test('la versione dello schema è 5', () {
    expect(LocalDatabase.version, 5);
  });

  test('un file della versione 3 arriva alla 4: dati uguali, status disponibile, vincolo attivo, riapertura invariata',
      () async {
    await writeV3File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    final expected = withStatus(await snapshotAll(before));
    await before.close();

    var database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    var db = await database.instance;
    expect(await snapshotAll(db), expected);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
    expect((await db.query('items')).single['status'], 'disponibile');

    // Il vincolo CHECK rifiuta uno stato sconosciuto; quelli validi passano.
    await expectLater(db.update('items', {'status': 'perso'}), throwsA(isA<DatabaseException>()));
    await db.update('items', {'status': 'prestato'});
    expect((await db.query('items')).single['status'], 'prestato');
    await db.update('items', {'status': 'disponibile'});

    final schema = await schemaOf(db);
    await database.close();

    // Seconda apertura: niente cambia, nemmeno lo schema.
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    db = await database.instance;
    expect(await snapshotAll(db), expected);
    expect(await schemaOf(db), schema);
  });

  test('la migrazione alla 4 non fallisce se la colonna status c\'è già', () async {
    await writeV3File();
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute("ALTER TABLE items ADD COLUMN status TEXT NOT NULL DEFAULT 'disponibile' "
        "CHECK (status IN ('disponibile','lavanderia','prestato','archiviato'))");
    await raw.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect((await db.query('items')).single['status'], 'disponibile');
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
  });

  test('un file della versione 1 arriva alla 4: dati uguali, settings, look e status', () async {
    await writeV1File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    final expected = withStatus(await snapshot(before));
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;

    expect(await snapshot(db), expected);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
    expect(await db.query('settings'), isEmpty);
    expect(await db.query('looks'), isEmpty);
    expect(await db.query('look_items'), isEmpty);
    await db.insert('looks', {'id': 'l1', 'title': 'Look', 'created_at': 'x', 'updated_at': 'x'});
    await db.insert('look_items', {'look_id': 'l1', 'position': 0, 'item_id': 'capo-1', 'item_name': 'Maglione di prova'});
    expect((await db.query('look_items')).single['item_id'], 'capo-1');
  });

  test('un file della versione 1 con storico: utilizzi e ultimo giorno si calcolano senza nuove colonne', () async {
    await writeV1File();
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final repository = LocalWardrobeRepository(database, photosDirectory: () async => dir.path);

    final item = (await repository.getItem('capo-1'))!;
    expect(item.wearCount, 2);
    expect(item.lastWornAt, '2026-12-02');
    expect((await repository.listItems()).single.wearCount, 2);
    final columns = (await (await database.instance).rawQuery('PRAGMA table_info(items)')).map((r) => r['name']);
    expect(columns, isNot(contains('wear_count')));
  });

  test('un file della versione 2 arriva alla 4: capi, storico e impostazioni conservati, look aggiunti', () async {
    await writeV2File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    final expected = withStatus(await snapshotWithSettings(before));
    expect(await schemaOf(before), isNot(contains(startsWith('table|looks|'))));
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;

    expect(await snapshotWithSettings(db), expected);
    expect((await db.query('settings')).single['value'], 'citta');
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
    final schema = await schemaOf(db);
    for (final name in ['table|looks|looks|', 'table|look_items|look_items|', 'index|looks_list_idx|looks|',
        'index|look_items_unique_item_idx|look_items|', 'index|look_items_item_idx|look_items|']) {
      expect(schema, contains(startsWith(name)), reason: name);
    }
  });

  test('l\'installazione nuova ha lo stesso schema di un file 2 aggiornato', () async {
    await writeV2File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    expect(await schemaOf(await fresh.instance), upgradedSchema);
  });

  test('i vincoli dei look: titolo, origine, preferito, capo ripetuto; cancellare un capo azzera item_id', () async {
    await writeV1File();
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    Map<String, Object?> look(String id, {Object? title = 'Look', Object? source, Object? favourite}) => {
          'id': id,
          'title': title,
          if (source != null) 'source': source,
          if (favourite != null) 'favourite': favourite,
          'created_at': 'x',
          'updated_at': 'x',
        };
    await expectLater(db.insert('looks', look('a', title: '')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('looks', look('a', title: 'x' * 81)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('looks', look('a', source: 'altro')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('looks', look('a', favourite: 2)), throwsA(isA<DatabaseException>()));
    await db.insert('looks', look('a'));
    expect((await db.query('looks')).single['source'], 'manuale');

    await db.insert('look_items', {'look_id': 'a', 'position': 0, 'item_id': 'capo-1', 'item_name': 'Maglione di prova'});
    await expectLater(
        db.insert('look_items', {'look_id': 'a', 'position': 1, 'item_id': 'capo-1', 'item_name': 'Maglione di prova'}),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        db.insert('look_items', {'look_id': 'a', 'position': 1, 'item_id': 'non-esiste', 'item_name': 'x'}),
        throwsA(isA<DatabaseException>()));

    await db.delete('items', where: 'id = ?', whereArgs: ['capo-1']);
    final row = (await db.query('look_items')).single;
    expect(row['item_id'], isNull);
    expect(row['item_name'], 'Maglione di prova');

    await db.delete('looks', where: 'id = ?', whereArgs: ['a']);
    expect(await db.query('look_items'), isEmpty);
  });

  test('un file della versione 1 si aggiorna: capo e storico uguali, la tabella settings esiste', () async {
    await writeV1File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    final expected = withStatus(await snapshot(before));
    expect(await schemaOf(before), isNot(contains(startsWith('table|settings|'))));
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;

    expect(await snapshot(db), expected);
    expect((await db.query('items')).single['name'], 'Maglione di prova');
    expect((await db.query('wear_history')).map((r) => r['worn_on']), ['2026-11-20', '2026-12-02']);
    expect(await db.query('settings'), isEmpty);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
    // La tabella funziona.
    await db.insert('settings', {'key': 'weather.source', 'value': 'citta'});
    expect((await db.query('settings')).single['value'], 'citta');
  });

  test('una seconda riapertura non cambia niente, nemmeno le impostazioni già salvate', () async {
    await writeV1File();
    var database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    var db = await database.instance;
    await db.insert('settings', {'key': 'weather.source', 'value': 'nessuna'});
    final first = await snapshot(db);
    final schema = await schemaOf(db);
    await database.close();

    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    db = await database.instance;
    expect(await snapshot(db), first);
    expect(await schemaOf(db), schema);
    expect(await db.query('settings'), [
      {'key': 'weather.source', 'value': 'nessuna'},
    ]);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 5);
  });

  test('un\'installazione nuova ha lo stesso schema di una aggiornata', () async {
    await writeV1File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshSchema = await schemaOf(await fresh.instance);

    expect(freshSchema, upgradedSchema);
    expect(freshSchema, contains(startsWith('table|settings|settings|')));
    expect(freshSchema, contains(startsWith('table|looks|looks|')));
    expect(freshSchema.firstWhere((s) => s.startsWith('table|items|')), contains('status TEXT NOT NULL'));
    expect(Sqflite.firstIntValue(await (await fresh.instance).rawQuery('PRAGMA user_version')), 5);
  });

  test('settings ha chiave primaria e valore obbligatorio', () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(database.close);
    final db = await database.instance;
    await db.insert('settings', {'key': 'a', 'value': '1'});
    await expectLater(db.insert('settings', {'key': 'a', 'value': '2'}), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('settings', {'key': 'b', 'value': null}), throwsA(isA<DatabaseException>()));
  });
}
