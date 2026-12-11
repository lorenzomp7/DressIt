// Il meteo di un giorno futuro (pianificazione della settimana): risposta sintetica di 7 giorni, fuso +1 ora.
import 'dart:convert';

import 'package:dressit/stylist/weather.dart';
import 'package:dressit/weather/open_meteo.dart';
import 'package:flutter_test/flutter_test.dart';

/// Secondi UTC dell'ora locale [hour] del giorno 2026-12-[day], con il fuso fisso +1 ora della risposta.
int at(int day, int hour) => DateTime.utc(2026, 12, day, hour).millisecondsSinceEpoch ~/ 1000 - 3600;

/// Sette giorni dall'11 dicembre 2026 (adesso: 09:30 locali dell'11). Ora i-esima: percepita 10 + (ora del
/// giorno), pioggia 60% alle 09:00, codice 61 (pioggia leggera) alle 10:00. Giorno d: minima 1+d, massima 10+d,
/// pioggia 5d.
Map<String, dynamic> sevenDays({int days = 7, bool brokenHourly = false}) {
  final hours = days * 24;
  return {
    'utc_offset_seconds': 3600,
    'current': {
      'time': at(11, 9) + 1800,
      'temperature_2m': 8.0,
      'apparent_temperature': 7.0,
      'weather_code': 0,
      'wind_speed_10m': 5.0,
    },
    'daily': {
      'time': [for (var d = 0; d < days; d++) at(11 + d, 0)],
      'temperature_2m_min': [for (var d = 0; d < days; d++) 1 + d],
      'temperature_2m_max': [for (var d = 0; d < days; d++) 10 + d],
      'precipitation_probability_max': [for (var d = 0; d < days; d++) 5 * d],
    },
    'hourly': {
      'time': [for (var i = 0; i < hours; i++) at(11, 0) + i * 3600],
      'temperature_2m': [for (var i = 0; i < hours; i++) 9 + i % 24],
      'apparent_temperature': [for (var i = 0; i < (brokenHourly ? hours - 5 : hours); i++) 10 + i % 24],
      'precipitation_probability': [for (var i = 0; i < hours; i++) i % 24 == 9 ? 60 : 0],
      'weather_code': [for (var i = 0; i < hours; i++) i % 24 == 10 ? 61 : 0],
      'wind_speed_10m': [for (var i = 0; i < hours; i++) 4.0],
    },
  };
}

void main() {
  group('summarizeForecastForDay', () {
    test('dopodomani: sorgente selettore, finestra 08:00–11:00 e meteo di quel giorno', () {
      final summary = summarizeForecastForDay(sevenDays(), '2026-12-13')!;
      final event = summary.event!;
      expect(event.source, 'selettore');
      expect(event.label, 'dopodomani 08:00–11:00');
      expect(event.minApparentC, 18);
      expect(event.maxApparentC, 20);
      expect(event.precipitationProbability, 60);
      expect(event.weatherCode, 61);
      // Da uscita a rientro: dalle 08:00 alle 20:00.
      expect(summary.swing!.minApparentC, 18);
      expect(summary.swing!.maxApparentC, 30);
      expect(summary.swing!.precipitationProbability, 60);
      // Minima, massima e pioggia dall'elemento daily del 13 (indice 2).
      expect([summary.minC, summary.maxC, summary.precipitationProbability], [3, 12, 10]);
      expect(summary.description, 'pioggia leggera');
      expect(summary.temperatureC, isNull);
      expect(summary.note, isNull);
    });

    test('domani e il sesto giorno', () {
      expect(summarizeForecastForDay(sevenDays(), '2026-12-12')!.event!.label, 'domani 08:00–11:00');
      final last = summarizeForecastForDay(sevenDays(), '2026-12-17')!;
      expect(last.event!.label, '17 dicembre 08:00–11:00');
      expect(last.minC, 7);
    });

    test('un giorno fuori dalla risposta, passato o malformato: null, mai il meteo di adesso', () {
      expect(summarizeForecastForDay(sevenDays(), '2026-12-18'), isNull);
      expect(summarizeForecastForDay(sevenDays(), '2026-12-10'), isNull);
      expect(summarizeForecastForDay(sevenDays(days: 3), '2026-12-15'), isNull);
      expect(summarizeForecastForDay(sevenDays(), 'domani'), isNull);
    });

    test('risposta rotta: null', () {
      expect(summarizeForecastForDay(sevenDays(brokenHourly: true), '2026-12-13'), isNull);
      expect(summarizeForecastForDay({...sevenDays(), 'current': <String, dynamic>{}}, '2026-12-13'), isNull);
      expect(summarizeForecastForDay({...sevenDays(), 'daily': 'no'}, '2026-12-13'), isNull);
      expect(summarizeForecastForDay({...sevenDays(), 'hourly': <String, dynamic>{}}, '2026-12-13'), isNull);
      expect(summarizeForecastForDay(<String, dynamic>{}, '2026-12-13'), isNull);
    });
  });

  group('forecastUri', () {
    test('senza days resta di 3 giorni; con days: 7 chiede 7 giorni', () {
      expect(forecastUri(45.46, 9.19).queryParameters['forecast_days'], '3');
      expect(forecastUri(45.46, 9.19, days: 7).queryParameters['forecast_days'], '7');
      expect(forecastUri(45.46, 9.19, days: 7).queryParameters['latitude'], '45.46');
    });

    test('giorni fuori da 1–16: ArgumentError', () {
      expect(() => forecastUri(45, 9, days: 0), throwsArgumentError);
      expect(() => forecastUri(45, 9, days: 17), throwsArgumentError);
    });
  });

  group('WeatherClient.forecastForDay', () {
    final today = DateTime(2026, 12, 11, 9, 30);

    test('per oggi usa la richiesta di sempre (3 giorni)', () async {
      final uris = <Uri>[];
      final client = WeatherClient(
        now: () => today,
        fetch: (uri, _) async {
          uris.add(uri);
          return HttpReply(200, jsonEncode(sevenDays()));
        },
      );
      final summary = await client.forecastForDay(45.46, 9.19, '2026-12-11');
      expect(summary, isNotNull);
      expect(uris.single.queryParameters['forecast_days'], '3');
      expect(summary!.temperatureC, 8);
    });

    test('per un altro giorno chiede 7 giorni e legge quel giorno', () async {
      final uris = <Uri>[];
      final client = WeatherClient(
        now: () => today,
        fetch: (uri, _) async {
          uris.add(uri);
          return HttpReply(200, jsonEncode(sevenDays()));
        },
      );
      final summary = await client.forecastForDay(45.46, 9.19, '2026-12-13');
      expect(uris.single.queryParameters['forecast_days'], '7');
      expect(summary!.event!.label, 'dopodomani 08:00–11:00');
    });

    test('errore di rete, stato diverso da 200, corpo non valido, giorno assente: null', () async {
      Future<WeatherSummary?> ask(HttpFetch fetch) =>
          WeatherClient(now: () => today, fetch: fetch).forecastForDay(45.46, 9.19, '2026-12-13');
      expect(await ask((_, __) async => throw const SocketLikeError()), isNull);
      expect(await ask((_, __) async => const HttpReply(500, '{}')), isNull);
      expect(await ask((_, __) async => const HttpReply(200, 'non json')), isNull);
      expect(await ask((_, __) async => HttpReply(200, jsonEncode(sevenDays(days: 2)))), isNull);
    });

    test('coordinate non valide: null senza rete', () async {
      var calls = 0;
      final client = WeatherClient(
        now: () => today,
        fetch: (_, __) async {
          calls++;
          return HttpReply(200, jsonEncode(sevenDays()));
        },
      );
      expect(await client.forecastForDay(999, 0, '2026-12-13'), isNull);
      expect(calls, 0);
    });
  });
}

class SocketLikeError implements Exception {
  const SocketLikeError();
}
