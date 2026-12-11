// Il repository locale su un database SQLite vero (sqflite_common_ffi, in memoria) e una cartella foto temporanea.
// Nota: la SQLite di questi test è recente; i limiti di quella di Android 7 sono descritti in local_database.dart.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show DatabaseException, databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

/// Un capo di prova; [overrides] sostituisce i campi JSON di itemJson.
Item testItem(String id, [Map<String, dynamic> overrides = const {}]) => Item.fromJson({...itemJson(id), ...overrides});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('armadio_test_');
    repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
  });

  tearDown(() async {
    // Obbligatorio: il database in memoria resta lo stesso finché è aperto.
    await database.close();
    await photos.delete(recursive: true);
  });

  /// Tutte le righe dello storico, di qualunque capo.
  Future<int> historyRows() async => (await (await database.instance).query('wear_history')).length;

  test('salvare di nuovo un capo esistente conserva storico e data di creazione', () async {
    await repository.saveItem(testItem('a'));
    expect(await repository.markWorn('a', '2026-12-01'), isTrue);

    await repository.saveItem(testItem('a', {'name': 'Maglione rosso', 'warmth': 2, 'createdAt': '2027-01-01T00:00:00Z'}));

    expect(await repository.wearDays('a'), ['2026-12-01']);
    final saved = await repository.getItem('a');
    expect(saved!.name, 'Maglione rosso');
    expect(saved.warmth, 2);
    expect(saved.createdAt, '2026-12-01T10:00:00Z');
    expect(saved.lastWornAt, '2026-12-01');
    expect(await repository.listItems(), hasLength(1));
  });

  test("l'ultimo giorno indossato viene dallo storico, non dal capo salvato", () async {
    await repository.saveItem(testItem('a', {'lastWornAt': '2030-01-01'}));
    expect((await repository.getItem('a'))!.lastWornAt, isNull);

    await repository.markWorn('a', '2026-12-05');
    expect((await repository.getItem('a'))!.lastWornAt, '2026-12-05');
    expect((await repository.listItems()).single.lastWornAt, '2026-12-05');
  });

  test('wearCount: 0 se mai indossato; segue lo storico (markWorn, setWornOn, unmarkWorn) in getItem e listItems', () async {
    await repository.saveItem(testItem('a'));
    expect((await repository.getItem('a'))!.wearCount, 0);
    expect((await repository.listItems()).single.wearCount, 0);

    await repository.markWorn('a', '2026-12-01');
    await repository.markWorn('a', '2026-12-05');
    await repository.setWornOn('2026-12-09', add: {'a'}, remove: {});
    expect((await repository.getItem('a'))!.wearCount, 3);
    expect((await repository.listItems()).single.wearCount, 3);

    await repository.unmarkWorn('a', '2026-12-05');
    expect((await repository.getItem('a'))!.wearCount, 2);
    expect((await repository.listItems()).single.wearCount, 2);
  });

  test('wearCount viene dallo storico, non dal capo salvato; due capi sono indipendenti', () async {
    await repository.saveItem(testItem('a', {'wearCount': 99}));
    await repository.saveItem(testItem('b'));
    expect((await repository.getItem('a'))!.wearCount, 0);

    await repository.markWorn('a', '2026-12-01');
    await repository.markWorn('b', '2026-12-01');
    await repository.markWorn('b', '2026-12-02');
    final counts = {for (final i in await repository.listItems()) i.id: i.wearCount};
    expect(counts, {'a': 1, 'b': 2});

    // Salvare di nuovo con un conteggio finto non lo cambia.
    await repository.saveItem(testItem('a', {'wearCount': 99}));
    expect((await repository.getItem('a'))!.wearCount, 1);
  });

  test('lo stesso giorno si segna una volta sola', () async {
    await repository.saveItem(testItem('a'));
    expect(await repository.markWorn('a', '2026-12-09'), isTrue);
    expect(await repository.markWorn('a', '2026-12-09'), isFalse);
    expect(await repository.wearDays('a'), hasLength(1));
  });

  test("segnare un giorno precedente non cambia l'ultimo giorno indossato", () async {
    await repository.saveItem(testItem('a'));
    await repository.markWorn('a', '2026-12-09');
    await repository.markWorn('a', '2026-12-01');
    expect((await repository.getItem('a'))!.lastWornAt, '2026-12-09');
    expect(await repository.wearDays('a'), ['2026-12-09', '2026-12-01']);
  });

  test("togliere un giorno ricalcola l'ultimo giorno indossato", () async {
    await repository.saveItem(testItem('a'));
    await repository.markWorn('a', '2026-12-01');
    await repository.markWorn('a', '2026-12-09');

    expect(await repository.unmarkWorn('a', '2026-12-09'), isTrue);
    expect((await repository.getItem('a'))!.lastWornAt, '2026-12-01');

    expect(await repository.unmarkWorn('a', '2026-12-01'), isTrue);
    expect((await repository.getItem('a'))!.lastWornAt, isNull);

    expect(await repository.unmarkWorn('a', '2026-12-15'), isFalse);
  });

  test('lo stato del capo si salva e si rilegge; un capo senza stato è disponibile', () async {
    await repository.saveItem(testItem('a'));
    expect((await repository.getItem('a'))!.status, itemStatusDisponibile);

    await repository.saveItem(testItem('b', {'status': 'prestato'}));
    expect((await repository.getItem('b'))!.status, itemStatusPrestato);
    final listed = {for (final i in await repository.listItems()) i.id: i.status};
    expect(listed, {'a': itemStatusDisponibile, 'b': itemStatusPrestato});
  });

  test('salvare con copyWith (nome) conserva lo stato; cambiare lo stato conserva il resto; markWorn non lo tocca', () async {
    await repository.saveItem(testItem('a', {'status': 'lavanderia'}));
    final saved = (await repository.getItem('a'))!;

    await repository.saveItem(saved.copyWith(name: 'Maglione rosso'));
    var reread = (await repository.getItem('a'))!;
    expect(reread.name, 'Maglione rosso');
    expect(reread.status, itemStatusLavanderia);

    await repository.markWorn('a', '2026-12-09');
    reread = (await repository.getItem('a'))!;
    expect(reread.status, itemStatusLavanderia);
    expect(reread.lastWornAt, '2026-12-09');

    await repository.saveItem(reread.copyWith(status: itemStatusArchiviato));
    reread = (await repository.getItem('a'))!;
    expect(reread.status, itemStatusArchiviato);
    expect(reread.name, 'Maglione rosso');
    expect(reread.createdAt, '2026-12-01T10:00:00Z');
    expect(await repository.wearDays('a'), ['2026-12-09']);
  });

  test('prezzo 6000 e 4 giorni diversi: costo per utilizzo 1500; risalvare con null scrive NULL; il nome conserva prezzo e storico',
      () async {
    await repository.saveItem(testItem('a', {'priceCents': 6000, 'purchasedOn': '2026-03-01'}));
    for (final day in ['2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04']) {
      await repository.markWorn('a', day);
    }
    var item = (await repository.getItem('a'))!;
    expect(item.costPerWearCents, 1500);
    expect(item.currency, 'EUR');
    expect(item.purchasedOn, '2026-03-01');

    await repository.saveItem(item.copyWith(name: 'Maglione rosso'));
    item = (await repository.getItem('a'))!;
    expect(item.name, 'Maglione rosso');
    expect(item.priceCents, 6000);
    expect(item.wearCount, 4);

    await repository.saveItem(item.withPurchase(priceCents: null, purchasedOn: null));
    final row = (await (await database.instance).query('items')).single;
    expect(row['price_cents'], isNull);
    expect(row['purchased_on'], isNull);
    expect(row['currency'], 'EUR');
    item = (await repository.getItem('a'))!;
    expect(item.priceCents, isNull);
    expect(item.costPerWearCents, isNull);
    expect(item.wearCount, 4);
  });

  test('un capo inesistente non si segna, non si toglie e non si cancella', () async {
    expect(await repository.markWorn('manca', '2026-12-09'), isFalse);
    expect(await repository.unmarkWorn('manca', '2026-12-09'), isFalse);
    expect(await repository.deleteItem('manca'), isFalse);
    expect(await historyRows(), 0);
    expect(await repository.listItems(), isEmpty);
  });

  test('la chiave dello storico rifiuta un giorno duplicato anche con un INSERT diretto', () async {
    await repository.saveItem(testItem('a'));
    final db = await database.instance;
    await db.insert('wear_history', {'item_id': 'a', 'worn_on': '2026-12-09'});
    await expectLater(
        db.insert('wear_history', {'item_id': 'a', 'worn_on': '2026-12-09'}), throwsA(isA<DatabaseException>()));
    expect(await historyRows(), 1);
  });

  test('i giorni non validi sono rifiutati', () async {
    await repository.saveItem(testItem('a'));
    const invalid = [
      '2026-02-30',
      '2026-13-01',
      '2026-00-10',
      '2026-1-01',
      '26-01-01',
      '2026-12-09T00:00:00',
      ' 2026-12-09',
      '2026-12-09\n',
      '',
    ];
    for (final day in invalid) {
      await expectLater(repository.markWorn('a', day), throwsArgumentError, reason: day);
      await expectLater(repository.unmarkWorn('a', day), throwsArgumentError, reason: day);
    }
    expect(await historyRows(), 0);
  });

  test('setWornOn aggiunge e toglie in una volta; wornOn e lastWornAt restano coerenti', () async {
    await repository.saveItem(testItem('a'));
    await repository.saveItem(testItem('b'));
    await repository.saveItem(testItem('c'));
    await repository.markWorn('b', '2026-12-11');
    await repository.markWorn('b', '2026-12-01');

    final result = await repository.setWornOn('2026-12-11', add: {'a', 'c'}, remove: {'b'});
    expect(result, (added: 2, removed: 1));
    expect(await repository.wornOn('2026-12-11'), {'a', 'c'});
    expect((await repository.getItem('a'))!.lastWornAt, '2026-12-11');
    expect((await repository.getItem('b'))!.lastWornAt, '2026-12-01');
    expect(await repository.wearDays('b'), ['2026-12-01']);
  });

  test('setWornOn è idempotente e ignora gli id inesistenti', () async {
    await repository.saveItem(testItem('a'));
    expect(await repository.setWornOn('2026-12-11', add: {'a', 'manca'}, remove: {'altro'}), (added: 1, removed: 0));
    expect(await repository.setWornOn('2026-12-11', add: {'a', 'manca'}, remove: {'altro'}), (added: 0, removed: 0));
    expect(await repository.wornOn('2026-12-11'), {'a'});
    expect(await historyRows(), 1);
    expect(await repository.wornOn('2026-12-12'), isEmpty);
  });

  test('setWornOn e wornOn con un giorno non valido lanciano ArgumentError senza scrivere', () async {
    await repository.saveItem(testItem('a'));
    for (final day in ['2026-02-30', '2026-1-01', '', '2026-12-09T00:00:00']) {
      await expectLater(repository.setWornOn(day, add: {'a'}, remove: {}), throwsArgumentError, reason: day);
      await expectLater(repository.wornOn(day), throwsArgumentError, reason: day);
    }
    expect(await historyRows(), 0);
  });

  test('setWornOn non tocca updated_at né lo stato del capo', () async {
    await repository.saveItem(testItem('a', {'status': 'lavanderia'}));
    final db = await database.instance;
    await db.update('items', {'updated_at': '2020-01-01T00:00:00.000Z'}, where: 'id = ?', whereArgs: ['a']);

    await repository.setWornOn('2026-12-11', add: {'a'}, remove: {});
    await repository.setWornOn('2026-12-11', add: {}, remove: {'a'});
    await repository.setWornOn('2026-12-11', add: {'a'}, remove: {});

    final row = (await db.query('items', where: 'id = ?', whereArgs: ['a'])).single;
    expect(row['updated_at'], '2020-01-01T00:00:00.000Z');
    expect(row['status'], itemStatusLavanderia);
  });

  test('i giorni segnati con setWornOn si cancellano con il capo', () async {
    await repository.saveItem(testItem('a'));
    await repository.setWornOn('2026-12-11', add: {'a'}, remove: {});
    expect(await repository.deleteItem('a'), isTrue);
    expect(await historyRows(), 0);
    expect(await repository.wornOn('2026-12-11'), isEmpty);
  });

  test('cancellare un capo cancella storico e foto nella cartella delle foto', () async {
    final photo = File(p.join(photos.path, 'a.jpg'))..writeAsStringSync('foto');
    await repository.saveItem(testItem('a'), imagePath: photo.path);
    await repository.markWorn('a', '2026-12-09');

    expect(await repository.deleteItem('a'), isTrue);
    expect(photo.existsSync(), isFalse);
    expect(await repository.getItem('a'), isNull);
    expect(await historyRows(), 0);
  });

  test('una foto già mancante non impedisce la cancellazione del capo', () async {
    await repository.saveItem(testItem('a'), imagePath: p.join(photos.path, 'manca.jpg'));
    expect(await repository.deleteItem('a'), isTrue);
    expect(await repository.getItem('a'), isNull);
  });

  test('foto fuori dalla cartella e URL remoti non si toccano', () async {
    final outside = await Directory.systemTemp.createTemp('fuori_test_');
    addTearDown(() => outside.delete(recursive: true));
    final photo = File(p.join(outside.path, 'b.jpg'))..writeAsStringSync('foto');

    await repository.saveItem(testItem('fuori'), imagePath: photo.path);
    // Lo stesso file raggiunto risalendo dalla cartella delle foto.
    await repository.saveItem(testItem('risale'),
        imagePath: p.join(photos.path, '..', p.basename(outside.path), 'b.jpg'));
    await repository.saveItem(testItem('url'), imagePath: 'https://example.com/foto/c.jpg');

    expect(await repository.deleteItem('fuori'), isTrue);
    expect(await repository.deleteItem('risale'), isTrue);
    expect(await repository.deleteItem('url'), isTrue);
    expect(photo.existsSync(), isTrue);
    expect(await repository.listItems(), isEmpty);
  });

  test('una foto indicata come URI file:// nella cartella delle foto si cancella', () async {
    final photo = File(p.join(photos.path, 'uri.jpg'))..writeAsStringSync('foto');
    await repository.saveItem(testItem('a'), imagePath: Uri.file(photo.path).toString());

    expect(await repository.deleteItem('a'), isTrue);
    expect(photo.existsSync(), isFalse);
    expect(await repository.getItem('a'), isNull);
  });

  test('un nome di file è la foto nella cartella delle foto e si cancella con il capo', () async {
    final photo = File(p.join(photos.path, 'relativa.jpg'))..writeAsStringSync('foto');
    await repository.saveItem(testItem('a'), imagePath: 'relativa.jpg');

    expect(await repository.deleteItem('a'), isTrue);
    expect(photo.existsSync(), isFalse);
    expect(await repository.getItem('a'), isNull);
  });

  test('un nome di file che risale la cartella non cancella nulla', () async {
    final outside = await Directory.systemTemp.createTemp('fuori_test_');
    addTearDown(() => outside.delete(recursive: true));
    final photo = File(p.join(outside.path, 'b.jpg'))..writeAsStringSync('foto');
    await repository.saveItem(testItem('a'), imagePath: '../${p.basename(outside.path)}/b.jpg');

    expect(await repository.deleteItem('a'), isTrue);
    expect(photo.existsSync(), isTrue);
  });

  test('nel database resta solo il nome del file; in lettura torna il percorso assoluto', () async {
    final photo = p.join(photos.path, 'a.jpg');
    await repository.saveItem(testItem('a'), imagePath: photo);

    final rows = await (await database.instance).query('items', columns: ['image_path']);
    expect(rows.single['image_path'], 'a.jpg');
    expect((await repository.getItem('a'))!.imageUrl, photo);
    expect((await repository.listItems()).single.imageUrl, photo);
  });

  test('salvare di nuovo un capo letto dal repository tiene il nome del file', () async {
    await repository.saveItem(testItem('a'), imagePath: p.join(photos.path, 'a.jpg'));
    final read = (await repository.getItem('a'))!;

    await repository.saveItem(read.copyWith(name: 'Nuovo nome'));

    final rows = await (await database.instance).query('items', columns: ['image_path', 'name']);
    expect(rows.single['image_path'], 'a.jpg');
    expect(rows.single['name'], 'Nuovo nome');
  });

  test('percorsi assoluti fuori cartella, URL e capi senza foto restano come sono', () async {
    final outside = p.join(Directory.systemTemp.path, 'altrove', 'b.jpg');
    await repository.saveItem(testItem('fuori'), imagePath: outside);
    await repository.saveItem(testItem('url'), imagePath: 'https://example.com/foto/c.jpg');
    await repository.saveItem(testItem('senza'));

    expect((await repository.getItem('fuori'))!.imageUrl, outside);
    expect((await repository.getItem('url'))!.imageUrl, 'https://example.com/foto/c.jpg');
    expect((await repository.getItem('senza'))!.imageUrl, '');
  });

  test('due chiamate insieme a instance aprono lo stesso database una volta sola', () async {
    final fresh = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    addTearDown(fresh.close);
    final both = await Future.wait([fresh.instance, fresh.instance]);
    expect(identical(both[0], both[1]), isTrue);
    expect(identical(await fresh.instance, both[0]), isTrue);
  });

  test('un capo salvato su file resta dopo aver chiuso e riaperto il database', () async {
    final dir = await Directory.systemTemp.createTemp('db_test_');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'dressit.db');

    final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    await LocalWardrobeRepository(first, photosDirectory: () async => photos.path)
        .saveItem(testItem('a', {'name': 'Maglia'}), imagePath: p.join(photos.path, 'a.jpg'));
    await first.close();

    final second = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(second.close);
    final item = await LocalWardrobeRepository(second, photosDirectory: () async => photos.path).getItem('a');
    expect(item, isNotNull);
    expect(item!.name, 'Maglia');
    expect(item.imageUrl, p.join(photos.path, 'a.jpg'));
  });

  test('un URI file: che non diventa un percorso non fa fallire la cancellazione', () async {
    // %2F è una «/» dentro un nome di file: uri.toFilePath() lancia UnsupportedError.
    await repository.saveItem(testItem('a'), imagePath: '${Uri.directory(photos.path)}a%2Fb.jpg');

    expect(await repository.deleteItem('a'), isTrue);
    expect(await repository.getItem('a'), isNull);
  });
}
