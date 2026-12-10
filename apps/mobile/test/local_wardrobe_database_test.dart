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

  test('un percorso relativo non cancella nulla', () async {
    final photo = File(p.join(photos.path, 'relativa.jpg'))..writeAsStringSync('foto');
    await repository.saveItem(testItem('a'), imagePath: 'relativa.jpg');

    expect(await repository.deleteItem('a'), isTrue);
    expect(photo.existsSync(), isTrue);
    expect(await repository.getItem('a'), isNull);
  });

  test('un URI file: che non diventa un percorso non fa fallire la cancellazione', () async {
    // %2F è una «/» dentro un nome di file: uri.toFilePath() lancia UnsupportedError.
    await repository.saveItem(testItem('a'), imagePath: '${Uri.directory(photos.path)}a%2Fb.jpg');

    expect(await repository.deleteItem('a'), isTrue);
    expect(await repository.getItem('a'), isNull);
  });
}
