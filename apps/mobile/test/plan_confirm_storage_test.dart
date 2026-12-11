// «Confermo» su un database vero: il piano di oggi con un look di 2 capi; confermare due volte (anche dopo
// un fallimento a metà) non crea doppioni nello storico. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';
import 'package:dressit/storage/local_plans_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';

Item garment(String id, String name) => Item.fromJson({...itemJson(id), 'name': name});

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;
  late LocalPlansRepository plans;
  late Look look;
  const today = '2026-12-11';

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('piano_conferma_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    final looks = LocalLooksRepository(database);
    plans = LocalPlansRepository(database, now: () => DateTime(2026, 12, 11, 9));
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
    look = await looks.createLook(title: 'Look di oggi', itemIds: ['a', 'b']);
    await plans.planLook(today, look.id);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<int> historyRows() async => (await (await database.instance).query('wear_history')).length;

  Future<void> confirm() async {
    final plan = (await plans.planFor(today))!;
    await wardrobe.setWornOn(today, add: {for (final i in plan.look.items) i.itemId!}, remove: const {});
    await plans.confirmPlan(today);
  }

  test('conferma due volte: 2 righe nello storico, un utilizzo per capo', () async {
    await confirm();
    await confirm();
    expect(await historyRows(), 2);
    expect((await wardrobe.getItem('a'))!.wearCount, 1);
    expect((await wardrobe.getItem('b'))!.wearCount, 1);
    expect((await plans.planFor(today))!.confirmed, isTrue);
  });

  test('fallimento dopo lo storico e prima del piano: riprovare non crea doppioni', () async {
    final plan = (await plans.planFor(today))!;
    await wardrobe.setWornOn(today, add: {for (final i in plan.look.items) i.itemId!}, remove: const {});
    // Il piano non è stato confermato: lo storico c'è già.
    expect((await plans.planFor(today))!.confirmed, isFalse);
    await confirm();
    expect(await historyRows(), 2);
    expect((await wardrobe.getItem('a'))!.wearCount, 1);
    expect((await plans.planFor(today))!.confirmed, isTrue);
  });

  test('un capo già segnato oggi a mano non viene tolto né duplicato', () async {
    await wardrobe.setWornOn(today, add: {'a'}, remove: const {});
    await confirm();
    expect(await historyRows(), 2);
    expect(await wardrobe.wornOn(today), {'a', 'b'});
  });

  test('un piano non confermato non è un utilizzo', () async {
    expect(await historyRows(), 0);
    expect((await wardrobe.getItem('a'))!.wearCount, 0);
  });
}
