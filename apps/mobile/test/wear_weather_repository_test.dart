// Il meteo dei giorni indossati nel database vero (SQLite in memoria): scrittura, cancellazione, letture.
// Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

Item testItem(String id) => Item.fromJson(itemJson(id));

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;

  const rainy = WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true);
  const sunny = WearWeather(feelsLikeC: 20, minC: 14, maxC: 24, rain: false);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('meteo_test_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    for (final id in ['a', 'b', 'c']) {
      await wardrobe.saveItem(testItem(id));
    }
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<List<Map<String, Object?>>> weatherRows() async =>
      (await database.instance).query('wear_weather', orderBy: 'worn_on');

  test('setWornOn scrive il meteo del giorno quando aggiunge capi', () async {
    final r = await wardrobe.setWornOn('2026-12-10', add: {'a', 'b'}, remove: {}, weather: rainy);
    expect(r.added, 2);
    expect(await weatherRows(), [
      {'worn_on': '2026-12-10', 'feels_like_c': 8, 'min_c': 5, 'max_c': 11, 'rain': 1},
    ]);
  });

  test('senza meteo non scrive niente, e il salvataggio dei capi riesce', () async {
    final r = await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {});
    expect(r.added, 1);
    expect(await weatherRows(), isEmpty);
    expect(await wardrobe.wornOn('2026-12-10'), {'a'});
  });

  test('se nessun capo è stato davvero aggiunto il meteo non si scrive', () async {
    await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {});
    await wardrobe.setWornOn('2026-12-11', add: {'inesistente'}, remove: {}, weather: rainy);
    // 'a' era già segnato: added == 0.
    final again = await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: sunny);
    expect(again.added, 0);
    expect(await weatherRows(), isEmpty);
  });

  test('il primo meteo del giorno vince: una seconda scrittura non lo sovrascrive', () async {
    await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
    await wardrobe.setWornOn('2026-12-10', add: {'b'}, remove: {}, weather: sunny);
    expect((await weatherRows()).single['feels_like_c'], 8);
    expect(await wardrobe.wornOn('2026-12-10'), {'a', 'b'});
  });

  test('togliendo l\'ultimo capo del giorno sparisce anche il meteo; se restano capi, resta', () async {
    await wardrobe.setWornOn('2026-12-10', add: {'a', 'b'}, remove: {}, weather: rainy);
    await wardrobe.setWornOn('2026-12-10', add: {}, remove: {'a'});
    expect(await weatherRows(), hasLength(1));
    await wardrobe.setWornOn('2026-12-10', add: {}, remove: {'b'});
    expect(await weatherRows(), isEmpty);
  });

  test('unmarkWorn: stessa regola', () async {
    await wardrobe.setWornOn('2026-12-10', add: {'a', 'b'}, remove: {}, weather: rainy);
    expect(await wardrobe.unmarkWorn('a', '2026-12-10'), isTrue);
    expect(await weatherRows(), hasLength(1));
    expect(await wardrobe.unmarkWorn('b', '2026-12-10'), isTrue);
    expect(await weatherRows(), isEmpty);
    expect(await wardrobe.unmarkWorn('b', '2026-12-10'), isFalse);
  });

  test('un giorno senza meteo, svuotato, non crea né rompe niente', () async {
    await wardrobe.setWornOn('2026-12-09', add: {'a'}, remove: {});
    await wardrobe.setWornOn('2026-12-10', add: {'b'}, remove: {}, weather: rainy);
    await wardrobe.setWornOn('2026-12-09', add: {}, remove: {'a'});
    expect(await weatherRows(), hasLength(1));
  });

  test('removeItem + restoreItem: il meteo del giorno ritorna a contare', () async {
    await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
    final deleted = await wardrobe.removeItem('a');
    expect(deleted, isNotNull);
    expect(await wardrobe.weatherDays(), isEmpty);
    expect(await wardrobe.restoreItem(deleted!), isTrue);
    final days = await wardrobe.weatherDays();
    expect(days.single.day, '2026-12-10');
    expect(days.single.itemIds, ['a']);
    expect(days.single.weather, rainy);
  });

  test('purgeOrphanWearWeather toglie solo i meteo dei giorni senza capi, e non lancia', () async {
    await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
    await wardrobe.setWornOn('2026-12-11', add: {'b'}, remove: {}, weather: sunny);
    final deleted = await wardrobe.removeItem('a');
    await wardrobe.purgeDeleted(deleted!);
    expect(await weatherRows(), hasLength(2));
    await wardrobe.purgeOrphanWearWeather();
    expect([for (final r in await weatherRows()) r['worn_on']], ['2026-12-11']);
    await wardrobe.purgeOrphanWearWeather();
    expect(await weatherRows(), hasLength(1));
  });

  test('purgeOrphanWearWeather non lancia nemmeno se il database non si apre', () async {
    final broken = LocalWardrobeRepository(
        LocalDatabase(factory: databaseFactoryFfi, databasePath: '/percorso/che/non/esiste/dressit.db'));
    await broken.purgeOrphanWearWeather();
  });

  test('wearWeatherFor: i vecchi utilizzi hanno meteo null, dal più recente', () async {
    await wardrobe.markWorn('a', '2026-11-20');
    await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
    await wardrobe.setWornOn('2026-12-05', add: {'b'}, remove: {}, weather: sunny);
    final days = await wardrobe.wearWeatherFor('a');
    expect([for (final d in days) d.day], ['2026-12-10', '2026-11-20']);
    expect(days[0].weather, rainy);
    expect(days[1].weather, isNull);
    expect(await wardrobe.wearWeatherFor('c'), isEmpty);
  });

  test('weatherDays raggruppa per giorno con gli id dei capi, dal più recente', () async {
    await wardrobe.setWornOn('2026-12-05', add: {'c'}, remove: {}, weather: sunny);
    await wardrobe.setWornOn('2026-12-10', add: {'a', 'b'}, remove: {}, weather: rainy);
    await wardrobe.markWorn('c', '2026-12-01'); // senza meteo: non compare
    final days = await wardrobe.weatherDays();
    expect([for (final d in days) d.day], ['2026-12-10', '2026-12-05']);
    expect(days[0].itemIds.toSet(), {'a', 'b'});
    expect(days[0].weather, rainy);
    expect(days[1].itemIds, ['c']);
    expect(days[1].weather, sunny);
  });
}
