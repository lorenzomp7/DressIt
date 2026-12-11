// I look pianificati per giorno su un database SQLite vero, con l'orologio fisso all'11 dicembre 2026.
// Dati sintetici.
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
  late LocalWardrobeRepository wardrobe;
  late LocalLooksRepository looks;
  late LocalPlansRepository plans;
  late Look first;
  late Look second;
  var clock = DateTime(2026, 12, 11, 9);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    clock = DateTime(2026, 12, 11, 9);
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    wardrobe = LocalWardrobeRepository(database);
    looks = LocalLooksRepository(database, now: () => DateTime.utc(2026, 12, 10, 10));
    plans = LocalPlansRepository(database, now: () => clock);
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
    first = await looks.createLook(title: 'Primo', itemIds: ['a', 'b']);
    second = await looks.createLook(title: 'Secondo', itemIds: ['b']);
  });

  tearDown(() => database.close());

  Future<int> count() async => (await (await database.instance).query('look_plans')).length;

  test('un giorno passato è rifiutato e non scrive niente', () async {
    await expectLater(plans.planLook('2026-12-10', first.id), throwsA(isA<PlanException>()));
    expect(await count(), 0);
  });

  test('oggi e oggi+6 si pianificano, oggi+7 no', () async {
    expect(await plans.planLook('2026-12-11', first.id), isNull);
    expect(await plans.planLook('2026-12-17', first.id), isNull);
    await expectLater(plans.planLook('2026-12-18', first.id), throwsA(isA<PlanException>()));
    expect(await count(), 2);
  });

  test('il limite segue il calendario: a fine mese oggi+6 passa il cambio di mese', () async {
    clock = DateTime(2026, 12, 28, 23, 30);
    expect(await plans.planLook('2027-01-03', first.id), isNull);
    await expectLater(plans.planLook('2027-01-04', first.id), throwsA(isA<PlanException>()));
  });

  test('giorno inesistente o malformato, look inesistente: rifiutati', () async {
    await expectLater(plans.planLook('2026-12-32', first.id), throwsA(isA<PlanException>()));
    await expectLater(plans.planLook('2026-02-30', first.id), throwsA(isA<PlanException>()));
    await expectLater(plans.planLook('12/12/2026', first.id), throwsA(isA<PlanException>()));
    await expectLater(plans.planLook('2026-12-12', 'non-esiste'), throwsA(isA<PlanException>()));
    expect(await count(), 0);
  });

  test('ripianificare un giorno restituisce il piano sostituito e ne resta uno solo', () async {
    await plans.planLook('2026-12-12', first.id);
    final replaced = await plans.planLook('2026-12-12', second.id);
    expect(replaced!.look.id, first.id);
    expect(replaced.day, '2026-12-12');
    expect(await count(), 1);
    expect((await plans.planFor('2026-12-12'))!.look.id, second.id);
  });

  test('planFor dà il look con i capi nell\'ordine; plansBetween i giorni in ordine', () async {
    await plans.planLook('2026-12-14', second.id);
    await plans.planLook('2026-12-12', first.id);
    final plan = (await plans.planFor('2026-12-12'))!;
    expect(plan.look.title, 'Primo');
    expect([for (final i in plan.look.items) i.itemId], ['a', 'b']);
    expect(plan.confirmed, isFalse);
    expect(await plans.planFor('2026-12-13'), isNull);
    final range = await plans.plansBetween('2026-12-11', '2026-12-17');
    expect([for (final p in range) p.day], ['2026-12-12', '2026-12-14']);
    expect(await plans.plansBetween('2026-12-15', '2026-12-17'), isEmpty);
  });

  test('un piano confermato non si sostituisce né si toglie', () async {
    await plans.planLook('2026-12-11', first.id);
    expect(await plans.confirmPlan('2026-12-11'), isTrue);
    await expectLater(plans.planLook('2026-12-11', second.id), throwsA(isA<PlanException>()));
    await expectLater(plans.removePlan('2026-12-11'), throwsA(isA<PlanException>()));
    final plan = (await plans.planFor('2026-12-11'))!;
    expect(plan.look.id, first.id);
    expect(plan.confirmed, isTrue);
  });

  test('confirmPlan: la prima volta true, poi false; confirmed_at non cambia', () async {
    await plans.planLook('2026-12-11', first.id);
    expect(await plans.confirmPlan('2026-12-11'), isTrue);
    final stamp = (await plans.planFor('2026-12-11'))!.confirmedAt;
    expect(stamp, isNotNull);
    clock = DateTime(2026, 12, 11, 20);
    expect(await plans.confirmPlan('2026-12-11'), isFalse);
    expect((await plans.planFor('2026-12-11'))!.confirmedAt, stamp);
    expect(await plans.confirmPlan('2026-12-11'), isFalse);
  });

  test('un giorno futuro non si conferma; un giorno senza piano dà false', () async {
    await plans.planLook('2026-12-12', first.id);
    await expectLater(plans.confirmPlan('2026-12-12'), throwsA(isA<PlanException>()));
    expect((await plans.planFor('2026-12-12'))!.confirmed, isFalse);
    expect(await plans.confirmPlan('2026-12-11'), isFalse);
  });

  test('removePlan restituisce il piano tolto, null se non c\'era', () async {
    await plans.planLook('2026-12-12', first.id);
    expect((await plans.removePlan('2026-12-12'))!.look.id, first.id);
    expect(await plans.removePlan('2026-12-12'), isNull);
    expect(await count(), 0);
  });

  test('un piano non è un utilizzo: lo storico dei capi non cambia finché non lo scrive la conferma', () async {
    await plans.planLook('2026-12-11', first.id);
    await plans.confirmPlan('2026-12-11');
    expect(await wardrobe.wornOn('2026-12-11'), isEmpty);
  });

  test('cancellare il look toglie il suo piano', () async {
    await plans.planLook('2026-12-12', first.id);
    await looks.deleteLook(first.id);
    expect(await plans.planFor('2026-12-12'), isNull);
    expect(await count(), 0);
  });

  test('pianificare con la stessa data: il look non esistente non cancella il piano precedente', () async {
    await plans.planLook('2026-12-12', first.id);
    await expectLater(plans.planLook('2026-12-12', 'non-esiste'), throwsA(isA<PlanException>()));
    expect((await plans.planFor('2026-12-12'))!.look.id, first.id);
  });
}
