// Migrazione alla versione 11 (tabella wishlist: la lista dei desideri) su un file SQLite vero: i dati già sul
// telefono restano, la tabella nuova è vuota. Dati sintetici.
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
    dir = Directory.systemTemp.createTempSync('migrazione11_');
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

  /// Un file della versione 10 com'è sui telefoni: tutte le tabelle fino alle proposte, senza `wishlist`.
  /// Si parte dallo schema creato dal codice e si toglie solo la tabella nuova, riportando la versione a 10.
  Future<void> writeV10File() async {
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('items', item('capo-10'));
    await db.insert('wear_history', {'item_id': 'capo-10', 'worn_on': '2026-12-08'});
    await db.insert('wear_weather', {'worn_on': '2026-12-08', 'feels_like_c': 8, 'min_c': 5, 'max_c': 11, 'rain': 0});
    await db.insert('stylist_proposals', {
      'id': 'p1',
      'proposed_on': '2026-12-12',
      'created_at': '2026-12-12T09:00:00Z',
      'weather_kind': 'nessuno',
    });
    await db.insert('stylist_proposal_items', {'proposal_id': 'p1', 'position': 0, 'item_id': 'capo-10', 'item_name': 'M'});
    await first.close();
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('DROP TABLE wishlist');
    await raw.execute('PRAGMA user_version = 10');
    await raw.close();
  }

  Future<Map<String, Object?>> snapshot(Database db) async => {
        for (final table in ['items', 'wear_history', 'wear_weather', 'stylist_proposals', 'stylist_proposal_items'])
          table: await db.query(table),
      };

  test('un file della versione 10 arriva alla 11: dati uguali e lista dei desideri vuota', () async {
    await writeV10File();
    final before = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    expect(Sqflite.firstIntValue(await before.rawQuery('PRAGMA user_version')), 10);
    final expected = await snapshot(before);
    await before.close();

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    expect(await snapshot(db), expected);
    expect(await db.query('wishlist'), isEmpty);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 12);
  });

  test('una seconda apertura non cambia niente', () async {
    await writeV10File();
    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    final db = await first.instance;
    await db.insert('wishlist', {
      'category': 'shoes',
      'times_suggested': 3,
      'first_suggested_on': '2026-12-01',
      'last_suggested_on': '2026-12-12',
    });
    final schema = await schemaOf(db);
    await first.close();

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    final again = await second.instance;
    expect(await schemaOf(again), schema);
    expect((await again.query('wishlist')).single['times_suggested'], 3);
    expect((await again.query('items')).length, 1);
    expect(Sqflite.firstIntValue(await again.rawQuery('PRAGMA user_version')), 12);
  });

  test('un\'installazione nuova ha lo stesso schema della lista dei desideri di un file 10 aggiornato', () async {
    await writeV10File();
    final upgraded = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(upgraded.close);
    final upgradedSchema = await schemaOf(await upgraded.instance);

    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'nuovo.db'));
    addTearDown(fresh.close);
    final freshSchema = await schemaOf(await fresh.instance);

    final freshWishlist = freshSchema.where((s) => s.contains('wishlist'));
    expect(freshWishlist, isNotEmpty);
    expect(freshWishlist, upgradedSchema.where((s) => s.contains('wishlist')));
  });

  test('i vincoli: categoria nota, conteggio da 1, giorni validi, una riga per categoria', () async {
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;
    Map<String, Object?> row({
      Object? category = 'top',
      Object? times = 1,
      Object? first = '2026-12-01',
      Object? last = '2026-12-12',
    }) =>
        {'category': category, 'times_suggested': times, 'first_suggested_on': first, 'last_suggested_on': last};

    await expectLater(db.insert('wishlist', row(category: 'cappelli')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('wishlist', row(times: 0)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('wishlist', row(first: '01/12/2026')), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('wishlist', row(last: null)), throwsA(isA<DatabaseException>()));
    await expectLater(db.insert('wishlist', row(last: 'ieri')), throwsA(isA<DatabaseException>()));
    for (final category in ['top', 'bottom', 'dress', 'outerwear', 'shoes', 'accessory', 'bag']) {
      await db.insert('wishlist', row(category: category));
    }
    expect((await db.query('wishlist')).length, 7);
    await expectLater(db.insert('wishlist', row(category: 'top')), throwsA(isA<DatabaseException>()));
  });
}
