// QA del Punto 36: casi di confine del meteo dei giorni indossati, nel database vero (SQLite in memoria)
// e nella funzione dei giorni simili. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

WornWeatherDay _day(String d, int feels, {bool rain = false, List<String> ids = const ['x']}) => WornWeatherDay(
      day: d,
      weather: WearWeather(feelsLikeC: feels, minC: feels - 2, maxC: feels + 2, rain: rain),
      itemIds: ids,
    );

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;

  const rainy = WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true);
  const sunny = WearWeather(feelsLikeC: 20, minC: 14, maxC: 24, rain: false);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('meteo_qa_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    for (final id in ['a', 'b', 'c']) {
      await wardrobe.saveItem(Item.fromJson(itemJson(id)));
    }
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<List<Map<String, Object?>>> rows() async => (await database.instance).query('wear_weather', orderBy: 'worn_on');

  group('similarWeatherDays: confini', () {
    const ref = WearWeather(feelsLikeC: 10, minC: 8, maxC: 12, rain: false);

    test('distanza esattamente 3 dentro, 4 fuori, da entrambi i lati', () {
      final r = similarWeatherDays(
        reference: ref,
        days: [_day('2026-12-01', 13), _day('2026-12-02', 7), _day('2026-12-03', 14), _day('2026-12-04', 6)],
        today: '2026-12-12',
      );
      expect({for (final d in r) d.day}, {'2026-12-01', '2026-12-02'});
    });

    test('parità di distanza: dal più recente; tutto uguale: ordine stabile per giorno', () {
      final r = similarWeatherDays(
        reference: ref,
        days: [_day('2026-12-01', 11), _day('2026-12-05', 9), _day('2026-12-03', 11), _day('2026-12-02', 10)],
        today: '2026-12-12',
      );
      expect([for (final d in r) d.day], ['2026-12-02', '2026-12-05', '2026-12-03', '2026-12-01']);
    });

    test('esattamente 5 e 6 candidati: al massimo 5, i più lontani restano fuori', () {
      final six = [for (var i = 0; i < 6; i++) _day('2026-12-0${i + 1}', 10 + (i % 2 == 0 ? i ~/ 2 : -(i ~/ 2 + 1)))];
      final r = similarWeatherDays(reference: ref, days: six, today: '2026-12-12');
      expect(r, hasLength(maxSimilarWeatherDays));
      final dist = [for (final d in r) (d.weather.feelsLikeC - 10).abs()];
      expect(dist, [...dist]..sort());
    });

    test('oggi escluso anche con altri giorni dopo; lista vuota se nessuno è simile', () {
      expect(similarWeatherDays(reference: ref, days: [_day('2026-12-12', 10)], today: '2026-12-12'), isEmpty);
      expect(similarWeatherDays(reference: ref, days: const [], today: '2026-12-12'), isEmpty);
      expect(similarWeatherDays(reference: ref, days: [_day('2026-12-01', 10, rain: true)], today: '2026-12-12'),
          isEmpty);
    });

    test('temperature negative: la distanza vale anche a cavallo dello zero', () {
      const cold = WearWeather(feelsLikeC: -1, minC: -4, maxC: 1, rain: false);
      final r = similarWeatherDays(
        reference: cold,
        days: [_day('2026-12-01', 2), _day('2026-12-02', 3), _day('2026-12-03', -4), _day('2026-12-04', -5)],
        today: '2026-12-12',
      );
      expect({for (final d in r) d.day}, {'2026-12-01', '2026-12-03'});
    });

    test('non modifica la lista passata', () {
      final input = [_day('2026-12-01', 12), _day('2026-12-02', 10)];
      similarWeatherDays(reference: ref, days: input, today: '2026-12-12');
      expect([for (final d in input) d.day], ['2026-12-01', '2026-12-02']);
    });
  });

  group('database: vincoli e casi di confine', () {
    test('il database rifiuta valori fuori range e giorni non validi (CHECK)', () async {
      final db = await database.instance;
      Future<void> insert(String day, int feels, int rain) => db.rawInsert(
          'INSERT INTO wear_weather (worn_on, feels_like_c, min_c, max_c, rain) VALUES (?, ?, 0, 0, ?)',
          [day, feels, rain]);
      await expectLater(insert('2026-12-10', 61, 0), throwsA(anything));
      await expectLater(insert('2026-12-10', -61, 0), throwsA(anything));
      await expectLater(insert('2026-12-10', 0, 2), throwsA(anything));
      await expectLater(insert('oggi', 0, 0), throwsA(anything));
      await insert('2026-12-10', 60, 1);
      await insert('2026-12-11', -60, 0);
      expect(await rows(), hasLength(2));
    });

    test('un giorno non valido lancia e non scrive niente', () async {
      await expectLater(wardrobe.setWornOn('10/12/2026', add: {'a'}, remove: {}, weather: rainy), throwsA(anything));
      expect(await rows(), isEmpty);
      expect(await wardrobe.wornOn('2026-12-10'), isEmpty);
    });

    test('aggiungere b e togliere a nella stessa chiamata: il meteo resta (c\'è b)', () async {
      await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
      await wardrobe.setWornOn('2026-12-10', add: {'b'}, remove: {'a'}, weather: sunny);
      // Il primo meteo del giorno vince anche se il capo che lo aveva portato è stato tolto.
      expect((await rows()).single['feels_like_c'], 8);
      expect(await wardrobe.wornOn('2026-12-10'), {'b'});
    });

    test('giorno segnato senza meteo e poi con meteo (altro capo): il meteo vale per il giorno intero', () async {
      await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {});
      await wardrobe.setWornOn('2026-12-10', add: {'b'}, remove: {}, weather: rainy);
      final days = await wardrobe.wearWeatherFor('a');
      expect(days.single.weather, rainy);
    });

    test('capi diversi in giorni diversi con meteo diverso: ciascuno il suo', () async {
      await wardrobe.setWornOn('2026-12-09', add: {'a'}, remove: {}, weather: sunny);
      await wardrobe.setWornOn('2026-12-10', add: {'a', 'b'}, remove: {}, weather: rainy);
      final a = await wardrobe.wearWeatherFor('a');
      expect([for (final d in a) d.weather], [rainy, sunny]);
      expect((await wardrobe.wearWeatherFor('b')).single.weather, rainy);
    });

    test('capo eliminato per sempre: wearWeatherFor vuoto e weatherDays senza quel giorno', () async {
      await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
      final deleted = await wardrobe.removeItem('a');
      await wardrobe.purgeDeleted(deleted!);
      expect(await wardrobe.wearWeatherFor('a'), isEmpty);
      expect(await wardrobe.weatherDays(), isEmpty);
    });

    test('restoreItem dopo che il giorno è stato ripreso da un altro capo: un solo meteo, due capi', () async {
      await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
      final deleted = await wardrobe.removeItem('a');
      await wardrobe.setWornOn('2026-12-10', add: {'b'}, remove: {}, weather: sunny);
      await wardrobe.restoreItem(deleted!);
      final days = await wardrobe.weatherDays();
      expect(days, hasLength(1));
      expect(days.single.itemIds.toSet(), {'a', 'b'});
      expect(await rows(), hasLength(1));
    });

    test('setWornOn con remove di un capo non segnato non tocca il meteo', () async {
      await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
      final r = await wardrobe.setWornOn('2026-12-10', add: {}, remove: {'c'});
      expect(r.removed, 0);
      expect(await rows(), hasLength(1));
    });

    test('markWorn di un altro giorno non crea meteo; unmarkWorn di un giorno senza meteo non lo tocca', () async {
      await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {}, weather: rainy);
      await wardrobe.markWorn('b', '2026-12-09');
      expect(await rows(), hasLength(1));
      await wardrobe.unmarkWorn('b', '2026-12-09');
      expect(await rows(), hasLength(1));
    });
  });
}
