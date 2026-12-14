// Il meteo di più giorni per la valigia: una sola richiesta da 16 giorni. Risposta sintetica, fuso +1 ora.
import 'dart:convert';

import 'package:dressit/weather/open_meteo.dart';
import 'package:flutter_test/flutter_test.dart';

import 'weather_day_test.dart' show sevenDays;

void main() {
  final today = DateTime(2026, 12, 11, 9, 30);

  test('una sola richiesta con forecast_days=16 per tutti i giorni, e ognuno ha il suo meteo', () async {
    final uris = <Uri>[];
    final client = WeatherClient(
      now: () => today,
      fetch: (uri, _) async {
        uris.add(uri);
        return HttpReply(200, jsonEncode(sevenDays(days: 16)));
      },
    );
    final days = ['2026-12-11', '2026-12-12', '2026-12-13', '2026-12-20', '2026-12-26'];
    final result = await client.forecastForDays(43.77, 11.26, days);
    expect(uris, hasLength(1));
    expect(uris.single.queryParameters['forecast_days'], '16');
    expect(uris.single.queryParameters['latitude'], '43.77');
    expect(uris.single.queryParameters['longitude'], '11.26');
    expect(result.keys, days);
    // Giorno d: minima 1+d, massima 10+d (d = giorni dall'11).
    expect([result['2026-12-13']!.minC, result['2026-12-13']!.maxC], [3, 12]);
    expect([result['2026-12-26']!.minC, result['2026-12-26']!.maxC], [16, 25]);
    expect(result.values.every((w) => w != null), isTrue);
  });

  test('i giorni fuori dalla risposta valgono null, gli altri no', () async {
    final client = WeatherClient(
      now: () => today,
      fetch: (_, _) async => HttpReply(200, jsonEncode(sevenDays(days: 16))),
    );
    final result = await client.forecastForDays(43.77, 11.26, ['2026-12-26', '2026-12-27', '2026-12-10']);
    expect(result['2026-12-26'], isNotNull);
    expect(result['2026-12-27'], isNull);
    expect(result['2026-12-10'], isNull);
  });

  test('con una risposta di soli 3 giorni i giorni dopo valgono null', () async {
    final client = WeatherClient(
      now: () => today,
      fetch: (_, _) async => HttpReply(200, jsonEncode(sevenDays(days: 3))),
    );
    final result = await client.forecastForDays(43.77, 11.26, ['2026-12-12', '2026-12-14']);
    expect(result['2026-12-12'], isNotNull);
    expect(result['2026-12-14'], isNull);
  });

  test('errore di rete: tutti i giorni null e nessuna eccezione', () async {
    var calls = 0;
    final client = WeatherClient(
      now: () => today,
      fetch: (_, _) async {
        calls++;
        throw const FormatException('rete assente');
      },
    );
    final result = await client.forecastForDays(43.77, 11.26, ['2026-12-12', '2026-12-13']);
    expect(calls, 1);
    expect(result, {'2026-12-12': null, '2026-12-13': null});
  });

  test('stato HTTP diverso da 200, corpo non valido o coordinate sbagliate: tutti null', () async {
    final bad500 = WeatherClient(now: () => today, fetch: (_, _) async => const HttpReply(500, 'errore'));
    expect(await bad500.forecastForDays(43.77, 11.26, ['2026-12-12']), {'2026-12-12': null});
    final notJson = WeatherClient(now: () => today, fetch: (_, _) async => const HttpReply(200, 'non json'));
    expect(await notJson.forecastForDays(43.77, 11.26, ['2026-12-12']), {'2026-12-12': null});
    final notMap = WeatherClient(now: () => today, fetch: (_, _) async => const HttpReply(200, '[1,2]'));
    expect(await notMap.forecastForDays(43.77, 11.26, ['2026-12-12']), {'2026-12-12': null});
    final badCoords = WeatherClient(now: () => today, fetch: (_, _) async => HttpReply(200, jsonEncode(sevenDays())));
    expect(await badCoords.forecastForDays(95, 11.26, ['2026-12-12']), {'2026-12-12': null});
  });

  test('senza giorni non parte nessuna richiesta', () async {
    var calls = 0;
    final client = WeatherClient(
      now: () => today,
      fetch: (_, _) async {
        calls++;
        return HttpReply(200, jsonEncode(sevenDays()));
      },
    );
    expect(await client.forecastForDays(43.77, 11.26, const []), isEmpty);
    expect(calls, 0);
  });
}
