// Segnare un giorno passato nel database vero (SQLite in memoria): ultimo giorno e conteggio dei capi, meteo,
// capi eliminati e versione dello schema. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository wardrobe;

  const rainy = WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true);
  const sunny = WearWeather(feelsLikeC: 20, minC: 14, maxC: 24, rain: false);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('giorno_passato_');
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    for (final id in ['a', 'b']) {
      await wardrobe.saveItem(Item.fromJson(itemJson(id)));
    }
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  Future<List<Map<String, Object?>>> weatherRows() async =>
      (await database.instance).query('wear_weather', orderBy: 'worn_on');

  test('un giorno passato con uno più recente già segnato: l\'ultimo giorno resta il più recente, il conteggio sale',
      () async {
    await wardrobe.setWornOn('2026-12-10', add: {'a'}, remove: {});
    final before = (await wardrobe.getItem('a'))!;
    expect(before.lastWornAt, '2026-12-10');
    expect(before.wearCount, 1);

    final result = await wardrobe.setWornOn('2026-12-03', add: {'a'}, remove: {});
    expect(result, (added: 1, removed: 0));
    final after = (await wardrobe.getItem('a'))!;
    expect(after.lastWornAt, '2026-12-10');
    expect(after.wearCount, 2);
    expect(await wardrobe.wearDays('a'), ['2026-12-10', '2026-12-03']);
  });

  test('un giorno passato su un capo mai indossato: l\'ultimo giorno è quello', () async {
    final before = (await wardrobe.getItem('a'))!;
    expect(before.lastWornAt, isNull);
    expect(before.wearCount, 0);

    await wardrobe.setWornOn('2026-12-03', add: {'a'}, remove: {});
    final after = (await wardrobe.getItem('a'))!;
    expect(after.lastWornAt, '2026-12-03');
    expect(after.wearCount, 1);
  });

  test('un giorno passato con il meteo già salvato: la riga non cambia', () async {
    await wardrobe.setWornOn('2026-12-03', add: {'a'}, remove: {}, weather: rainy);
    await wardrobe.setWornOn('2026-12-03', add: {'b'}, remove: {}, weather: sunny);
    expect(await weatherRows(), [
      {'worn_on': '2026-12-03', 'feels_like_c': 8, 'min_c': 5, 'max_c': 11, 'rain': 1},
    ]);
    expect(await wardrobe.wornOn('2026-12-03'), {'a', 'b'});
  });

  test('senza meteo (giorno passato) nessuna riga in wear_weather', () async {
    await wardrobe.setWornOn('2026-12-03', add: {'a'}, remove: {}, weather: null);
    expect(await weatherRows(), isEmpty);
    expect(await wardrobe.wornOn('2026-12-03'), {'a'});
  });

  test('un capo eliminato nel frattempo: nessun aggiunto e nessuna riga orfana', () async {
    await wardrobe.deleteItem('b');
    final result = await wardrobe.setWornOn('2026-12-03', add: {'b'}, remove: {}, weather: rainy);
    expect(result, (added: 0, removed: 0));
    final db = await database.instance;
    expect(await db.query('wear_history', where: 'item_id = ?', whereArgs: ['b']), isEmpty);
    expect(await weatherRows(), isEmpty);
  });

  test('lo schema resta alla versione 13', () async {
    final db = await database.instance;
    final rows = await db.rawQuery('PRAGMA user_version');
    expect(rows.single.values.single, 13);
    expect(LocalDatabase.version, 13);
  });
}
