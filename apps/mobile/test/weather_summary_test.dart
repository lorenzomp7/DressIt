import 'dart:convert';
import 'dart:io';

import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/weather/open_meteo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('summarizeForecast corrisponde all\'oracolo (derivato a mano dal TypeScript, vedi README_oracolo)', () {
    final fixture = jsonDecode(File('test/fixtures/weather_oracle.json').readAsStringSync()) as Map<String, dynamic>;
    expect(fixture['version'], 1);
    final cases = fixture['cases'] as List<dynamic>;
    expect(cases.length, greaterThanOrEqualTo(10));

    for (final rawCase in cases) {
      final testCase = rawCase as Map<String, dynamic>;
      final reason = 'Scenario: ${testCase['name']}';
      final data = Map<String, dynamic>.from((testCase['input'] as Map)['data'] as Map);
      final expected = testCase['expected'] as Map<String, dynamic>;
      final summary = summarizeForecast(data);

      final want = expected['summary'] as Map<String, dynamic>?;
      if (want == null) {
        expect(summary, isNull, reason: reason);
        expect(expected['rules'], isNull, reason: reason);
        continue;
      }
      expect(summary, isNotNull, reason: reason);
      expect(summary!.description, want['description'], reason: reason);
      expect(summary.temperatureC, want['temperatureC'], reason: reason);
      expect(summary.feelsLikeC, want['feelsLikeC'], reason: reason);
      expect(summary.minC, want['minC'], reason: reason);
      expect(summary.maxC, want['maxC'], reason: reason);
      expect(summary.precipitationProbability, want['precipitationProbability'], reason: reason);
      expect(summary.windKmh, want['windKmh'], reason: reason);
      expect(summary.weatherCode, want['weatherCode'] ?? 0, reason: reason);
      expect(summary.note, want['note'], reason: reason);

      final event = want['event'] as Map<String, dynamic>?;
      if (event == null) {
        expect(summary.event, isNull, reason: reason);
      } else {
        expect(summary.event, isNotNull, reason: reason);
        expect(summary.event!.source, event['source'], reason: reason);
        expect(summary.event!.label, event['label'], reason: reason);
        expect(summary.event!.minApparentC, event['minApparentC'], reason: reason);
        expect(summary.event!.maxApparentC, event['maxApparentC'], reason: reason);
        expect(summary.event!.precipitationProbability, event['precipitationProbability'], reason: reason);
        expect(summary.event!.weatherCode, event['weatherCode'], reason: reason);
      }
      final swing = want['swing'] as Map<String, dynamic>?;
      if (swing == null) {
        expect(summary.swing, isNull, reason: reason);
      } else {
        expect(summary.swing, isNotNull, reason: reason);
        expect(summary.swing!.minApparentC, swing['minApparentC'], reason: reason);
        expect(summary.swing!.maxApparentC, swing['maxApparentC'], reason: reason);
        expect(summary.swing!.precipitationProbability, swing['precipitationProbability'], reason: reason);
        expect(summary.swing!.weatherCode, swing['weatherCode'], reason: reason);
      }

      // Le regole sul riepilogo ottenuto sono quelle dell'oracolo: meteo e regole insieme.
      expect(layeringRules(summary).toJson(), expected['rules'], reason: reason);
    }
  });

  test('un campo meteo del tipo sbagliato si ignora, non fa perdere il meteo', () {
    final summary = summarizeForecast({
      'current': {
        'time': 1796927400,
        'temperature_2m': 10.0,
        'apparent_temperature': 9.0,
        'weather_code': 'sereno',
        'wind_speed_10m': null,
      },
      'daily': 'no',
      'hourly': [1, 2],
      'utc_offset_seconds': 'x',
    });
    expect(summary, isNotNull);
    expect(summary!.temperatureC, 10);
    expect(summary.description, 'variabile');
    expect(summary.weatherCode, 0);
    expect(summary.windKmh, 0);
    expect(summary.minC, 10);
    expect(summary.event, isNull);
  });

  test('current senza temperatura o senza temperatura percepita: nessun meteo', () {
    expect(summarizeForecast({}), isNull);
    expect(summarizeForecast({'current': 'x'}), isNull);
    expect(summarizeForecast({'current': {'temperature_2m': 5, 'apparent_temperature': double.nan}}), isNull);
    expect(summarizeForecast({'current': {'apparent_temperature': 5}}), isNull);
  });

  group('forecastUri', () {
    test('stessi parametri della richiesta dell\'API, coordinate a 2 decimali', () {
      final uri = forecastUri(45.464211, 9.189982);
      expect(uri.scheme, 'https');
      expect(uri.host, 'api.open-meteo.com');
      expect(uri.path, '/v1/forecast');
      expect(uri.queryParameters, {
        'latitude': '45.46',
        'longitude': '9.19',
        'current': 'temperature_2m,apparent_temperature,weather_code,wind_speed_10m',
        'daily': 'temperature_2m_max,temperature_2m_min,precipitation_probability_max',
        'hourly': 'temperature_2m,apparent_temperature,precipitation_probability,weather_code,wind_speed_10m',
        'timezone': 'auto',
        'timeformat': 'unixtime',
        'forecast_days': '3',
      });
    });

    test('arrotonda e non scrive mai -0.00', () {
      expect(forecastUri(41.905, -0.004).queryParameters['longitude'], '0.00');
      expect(forecastUri(-33.8688, 151.2093).queryParameters['latitude'], '-33.87');
      expect(forecastUri(-33.8688, 151.2093).queryParameters['longitude'], '151.21');
      expect(forecastUri(0, 0).queryParameters['latitude'], '0.00');
    });

    test('con più decimali non esce niente di più preciso di 2 cifre', () {
      final query = forecastUri(41.123456789, 12.987654321).query;
      expect(query, contains('latitude=41.12'));
      expect(query, contains('longitude=12.99'));
      expect(query, isNot(contains('41.123')));
      expect(query, isNot(contains('12.987')));
    });
  });

  test('WeatherSummary.fromJson legge i campi di sempre e quelli facoltativi nuovi', () {
    final old = WeatherSummary.fromJson({
      'feelsLikeC': 6,
      'minC': 3,
      'maxC': 9,
      'precipitationProbability': 10,
    });
    expect(old.feelsLikeC, 6);
    expect(old.weatherCode, 0);
    expect(old.temperatureC, isNull);
    expect(old.description, isNull);
    expect(old.windKmh, isNull);
    expect(old.note, isNull);

    final full = WeatherSummary.fromJson({
      'feelsLikeC': 6,
      'minC': 3,
      'maxC': 9,
      'precipitationProbability': 10,
      'temperatureC': 7,
      'description': 'sereno',
      'windKmh': 12,
      'note': 'una nota',
    });
    expect(full.temperatureC, 7);
    expect(full.description, 'sereno');
    expect(full.windKmh, 12);
    expect(full.note, 'una nota');
  });
}
