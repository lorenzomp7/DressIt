// Casi limite del meteo (passo 7): risposte incomplete o rotte di Open-Meteo, arrotondamenti, fusi,
// coordinate fuori intervallo. Dati sintetici.
import 'dart:convert';

import 'package:dressit/weather/open_meteo.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un'ora piena (secondi UTC): 2026-12-10 circa, multipla di 3600.
const _base = 1796925600;

Map<String, dynamic> response({
  int now = _base + 1800,
  List<Object?>? times,
  Object? apparent,
  Object? temps,
  Object? precip,
  Object? codes,
  Object? winds,
  int offset = 0,
  Object? currentApparent = 8.0,
  Object? currentCode = 1,
}) {
  final hours = times ?? [for (var i = 0; i < 24; i++) _base + i * 3600];
  List<double> series(double v) => [for (var i = 0; i < hours.length; i++) v + i * 0.0];
  return {
    'utc_offset_seconds': offset,
    'current': {
      'time': now,
      'temperature_2m': 10.0,
      'apparent_temperature': currentApparent,
      'weather_code': currentCode,
      'wind_speed_10m': 5.0,
    },
    'daily': {
      'temperature_2m_max': [12.0],
      'temperature_2m_min': [4.0],
      'precipitation_probability_max': [20],
    },
    'hourly': {
      'time': hours,
      'temperature_2m': temps ?? series(10),
      'apparent_temperature': apparent ?? series(8),
      'precipitation_probability': precip ?? series(10),
      'weather_code': codes ?? series(1),
      'wind_speed_10m': winds ?? series(5),
    },
  };
}

void main() {
  test('risposta completa: finestra di 3 ore e escursione', () {
    final s = summarizeForecast(response())!;
    expect(s.event, isNotNull);
    expect(s.event!.label, startsWith('oggi'));
    expect(s.event!.source, 'adesso');
    expect(s.swing, isNotNull);
    expect(s.note, isNull);
  });

  test('il fuso di utc_offset_seconds sposta le ore dell\'etichetta', () {
    int startHour(int offset) {
      final label = summarizeForecast(response(offset: offset))!.event!.label;
      return int.parse(RegExp(r'(\d\d):00–').firstMatch(label)!.group(1)!);
    }

    expect((startHour(7200) - startHour(0)) % 24, 2);
    expect((startHour(-18000) - startHour(0)) % 24, 19);
  });

  group('previsione oraria inutilizzabile: resta il meteo attuale, con la nota', () {
    void expectNote(Map<String, dynamic> data, String reason) {
      final s = summarizeForecast(data);
      expect(s, isNotNull, reason: reason);
      expect(s!.event, isNull, reason: reason);
      expect(s.swing, isNull, reason: reason);
      expect(s.note, startsWith('Previsione oraria non disponibile'), reason: reason);
      expect(s.feelsLikeC, 8, reason: reason);
    }

    test('adesso è dopo l\'ultima ora della previsione', () {
      expectNote(response(now: _base + 30 * 3600), 'adesso fuori dalla previsione');
    });

    test('adesso è prima della prima ora', () {
      expectNote(response(now: _base - 7200), 'adesso prima della previsione');
    });

    test('una serie più corta delle ore', () {
      expectNote(response(apparent: [for (var i = 0; i < 5; i++) 8.0]), 'serie troppo corta');
    });

    test('un istante che non è un numero', () {
      expectNote(response(times: [_base, 'x', _base + 7200]), 'istante testuale');
      expectNote(response(times: [_base, null, _base + 7200]), 'istante nullo');
    });

    test('temperature percepite tutte nulle o non numeriche', () {
      expectNote(response(apparent: [for (var i = 0; i < 24; i++) null]), 'tutte nulle');
      expectNote(response(apparent: [for (var i = 0; i < 24; i++) 'caldo']), 'tutte testo');
    });
  });

  test('elenco delle ore vuoto o assente: meteo attuale, senza nota e senza finestra', () {
    final empty = summarizeForecast(response(times: const []))!;
    expect(empty.event, isNull);
    expect(empty.note, isNull);

    final data = response()..remove('hourly');
    final none = summarizeForecast(data)!;
    expect(none.event, isNull);
    expect(none.temperatureC, 10);
  });

  test('senza current.time il meteo attuale basta', () {
    final data = response();
    (data['current'] as Map).remove('time');
    final s = summarizeForecast(data)!;
    expect(s.event, isNull);
    expect(s.feelsLikeC, 8);
  });

  test('valori nulli nelle serie orarie si saltano senza rompere la finestra', () {
    final apparent = <Object?>[for (var i = 0; i < 24; i++) i == 0 ? null : 5.0];
    final s = summarizeForecast(response(apparent: apparent))!;
    expect(s.event, isNotNull);
    expect(s.event!.minApparentC, 5);
  });

  test('arrotondamenti come Math.round di JavaScript: le metà vanno verso l\'alto', () {
    final s = summarizeForecast(response(currentApparent: -1.5))!;
    expect(s.feelsLikeC, -1);
    expect(summarizeForecast(response(currentApparent: -0.5))!.feelsLikeC, 0);
    expect(summarizeForecast(response(currentApparent: 2.5))!.feelsLikeC, 3);
    expect(summarizeForecast(response(currentApparent: -2.5))!.feelsLikeC, -2);
  });

  test('un codice WMO sconosciuto o frazionario si descrive «variabile»', () {
    expect(summarizeForecast(response(currentCode: 56))!.description, 'variabile');
    expect(summarizeForecast(response(currentCode: 63))!.description, 'pioggia');
    expect(summarizeForecast(response(currentCode: null))!.description, 'variabile');
  });

  test('la peggiore condizione della finestra vince sul codice attuale', () {
    final codes = <Object?>[for (var i = 0; i < 24; i++) i == 1 ? 65 : 0];
    final s = summarizeForecast(response(codes: codes))!;
    expect(s.event!.weatherCode, 65);
    expect(s.swing!.weatherCode, 65);
  });

  group('WeatherClient e coordinate fuori intervallo', () {
    test('coordinate fuori range: null senza nessuna richiesta di rete', () async {
      var calls = 0;
      final client = WeatherClient(fetch: (uri, timeout) async {
        calls++;
        return const HttpReply(200, '{}');
      });
      expect(await client.forecast(999, 999), isNull);
      expect(await client.forecast(90.5, 0), isNull);
      expect(await client.forecast(0, -180.5), isNull);
      expect(calls, 0);
      expect(() => forecastUri(91, 0), throwsArgumentError);
      expect(() => forecastUri(0, 181), throwsArgumentError);
    });

    test('NaN e infinito: null senza rete, il client non lancia', () async {
      var calls = 0;
      final client = WeatherClient(fetch: (uri, timeout) async {
        calls++;
        return const HttpReply(400, '');
      });
      expect(await client.forecast(double.nan, double.infinity), isNull);
      expect(await client.forecast(double.infinity, 0), isNull);
      expect(calls, 0);
      expect(() => forecastUri(double.nan, 0), throwsArgumentError);
    });

    test('i limiti esatti (90, -90, 180, -180) sono validi', () async {
      var calls = 0;
      final client = WeatherClient(fetch: (uri, timeout) async {
        calls++;
        return const HttpReply(500, '');
      });
      expect(await client.forecast(90, 180), isNull);
      expect(await client.forecast(-90, -180), isNull);
      expect(calls, 2);
    });

    test('risposta 200 con corpo vuoto, testo o lista: null', () async {
      for (final body in ['', 'null', '"testo"', '[]', '{', '{"current":null}']) {
        final client = WeatherClient(fetch: (uri, timeout) async => HttpReply(200, body));
        expect(await client.forecast(45, 9), isNull, reason: body);
      }
    });

    test('risposta 200 con meteo valido ma ore rotte: il meteo attuale si salva', () async {
      final body = jsonEncode(response(times: [_base, 'x']));
      final client = WeatherClient(fetch: (uri, timeout) async => HttpReply(200, body));
      final s = await client.forecast(45, 9);
      expect(s, isNotNull);
      expect(s!.note, isNotNull);
    });

    test('stati 3xx, 429 e 500: null', () async {
      for (final status in [301, 404, 429, 500, 503]) {
        final client = WeatherClient(fetch: (uri, timeout) async => HttpReply(status, '{}'));
        expect(await client.forecast(45, 9), isNull, reason: '$status');
      }
    });

    test('la richiesta passa il limite di 5 secondi', () async {
      Duration? seen;
      final client = WeatherClient(fetch: (uri, timeout) async {
        seen = timeout;
        return const HttpReply(500, '');
      });
      await client.forecast(45, 9);
      expect(seen, const Duration(seconds: 5));
    });
  });
}
