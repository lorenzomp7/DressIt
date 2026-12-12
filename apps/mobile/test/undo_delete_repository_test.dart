// «Annulla» dopo l'eliminazione: removeItem/restoreItem/purgeDeleted/emptyPhotoTrash e removeLook/restoreLook
// su un database SQLite vero (in memoria) e una cartella foto temporanea. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

Item testItem(String id, [Map<String, dynamic> overrides = const {}]) => Item.fromJson({...itemJson(id), ...overrides});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;
  late LocalLooksRepository looks;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('annulla_test_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    looks = LocalLooksRepository(database);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<List<Map<String, Object?>>> rows(String sql, [List<Object?> args = const []]) async =>
      (await database.instance).rawQuery(sql, args);

  Directory trash() => Directory(p.join(photos.path, 'eliminati'));

  List<File> trashFiles() => trash().existsSync() ? trash().listSync().whereType<File>().toList() : [];

  /// Un capo con foto, due giorni indossati, in un look insieme a un secondo capo.
  Future<File> seed() async {
    final photo = File(p.join(photos.path, 'a.jpg'))..writeAsStringSync('foto sintetica');
    await wardrobe.saveItem(testItem('a', {'status': 'lavanderia'}), imagePath: photo.path);
    await wardrobe.saveItem(testItem('b', {'name': 'Altro capo'}));
    await wardrobe.markWorn('a', '2026-12-01');
    await wardrobe.markWorn('a', '2026-12-09');
    return photo;
  }

  test('removeItem + restoreItem: riga, giorni, look e foto tornano identici', () async {
    final photo = await seed();
    final look = await looks.createLook(title: 'Uno', itemIds: ['b', 'a']);
    final before = (await rows('SELECT * FROM items WHERE id = ?', ['a'])).single;

    final deleted = await wardrobe.removeItem('a');
    expect(deleted, isNotNull);
    expect(await wardrobe.getItem('a'), isNull);
    expect(await rows('SELECT * FROM wear_history'), isEmpty);
    expect(photo.existsSync(), isFalse);
    expect(trashFiles(), hasLength(1));
    // Il look tiene il nome e perde solo il collegamento.
    expect((await looks.getLook(look.id))!.items.map((i) => i.itemId), ['b', null]);

    expect(await wardrobe.restoreItem(deleted!), isTrue);
    expect((await rows('SELECT * FROM items WHERE id = ?', ['a'])).single, before);
    expect(await wardrobe.wearDays('a'), ['2026-12-09', '2026-12-01']);
    expect((await wardrobe.getItem('a'))!.status, itemStatusLavanderia);
    expect(photo.readAsStringSync(), 'foto sintetica');
    expect(trashFiles(), isEmpty);
    expect((await looks.getLook(look.id))!.items.map((i) => i.itemId), ['b', 'a']);
  });

  test('removeItem di un capo che non c\'è: null', () async {
    expect(await wardrobe.removeItem('manca'), isNull);
  });

  test('restoreItem: un look cambiato nel frattempo non viene toccato', () async {
    await seed();
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    final deleted = await wardrobe.removeItem('a');

    // Il look viene riscritto: ora ha solo «b», quindi il vecchio collegamento non esiste più.
    await looks.updateLook(look.id, itemIds: ['b']);
    expect(await wardrobe.restoreItem(deleted!), isTrue);
    expect((await looks.getLook(look.id))!.items.map((i) => i.itemId), ['b']);
    expect(await wardrobe.getItem('a'), isNotNull);
  });

  test('restoreItem: un look eliminato nel frattempo non dà errori', () async {
    await seed();
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    final deleted = await wardrobe.removeItem('a');
    await looks.deleteLook(look.id);

    expect(await wardrobe.restoreItem(deleted!), isTrue);
    expect(await looks.getLook(look.id), isNull);
    expect(await rows('SELECT * FROM look_items'), isEmpty);
  });

  test('restoreItem due volte: la seconda è false e non cambia nulla', () async {
    final photo = await seed();
    final deleted = await wardrobe.removeItem('a');
    expect(await wardrobe.restoreItem(deleted!), isTrue);
    expect(await wardrobe.restoreItem(deleted), isFalse);
    expect(await wardrobe.wearDays('a'), hasLength(2));
    expect(photo.existsSync(), isTrue);
    expect(trashFiles(), isEmpty);
  });

  test('restoreItem con un capo con lo stesso id già presente: false, foto di nuovo nel cestino', () async {
    await seed();
    final deleted = await wardrobe.removeItem('a');
    await wardrobe.saveItem(testItem('a', {'name': 'Nuovo'}));
    expect(await wardrobe.restoreItem(deleted!), isFalse);
    expect((await wardrobe.getItem('a'))!.name, 'Nuovo');
    expect(trashFiles(), hasLength(1));
  });

  test('foto fuori cartella, URL e file:///.. non si spostano mai', () async {
    final outside = await Directory.systemTemp.createTemp('fuori_annulla_');
    addTearDown(() => outside.delete(recursive: true));
    final photo = File(p.join(outside.path, 'b.jpg'))..writeAsStringSync('foto');
    await wardrobe.saveItem(testItem('fuori'), imagePath: photo.path);
    await wardrobe.saveItem(testItem('url'), imagePath: 'https://example.com/foto/c.jpg');
    await wardrobe.saveItem(testItem('risale'), imagePath: '../${p.basename(outside.path)}/b.jpg');
    await wardrobe.saveItem(testItem('uri'), imagePath: 'file:///${p.basename(outside.path)}/../b.jpg');

    for (final id in ['fuori', 'url', 'risale', 'uri']) {
      final deleted = await wardrobe.removeItem(id);
      expect(deleted!.trashPhotoFile, isNull, reason: id);
      await wardrobe.purgeDeleted(deleted);
    }
    expect(photo.existsSync(), isTrue);
    expect(trashFiles(), isEmpty);
  });

  test('foto mancante: il capo si elimina e si ripristina senza errori', () async {
    await wardrobe.saveItem(testItem('a'), imagePath: p.join(photos.path, 'manca.jpg'));
    final deleted = await wardrobe.removeItem('a');
    expect(deleted!.trashPhotoFile, isNull);
    expect(await wardrobe.restoreItem(deleted), isTrue);
    expect(await wardrobe.getItem('a'), isNotNull);
  });

  test('purgeDeleted cancella la foto nel cestino e dopo non si ripristina la foto', () async {
    final photo = await seed();
    final deleted = await wardrobe.removeItem('a');
    expect(trashFiles(), hasLength(1));
    await wardrobe.purgeDeleted(deleted!);
    expect(trashFiles(), isEmpty);
    expect(photo.existsSync(), isFalse);
  });

  test('deleteItem si comporta come prima: capo, storico e foto spariti, nessun file nel cestino', () async {
    final photo = await seed();
    expect(await wardrobe.deleteItem('a'), isTrue);
    expect(await wardrobe.deleteItem('a'), isFalse);
    expect(photo.existsSync(), isFalse);
    expect(trashFiles(), isEmpty);
    expect(await rows('SELECT * FROM wear_history'), isEmpty);
  });

  test('emptyPhotoTrash toglie i file del cestino ma non quelli in attesa, né le foto dei capi', () async {
    final photo = await seed();
    final pending = await wardrobe.removeItem('a');
    // Un file rimasto da una sessione precedente.
    final leftover = File(p.join(trash().path, 'vecchio.jpg'))..writeAsStringSync('x');
    // Una sottocartella non si tocca.
    final sub = Directory(p.join(trash().path, 'sotto'))..createSync();
    final other = File(p.join(photos.path, 'b.jpg'))..writeAsStringSync('foto b');

    await wardrobe.emptyPhotoTrash();
    expect(leftover.existsSync(), isFalse);
    expect(sub.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
    expect(File(pending!.trashPhotoFile!).existsSync(), isTrue);

    expect(await wardrobe.restoreItem(pending), isTrue);
    expect(photo.existsSync(), isTrue);
    // Senza cartella né errori.
    await LocalWardrobeRepository(database, photosDirectory: () async => p.join(photos.path, 'non-esiste'))
        .emptyPhotoTrash();
  });

  test('removeItem + restoreItem conservano prezzo, valuta e data d\'acquisto', () async {
    await wardrobe.saveItem(testItem('p', {'priceCents': 5990, 'currency': 'USD', 'purchasedOn': '2026-03-01'}));
    final deleted = await wardrobe.removeItem('p');
    expect(await wardrobe.restoreItem(deleted!), isTrue);
    final item = (await wardrobe.getItem('p'))!;
    expect([item.priceCents, item.currency, item.purchasedOn], [5990, 'USD', '2026-03-01']);
  });

  test('schema: versione 10', () {
    expect(LocalDatabase.version, 10);
  });

  test('removeItem + restoreItem conservano «Non propormelo per ora»', () async {
    await wardrobe.saveItem(testItem('z', {'pausedForStylist': true}));
    final deleted = await wardrobe.removeItem('z');
    expect(await wardrobe.restoreItem(deleted!), isTrue);
    expect((await wardrobe.getItem('z'))!.pausedForStylist, isTrue);
  });

  test('removeLook + restoreLook: look identico, anche con un capo eliminato nel frattempo', () async {
    await seed();
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b'], favourite: true);
    final before = (await rows('SELECT * FROM looks')).single;

    final deleted = await looks.removeLook(look.id);
    expect(deleted, isNotNull);
    expect(await looks.getLook(look.id), isNull);
    expect(await rows('SELECT * FROM look_items'), isEmpty);
    expect(await looks.removeLook(look.id), isNull);

    await wardrobe.deleteItem('a');
    expect(await looks.restoreLook(deleted!), isTrue);
    expect((await rows('SELECT * FROM looks')).single, before);
    final restored = (await looks.getLook(look.id))!;
    // «a» non esiste più: item_id NULL e nome salvato; «b» è ancora collegato.
    expect(restored.items.map((i) => i.itemId), [null, 'b']);
    expect(restored.items.map((i) => i.name), ['Maglia', 'Altro capo']);
    expect(restored.favourite, isTrue);
  });

  test('restoreLook due volte: la seconda è false', () async {
    await seed();
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    final deleted = await looks.removeLook(look.id);
    expect(await looks.restoreLook(deleted!), isTrue);
    expect(await looks.restoreLook(deleted), isFalse);
    expect(await rows('SELECT * FROM look_items'), hasLength(1));
  });
}
