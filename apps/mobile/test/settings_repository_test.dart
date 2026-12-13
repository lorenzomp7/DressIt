// SettingsRepository su SQLite vero (sqflite_common_ffi, in memoria).
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LocalDatabase database;
  late SettingsRepository settings;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: inMemoryDatabasePath);
    settings = SettingsRepository(database);
  });

  tearDown(() => database.close());

  test('senza scelte tutto è null', () async {
    expect(await settings.get('x'), isNull);
    expect(await settings.weatherSource(), isNull);
    expect(await settings.weatherCity(), isNull);
  });

  test('set crea e poi aggiorna la stessa riga, senza UPSERT', () async {
    await settings.set('x', '1');
    await settings.set('x', '2');
    await settings.set('y', '3');
    expect(await settings.get('x'), '2');
    expect(await settings.get('y'), '3');
    final rows = await (await database.instance).query('settings');
    expect(rows, hasLength(2));
  });

  test('animazioni e vibrazione: acceso se manca o non si riconosce, poi round-trip', () async {
    expect(await settings.feedbackEnabled(), isTrue);
    await settings.set('ui.feedback', 'x');
    expect(await settings.feedbackEnabled(), isTrue);
    await settings.set('ui.feedback', '0');
    expect(await settings.feedbackEnabled(), isFalse);
    await settings.setFeedbackEnabled(true);
    expect(await settings.get('ui.feedback'), '1');
    expect(await settings.feedbackEnabled(), isTrue);
    await settings.setFeedbackEnabled(false);
    expect(await settings.get('ui.feedback'), '0');
    expect(await settings.feedbackEnabled(), isFalse);
    final rows = await (await database.instance).query('settings', where: 'key = ?', whereArgs: ['ui.feedback']);
    expect(rows, hasLength(1));
  });

  test('remove toglie la riga', () async {
    await settings.set('x', '1');
    await settings.remove('x');
    expect(await settings.get('x'), isNull);
    await settings.remove('non-c-era');
  });

  test('la fonte del meteo si salva come posizione, citta o nessuna', () async {
    for (final source in WeatherSource.values) {
      await settings.setWeatherSource(source);
      expect(await settings.weatherSource(), source);
    }
    expect(await settings.get('weather.source'), 'nessuna');
    await settings.set('weather.source', 'posizione');
    expect(await settings.weatherSource(), WeatherSource.posizione);
    await settings.set('weather.source', 'citta');
    expect(await settings.weatherSource(), WeatherSource.citta);
  });

  test('un valore della fonte che non si riconosce vale «nessuna scelta»', () async {
    await settings.set('weather.source', 'gps');
    expect(await settings.weatherSource(), isNull);
  });

  test('la città si salva come JSON con nome e coordinate', () async {
    const city = WeatherCity(name: 'Bologna', lat: 44.49, lon: 11.34);
    await settings.setWeatherCity(city);
    expect(await settings.get('weather.city'), '{"name":"Bologna","lat":44.49,"lon":11.34}');
    expect(await settings.weatherCity(), city);

    const other = WeatherCity(name: 'Napoli', lat: 40.85, lon: 14.27);
    await settings.setWeatherCity(other);
    expect(await settings.weatherCity(), other);
  });

  test('una città salvata male vale «nessuna città»', () async {
    for (final bad in [
      'non è json',
      '[]',
      '{"name":"","lat":1,"lon":1}',
      '{"name":"X","lat":"1","lon":1}',
      '{"name":"X","lat":100,"lon":1}',
      '{"name":"X","lat":1,"lon":181}',
      '{"lat":1,"lon":1}',
    ]) {
      await settings.set('weather.city', bad);
      expect(await settings.weatherCity(), isNull, reason: bad);
    }
  });

  test('le impostazioni non toccano capi e storico', () async {
    final db = await database.instance;
    await settings.setWeatherSource(WeatherSource.citta);
    expect(await db.query('items'), isEmpty);
    expect(await db.query('wear_history'), isEmpty);
  });
}
