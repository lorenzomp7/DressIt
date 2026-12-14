// Le capsule su un database SQLite vero. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_capsules_repository.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';

Item garment(String id, String name) => Item.fromJson({...itemJson(id), 'name': name});

void main() {
  late LocalDatabase database;
  late LocalWardrobeRepository wardrobe;
  late LocalCapsulesRepository capsules;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    final photos = Directory.systemTemp.createTempSync('capsule_foto_');
    addTearDown(() => photos.deleteSync(recursive: true));
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    capsules = LocalCapsulesRepository(database, now: () => DateTime.utc(2026, 12, 12, 9));
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
  });

  tearDown(() => database.close());

  test('si crea una capsula con nome, date e capi, e si rilegge', () async {
    final created = await capsules.createCapsule(
        name: '  Ufficio ', startsOn: '2026-12-01', endsOn: '2026-12-31', itemIds: ['a', 'b', 'a']);
    expect(created.name, 'Ufficio');
    expect(created.itemIds, ['a', 'b']);
    final read = await capsules.getCapsule(created.id);
    expect(read!.startsOn, '2026-12-01');
    expect(read.endsOn, '2026-12-31');
    expect((await capsules.listCapsules()).map((c) => c.name), ['Ufficio']);
  });

  test('il nome deve avere da 1 a 40 caratteri (si contano i caratteri, non le unità UTF-16)', () async {
    await expectLater(capsules.createCapsule(name: '   '), throwsA(isA<CapsuleException>()));
    await expectLater(capsules.createCapsule(name: 'x' * 41), throwsA(isA<CapsuleException>()));
    await capsules.createCapsule(name: '😀' * 40);
    await capsules.createCapsule(name: 'x' * 40);
    expect((await capsules.listCapsules()).length, 2);
  });

  test('le date: esistenti e la prima non dopo la seconda; una sola data va bene', () async {
    await expectLater(capsules.createCapsule(name: 'A', startsOn: '2026-02-30'), throwsA(isA<CapsuleException>()));
    await expectLater(capsules.createCapsule(name: 'A', endsOn: '31/12/2026'), throwsA(isA<CapsuleException>()));
    await expectLater(capsules.createCapsule(name: 'A', startsOn: '2026-12-10', endsOn: '2026-12-09'),
        throwsA(isA<CapsuleException>()));
    await capsules.createCapsule(name: 'Una', startsOn: '2026-12-10');
    await capsules.createCapsule(name: 'Stesso', startsOn: '2026-12-10', endsOn: '2026-12-10');
    expect((await capsules.listCapsules()).length, 2);
  });

  test('un capo che non esiste fa fallire tutto: nessuna capsula a metà', () async {
    await expectLater(capsules.createCapsule(name: 'A', itemIds: ['a', 'non-esiste']), throwsA(isA<CapsuleException>()));
    expect(await capsules.listCapsules(), isEmpty);
    expect(await (await database.instance).query('capsule_items'), isEmpty);
  });

  test('updateCapsule cambia nome, date e capi insieme; un errore non cambia niente', () async {
    final c = await capsules.createCapsule(name: 'Mare', startsOn: '2026-07-01', endsOn: '2026-07-31', itemIds: ['a']);
    expect(await capsules.updateCapsule(c.id, name: 'Estate', dates: (startsOn: null, endsOn: null), itemIds: ['b']), isTrue);
    final read = (await capsules.getCapsule(c.id))!;
    expect(read.name, 'Estate');
    expect(read.hasDates, isFalse);
    expect(read.itemIds, ['b']);

    await expectLater(capsules.updateCapsule(c.id, name: 'Nuovo', itemIds: ['non-esiste']), throwsA(isA<CapsuleException>()));
    final unchanged = (await capsules.getCapsule(c.id))!;
    expect(unchanged.name, 'Estate');
    expect(unchanged.itemIds, ['b']);
    expect(await capsules.updateCapsule('non-esiste', name: 'X'), isFalse);
  });

  test('eliminando un capo esce dalle capsule; Annulla lo rimette solo dove la capsula c\'è ancora', () async {
    final one = await capsules.createCapsule(name: 'Uno', itemIds: ['a', 'b']);
    final two = await capsules.createCapsule(name: 'Due', itemIds: ['a']);
    final deleted = (await wardrobe.removeItem('a'))!;
    expect((await capsules.getCapsule(one.id))!.itemIds, ['b']);
    expect((await capsules.getCapsule(two.id))!.itemIds, isEmpty);
    expect(deleted.capsuleIds.toSet(), {one.id, two.id});

    await capsules.removeCapsule(two.id);
    expect(await wardrobe.restoreItem(deleted), isTrue);
    expect((await capsules.getCapsule(one.id))!.itemIds, ['a', 'b']);
    expect(await capsules.getCapsule(two.id), isNull);
    expect(await (await database.instance).query('capsule_items'), hasLength(2));
  });

  test('removeCapsule e restoreCapsule: la capsula torna com\'era, il viaggio ritrova la capsula', () async {
    final c = await capsules.createCapsule(name: 'Mare', startsOn: '2026-12-20', itemIds: ['a', 'b']);
    final db = await database.instance;
    await db.insert('trips', {
      'id': 't1',
      'city_name': 'Firenze',
      'lat': 43.77,
      'lon': 11.26,
      'starts_on': '2026-12-20',
      'days': 2,
      'capsule_id': c.id,
      'created_at': '2026-12-12T09:00:00Z',
    });
    final deleted = (await capsules.removeCapsule(c.id))!;
    expect(await capsules.getCapsule(c.id), isNull);
    expect((await db.query('trips')).single['capsule_id'], isNull);
    expect(await capsules.removeCapsule(c.id), isNull);

    // Un capo eliminato nel frattempo non torna nella capsula.
    await wardrobe.deleteItem('b');
    expect(await capsules.restoreCapsule(deleted), isTrue);
    final back = (await capsules.getCapsule(c.id))!;
    expect(back.name, 'Mare');
    expect(back.startsOn, '2026-12-20');
    expect(back.itemIds, ['a']);
    expect((await db.query('trips')).single['capsule_id'], c.id);
    expect(await capsules.restoreCapsule(deleted), isFalse);
  });

  test('la capsula scelta per lo stylist: salvata, e togliendola la chiave sparisce', () async {
    final settings = SettingsRepository(database);
    expect(await settings.stylistCapsuleId(), isNull);
    await settings.setStylistCapsuleId('c1');
    expect(await settings.stylistCapsuleId(), 'c1');
    await settings.setStylistCapsuleId(null);
    expect(await settings.stylistCapsuleId(), isNull);
    expect(await settings.get(SettingsRepository.stylistCapsuleKey), isNull);
  });
}
