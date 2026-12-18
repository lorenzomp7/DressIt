// Coppie da non abbinare (tabella mismatch_rules): salvare, elencare, cancellare e «Annulla» dopo l'eliminazione
// di un capo, su un database SQLite vero (in memoria) e una cartella foto temporanea. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';
import 'memory_wardrobe.dart';

Item testItem(String id, [Map<String, dynamic> overrides = const {}]) => Item.fromJson({...itemJson(id), ...overrides});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;
  late DateTime clock;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('regole_test_');
    clock = DateTime.utc(2026, 12, 1, 9);
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path, now: () => clock);
    for (final id in ['a', 'b', 'c']) {
      await wardrobe.saveItem(testItem(id, {'name': 'Capo $id'}));
    }
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<int> count() async => (await (await database.instance).query('mismatch_rules')).length;

  test('salvare una coppia di capi: regola nuova con nomi e foto; invertita è la stessa (created false)', () async {
    final photo = File(p.join(photos.path, 'a.jpg'))..writeAsStringSync('foto sintetica');
    await wardrobe.saveItem(testItem('a', {'name': 'Capo a'}), imagePath: photo.path);

    final first = await wardrobe.saveItemMismatch('b', 'a');
    expect(first, isNotNull);
    expect(first!.created, isTrue);
    expect(first.rule.kind, 'capo');
    expect(first.rule.items.map((i) => i.id), ['a', 'b']);
    expect(first.rule.items.map((i) => i.name), ['Capo a', 'Capo b']);
    expect(first.rule.items.first.imageUrl, photo.path);
    expect(first.rule.categories, isEmpty);

    final again = await wardrobe.saveItemMismatch('a', 'b');
    expect(again!.created, isFalse);
    expect(again.rule.id, first.rule.id);
    expect(await count(), 1);
  });

  test('stesso capo due volte: ArgumentError, niente scritto; capo inesistente: null, niente scritto', () async {
    await expectLater(wardrobe.saveItemMismatch('a', 'a'), throwsArgumentError);
    expect(await wardrobe.saveItemMismatch('a', 'non-esiste'), isNull);
    expect(await wardrobe.saveItemMismatch('non-esiste', 'a'), isNull);
    expect(await count(), 0);
  });

  test('coppia di tipi: tipo normalizzato e lati ordinati; invertita è la stessa regola', () async {
    final first = await wardrobe.saveCategoryMismatch(
        const CategoryRef('shoes', ' Sandali  Alti '), const CategoryRef('outerwear', ''));
    expect(first.created, isTrue);
    expect(first.rule.kind, 'categoria');
    expect(first.rule.items, isEmpty);
    expect(first.rule.categories.map((c) => (c.category, c.subcategory)), [('outerwear', ''), ('shoes', 'sandali alti')]);

    final again = await wardrobe.saveCategoryMismatch(
        const CategoryRef('outerwear', ''), const CategoryRef('shoes', 'sandali alti'));
    expect(again.created, isFalse);
    expect(again.rule.id, first.rule.id);
    expect(await count(), 1);
  });

  test('tipi: lati uguali dopo la normalizzazione o categoria non nota: ArgumentError', () async {
    await expectLater(
        wardrobe.saveCategoryMismatch(const CategoryRef('shoes', 'Sandali'), const CategoryRef('shoes', ' sandali ')),
        throwsArgumentError);
    await expectLater(
        wardrobe.saveCategoryMismatch(const CategoryRef('cappelli', ''), const CategoryRef('shoes', '')), throwsArgumentError);
    await expectLater(
        wardrobe.saveCategoryMismatch(const CategoryRef('top', ''), const CategoryRef('', '')), throwsArgumentError);
    expect(await count(), 0);
  });

  test('elenco dalla più recente; a parità di data per id', () async {
    await wardrobe.saveItemMismatch('a', 'b');
    clock = clock.add(const Duration(minutes: 1));
    await wardrobe.saveCategoryMismatch(const CategoryRef('top', ''), const CategoryRef('shoes', ''));
    clock = clock.add(const Duration(minutes: 1));
    await wardrobe.saveItemMismatch('b', 'c');

    final rules = await wardrobe.listMismatchRules();
    expect(rules.map((r) => r.kind), ['capo', 'categoria', 'capo']);
    expect(rules.first.items.map((i) => i.id), ['b', 'c']);
    expect(rules.last.items.map((i) => i.id), ['a', 'b']);

    // Stesso istante: ordine stabile per id.
    final db = await database.instance;
    await db.update('mismatch_rules', {'created_at': '2026-12-01T00:00:00.000Z'});
    final tied = await wardrobe.listMismatchRules();
    final ids = tied.map((r) => r.id).toList();
    expect(ids, [...ids]..sort());
  });

  test('cancellare: true la prima volta, false la seconda', () async {
    final saved = (await wardrobe.saveItemMismatch('a', 'b'))!;
    expect(await wardrobe.deleteMismatchRule(saved.rule.id), isTrue);
    expect(await wardrobe.deleteMismatchRule(saved.rule.id), isFalse);
    expect(await wardrobe.listMismatchRules(), isEmpty);
  });

  test('eliminare un capo toglie le sue regole; Annulla le rimette se l\'altro capo c\'è ancora', () async {
    final ab = (await wardrobe.saveItemMismatch('a', 'b'))!.rule;
    final ac = (await wardrobe.saveItemMismatch('a', 'c'))!.rule;
    await wardrobe.saveCategoryMismatch(const CategoryRef('top', ''), const CategoryRef('shoes', ''));
    final db = await database.instance;
    final createdAtAb = (await db.query('mismatch_rules', where: 'id = ?', whereArgs: [ab.id])).single['created_at'];

    final deletedA = await wardrobe.removeItem('a');
    expect(deletedA!.mismatchRules, hasLength(2));
    expect((await wardrobe.listMismatchRules()).map((r) => r.kind), ['categoria']);

    final deletedC = await wardrobe.removeItem('c');
    await wardrobe.purgeDeleted(deletedC!);

    expect(await wardrobe.restoreItem(deletedA), isTrue);
    final rules = await wardrobe.listMismatchRules();
    expect(rules.where((r) => r.kind == 'capo').map((r) => r.id), [ab.id]);
    expect(rules.map((r) => r.id), isNot(contains(ac.id)));
    expect((await db.query('mismatch_rules', where: 'id = ?', whereArgs: [ab.id])).single['created_at'], createdAtAb);
  });

  test('MemoryWardrobe ha gli stessi metodi (salva, elenca, cancella)', () async {
    final memory = MemoryWardrobe([testItem('a'), testItem('b')]);
    final saved = await memory.saveItemMismatch('b', 'a');
    expect(saved!.created, isTrue);
    expect((await memory.saveItemMismatch('a', 'b'))!.created, isFalse);
    expect(await memory.listMismatchRules(), hasLength(1));
    expect(await memory.deleteMismatchRule(saved.rule.id), isTrue);
    expect(await memory.listMismatchRules(), isEmpty);
  });
}
