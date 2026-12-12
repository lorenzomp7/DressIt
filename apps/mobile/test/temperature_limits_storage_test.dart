// Limiti di temperatura del capo nell'archivio locale (SQLite vero, in memoria): salvataggio, lettura,
// «Annulla» dopo l'eliminazione e impostazioni dello stylist. Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/manual_weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

import 'fixtures.dart';

Item _item(String id, {int? min, int? max}) =>
    Item.fromJson(itemJson(id, name: 'Giacca', category: 'outerwear', minTempC: min, maxTempC: max));

void main() {
  late LocalDatabase database;
  late Directory photos;
  late LocalWardrobeRepository repository;
  late SettingsRepository settings;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    photos = await Directory.systemTemp.createTemp('limiti_test_');
    repository = LocalWardrobeRepository(database, photosDirectory: () async => photos.path);
    settings = SettingsRepository(database);
  });

  tearDown(() async {
    await database.close();
    await photos.delete(recursive: true);
  });

  test('un capo senza limiti: restano null', () async {
    await repository.saveItem(_item('a'));
    final saved = await repository.getItem('a');
    expect([saved!.minTempC, saved.maxTempC], [null, null]);
  });

  test('i limiti si salvano e si rileggono (getItem e listItems), anche uno solo', () async {
    await repository.saveItem(_item('a', min: 8, max: 16));
    await repository.saveItem(_item('b', min: -5));
    await repository.saveItem(_item('c', max: 22));
    final byId = {for (final i in await repository.listItems()) i.id: i};
    expect([byId['a']!.minTempC, byId['a']!.maxTempC], [8, 16]);
    expect([byId['b']!.minTempC, byId['b']!.maxTempC], [-5, null]);
    expect([byId['c']!.minTempC, byId['c']!.maxTempC], [null, 22]);
    final one = await repository.getItem('a');
    expect([one!.minTempC, one.maxTempC], [8, 16]);
  });

  test('salvare di nuovo senza limiti li svuota; rinominare il capo li conserva', () async {
    await repository.saveItem(_item('a', min: 8, max: 16));
    final renamed = (await repository.getItem('a'))!.copyWith(name: 'Giacca nuova');
    await repository.saveItem(renamed);
    expect([(await repository.getItem('a'))!.minTempC, (await repository.getItem('a'))!.maxTempC], [8, 16]);

    await repository.saveItem(renamed.withTemperatureLimits());
    final cleared = await repository.getItem('a');
    expect([cleared!.minTempC, cleared.maxTempC], [null, null]);
  });

  test('i limiti non toccano lo storico degli utilizzi', () async {
    await repository.saveItem(_item('a', min: 8, max: 16));
    await repository.markWorn('a', '2026-12-01');
    await repository.saveItem((await repository.getItem('a'))!.withTemperatureLimits(minC: 0, maxC: 10));
    expect(await repository.wearDays('a'), ['2026-12-01']);
  });

  test('elimina e ripristina (Annulla) conserva i limiti', () async {
    await repository.saveItem(_item('a', min: 8, max: 16));
    final deleted = await repository.removeItem('a');
    expect(await repository.getItem('a'), isNull);
    expect(await repository.restoreItem(deleted!), isTrue);
    final back = await repository.getItem('a');
    expect([back!.minTempC, back.maxTempC], [8, 16]);
  });

  test('un valore non valido nel database si legge come nessun limite', () {
    final row = LocalWardrobeRepository.rowForTest(_item('a', min: 8, max: 16));
    expect(LocalWardrobeRepository.itemFromRowForTest(row).minTempC, 8);
    final bad = LocalWardrobeRepository.itemFromRowForTest({...row, 'min_temp_c': 99, 'max_temp_c': 3});
    expect([bad.minTempC, bad.maxTempC], [null, 3]);
    final inverted = LocalWardrobeRepository.itemFromRowForTest({...row, 'min_temp_c': 20, 'max_temp_c': 3});
    expect([inverted.minTempC, inverted.maxTempC], [null, null]);
    final missing = LocalWardrobeRepository.itemFromRowForTest({...row}..remove('min_temp_c')..remove('max_temp_c'));
    expect([missing.minTempC, missing.maxTempC], [null, null]);
  });

  group('impostazioni dello stylist', () {
    test('sensibilità: 0 di default, si salva da -4 a 4', () async {
      expect(await settings.sensitivity(), 0);
      for (final v in [-4, -1, 0, 3, 4]) {
        await settings.setSensitivity(v);
        expect(await settings.sensitivity(), v);
      }
      expect(await settings.get('stylist.sensitivity'), '4');
    });

    test('sensibilità: fuori da -4..4 non si salva; un valore salvato male vale 0', () async {
      await settings.setSensitivity(2);
      expect(() => settings.setSensitivity(5), throwsArgumentError);
      expect(() => settings.setSensitivity(-5), throwsArgumentError);
      expect(await settings.sensitivity(), 2);
      for (final bad in ['abc', '9', '-7', '1.5', '']) {
        await settings.set('stylist.sensitivity', bad);
        expect(await settings.sensitivity(), 0, reason: bad);
      }
    });

    test('preset: nessuno di default, roundtrip su SQLite, valore rotto = nessuno', () async {
      expect(await settings.weatherPresets(), isEmpty);
      await settings.setWeatherPresets(const [
        ManualWeather(name: 'Ufficio', minC: 18, maxC: 22),
        ManualWeather(name: 'Montagna', minC: -2, maxC: 8, rain: true),
      ]);
      final read = await settings.weatherPresets();
      expect(read.map((p) => (p.name, p.minC, p.maxC, p.rain)), [
        ('Ufficio', 18, 22, false),
        ('Montagna', -2, 8, true),
      ]);
      expect(await settings.get('stylist.weatherPresets'),
          '[{"name":"Ufficio","minC":18,"maxC":22,"rain":false},{"name":"Montagna","minC":-2,"maxC":8,"rain":true}]');
      await settings.set('stylist.weatherPresets', 'non è json');
      expect(await settings.weatherPresets(), isEmpty);
    });

    test('le impostazioni non toccano capi e storico', () async {
      await repository.saveItem(_item('a', min: 8, max: 16));
      await repository.markWorn('a', '2026-12-01');
      await settings.setSensitivity(-3);
      await settings.setWeatherPresets(const [ManualWeather(name: 'Ufficio', minC: 18, maxC: 22)]);
      final item = await repository.getItem('a');
      expect([item!.minTempC, item.maxTempC], [8, 16]);
      expect(await repository.wearDays('a'), ['2026-12-01']);
      expect(WeatherSource.values, isNotEmpty);
    });
  });
}
