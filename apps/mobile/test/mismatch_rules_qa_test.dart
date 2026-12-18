// Casi limite delle coppie da non abbinare (QA): tipi molto lunghi o con maiuscole, Annulla dopo una regola
// rifatta a mano, regole di tipo che non spariscono con un capo, eliminazione di un capo con più coppie.
// Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

Item testItem(String id) => Item.fromJson({...itemJson(id), 'name': 'Capo $id'});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('regole_qa_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    for (final id in ['a', 'b', 'c']) {
      await wardrobe.saveItem(testItem(id));
    }
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  test('un tipo di 60 caratteri con emoji e maiuscole si salva (accorciato a 40) e rifatto uguale è la stessa regola', () async {
    final long = 'SANDALI   ${'x' * 40} 👟👟👟 finale';
    final first = await wardrobe.saveCategoryMismatch(CategoryRef('shoes', long), CategoryRef('outerwear', ''));
    expect(first.created, isTrue);
    final stored = first.rule.categories.map((c) => c.subcategory).toList();
    expect(stored.every((s) => s.length <= 40), isTrue);
    final again = await wardrobe.saveCategoryMismatch(CategoryRef('outerwear', ''), CategoryRef('shoes', long.toLowerCase()));
    expect(again.created, isFalse);
    expect(again.rule.id, first.rule.id);
    expect(await wardrobe.listMismatchRules(), hasLength(1));
  });

  test('stessa categoria con tipi diversi è una coppia valida; stessa categoria e stesso tipo (anche con spazi) è rifiutata', () async {
    final ok = await wardrobe.saveCategoryMismatch(CategoryRef('top', 'camicia'), CategoryRef('top', 'felpa'));
    expect(ok.created, isTrue);
    expect(ok.rule.categories.map((c) => c.subcategory), ['camicia', 'felpa']);
    expect(
      () => wardrobe.saveCategoryMismatch(CategoryRef('top', ' Camicia '), CategoryRef('top', 'camicia')),
      throwsArgumentError,
    );
    expect(await wardrobe.listMismatchRules(), hasLength(1));
  });

  test('una regola di tipo non sparisce quando si elimina un capo di quel tipo e l\'Annulla non la duplica', () async {
    await wardrobe.saveCategoryMismatch(CategoryRef('top', ''), CategoryRef('shoes', ''));
    final deleted = await wardrobe.removeItem('a');
    expect(deleted!.mismatchRules, isEmpty);
    expect(await wardrobe.listMismatchRules(), hasLength(1));
    expect(await wardrobe.restoreItem(deleted), isTrue);
    expect(await wardrobe.listMismatchRules(), hasLength(1));
  });

  test('Annulla dopo che la stessa coppia è stata rifatta a mano: nessun errore e una sola regola', () async {
    final original = (await wardrobe.saveItemMismatch('a', 'b'))!;
    final deleted = await wardrobe.removeItem('a');
    expect(deleted!.mismatchRules, hasLength(1));
    // Il capo torna da un altro giro (stesso id) e l'utente rifà la regola prima dell'Annulla.
    await wardrobe.saveItem(testItem('a'));
    final remade = (await wardrobe.saveItemMismatch('b', 'a'))!;
    expect(remade.rule.id, isNot(original.rule.id));
    // L'id del capo esiste già: l'Annulla non scrive niente (false) e la regola rifatta resta unica.
    expect(await wardrobe.restoreItem(deleted), isFalse);
    expect(await wardrobe.listMismatchRules(), hasLength(1));
  });

  test('capo con due coppie: eliminarlo e annullare rimette entrambe con gli stessi id; purgeDeleted non le rimette', () async {
    final ab = (await wardrobe.saveItemMismatch('a', 'b'))!.rule;
    final ac = (await wardrobe.saveItemMismatch('c', 'a'))!.rule;
    final deleted = await wardrobe.removeItem('a');
    expect(await wardrobe.listMismatchRules(), isEmpty);
    expect(await wardrobe.restoreItem(deleted!), isTrue);
    expect((await wardrobe.listMismatchRules()).map((r) => r.id).toSet(), {ab.id, ac.id});

    final again = await wardrobe.removeItem('a');
    await wardrobe.purgeDeleted(again!);
    expect(await wardrobe.listMismatchRules(), isEmpty);
  });

  test('cancellare una regola che non esiste è false e non tocca le altre', () async {
    await wardrobe.saveItemMismatch('a', 'b');
    expect(await wardrobe.deleteMismatchRule('non-esiste'), isFalse);
    expect(await wardrobe.listMismatchRules(), hasLength(1));
  });
}
