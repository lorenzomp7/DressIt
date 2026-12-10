// I look su un database SQLite vero (sqflite_common_ffi, in memoria). Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

Item garment(String id, String name) => Item.fromJson({...itemJson(id), 'name': name});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;
  late LocalLooksRepository looks;
  var minute = 0;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    minute = 0;
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('look_test_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    // Un orologio che avanza di un minuto a ogni look: l'ordine per data è sempre deciso.
    looks = LocalLooksRepository(database, now: () => DateTime.utc(2026, 12, 10, 10, minute++));
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
    await wardrobe.saveItem(garment('c', 'Scarpe C'));
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<int> count(String table) async => (await (await database.instance).query(table)).length;

  test('creare un look: titolo, origine di default e capi nell\'ordine dato', () async {
    final look = await looks.createLook(title: '  Domenica  ', itemIds: ['c', 'a', 'b']);

    expect(look.title, 'Domenica');
    expect(look.source, lookSourceManual);
    expect(look.favourite, isFalse);
    expect([for (final i in look.items) (i.itemId, i.name)], [('c', 'Scarpe C'), ('a', 'Maglia A'), ('b', 'Jeans B')]);
    final read = await looks.getLook(look.id);
    expect([for (final i in read!.items) i.itemId], ['c', 'a', 'b']);
    expect(await looks.getLook('non-esiste'), isNull);
  });

  test('un look dello stylist ha origine «stylist»; un look senza capi è valido', () async {
    final fromStylist = await looks.createLook(title: 'Proposta', itemIds: ['a'], source: lookSourceStylist);
    final empty = await looks.createLook(title: 'Vuoto');
    expect(fromStylist.source, lookSourceStylist);
    expect(empty.items, isEmpty);
    await expectLater(looks.createLook(title: 'X', source: 'altro'), throwsA(isA<LookException>()));
  });

  test('titolo vuoto, di soli spazi o oltre 80 caratteri: rifiutato, niente scritto', () async {
    for (final bad in ['', '   ', 'x' * 81]) {
      await expectLater(looks.createLook(title: bad, itemIds: ['a']), throwsA(isA<LookException>()), reason: bad);
    }
    expect(await count('looks'), 0);
    expect(await count('look_items'), 0);
    // 80 caratteri vanno bene, anche se sono emoji (si contano i caratteri, non le unità UTF-16).
    final ok = await looks.createLook(title: '😀' * 80);
    expect(ok.title.runes.length, 80);
    await expectLater(looks.createLook(title: '😀' * 81), throwsA(isA<LookException>()));
  });

  test('capo ripetuto: rifiutato e il look non viene creato', () async {
    await expectLater(looks.createLook(title: 'Doppio', itemIds: ['a', 'b', 'a']), throwsA(isA<LookException>()));
    expect(await count('looks'), 0);
  });

  test('capo inesistente: rifiutato e il look non viene creato, nemmeno a metà', () async {
    await expectLater(looks.createLook(title: 'Fantasma', itemIds: ['a', 'zzz']), throwsA(isA<LookException>()));
    expect(await count('looks'), 0);
    expect(await count('look_items'), 0);
  });

  test('un capo cancellato resta nel look con il suo nome, senza id', () async {
    final look = await looks.createLook(title: 'Con capo che sparisce', itemIds: ['a', 'b']);
    await wardrobe.saveItem(garment('a', 'Maglia A rinominata'));
    expect((await looks.getLook(look.id))!.items.first.name, 'Maglia A rinominata');

    expect(await wardrobe.deleteItem('a'), isTrue);

    final read = (await looks.getLook(look.id))!;
    expect(read.items, hasLength(2));
    expect(read.items.first.itemId, isNull);
    expect(read.items.first.deleted, isTrue);
    // Il nome è quello che il capo aveva alla creazione del look: l'ultimo salvato prima di cancellarlo non c'è più.
    expect(read.items.first.name, 'Maglia A');
    expect(read.items.last.itemId, 'b');
    expect((await looks.listLooks()).single.items.first.deleted, isTrue);
  });

  test('cancellare un look non cancella i capi', () async {
    final look = await looks.createLook(title: 'Da cancellare', itemIds: ['a', 'b']);
    expect(await looks.deleteLook(look.id), isTrue);
    expect(await looks.deleteLook(look.id), isFalse);
    expect(await looks.getLook(look.id), isNull);
    expect(await count('look_items'), 0);
    expect((await wardrobe.listItems()).map((i) => i.id), unorderedEquals(['a', 'b', 'c']));
  });

  test('i preferiti stanno in cima, poi i più recenti', () async {
    final first = await looks.createLook(title: 'Primo');
    final second = await looks.createLook(title: 'Secondo');
    final third = await looks.createLook(title: 'Terzo');
    expect((await looks.listLooks()).map((l) => l.title), ['Terzo', 'Secondo', 'Primo']);

    expect(await looks.updateLook(first.id, favourite: true), isTrue);
    expect((await looks.listLooks()).map((l) => l.title), ['Primo', 'Terzo', 'Secondo']);

    expect(await looks.updateLook(second.id, favourite: true), isTrue);
    expect((await looks.listLooks()).map((l) => l.title), ['Secondo', 'Primo', 'Terzo']);

    expect(await looks.updateLook(first.id, favourite: false), isTrue);
    expect((await looks.listLooks()).map((l) => l.title), ['Secondo', 'Terzo', 'Primo']);
    expect(third.favourite, isFalse);
  });

  test('updateLook cambia titolo, capi e ordine; i campi non passati restano', () async {
    final look = await looks.createLook(title: 'Prima', itemIds: ['a', 'b'], favourite: true);

    expect(await looks.updateLook(look.id, title: 'Dopo'), isTrue);
    var read = (await looks.getLook(look.id))!;
    expect(read.title, 'Dopo');
    expect(read.favourite, isTrue);
    expect([for (final i in read.items) i.itemId], ['a', 'b']);
    expect(read.updatedAt.compareTo(look.updatedAt), greaterThan(0));
    expect(read.createdAt, look.createdAt);

    expect(await looks.updateLook(look.id, itemIds: ['c', 'b']), isTrue);
    read = (await looks.getLook(look.id))!;
    expect([for (final i in read.items) i.itemId], ['c', 'b']);
    expect(read.title, 'Dopo');

    expect(await looks.updateLook(look.id, itemIds: []), isTrue);
    expect((await looks.getLook(look.id))!.items, isEmpty);
    expect(await looks.updateLook('non-esiste', title: 'X'), isFalse);
  });

  test('updateLook è atomica: se un capo non va, né titolo né preferito né capi cambiano', () async {
    final look = await looks.createLook(title: 'Intatto', itemIds: ['a', 'b']);

    await expectLater(
      looks.updateLook(look.id, title: 'Nuovo titolo', favourite: true, itemIds: ['c', 'zzz']),
      throwsA(isA<LookException>()),
    );
    var read = (await looks.getLook(look.id))!;
    expect(read.title, 'Intatto');
    expect(read.favourite, isFalse);
    expect([for (final i in read.items) i.itemId], ['a', 'b']);
    expect(read.updatedAt, look.updatedAt);

    await expectLater(looks.updateLook(look.id, title: 'Nuovo', itemIds: ['a', 'a']), throwsA(isA<LookException>()));
    await expectLater(looks.updateLook(look.id, title: ''), throwsA(isA<LookException>()));
    read = (await looks.getLook(look.id))!;
    expect(read.title, 'Intatto');
    expect([for (final i in read.items) i.itemId], ['a', 'b']);
  });

  test('cambiare i capi toglie quelli già eliminati, rinominare no', () async {
    final look = await looks.createLook(title: 'Misto', itemIds: ['a', 'b']);
    await wardrobe.deleteItem('a');

    await looks.updateLook(look.id, title: 'Rinominato');
    expect((await looks.getLook(look.id))!.items.map((i) => i.deleted), [true, false]);

    await looks.updateLook(look.id, itemIds: ['b', 'c']);
    expect((await looks.getLook(look.id))!.items.map((i) => i.itemId), ['b', 'c']);
  });
}
