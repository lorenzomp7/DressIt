// Punto 21, casi limite del database vero (SQLite): mezzanotte, capo eliminato, look cancellato e storico,
// conferme in parallelo. Dati sintetici.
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
  late LocalLooksRepository looks;
  late LocalPlansRepository plans;
  late Look look;
  var clock = DateTime(2026, 12, 11, 9);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    clock = DateTime(2026, 12, 11, 9);
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('piano_qa_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    looks = LocalLooksRepository(database);
    plans = LocalPlansRepository(database, now: () => clock);
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
    look = await looks.createLook(title: 'Look QA', itemIds: ['a', 'b']);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<int> count(String table) async => (await (await database.instance).query(table)).length;

  test('mezzanotte: il giorno appena passato non si pianifica più e oggi+7 diventa pianificabile', () async {
    clock = DateTime(2026, 12, 11, 23, 59);
    await plans.planLook('2026-12-11', look.id);
    await expectLater(plans.planLook('2026-12-18', look.id), throwsA(isA<PlanException>()));

    clock = DateTime(2026, 12, 12, 0, 1);
    await expectLater(plans.planLook('2026-12-11', look.id), throwsA(isA<PlanException>()));
    expect(await plans.planLook('2026-12-18', look.id), isNull);
    // Il piano del giorno passato resta leggibile ma non è più «oggi».
    expect((await plans.planFor('2026-12-11'))!.look.id, look.id);
  });

  test('mezzanotte: un giorno futuro non si conferma; domani diventa «oggi» e si conferma', () async {
    clock = DateTime(2026, 12, 11, 23, 59);
    await plans.planLook('2026-12-12', look.id);
    await expectLater(plans.confirmPlan('2026-12-12'), throwsA(isA<PlanException>()));
    clock = DateTime(2026, 12, 12, 0, 0);
    expect(await plans.confirmPlan('2026-12-12'), isTrue);
  });

  test('capo eliminato: il piano resta, il capo risulta eliminato e la conferma scrive solo i capi rimasti', () async {
    await plans.planLook('2026-12-11', look.id);
    expect(await wardrobe.deleteItem('a'), isTrue);

    final plan = (await plans.planFor('2026-12-11'))!;
    expect([for (final i in plan.look.items) (i.name, i.deleted)], [('Maglia A', true), ('Jeans B', false)]);

    final ids = {for (final i in plan.look.items) if (!i.deleted) i.itemId!};
    await wardrobe.setWornOn('2026-12-11', add: ids, remove: const {});
    await plans.confirmPlan('2026-12-11');
    expect(await wardrobe.wornOn('2026-12-11'), {'b'});
    expect(await count('wear_history'), 1);
  });

  test('un look con tutti i capi eliminati si pianifica e si legge senza errori', () async {
    await wardrobe.deleteItem('a');
    await wardrobe.deleteItem('b');
    await plans.planLook('2026-12-12', look.id);
    final plan = (await plans.planFor('2026-12-12'))!;
    expect(plan.look.items.every((i) => i.deleted), isTrue);
  });

  test('cancellare un look confermato toglie il piano ma non lo storico dei capi', () async {
    await plans.planLook('2026-12-11', look.id);
    await wardrobe.setWornOn('2026-12-11', add: {'a', 'b'}, remove: const {});
    await plans.confirmPlan('2026-12-11');

    await looks.deleteLook(look.id);

    expect(await count('look_plans'), 0);
    expect(await count('wear_history'), 2);
    expect(await wardrobe.wornOn('2026-12-11'), {'a', 'b'});
    expect((await wardrobe.getItem('a'))!.wearCount, 1);
  });

  test('undo dell\'eliminazione di un look confermato: piano di nuovo lì, storico senza doppioni', () async {
    await plans.planLook('2026-12-11', look.id);
    await wardrobe.setWornOn('2026-12-11', add: {'a', 'b'}, remove: const {});
    await plans.confirmPlan('2026-12-11');
    final deleted = (await looks.removeLook(look.id))!;
    expect(await looks.restoreLook(deleted), isTrue);
    // Un secondo restore (doppio tocco su «Annulla») non crea nulla di nuovo.
    await looks.restoreLook(deleted);

    final plan = (await plans.planFor('2026-12-11'))!;
    expect(plan.confirmed, isTrue);
    expect(await count('look_plans'), 1);
    expect(await count('wear_history'), 2);
  });

  test('conferme in parallelo (doppio tocco): una riga per capo e giorno, un solo vero true', () async {
    await plans.planLook('2026-12-11', look.id);
    final results = await Future.wait([
      for (var i = 0; i < 4; i++)
        () async {
          await wardrobe.setWornOn('2026-12-11', add: {'a', 'b'}, remove: const {});
          return plans.confirmPlan('2026-12-11');
        }(),
    ]);
    expect(results.where((r) => r).length, 1);
    expect(await count('wear_history'), 2);
    expect((await wardrobe.getItem('a'))!.wearCount, 1);
  });

  test('pianificazioni in parallelo sullo stesso giorno: resta un solo piano', () async {
    final other = await looks.createLook(title: 'Altro', itemIds: ['b']);
    await Future.wait([
      plans.planLook('2026-12-13', look.id),
      plans.planLook('2026-12-13', other.id),
      plans.planLook('2026-12-13', look.id),
    ]);
    expect(await count('look_plans'), 1);
  });

  test('un piano di giorni passati lasciato nella tabella non compare nella finestra di oggi', () async {
    await plans.planLook('2026-12-11', look.id);
    clock = DateTime(2026, 12, 15, 9);
    expect(await plans.plansBetween('2026-12-15', '2026-12-21'), isEmpty);
  });

  test('sostituzione: il piano precedente è restituito intero per l\'«Annulla» e il nuovo vale', () async {
    final other = await looks.createLook(title: 'Altro', itemIds: ['b']);
    await plans.planLook('2026-12-14', look.id);
    final replaced = (await plans.planLook('2026-12-14', other.id))!;
    expect(replaced.look.title, 'Look QA');
    expect([for (final i in replaced.look.items) i.itemId], ['a', 'b']);
    // «Annulla» = ripianificare il precedente.
    expect((await plans.planLook('2026-12-14', replaced.look.id))!.look.id, other.id);
    expect((await plans.planFor('2026-12-14'))!.look.id, look.id);
  });
}
