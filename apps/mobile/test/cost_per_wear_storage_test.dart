// Prezzo, valuta e data d'acquisto su un database SQLite vero: restano al loro posto quando cambia
// altro (stato, nome, giorni indossati, eliminazione e ripristino) e dopo la migrazione da un file v4.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';

Item testItem(String id, [Map<String, dynamic> overrides = const {}]) => Item.fromJson({...itemJson(id), ...overrides});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('costo_test_');
    repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<void> wear(String id, int days) async {
    for (var d = 1; d <= days; d++) {
      await repository.markWorn(id, '2026-12-0$d');
    }
  }

  test('60 € e 4 giorni indossati: 15 € letti dal database (getItem e listItems)', () async {
    await repository.saveItem(testItem('a', {'priceCents': 6000, 'purchasedOn': '2026-03-01'}));
    await wear('a', 4);
    expect((await repository.getItem('a'))!.costPerWearCents, 1500);
    expect((await repository.listItems()).single.costPerWearCents, 1500);
  });

  test('senza giorni indossati nessun valore; segnare e togliere un giorno lo fa comparire e sparire', () async {
    await repository.saveItem(testItem('a', {'priceCents': 6000}));
    expect((await repository.getItem('a'))!.costPerWearCents, isNull);
    await repository.markWorn('a', '2026-12-01');
    expect((await repository.getItem('a'))!.costPerWearCents, 6000);
    await repository.markWorn('a', '2026-12-02');
    expect((await repository.getItem('a'))!.costPerWearCents, 3000);
    await repository.unmarkWorn('a', '2026-12-01');
    await repository.unmarkWorn('a', '2026-12-02');
    expect((await repository.getItem('a'))!.costPerWearCents, isNull);
  });

  test('segnare lo stesso giorno due volte non cambia il costo', () async {
    await repository.saveItem(testItem('a', {'priceCents': 6000}));
    await repository.markWorn('a', '2026-12-01');
    await repository.markWorn('a', '2026-12-01');
    expect((await repository.getItem('a'))!.costPerWearCents, 6000);
  });

  test('cambio di stato, modifica del nome, markWorn e setWornOn non perdono prezzo, valuta e data', () async {
    await repository.saveItem(testItem('a', {'priceCents': 5990, 'currency': 'CHF', 'purchasedOn': '2026-03-01'}));
    List<Object?> purchase(Item i) => [i.priceCents, i.currency, i.purchasedOn];
    final expected = [5990, 'CHF', '2026-03-01'];

    await repository.saveItem((await repository.getItem('a'))!.copyWith(status: itemStatusLavanderia));
    expect(purchase((await repository.getItem('a'))!), expected);

    await repository.saveItem((await repository.getItem('a'))!.copyWith(name: 'Nuovo nome', warmth: 2, tags: ['x']));
    expect(purchase((await repository.getItem('a'))!), expected);

    await repository.markWorn('a', '2026-12-03');
    await repository.setWornOn('2026-12-04', add: {'a'}, remove: {});
    final reread = (await repository.getItem('a'))!;
    expect(purchase(reread), expected);
    expect(reread.status, itemStatusLavanderia);
    expect(reread.costPerWearCents, 2995);

    await repository.saveItem(reread.copyWith(status: itemStatusArchiviato));
    expect(purchase((await repository.getItem('a'))!), expected);
  });

  test('withPurchase salva e cancella: l\'utilizzo e lo storico restano', () async {
    await repository.saveItem(testItem('a', {'priceCents': 6000, 'purchasedOn': '2026-03-01'}));
    await wear('a', 2);
    await repository.saveItem((await repository.getItem('a'))!.withPurchase(currency: 'USD'));
    final cleared = (await repository.getItem('a'))!;
    expect([cleared.priceCents, cleared.currency, cleared.purchasedOn], [null, 'USD', null]);
    expect(cleared.costPerWearCents, isNull);
    expect(cleared.wearCount, 2);
  });

  test('eliminare e annullare: prezzo, valuta, data e giorni tornano uguali, costo compreso', () async {
    await repository.saveItem(testItem('a', {'priceCents': 6000, 'currency': 'USD', 'purchasedOn': '2026-03-01'}));
    await wear('a', 4);
    final deleted = await repository.removeItem('a');
    expect(deleted, isNotNull);
    expect(await repository.getItem('a'), isNull);
    expect(await repository.restoreItem(deleted!), isTrue);
    final back = (await repository.getItem('a'))!;
    expect([back.priceCents, back.currency, back.purchasedOn], [6000, 'USD', '2026-03-01']);
    expect(back.costPerWearCents, 1500);
  });

  test('l\'ordine per costo si applica a quello che legge il database', () async {
    await repository.saveItem(testItem('basso', {'priceCents': 1000, 'createdAt': '2026-12-01T10:00:00Z'}));
    await repository.saveItem(testItem('alto', {'priceCents': 9000, 'createdAt': '2026-12-02T10:00:00Z'}));
    await repository.saveItem(testItem('mai', {'priceCents': 50000, 'createdAt': '2026-12-03T10:00:00Z'}));
    await repository.saveItem(testItem('senza', {'createdAt': '2026-12-04T10:00:00Z'}));
    await wear('basso', 1);
    await wear('alto', 1);
    await wear('senza', 1);
    final listed = await repository.listItems();
    expect([for (final i in listed) i.id], ['senza', 'mai', 'alto', 'basso']);
    expect([for (final i in sortWardrobe(listed, WardrobeSort.costoPerUtilizzo)) i.id],
        ['alto', 'basso', 'senza', 'mai']);
  });

  group('vincoli di items', () {
    Future<Object?> update(Map<String, Object?> values) async {
      await repository.saveItem(testItem('a'));
      final db = await database.instance;
      try {
        await db.update('items', values, where: 'id = ?', whereArgs: ['a']);
        return null;
      } on DatabaseException catch (e) {
        return e;
      }
    }

    test('valuta minuscola o di lunghezza sbagliata e data con formato sbagliato sono rifiutate', () async {
      expect(await update({'currency': 'eur'}), isA<DatabaseException>());
      expect(await update({'currency': 'EU'}), isA<DatabaseException>());
      expect(await update({'currency': 'EURO'}), isA<DatabaseException>());
      expect(await update({'purchased_on': '1/3/2025'}), isA<DatabaseException>());
      expect(await update({'purchased_on': 'oggi'}), isA<DatabaseException>());
      expect(await update({'purchased_on': '2026-03-01'}), isNull);
    });

    test('una data col formato giusto ma inesistente (2026-13-45) si legge come «nessuna data»', () async {
      expect(await update({'purchased_on': '2026-13-45', 'price_cents': 100}), isNull);
      final item = (await repository.getItem('a'))!;
      expect(item.purchasedOn, isNull);
      expect(item.priceCents, 100);
    });
  });

  test('un file v4 con capi e giorni indossati: dopo la migrazione si aggiunge il prezzo senza perdere lo storico', () async {
    final dir = Directory.systemTemp.createTempSync('migrazione_costo_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = p.join(dir.path, 'dressit.db');
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE items (
                id TEXT PRIMARY KEY, image_path TEXT NOT NULL, name TEXT NOT NULL, category TEXT NOT NULL,
                subcategory TEXT NOT NULL, colors TEXT NOT NULL, pattern TEXT NOT NULL, material TEXT NOT NULL,
                seasons TEXT NOT NULL, formality TEXT NOT NULL, warmth INTEGER NOT NULL, tags TEXT NOT NULL,
                description TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, dominant_color INTEGER
              )''');
            await db.execute('''
              CREATE TABLE wear_history (
                item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
                worn_on TEXT NOT NULL,
                PRIMARY KEY (item_id, worn_on)
              )''');
            await db.execute("ALTER TABLE items ADD COLUMN status TEXT NOT NULL DEFAULT 'disponibile' "
                "CHECK (status IN ('disponibile','lavanderia','prestato','archiviato'))");
          },
        ));
    await old.insert('items', {
      'id': 'vecchio',
      'image_path': 'vecchio.jpg',
      'name': 'Capo vecchio',
      'category': 'top',
      'subcategory': 'maglione',
      'colors': '[]',
      'pattern': '',
      'material': '',
      'seasons': '[]',
      'formality': 'casual',
      'warmth': 3,
      'tags': '[]',
      'description': '',
      'created_at': '2026-10-01T10:00:00Z',
      'updated_at': '2026-10-01T10:00:00Z',
      'status': 'lavanderia',
    });
    for (final day in ['2026-11-01', '2026-11-02', '2026-11-03']) {
      await old.insert('wear_history', {'item_id': 'vecchio', 'worn_on': day});
    }
    await old.close();

    final migrated = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(migrated.close);
    final repo = LocalWardrobeRepository(migrated, photosDirectory: () async => photos.path);

    final before = (await repo.getItem('vecchio'))!;
    expect([before.priceCents, before.currency, before.purchasedOn], [null, 'EUR', null]);
    expect(before.costPerWearCents, isNull);
    expect(before.wearCount, 3);
    expect(before.status, itemStatusLavanderia);

    await repo.saveItem(before.withPurchase(priceCents: 4500, purchasedOn: '2025-09-15'));
    final after = (await repo.getItem('vecchio'))!;
    expect(after.costPerWearCents, 1500);
    expect(after.wearCount, 3);
    expect(after.status, itemStatusLavanderia);
    expect(after.createdAt, '2026-10-01T10:00:00Z');
    expect(await repo.wearDays('vecchio'), ['2026-11-03', '2026-11-02', '2026-11-01']);
  });
}
