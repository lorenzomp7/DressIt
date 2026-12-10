// Conversione nome del file <-> percorso assoluto del repository (passo 6a), casi limite, su SQLite vero.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

Item testItem(String id, [Map<String, dynamic> overrides = const {}]) => Item.fromJson({...itemJson(id), ...overrides});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('conv_test_');
    repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<List<String>> storedPaths() async =>
      [for (final row in await (await database.instance).query('items', columns: ['image_path'], orderBy: 'id')) row['image_path']! as String];

  test('eliminare un capo cancella la sua foto e solo quella', () async {
    final a = File(p.join(photos.path, 'a.jpg'))..writeAsStringSync('A');
    final b = File(p.join(photos.path, 'b.jpg'))..writeAsStringSync('B');
    final other = File(p.join(photos.path, 'altro.txt'))..writeAsStringSync('X');
    await repository.saveItem(testItem('a'), imagePath: a.path);
    await repository.saveItem(testItem('b'), imagePath: b.path);

    expect(await repository.deleteItem('a'), isTrue);
    expect(a.existsSync(), isFalse);
    expect(b.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
    expect((await repository.listItems()).map((i) => i.id), ['b']);
  });

  test('capo senza foto (image_path vuoto): eliminarlo non tocca la cartella delle foto', () async {
    final keep = File(p.join(photos.path, 'resta.jpg'))..writeAsStringSync('A');
    await repository.saveItem(testItem('a'));
    expect(await repository.deleteItem('a'), isTrue);
    expect(keep.existsSync(), isTrue);
    expect(photos.existsSync(), isTrue);
  });

  test('doppia conversione: salva, rileggi, salva di nuovo, rileggi: stesso nome e stesso percorso', () async {
    final path = p.join(photos.path, 'a.jpg');
    await repository.saveItem(testItem('a'), imagePath: path);
    for (var i = 0; i < 3; i++) {
      final read = (await repository.getItem('a'))!;
      expect(read.imageUrl, path);
      await repository.saveItem(read);
      expect(await storedPaths(), ['a.jpg']);
    }
    // Anche passando dall'elenco.
    await repository.saveItem((await repository.listItems()).single.copyWith(name: 'x'));
    expect(await storedPaths(), ['a.jpg']);
  });

  test('cartella foto con barra finale o segmenti ridondanti: il capo salva comunque il solo nome', () async {
    final odd = LocalWardrobeRepository(database,
        photosDirectory: () async => '${photos.path}${p.separator}.${p.separator}');
    await odd.saveItem(testItem('a'), imagePath: p.join(photos.path, 'a.jpg'));
    expect(await storedPaths(), ['a.jpg']);
  });

  test('sottocartella della cartella foto: il percorso resta assoluto, non diventa un nome con barre', () async {
    final sub = p.join(photos.path, 'sotto', 'a.jpg');
    await repository.saveItem(testItem('a'), imagePath: sub);
    expect(await storedPaths(), [sub]);
    expect((await repository.getItem('a'))!.imageUrl, sub);
  });

  test('la cartella delle foto cambia (telefono nuovo, app spostata): il nome si risolve nella nuova', () async {
    await repository.saveItem(testItem('a'), imagePath: p.join(photos.path, 'a.jpg'));
    final moved = await Directory.systemTemp.createTemp('conv_moved_');
    addTearDown(() => moved.delete(recursive: true));
    final other = LocalWardrobeRepository(database, photosDirectory: () async => moved.path);
    expect((await other.getItem('a'))!.imageUrl, p.join(moved.path, 'a.jpg'));
  });

  test('un URL e un URI file: già nel database non vengono mai uniti alla cartella delle foto', () async {
    await repository.saveItem(testItem('u'), imagePath: 'https://example.com/a.jpg');
    await repository.saveItem(testItem('f'), imagePath: 'file:///altrove/a.jpg');
    expect((await repository.getItem('u'))!.imageUrl, 'https://example.com/a.jpg');
    expect((await repository.getItem('f'))!.imageUrl, 'file:///altrove/a.jpg');
  });

  test('nome con separatori o ".." nel database: non esce mai dalla cartella foto in cancellazione', () async {
    final outside = await Directory.systemTemp.createTemp('conv_fuori_');
    addTearDown(() => outside.delete(recursive: true));
    final victim = File(p.join(outside.path, 'v.jpg'))..writeAsStringSync('v');
    final name = p.basename(outside.path);
    // Righe scritte a mano, come se il database venisse da un backup alterato.
    final db = await database.instance;
    for (final (id, stored) in [
      ('r1', '../$name/v.jpg'),
      ('r2', 'a/../../$name/v.jpg'),
      ('r3', '..'),
      ('r4', '.'),
      ('r5', '../'),
    ]) {
      await db.insert('items', LocalWardrobeRepository.rowForTest(testItem(id), imagePath: stored));
    }
    for (final id in ['r1', 'r2', 'r3', 'r4', 'r5']) {
      expect(await repository.deleteItem(id), isTrue, reason: id);
    }
    expect(victim.existsSync(), isTrue);
    expect(photos.existsSync(), isTrue, reason: 'la cartella delle foto non si cancella con "." o ".."');
  });

  test('image_path "." non cancella la cartella delle foto con i suoi file', () async {
    final keep = File(p.join(photos.path, 'resta.jpg'))..writeAsStringSync('A');
    await repository.saveItem(testItem('a'), imagePath: '.');
    expect(await repository.deleteItem('a'), isTrue);
    expect(keep.existsSync(), isTrue);
  });

  test('una cartella con il nome del file non viene cancellata come se fosse una foto', () async {
    final dir = Directory(p.join(photos.path, 'finta.jpg'))..createSync();
    File(p.join(dir.path, 'dentro.txt')).writeAsStringSync('x');
    await repository.saveItem(testItem('a'), imagePath: p.join(photos.path, 'finta.jpg'));
    expect(await repository.deleteItem('a'), isTrue);
    expect(File(p.join(dir.path, 'dentro.txt')).existsSync(), isTrue);
  });

  test('un collegamento simbolico nella cartella foto: si toglie il link, non il file di destinazione', () async {
    final outside = await Directory.systemTemp.createTemp('conv_link_');
    addTearDown(() => outside.delete(recursive: true));
    final target = File(p.join(outside.path, 't.jpg'))..writeAsStringSync('t');
    Link(p.join(photos.path, 'l.jpg')).createSync(target.path);
    await repository.saveItem(testItem('a'), imagePath: p.join(photos.path, 'l.jpg'));
    expect(await repository.deleteItem('a'), isTrue);
    expect(target.existsSync(), isTrue);
  });

  test('eliminare due volte lo stesso capo: la seconda dice false e non cancella foto di altri', () async {
    final a = File(p.join(photos.path, 'a.jpg'))..writeAsStringSync('A');
    await repository.saveItem(testItem('a'), imagePath: a.path);
    expect(await repository.deleteItem('a'), isTrue);
    // Un altro capo prende lo stesso nome file: la seconda eliminazione di 'a' non deve toccarlo.
    final again = File(p.join(photos.path, 'a.jpg'))..writeAsStringSync('NUOVA');
    expect(await repository.deleteItem('a'), isFalse);
    expect(again.existsSync(), isTrue);
  });

  test('database vuoto: elenco vuoto, capo assente null', () async {
    expect(await repository.listItems(), isEmpty);
    expect(await repository.getItem('non-esiste'), isNull);
  });
}
