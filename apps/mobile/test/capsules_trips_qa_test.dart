// Casi limite aggiunti dal QA per capsule e valigia: funzioni pure e database SQLite vero. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_capsules_repository.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';
import 'package:dressit/storage/local_trips_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/storage/settings_repository.dart' show WeatherCity;
import 'package:dressit/stylist/trip_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';

Item garment(String id, String category, {String? name, String? lastWornAt}) =>
    Item.fromJson({...itemJson(id, category: category, lastWornAt: lastWornAt), 'name': name ?? id});

const firenze = WeatherCity(name: 'Firenze', lat: 43.77, lon: 11.26);

void main() {
  setUpAll(sqfliteFfiInit);

  group('planTripOutfits e packingList: casi limite', () {
    final wardrobe = [
      garment('t1', 'top', lastWornAt: '2026-12-01'),
      garment('t2', 'top'),
      garment('b1', 'bottom'),
      garment('s1', 'shoes'),
    ];

    test('non modifica i capi che riceve (le date «indossato» del viaggio sono solo in memoria)', () {
      final before = [for (final i in wardrobe) i.lastWornAt];
      planTripOutfits(items: wardrobe, days: ['2026-12-14', '2026-12-15'], weather: const {});
      expect([for (final i in wardrobe) i.lastWornAt], before);
    });

    test('nessun giorno: nessun look e valigia vuota', () {
      final plan = planTripOutfits(items: wardrobe, days: const [], weather: const {});
      expect(plan, isEmpty);
      expect(packingList([for (final d in plan) d.outfit]), isEmpty);
    });

    test('armadio vuoto: ogni giorno ha un look vuoto, senza eccezioni', () {
      final plan = planTripOutfits(items: const [], days: ['2026-12-14', '2026-12-15'], weather: const {});
      expect(plan.map((d) => d.outfit), [isEmpty, isEmpty]);
    });

    test('una capsula con id che non sono più nell\'armadio non fa entrare capi esterni', () {
      final capsule = Capsule(id: 'c', name: 'Vecchia', itemIds: ['non-esiste', 'neanche-questo']);
      final plan = planTripOutfits(items: wardrobe, days: ['2026-12-14', '2026-12-15'], weather: const {}, capsule: capsule);
      expect(plan.every((d) => d.outfit.isEmpty), isTrue);
      expect(plan.every((d) => d.capsuleUsed), isTrue);
    });

    test('il meteo di giorni che non sono nel viaggio si ignora', () {
      final plan = planTripOutfits(items: wardrobe, days: ['2026-12-14'], weather: {'2030-01-01': null});
      expect(plan.single.weather, isNull);
      expect(plan.single.outfit, isNotEmpty);
    });

    test('capi uguali per id in due look: la valigia ne ha uno', () {
      final list = packingList([
        [wardrobe[1], wardrobe[2]],
        [wardrobe[1], wardrobe[2], wardrobe[3]],
      ]);
      expect(list.map((i) => i.id), ['t2', 'b1', 's1']);
    });
  });

  group('viaggi e capsule su un database vero', () {
    late LocalDatabase database;
    late LocalWardrobeRepository wardrobe;
    late LocalLooksRepository looks;
    late LocalCapsulesRepository capsules;
    late LocalTripsRepository trips;

    setUp(() async {
      final now = DateTime(2026, 12, 14, 9);
      database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
      final photos = Directory.systemTemp.createTempSync('viaggio_qa_foto_');
      addTearDown(() => photos.deleteSync(recursive: true));
      wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
      looks = LocalLooksRepository(database, now: () => now);
      capsules = LocalCapsulesRepository(database, now: () => now);
      trips = LocalTripsRepository(database, now: () => now);
      await wardrobe.saveItem(garment('a', 'top', name: 'Maglia A'));
      await wardrobe.saveItem(garment('b', 'bottom', name: 'Jeans B'));
    });

    tearDown(() => database.close());

    Future<int> rows(String table) async => (await (await database.instance).query(table)).length;

    test('partenza in un formato che non è YYYY-MM-DD è rifiutata e non scrive niente', () async {
      for (final bad in ['2026-12-9', '2026-12-14T10:00:00', '', '14/12/2026', '2026-13-01']) {
        await expectLater(trips.createTrip(city: firenze, startsOn: bad, days: 1), throwsA(isA<TripException>()),
            reason: bad);
      }
      expect(await rows('trips'), 0);
    });

    test('un capo ripetuto nello stesso giorno compare una sola volta nel look', () async {
      final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 1, outfits: {
        '2026-12-14': ['a', 'a', 'b'],
      });
      final plan = (await trips.tripPlans(trip)).single;
      expect(plan.look.items.map((i) => i.itemId), ['a', 'b']);
    });

    test('outfits con giorni fuori dal viaggio si ignorano', () async {
      await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 1, outfits: {
        '2026-12-14': ['a'],
        '2026-12-20': ['b'],
      });
      expect(await rows('look_plans'), 1);
      expect(await rows('looks'), 1);
    });

    test('un look del viaggio eliminato dalla scheda Look toglie il piano e il viaggio resta', () async {
      final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 2, outfits: {
        '2026-12-14': ['a', 'b'],
        '2026-12-15': ['a'],
      });
      final first = (await trips.tripPlans(trip)).first;
      await looks.deleteLook(first.look.id);
      expect((await trips.tripPlans(trip)).map((p) => p.day), ['2026-12-15']);
      expect(await trips.getTrip(trip.id), isNotNull);
    });

    test('eliminare un capo del look: il piano resta con «capo eliminato», la valigia non lo conta', () async {
      final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 1, outfits: {
        '2026-12-14': ['a', 'b'],
      });
      await trips.setPacked(trip.id, 'a', true);
      await wardrobe.deleteItem('a');
      final plan = (await trips.tripPlans(trip)).single;
      expect(plan.look.items.where((i) => i.deleted).map((i) => i.name), ['Maglia A']);
      expect((await trips.getTrip(trip.id))!.packedItemIds, isEmpty);
    });

    test('Annulla dopo deleteTrip: restoreCapsule non fallisce se il viaggio non c\'è più', () async {
      final c = await capsules.createCapsule(name: 'Mare', itemIds: ['a']);
      final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 1, capsuleId: c.id);
      final deletedCapsule = (await capsules.removeCapsule(c.id))!;
      expect(deletedCapsule.tripIds, [trip.id]);
      expect(await trips.deleteTrip(trip.id), isTrue);
      expect(await trips.deleteTrip(trip.id), isFalse);
      expect(await capsules.restoreCapsule(deletedCapsule), isTrue);
      expect(await rows('trips'), 0);
      expect((await capsules.getCapsule(c.id))!.itemIds, ['a']);
    });

    test('Annulla di una capsula non sposta un viaggio che nel frattempo ha un\'altra capsula', () async {
      final c = await capsules.createCapsule(name: 'Mare', itemIds: ['a']);
      final other = await capsules.createCapsule(name: 'Monti', itemIds: ['b']);
      final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 1, capsuleId: c.id);
      final deleted = (await capsules.removeCapsule(c.id))!;
      final db = await database.instance;
      await db.update('trips', {'capsule_id': other.id}, where: 'id = ?', whereArgs: [trip.id]);
      await capsules.restoreCapsule(deleted);
      expect((await trips.getTrip(trip.id))!.capsuleId, other.id);
    });

    test('capsula eliminata e subito dopo un capo eliminato, poi Annulla del capo: niente righe orfane', () async {
      final c = await capsules.createCapsule(name: 'Mare', itemIds: ['a', 'b']);
      final deletedItem = (await wardrobe.removeItem('a'))!;
      await capsules.removeCapsule(c.id);
      expect(await wardrobe.restoreItem(deletedItem), isTrue);
      expect(await rows('capsule_items'), 0);
      expect(await rows('capsules'), 0);
    });

    test('capsule con lo stesso nome (anche con maiuscole diverse) possono esistere e si distinguono per id', () async {
      final one = await capsules.createCapsule(name: 'Ufficio');
      final two = await capsules.createCapsule(name: 'ufficio');
      expect(one.id, isNot(two.id));
      expect((await capsules.listCapsules()).length, 2);
    });

    test('aggiornare una capsula che non esiste: false e nessun capo scritto', () async {
      expect(await capsules.updateCapsule('fantasma', name: 'X', itemIds: ['a']), isFalse);
      expect(await rows('capsule_items'), 0);
    });

    test('updateCapsule con un capo inesistente non cambia niente (nome, date e capi come prima)', () async {
      final c = await capsules.createCapsule(name: 'Mare', startsOn: '2026-12-20', itemIds: ['a']);
      await expectLater(
        capsules.updateCapsule(c.id,
            name: 'Nuovo', dates: (startsOn: null, endsOn: null), itemIds: ['b', 'non-esiste']),
        throwsA(isA<CapsuleException>()),
      );
      final back = (await capsules.getCapsule(c.id))!;
      expect(back.name, 'Mare');
      expect(back.startsOn, '2026-12-20');
      expect(back.itemIds, ['a']);
    });
  });

  group('migrazione 12 -> 13 e uso dei nuovi repository sul file migrato', () {
    late Directory dir;
    late String path;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('qa_migrazione13_');
      path = p.join(dir.path, 'dressit.db');
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('un file 12 con capi, look e piani si apre, e un viaggio con capsula si crea senza toccare i dati vecchi',
        () async {
      final first = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
      final db = await first.instance;
      final photos = Directory.systemTemp.createTempSync('qa_migrazione13_foto_');
      addTearDown(() => photos.deleteSync(recursive: true));
      final repo = LocalWardrobeRepository(first, photosDirectory: () async => photos.path);
      await repo.saveItem(garment('x', 'top', name: 'Maglia X'));
      await repo.saveItem(garment('y', 'bottom', name: 'Jeans Y'));
      final lookRepo = LocalLooksRepository(first, now: () => DateTime(2026, 12, 14, 9));
      final old = await lookRepo.createLook(title: 'Vecchio', itemIds: ['x', 'y']);
      await db.insert('look_plans', {
        'planned_on': '2026-12-15',
        'look_id': old.id,
        'confirmed_at': null,
        'created_at': '2026-12-10T09:00:00Z',
        'updated_at': '2026-12-10T09:00:00Z',
      });
      await first.close();
      final raw = await databaseFactoryFfi.openDatabase(path);
      for (final table in ['trip_packed', 'trips', 'capsule_items', 'capsules']) {
        await raw.execute('DROP TABLE $table');
      }
      await raw.execute('PRAGMA user_version = 12');
      await raw.close();

      final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
      addTearDown(database.close);
      final now = DateTime(2026, 12, 14, 9);
      final capsules = LocalCapsulesRepository(database, now: () => now);
      final trips = LocalTripsRepository(database, now: () => now);
      final c = await capsules.createCapsule(name: 'Mare', itemIds: ['x']);
      final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 3, capsuleId: c.id, outfits: {
        '2026-12-14': ['x'],
        '2026-12-15': ['y'],
      });
      final plans = await trips.tripPlans(trip);
      // Il piano del 15 era già mio: non è stato sostituito.
      expect(plans.map((p) => p.day), ['2026-12-14', '2026-12-15']);
      expect(plans[1].look.id, old.id);
      expect(plans[1].look.title, 'Vecchio');
      final reopened = await database.instance;
      expect(await reopened.query('items'), hasLength(2));
    });
  });
}
