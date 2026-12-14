// Migrazione 10 -> 11 partendo da un file della versione 10 scritto A MANO (SQL come l'avrebbe lasciato l'app
// alla versione 10, senza passare dal codice di LocalDatabase) con dati sintetici in tutte le tabelle: tutto deve
// restare identico e la lista dei desideri deve funzionare sopra. Dati inventati, nessuna foto vera.
import 'dart:io';

import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wishlist_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'local_database_migration_test.dart' show withoutV12Columns;

const _tables = [
  'items',
  'wear_history',
  'settings',
  'looks',
  'look_items',
  'style_votes',
  'style_vote_reasons',
  'look_plans',
  'wear_weather',
  'stylist_proposals',
  'stylist_proposal_items',
];

/// Lo schema della versione 10, scritto qui a mano.
const _schemaV10 = [
  '''CREATE TABLE items (
    id TEXT PRIMARY KEY, image_path TEXT NOT NULL, name TEXT NOT NULL, category TEXT NOT NULL,
    subcategory TEXT NOT NULL, colors TEXT NOT NULL, pattern TEXT NOT NULL, material TEXT NOT NULL,
    seasons TEXT NOT NULL, formality TEXT NOT NULL, warmth INTEGER NOT NULL, tags TEXT NOT NULL,
    description TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, dominant_color INTEGER,
    status TEXT NOT NULL DEFAULT 'disponibile' CHECK (status IN ('disponibile','lavanderia','prestato','archiviato')),
    price_cents INTEGER CHECK (price_cents IS NULL OR (price_cents BETWEEN 0 AND 100000000)),
    currency TEXT NOT NULL DEFAULT 'EUR' CHECK (length(currency) = 3 AND currency = upper(currency)),
    purchased_on TEXT CHECK (purchased_on IS NULL OR purchased_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    stylist_paused INTEGER NOT NULL DEFAULT 0 CHECK (stylist_paused IN (0,1)),
    min_temp_c INTEGER CHECK (min_temp_c IS NULL OR min_temp_c BETWEEN -30 AND 45),
    max_temp_c INTEGER CHECK (max_temp_c IS NULL OR max_temp_c BETWEEN -30 AND 45)
  )''',
  '''CREATE TABLE wear_history (
    item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE, worn_on TEXT NOT NULL,
    PRIMARY KEY (item_id, worn_on)
  )''',
  'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  '''CREATE TABLE looks (
    id TEXT PRIMARY KEY, title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 80),
    source TEXT NOT NULL DEFAULT 'manuale' CHECK (source IN ('stylist','manuale')),
    favourite INTEGER NOT NULL DEFAULT 0 CHECK (favourite IN (0,1)),
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  'CREATE INDEX looks_list_idx ON looks (favourite DESC, created_at DESC)',
  '''CREATE TABLE look_items (
    look_id TEXT NOT NULL REFERENCES looks(id) ON DELETE CASCADE,
    position INTEGER NOT NULL CHECK (position >= 0),
    item_id TEXT REFERENCES items(id) ON DELETE SET NULL, item_name TEXT NOT NULL,
    PRIMARY KEY (look_id, position)
  )''',
  '''CREATE TABLE style_votes (
    id TEXT PRIMARY KEY, look_id TEXT REFERENCES looks(id) ON DELETE SET NULL, item_ids TEXT NOT NULL,
    liked INTEGER NOT NULL CHECK (liked IN (0,1)),
    voted_on TEXT NOT NULL CHECK (voted_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE style_vote_reasons (
    vote_id TEXT NOT NULL REFERENCES style_votes(id) ON DELETE CASCADE,
    reason TEXT NOT NULL CHECK (reason IN
      ('troppo_caldo','troppo_freddo','colori','troppo_formale','troppo_informale','non_mio_stile')),
    PRIMARY KEY (vote_id, reason)
  )''',
  '''CREATE TABLE look_plans (
    planned_on TEXT PRIMARY KEY CHECK (planned_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    look_id TEXT NOT NULL REFERENCES looks(id) ON DELETE CASCADE,
    confirmed_at TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE wear_weather (
    worn_on TEXT PRIMARY KEY CHECK (worn_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    feels_like_c INTEGER NOT NULL CHECK (feels_like_c BETWEEN -60 AND 60),
    min_c INTEGER NOT NULL CHECK (min_c BETWEEN -60 AND 60),
    max_c INTEGER NOT NULL CHECK (max_c BETWEEN -60 AND 60),
    rain INTEGER NOT NULL CHECK (rain IN (0,1))
  )''',
  '''CREATE TABLE stylist_proposals (
    id TEXT PRIMARY KEY,
    proposed_on TEXT NOT NULL CHECK (proposed_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    created_at TEXT NOT NULL,
    weather_kind TEXT NOT NULL CHECK (weather_kind IN ('reale','manuale','nessuno')),
    feels_like_c INTEGER, min_c INTEGER, max_c INTEGER, rain INTEGER
  )''',
  '''CREATE TABLE stylist_proposal_items (
    proposal_id TEXT NOT NULL REFERENCES stylist_proposals(id) ON DELETE CASCADE,
    position INTEGER NOT NULL CHECK (position >= 0), item_id TEXT NOT NULL, item_name TEXT NOT NULL,
    PRIMARY KEY (proposal_id, position)
  )''',
];

Map<String, Object?> _item(String id, String category, {String status = 'disponibile', int? price, int? min}) => {
      'id': id,
      'image_path': '$id.jpg',
      'name': 'Capo $id',
      'category': category,
      'subcategory': 'prova',
      'colors': '["verde","bianco"]',
      'pattern': 'righe',
      'material': 'cotone',
      'seasons': '["spring","autumn"]',
      'formality': 'casual',
      'warmth': 3,
      'tags': '["a","b"]',
      'description': 'Descrizione inventata',
      'created_at': '2026-10-01T08:00:00Z',
      'updated_at': '2026-11-01T08:00:00Z',
      'dominant_color': 4278190335,
      'status': status,
      'price_cents': price,
      'currency': 'EUR',
      'purchased_on': price == null ? null : '2026-09-15',
      'stylist_paused': status == 'lavanderia' ? 1 : 0,
      'min_temp_c': min,
      'max_temp_c': min == null ? null : min + 15,
    };

void main() {
  late Directory dir;
  late String path;

  setUpAll(sqfliteFfiInit);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('migrazione11_a_mano_');
    path = p.join(dir.path, 'dressit.db');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> writeHandmadeV10() async {
    final db = await databaseFactoryFfi.openDatabase(path);
    for (final sql in _schemaV10) {
      await db.execute(sql);
    }
    await db.insert('items', _item('a', 'top', price: 2599, min: 5));
    await db.insert('items', _item('b', 'bottom'));
    await db.insert('items', _item('c', 'shoes', status: 'lavanderia'));
    await db.insert('wear_history', {'item_id': 'a', 'worn_on': '2026-12-01'});
    await db.insert('wear_history', {'item_id': 'a', 'worn_on': '2026-12-05'});
    await db.insert('wear_history', {'item_id': 'b', 'worn_on': '2026-12-05'});
    await db.insert('settings', {'key': 'weather_source', 'value': 'city'});
    await db.insert('looks', {
      'id': 'l1', 'title': 'Look di prova', 'source': 'stylist', 'favourite': 1,
      'created_at': '2026-11-20T10:00:00Z', 'updated_at': '2026-11-20T10:00:00Z',
    });
    await db.insert('look_items', {'look_id': 'l1', 'position': 0, 'item_id': 'a', 'item_name': 'Capo a'});
    await db.insert('look_items', {'look_id': 'l1', 'position': 1, 'item_id': 'b', 'item_name': 'Capo b'});
    await db.insert('style_votes', {
      'id': 'v1', 'look_id': 'l1', 'item_ids': '["a","b"]', 'liked': 0, 'voted_on': '2026-12-02',
      'created_at': '2026-12-02T09:00:00Z',
    });
    await db.insert('style_vote_reasons', {'vote_id': 'v1', 'reason': 'colori'});
    await db.insert('look_plans', {
      'planned_on': '2026-12-14', 'look_id': 'l1', 'confirmed_at': null,
      'created_at': '2026-12-10T09:00:00Z', 'updated_at': '2026-12-10T09:00:00Z',
    });
    await db.insert('wear_weather', {'worn_on': '2026-12-05', 'feels_like_c': 7, 'min_c': 3, 'max_c': 10, 'rain': 1});
    await db.insert('stylist_proposals', {
      'id': 'p1', 'proposed_on': '2026-12-12', 'created_at': '2026-12-12T09:00:00Z', 'weather_kind': 'reale',
      'feels_like_c': 9, 'min_c': 4, 'max_c': 12, 'rain': 0,
    });
    await db.insert('stylist_proposal_items', {'proposal_id': 'p1', 'position': 0, 'item_id': 'a', 'item_name': 'Capo a'});
    await db.execute('PRAGMA user_version = 10');
    await db.close();
  }

  Future<Map<String, List<Map<String, Object?>>>> snapshot(Database db) async => {
        for (final t in _tables)
          t: t == 'items'
              ? withoutV12Columns(await db.query(t, orderBy: 'rowid'))
              : await db.query(t, orderBy: 'rowid'),
      };

  test('dati veri di una versione 10 scritta a mano: restano tutti identici, la lista dei desideri è vuota', () async {
    await writeHandmadeV10();
    final raw = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    final before = await snapshot(raw);
    await raw.close();
    expect(before['items']!.length, 3);
    expect(before['wear_history']!.length, 3);
    expect(before['stylist_proposal_items']!.length, 1);

    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final db = await database.instance;

    expect(await snapshot(db), before);
    expect(await db.query('wishlist'), isEmpty);
    expect(Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')), 13);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(await db.rawQuery('PRAGMA integrity_check'), [
      {'integrity_check': 'ok'}
    ]);
  });

  test('sopra il file migrato la lista funziona e cancellare un capo non tocca la lista né le proposte', () async {
    await writeHandmadeV10();
    final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(database.close);
    final wishlist = LocalWishlistRepository(database, now: () => DateTime(2026, 12, 13, 8));
    await wishlist.recordMissing(['top']);
    await wishlist.recordMissing(['top', 'bottom']);

    final db = await database.instance;
    await db.delete('items', where: 'id = ?', whereArgs: ['a']);

    expect({for (final e in await wishlist.list()) e.category: e.timesSuggested}, {'top': 2, 'bottom': 1});
    // Le regole di prima della 11 funzionano ancora: wear_history in cascata, look_items a NULL, proposte intatte.
    expect(await db.query('wear_history', where: 'item_id = ?', whereArgs: ['a']), isEmpty);
    expect((await db.query('look_items', where: 'position = 0')).single['item_id'], isNull);
    expect((await db.query('stylist_proposal_items')).single['item_id'], 'a');
    expect(await wishlist.remove('top'), isTrue);
    expect((await wishlist.list()).single.category, 'bottom');
  });
}
