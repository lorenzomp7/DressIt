// «Annulla» dopo l'eliminazione, casi limite sul database SQLite vero (in memoria) e una cartella foto
// temporanea: riavvio con foto nel cestino, ripristino fallito, cestino non creabile, collegamenti simbolici,
// più eliminazioni ravvicinate, look con capi già scollegati. Dati sintetici.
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
    photos = await Directory.systemTemp.createTemp('annulla_edge_');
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

  File photo(String name, [String content = 'foto sintetica']) =>
      File(p.join(photos.path, name))..writeAsStringSync(content);

  test('riavvio con la foto nel cestino: si svuota, e un vecchio «Annulla» rimette il capo senza lanciare', () async {
    await wardrobe.saveItem(testItem('a'), imagePath: photo('a.jpg').path);
    final deleted = await wardrobe.removeItem('a');
    expect(trashFiles(), hasLength(1));

    // Nuova sessione: un repository nuovo non conosce le eliminazioni in attesa.
    final restarted = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    await restarted.emptyPhotoTrash();
    expect(trashFiles(), isEmpty);

    // Il capo (dati) torna comunque; la foto non c'è più e non è un errore.
    expect(await restarted.restoreItem(deleted!), isTrue);
    final back = await restarted.getItem('a');
    expect(back, isNotNull);
    expect(File(back!.imageUrl).existsSync(), isFalse);
    expect(trashFiles(), isEmpty);
  });

  test('riavvio: l\'armadio senza il capo eliminato non ha righe orfane', () async {
    await wardrobe.saveItem(testItem('a'), imagePath: photo('a.jpg').path);
    await wardrobe.markWorn('a', '2026-12-01');
    await looks.createLook(title: 'Uno', itemIds: ['a']);
    await wardrobe.removeItem('a');
    await wardrobe.emptyPhotoTrash();
    // In attesa il file del cestino resta; il database non ha righe del capo.
    expect(await rows('SELECT * FROM items'), isEmpty);
    expect(await rows('SELECT * FROM wear_history'), isEmpty);
    expect((await rows('SELECT item_id, item_name FROM look_items')).single['item_id'], isNull);
    expect(trashFiles(), hasLength(1));
  });

  test('ripristino fallito: nessuna riga scritta e la foto torna nel cestino', () async {
    final file = photo('a.jpg');
    await wardrobe.saveItem(testItem('a'), imagePath: file.path);
    await wardrobe.markWorn('a', '2026-12-01');
    final deleted = (await wardrobe.removeItem('a'))!;

    // Riga rovinata: name NULL viola NOT NULL e la transazione si annulla.
    final broken = DeletedItem(
      row: {...deleted.row, 'name': null},
      wearDays: deleted.wearDays,
      lookLinks: deleted.lookLinks,
      originalPhotoFile: deleted.originalPhotoFile,
      trashPhotoFile: deleted.trashPhotoFile,
    );
    await expectLater(wardrobe.restoreItem(broken), throwsA(anything));
    expect(await rows('SELECT * FROM items'), isEmpty);
    expect(await rows('SELECT * FROM wear_history'), isEmpty);
    expect(file.existsSync(), isFalse);
    expect(File(deleted.trashPhotoFile!).existsSync(), isTrue);

    // Con la riga buona si può ancora ripristinare.
    expect(await wardrobe.restoreItem(deleted), isTrue);
    expect(file.readAsStringSync(), 'foto sintetica');
    expect(await wardrobe.wearDays('a'), ['2026-12-01']);
  });

  test('cestino non creabile (c\'è un file con quel nome): il capo si elimina, la foto resta dov\'è', () async {
    File(p.join(photos.path, 'eliminati')).writeAsStringSync('non sono una cartella');
    final file = photo('a.jpg');
    await wardrobe.saveItem(testItem('a'), imagePath: file.path);

    final deleted = (await wardrobe.removeItem('a'))!;
    expect(deleted.trashPhotoFile, isNull);
    expect(file.existsSync(), isTrue);
    expect(await wardrobe.getItem('a'), isNull);

    // Annulla: capo di nuovo lì, foto intatta.
    expect(await wardrobe.restoreItem(deleted), isTrue);
    expect((await wardrobe.getItem('a'))!.imageUrl, file.path);
    expect(file.existsSync(), isTrue);

    // Eliminazione confermata: la foto originale si cancella con le regole di sempre.
    final again = (await wardrobe.removeItem('a'))!;
    await wardrobe.purgeDeleted(again);
    expect(file.existsSync(), isFalse);
  });

  test('foto che è un collegamento simbolico verso fuori: il file di fuori non si tocca', () async {
    final outside = await Directory.systemTemp.createTemp('fuori_edge_');
    addTearDown(() => outside.delete(recursive: true));
    final target = File(p.join(outside.path, 'esterna.jpg'))..writeAsStringSync('dato altrui');
    final link = Link(p.join(photos.path, 'l.jpg'))..createSync(target.path);
    await wardrobe.saveItem(testItem('a'), imagePath: link.path);

    final deleted = (await wardrobe.removeItem('a'))!;
    await wardrobe.purgeDeleted(deleted);
    expect(target.readAsStringSync(), 'dato altrui');

    final link2 = Link(p.join(photos.path, 'm.jpg'))..createSync(target.path);
    await wardrobe.saveItem(testItem('b'), imagePath: link2.path);
    final second = (await wardrobe.removeItem('b'))!;
    expect(await wardrobe.restoreItem(second), isTrue);
    expect(target.readAsStringSync(), 'dato altrui');
  });

  test('foto in una sottocartella o con nome strano: resta dentro la cartella e si ripristina', () async {
    final sub = Directory(p.join(photos.path, 'sotto'))..createSync();
    final file = File(p.join(sub.path, 'a b.jpg'))..writeAsStringSync('x');
    await wardrobe.saveItem(testItem('a'), imagePath: file.path);
    final deleted = (await wardrobe.removeItem('a'))!;
    expect(p.isWithin(photos.path, deleted.trashPhotoFile!), isTrue);
    expect(await wardrobe.restoreItem(deleted), isTrue);
    expect(file.readAsStringSync(), 'x');
  });

  test('due capi eliminati di fila: ognuno si ripristina con la sua foto, in qualunque ordine', () async {
    final a = photo('a.jpg', 'foto A');
    final b = photo('b.jpg', 'foto B');
    await wardrobe.saveItem(testItem('a'), imagePath: a.path);
    await wardrobe.saveItem(testItem('b'), imagePath: b.path);
    final da = (await wardrobe.removeItem('a'))!;
    final db = (await wardrobe.removeItem('b'))!;
    expect(da.trashPhotoFile, isNot(db.trashPhotoFile));
    expect(trashFiles(), hasLength(2));

    await wardrobe.purgeDeleted(da);
    expect(trashFiles(), hasLength(1));
    expect(await wardrobe.restoreItem(db), isTrue);
    expect(b.readAsStringSync(), 'foto B');
    expect(a.existsSync(), isFalse);
    expect(trashFiles(), isEmpty);
    // Fuori tempo i dati tornano, la foto no.
    expect(await wardrobe.restoreItem(da), isTrue);
    expect(a.existsSync(), isFalse);
  });

  test('purgeDeleted due volte o con foto già sparita non lancia', () async {
    await wardrobe.saveItem(testItem('a'), imagePath: photo('a.jpg').path);
    final deleted = (await wardrobe.removeItem('a'))!;
    File(deleted.trashPhotoFile!).deleteSync();
    await wardrobe.purgeDeleted(deleted);
    await wardrobe.purgeDeleted(deleted);
  });

  test('capo archiviato: eliminare e annullare conserva la riga identica (stato compreso)', () async {
    await wardrobe.saveItem(testItem('a', {'status': 'archiviato'}), imagePath: photo('a.jpg').path);
    final before = (await rows('SELECT * FROM items')).single;
    final deleted = (await wardrobe.removeItem('a'))!;
    await wardrobe.restoreItem(deleted);
    expect((await rows('SELECT * FROM items')).single, before);
  });

  test('armadio vuoto: removeItem/removeLook null, emptyPhotoTrash non fa nulla', () async {
    expect(await wardrobe.removeItem('x'), isNull);
    expect(await looks.removeLook('x'), isNull);
    await wardrobe.emptyPhotoTrash();
    expect(trash().existsSync(), isFalse);
  });

  test('look: un capo già scollegato prima dell\'eliminazione resta scollegato dopo l\'annulla', () async {
    await wardrobe.saveItem(testItem('a'));
    await wardrobe.saveItem(testItem('b', {'name': 'Altro'}));
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    await wardrobe.deleteItem('a');
    final deleted = (await looks.removeLook(look.id))!;
    expect(await looks.restoreLook(deleted), isTrue);
    final restored = (await looks.getLook(look.id))!;
    expect(restored.items.map((i) => i.itemId), [null, 'b']);
    expect(restored.items.map((i) => i.name), ['Maglia', 'Altro']);
  });

  test('look: eliminare un capo del look, poi il look, poi annullare il look: il look torna con il capo scollegato',
      () async {
    await wardrobe.saveItem(testItem('a'));
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    final gone = (await wardrobe.removeItem('a'))!;
    final deleted = (await looks.removeLook(look.id))!;
    expect(await looks.restoreLook(deleted), isTrue);
    expect((await looks.getLook(look.id))!.items.single.itemId, isNull);
    // Poi anche il capo torna e si ricollega al look.
    expect(await wardrobe.restoreItem(gone), isTrue);
    expect((await looks.getLook(look.id))!.items.single.itemId, 'a');
  });

  test('restoreLook con una riga rovinata: niente a metà, nessun look scritto', () async {
    await wardrobe.saveItem(testItem('a'));
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    final deleted = (await looks.removeLook(look.id))!;
    final broken = DeletedLook(row: deleted.row, items: [
      {...deleted.items.first, 'item_name': null},
    ]);
    await expectLater(looks.restoreLook(broken), throwsA(anything));
    expect(await rows('SELECT * FROM looks'), isEmpty);
    expect(await rows('SELECT * FROM look_items'), isEmpty);
    expect(await looks.restoreLook(deleted), isTrue);
  });
}
