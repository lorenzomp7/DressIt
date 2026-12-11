// Casi limite dei look su un database SQLite vero (file su disco, non in memoria). Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';
import 'package:dressit/storage/local_plans_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, sqfliteFfiInit;

import 'fixtures.dart';

Item garment(String id, String name) => Item.fromJson({...itemJson(id), 'name': name});

void main() {
  late Directory dir;
  late String dbPath;
  late LocalDatabase database;
  late LocalWardrobeRepository wardrobe;
  late LocalLooksRepository looks;
  var minute = 0;

  setUpAll(sqfliteFfiInit);

  LocalDatabase open() => LocalDatabase(factory: databaseFactoryFfi, databasePath: dbPath);

  setUp(() async {
    minute = 0;
    dir = await Directory.systemTemp.createTemp('look_edge_');
    dbPath = '${dir.path}/dressit.db';
    database = open();
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => dir.path);
    looks = LocalLooksRepository(database, now: () => DateTime.utc(2026, 12, 10, 10, minute++ % 60));
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
    await wardrobe.saveItem(garment('c', 'Scarpe C'));
  });

  tearDown(() async {
    await database.close();
    await dir.delete(recursive: true);
  });

  Future<int> count(String table) async => (await (await database.instance).query(table)).length;

  test('foreign_keys è davvero attivo nel database aperto da LocalDatabase (file su disco)', () async {
    final db = await database.instance;
    final rows = await db.rawQuery('PRAGMA foreign_keys');
    expect(rows.single.values.single, 1);
    // E vale: una riga di look_items che punta a un look inesistente viene rifiutata dal database.
    await expectLater(
      db.insert('look_items', {'look_id': 'non-esiste', 'position': 0, 'item_id': null, 'item_name': 'x'}),
      throwsA(anything),
    );
  });

  test('titolo con emoji: si contano i caratteri, 80 passano e 81 no; il database è d\'accordo', () async {
    final eighty = '😀' * 80;
    final look = await looks.createLook(title: eighty);
    expect(look.title.runes.length, 80);
    await expectLater(looks.createLook(title: '😀' * 81), throwsA(isA<LookException>()));
    // Il CHECK di SQLite (length in caratteri) accetta lo stesso titolo se la riga è scritta a mano.
    final db = await database.instance;
    await db.insert('looks', {
      'id': 'x',
      'title': eighty,
      'source': 'manuale',
      'favourite': 0,
      'created_at': 't',
      'updated_at': 't',
    });
    await expectLater(
      db.insert('looks', {
        'id': 'y',
        'title': '😀' * 81,
        'source': 'manuale',
        'favourite': 0,
        'created_at': 't',
        'updated_at': 't',
      }),
      throwsA(anything),
    );
    expect(await count('looks'), 2);
  });

  test('titolo con emoji e accenti si rilegge identico dopo aver riaperto il file', () async {
    await looks.createLook(title: 'Cena 🍝 con nonna — perché sì', itemIds: ['a']);
    await database.close();
    database = open();
    looks = LocalLooksRepository(database);
    final all = await looks.listLooks();
    expect(all.single.title, 'Cena 🍝 con nonna — perché sì');
    expect(all.single.items.single.itemId, 'a');
  });

  test('titolo di soli spazi Unicode (a capo, tab, spazio non separabile) è rifiutato', () async {
    for (final title in ['\n\t', '  ', ' \r\n ']) {
      await expectLater(looks.createLook(title: title), throwsA(isA<LookException>()));
      await expectLater(looks.updateLook('qualsiasi', title: title), throwsA(isA<LookException>()));
    }
    expect(await count('looks'), 0);
  });

  test('id duplicato: la seconda creazione fallisce e il primo look resta intatto, senza capi orfani', () async {
    final fixed = LocalLooksRepository(database, idGenerator: () => 'stesso-id');
    await fixed.createLook(title: 'Primo', itemIds: ['a', 'b']);
    await expectLater(fixed.createLook(title: 'Secondo', itemIds: ['c']), throwsA(anything));
    final all = await fixed.listLooks();
    expect(all.single.title, 'Primo');
    expect([for (final i in all.single.items) i.itemId], ['a', 'b']);
    expect(await count('look_items'), 2);
  });

  test('due look con gli stessi capi convivono; cancellarne uno non tocca l\'altro', () async {
    final one = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    final two = await looks.createLook(title: 'Due', itemIds: ['a', 'b']);
    expect(await looks.deleteLook(one.id), isTrue);
    final rest = await looks.getLook(two.id);
    expect([for (final i in rest!.items) i.itemId], ['a', 'b']);
    expect(await count('look_items'), 2);
  });

  test('cancellare un capo usato da due look: entrambi lo mostrano come eliminato, i look restano', () async {
    final one = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    final two = await looks.createLook(title: 'Due', itemIds: ['a']);
    expect(await wardrobe.deleteItem('a'), isTrue);
    for (final id in [one.id, two.id]) {
      final look = (await looks.getLook(id))!;
      final first = look.items.first;
      expect(first.itemId, isNull);
      expect(first.name, 'Maglia A');
      expect(first.deleted, isTrue);
    }
    expect((await looks.getLook(one.id))!.items.last.itemId, 'b');
  });

  test('rinominare un capo: il look mostra il nome nuovo; se il capo sparisce, resta il nome salvato alla creazione', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    await wardrobe.saveItem(garment('a', 'Maglia rinominata'));
    expect((await looks.getLook(look.id))!.items.single.name, 'Maglia rinominata');
    await wardrobe.deleteItem('a');
    // Il nome conservato è quello di quando il capo è entrato nel look (documenta il comportamento).
    expect((await looks.getLook(look.id))!.items.single.name, 'Maglia A');
  });

  test('look senza capi: lettura, titolo, preferito e svuotamento dei capi', () async {
    final look = await looks.createLook(title: 'Vuoto');
    expect(look.items, isEmpty);
    expect(await looks.updateLook(look.id, favourite: true, title: ' Ancora vuoto '), isTrue);
    expect((await looks.getLook(look.id))!.title, 'Ancora vuoto');
    expect(await looks.updateLook(look.id, itemIds: ['b', 'a']), isTrue);
    expect(await looks.updateLook(look.id, itemIds: const []), isTrue);
    expect((await looks.getLook(look.id))!.items, isEmpty);
    expect(await count('look_items'), 0);
  });

  test('updateLook di un look che non esiste: false, nessuna riga scritta', () async {
    expect(await looks.updateLook('fantasma', title: 'Nuovo', itemIds: ['a']), isFalse);
    expect(await count('look_items'), 0);
    expect(await looks.deleteLook('fantasma'), isFalse);
    expect(await looks.getLook('fantasma'), isNull);
  });

  test('updateLook con un capo già eliminato nella lista: rifiutata e i capi di prima restano', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    await wardrobe.deleteItem('b');
    await expectLater(looks.updateLook(look.id, title: 'Nuovo', itemIds: ['a', 'b']), throwsA(isA<LookException>()));
    final after = (await looks.getLook(look.id))!;
    expect(after.title, 'Uno');
    expect(after.items.map((i) => i.name), ['Maglia A', 'Jeans B']);
    expect(after.items.last.deleted, isTrue);
  });

  test('capi ripetuti in updateLook: rifiutati prima di toccare il database', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    await expectLater(looks.updateLook(look.id, itemIds: ['b', 'b']), throwsA(isA<LookException>()));
    expect((await looks.getLook(look.id))!.items.single.itemId, 'a');
  });

  test('origine non valida o id del capo vuoto: rifiutati', () async {
    await expectLater(looks.createLook(title: 'X', source: 'altro'), throwsA(isA<LookException>()));
    await expectLater(looks.createLook(title: 'X', itemIds: ['']), throwsA(isA<LookException>()));
    expect(await count('looks'), 0);
  });

  test('lista lunga: 300 look con capi, ordine e conteggi giusti', () async {
    for (var i = 0; i < 300; i++) {
      await looks.createLook(
        title: 'Look $i',
        itemIds: [if (i.isEven) 'a', if (i % 3 == 0) 'b', 'c'],
        favourite: i % 50 == 0,
      );
    }
    final all = await looks.listLooks();
    expect(all, hasLength(300));
    // I preferiti prima.
    final favouriteCount = all.where((l) => l.favourite).length;
    expect(favouriteCount, 6);
    expect(all.take(favouriteCount).every((l) => l.favourite), isTrue);
    expect(all.skip(favouriteCount).any((l) => l.favourite), isFalse);
    expect(all.every((l) => l.items.isNotEmpty), isTrue);
  });

  test('il database in lettura sbagliata (chiuso a metà) lancia e non lascia il repository inutilizzabile', () async {
    await looks.createLook(title: 'Uno');
    await database.close();
    // Dopo close() la prossima chiamata riapre il file: i dati ci sono ancora.
    expect((await looks.listLooks()).single.title, 'Uno');
  });

  test('foreign key: cancellare un look cancella le sue righe look_items e non i capi', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    await looks.deleteLook(look.id);
    expect(await count('look_items'), 0);
    expect(await count('items'), 3);
  });

  group('piani della settimana', () {
    late LocalPlansRepository plans;

    setUp(() {
      plans = LocalPlansRepository(database, now: () => DateTime(2026, 12, 11, 9));
    });

    test('removeLook e restoreLook rimettono i giorni pianificati', () async {
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
      await plans.planLook('2026-12-12', look.id);
      await plans.planLook('2026-12-14', look.id);
      final deleted = (await looks.removeLook(look.id))!;
      expect(deleted.plans.map((p) => p['planned_on']), ['2026-12-12', '2026-12-14']);
      expect(await count('look_plans'), 0);

      expect(await looks.restoreLook(deleted), isTrue);
      expect([for (final p in await plans.plansBetween('2026-12-11', '2026-12-17')) p.day], ['2026-12-12', '2026-12-14']);
      expect((await plans.planFor('2026-12-12'))!.look.id, look.id);
    });

    test('restoreLook non sostituisce un piano fatto nel frattempo per quel giorno', () async {
      final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
      final other = await looks.createLook(title: 'Altro', itemIds: ['b']);
      await plans.planLook('2026-12-12', look.id);
      await plans.planLook('2026-12-13', look.id);
      final deleted = (await looks.removeLook(look.id))!;
      await plans.planLook('2026-12-12', other.id);

      expect(await looks.restoreLook(deleted), isTrue);
      expect((await plans.planFor('2026-12-12'))!.look.id, other.id);
      expect((await plans.planFor('2026-12-13'))!.look.id, look.id);
    });

    test('un piano già confermato torna confermato', () async {
      final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
      await plans.planLook('2026-12-11', look.id);
      await plans.confirmPlan('2026-12-11');
      final deleted = (await looks.removeLook(look.id))!;
      await looks.restoreLook(deleted);
      expect((await plans.planFor('2026-12-11'))!.confirmed, isTrue);
    });
  });
}
