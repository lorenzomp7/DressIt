// I viaggi su un database SQLite vero, con l'orologio fisso a lunedì 14 dicembre 2026. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_capsules_repository.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';
import 'package:dressit/storage/local_plans_repository.dart';
import 'package:dressit/storage/local_trips_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/storage/settings_repository.dart' show WeatherCity;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';

Item garment(String id, String name) => Item.fromJson({...itemJson(id), 'name': name});

const firenze = WeatherCity(name: 'Firenze', lat: 43.77, lon: 11.26);

void main() {
  late LocalDatabase database;
  late LocalWardrobeRepository wardrobe;
  late LocalLooksRepository looks;
  late LocalPlansRepository plans;
  late LocalCapsulesRepository capsules;
  late LocalTripsRepository trips;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    final now = DateTime(2026, 12, 14, 9);
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    final photos = Directory.systemTemp.createTempSync('viaggio_foto_');
    addTearDown(() => photos.deleteSync(recursive: true));
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    looks = LocalLooksRepository(database, now: () => now);
    plans = LocalPlansRepository(database, now: () => now);
    capsules = LocalCapsulesRepository(database, now: () => now);
    trips = LocalTripsRepository(database, now: () => now);
    await wardrobe.saveItem(garment('a', 'Maglia A'));
    await wardrobe.saveItem(garment('b', 'Jeans B'));
    await wardrobe.saveItem(garment('c', 'Scarpe C'));
  });

  tearDown(() => database.close());

  Future<int> rows(String table) async => (await (await database.instance).query(table)).length;

  test('createTrip salva il viaggio e un look pianificato per ogni giorno con capi', () async {
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 3, outfits: {
      '2026-12-17': ['a', 'b'],
      '2026-12-18': ['a', 'c'],
      '2026-12-19': ['b', 'c'],
    });
    expect(trip.cityName, 'Firenze');
    expect(trip.days, 3);
    final planned = await trips.tripPlans(trip);
    expect(planned.map((p) => p.day), ['2026-12-17', '2026-12-18', '2026-12-19']);
    expect(planned.first.look.title, 'Valigia Firenze · gio 17/12');
    expect(planned.first.look.source, lookSourceStylist);
    expect(planned.first.look.items.map((i) => i.itemId), ['a', 'b']);
    expect(await rows('looks'), 3);
  });

  test('giorni con gli stessi capi usano lo stesso look', () async {
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 3, outfits: {
      '2026-12-17': ['a', 'b'],
      '2026-12-18': ['b', 'a'],
      '2026-12-19': ['a', 'c'],
    });
    expect(await rows('looks'), 2);
    final planned = await trips.tripPlans(trip);
    expect(planned[0].look.id, planned[1].look.id);
    expect(planned[2].look.id, isNot(planned[0].look.id));
  });

  test('un giorno senza capi non ha look; un piano già esistente non si sostituisce mai', () async {
    final mine = await looks.createLook(title: 'Il mio', itemIds: ['c']);
    await plans.planLook('2026-12-18', mine.id);
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 3, outfits: {
      '2026-12-17': ['a'],
      '2026-12-18': ['a', 'b'],
      '2026-12-19': <String>[],
    });
    final planned = await trips.tripPlans(trip);
    expect(planned.map((p) => p.day), ['2026-12-17', '2026-12-18']);
    expect(planned[1].look.id, mine.id);
    expect(planned[1].look.title, 'Il mio');
    expect(await rows('looks'), 2);
  });

  test('un piano già confermato resta com\'è', () async {
    final mine = await looks.createLook(title: 'Il mio', itemIds: ['c']);
    await plans.planLook('2026-12-14', mine.id);
    await plans.confirmPlan('2026-12-14');
    await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 1, outfits: {
      '2026-12-14': ['a'],
    });
    final plan = (await plans.planFor('2026-12-14'))!;
    expect(plan.look.id, mine.id);
    expect(plan.confirmed, isTrue);
  });

  test('è atomico: un capo che non esiste annulla viaggio, look e piani', () async {
    await expectLater(
      trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 3, outfits: {
        '2026-12-17': ['a', 'b'],
        '2026-12-18': ['a', 'non-esiste'],
      }),
      throwsA(isA<TripException>()),
    );
    expect(await rows('trips'), 0);
    expect(await rows('looks'), 0);
    expect(await rows('look_items'), 0);
    expect(await rows('look_plans'), 0);
  });

  test('una capsula che non esiste è rifiutata e non scrive niente', () async {
    await expectLater(
        trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 2, capsuleId: 'non-esiste'),
        throwsA(isA<TripException>()));
    expect(await rows('trips'), 0);
    final capsule = await capsules.createCapsule(name: 'Mare', itemIds: ['a']);
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 2, capsuleId: capsule.id);
    expect(trip.capsuleId, capsule.id);
  });

  test('limiti: da 1 a 14 giorni, partenza da oggi a oggi+13', () async {
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 0), throwsA(isA<TripException>()));
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 15), throwsA(isA<TripException>()));
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-13', days: 2), throwsA(isA<TripException>()));
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-28', days: 2), throwsA(isA<TripException>()));
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-02-30', days: 2), throwsA(isA<TripException>()));
    expect(await rows('trips'), 0);
    await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 1);
    // oggi+13 e 14 giorni: l'ultimo giorno è oggi+26.
    final last = await trips.createTrip(city: firenze, startsOn: '2026-12-27', days: 14);
    expect(tripLastDay(last.startsOn, last.days), '2027-01-09');
  });

  test('città non valida rifiutata', () async {
    await expectLater(
        trips.createTrip(city: const WeatherCity(name: '  ', lat: 43, lon: 11), startsOn: '2026-12-17', days: 1),
        throwsA(isA<TripException>()));
    await expectLater(
        trips.createTrip(city: const WeatherCity(name: 'Fuori', lat: 91, lon: 11), startsOn: '2026-12-17', days: 1),
        throwsA(isA<TripException>()));
  });

  test('un viaggio che ha giorni in comune con un altro è rifiutato; uno attaccato va bene', () async {
    await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 3);
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-19', days: 2), throwsA(isA<TripException>()));
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-15', days: 3), throwsA(isA<TripException>()));
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-16', days: 6), throwsA(isA<TripException>()));
    await expectLater(trips.createTrip(city: firenze, startsOn: '2026-12-18', days: 1), throwsA(isA<TripException>()));
    expect(await rows('trips'), 1);
    await trips.createTrip(city: firenze, startsOn: '2026-12-20', days: 2);
    await trips.createTrip(city: firenze, startsOn: '2026-12-14', days: 3);
    expect(await rows('trips'), 3);
    expect((await trips.listTrips()).map((t) => t.startsOn), ['2026-12-14', '2026-12-17', '2026-12-20']);
  });

  test('il titolo del look non supera 80 caratteri', () async {
    final trip = await trips.createTrip(
        city: WeatherCity(name: 'C' * 120, lat: 43, lon: 11), startsOn: '2026-12-17', days: 1, outfits: {
      '2026-12-17': ['a'],
    });
    final title = (await trips.tripPlans(trip)).single.look.title;
    expect(title.runes.length, lessThanOrEqualTo(80));
    expect(title, startsWith('Valigia CCC'));
  });

  test('le coordinate si salvano a due decimali', () async {
    final trip = await trips.createTrip(
        city: const WeatherCity(name: 'Prova', lat: 43.77123, lon: 11.26987), startsOn: '2026-12-17', days: 1);
    expect(trip.lat, 43.77);
    expect(trip.lon, 11.27);
  });

  test('le spunte: si mettono, si tolgono, un capo o un viaggio inesistente non fa niente', () async {
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 1);
    expect(await trips.setPacked(trip.id, 'a', true), isTrue);
    expect(await trips.setPacked(trip.id, 'a', true), isFalse);
    expect(await trips.setPacked(trip.id, 'non-esiste', true), isFalse);
    expect(await trips.setPacked('non-esiste', 'a', true), isFalse);
    expect((await trips.getTrip(trip.id))!.packedItemIds, {'a'});
    expect(await trips.setPacked(trip.id, 'a', false), isTrue);
    expect(await trips.setPacked(trip.id, 'a', false), isFalse);
    expect((await trips.getTrip(trip.id))!.packedItemIds, isEmpty);
  });

  test('eliminando un capo la spunta sparisce; Annulla la rimette solo se il viaggio c\'è ancora', () async {
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 1);
    await trips.setPacked(trip.id, 'a', true);
    await trips.setPacked(trip.id, 'b', true);
    final deleted = (await wardrobe.removeItem('a'))!;
    expect((await trips.getTrip(trip.id))!.packedItemIds, {'b'});
    expect(deleted.packedTripIds, [trip.id]);
    expect(await wardrobe.restoreItem(deleted), isTrue);
    expect((await trips.getTrip(trip.id))!.packedItemIds, {'a', 'b'});

    final again = (await wardrobe.removeItem('a'))!;
    await trips.deleteTrip(trip.id);
    expect(await wardrobe.restoreItem(again), isTrue);
    expect(await rows('trip_packed'), 0);
  });

  test('deleteTrip toglie viaggio e spunte ma lascia look e piani', () async {
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 2, outfits: {
      '2026-12-17': ['a'],
      '2026-12-18': ['b'],
    });
    await trips.setPacked(trip.id, 'a', true);
    expect(await trips.deleteTrip(trip.id), isTrue);
    expect(await trips.deleteTrip(trip.id), isFalse);
    expect(await rows('trips'), 0);
    expect(await rows('trip_packed'), 0);
    expect(await rows('looks'), 2);
    expect(await rows('look_plans'), 2);
    expect((await plans.plansBetween('2026-12-17', '2026-12-18')).length, 2);
  });

  test('eliminando la capsula il viaggio resta, senza capsula', () async {
    final capsule = await capsules.createCapsule(name: 'Mare');
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 1, capsuleId: capsule.id);
    await capsules.removeCapsule(capsule.id);
    expect((await trips.getTrip(trip.id))!.capsuleId, isNull);
  });

  test('tripPlans legge solo i giorni del viaggio', () async {
    final other = await looks.createLook(title: 'Altro', itemIds: ['c']);
    await plans.planLook('2026-12-16', other.id);
    await plans.planLook('2026-12-20', other.id);
    final trip = await trips.createTrip(city: firenze, startsOn: '2026-12-17', days: 3, outfits: {
      '2026-12-17': ['a'],
    });
    expect((await trips.tripPlans(trip)).map((p) => p.day), ['2026-12-17']);
  });
}
