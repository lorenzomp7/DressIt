// La lista dei desideri su un database SQLite vero (sqflite_common_ffi, in memoria). Dati sintetici.
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wishlist_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

void main() {
  late LocalDatabase database;
  late LocalWishlistRepository wishlist;
  late DateTime clock;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    clock = DateTime(2026, 12, 10, 9);
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    wishlist = LocalWishlistRepository(database, now: () => clock);
  });

  tearDown(() => database.close());

  test('senza suggerimenti la lista è vuota', () async {
    expect(await wishlist.list(), isEmpty);
  });

  test('due suggerimenti uguali: un solo elemento con conteggio 2', () async {
    await wishlist.recordMissing(['top']);
    await wishlist.recordMissing(['top']);
    final list = await wishlist.list();
    expect(list.length, 1);
    expect(list.single.category, 'top');
    expect(list.single.timesSuggested, 2);
  });

  test('sopra e sotto insieme: due elementi, ognuno con conteggio 1', () async {
    await wishlist.recordMissing(['top', 'bottom']);
    final list = await wishlist.list();
    expect({for (final e in list) e.category: e.timesSuggested}, {'top': 1, 'bottom': 1});
  });

  test('il primo giorno resta, l\'ultimo si aggiorna', () async {
    await wishlist.recordMissing(['top']);
    clock = DateTime(2026, 12, 12, 18);
    await wishlist.recordMissing(['top']);
    final entry = (await wishlist.list()).single;
    expect(entry.firstSuggestedOn, '2026-12-10');
    expect(entry.lastSuggestedOn, '2026-12-12');
    expect(entry.timesSuggested, 2);
  });

  test('l\'ordine: più suggerito, poi ultima volta più recente, poi categoria', () async {
    await wishlist.recordMissing(['bottom']);
    clock = DateTime(2026, 12, 11, 9);
    await wishlist.recordMissing(['shoes']);
    await wishlist.recordMissing(['bag']);
    await wishlist.recordMissing(['top']);
    await wishlist.recordMissing(['top']);
    // top 2; bag, shoes e bottom 1: bag e shoes ultimo giorno 11 (per categoria bag prima), bottom giorno 10.
    expect([for (final e in await wishlist.list()) e.category], ['top', 'bag', 'shoes', 'bottom']);
  });

  test('i duplicati nella stessa chiamata contano una volta', () async {
    await wishlist.recordMissing(['top', 'top', 'top']);
    expect((await wishlist.list()).single.timesSuggested, 1);
  });

  test('una lista vuota non scrive niente', () async {
    await wishlist.recordMissing([]);
    expect(await wishlist.list(), isEmpty);
  });

  test('una categoria sconosciuta lancia e non scrive nemmeno le altre', () async {
    await expectLater(wishlist.recordMissing(['top', 'cappelli']), throwsA(isA<WishlistException>()));
    expect(await wishlist.list(), isEmpty);
  });

  test('remove: true se c\'era, false se no; poi si riparte da 1', () async {
    await wishlist.recordMissing(['top']);
    await wishlist.recordMissing(['top']);
    expect(await wishlist.remove('top'), isTrue);
    expect(await wishlist.remove('top'), isFalse);
    expect(await wishlist.remove('bag'), isFalse);
    expect(await wishlist.list(), isEmpty);

    clock = DateTime(2026, 12, 14, 9);
    await wishlist.recordMissing(['top']);
    final entry = (await wishlist.list()).single;
    expect(entry.timesSuggested, 1);
    expect(entry.firstSuggestedOn, '2026-12-14');
  });
}
