import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dressit/weather/open_meteo.dart';
import 'package:flutter_test/flutter_test.dart';

/// Una risposta minima ma valida: solo il meteo di adesso.
final okBody = jsonEncode({
  'current': {'time': 1796927400, 'temperature_2m': 12.2, 'apparent_temperature': 10.8, 'weather_code': 3},
});

void main() {
  group('WeatherClient', () {
    test('risposta 200: il riepilogo; la richiesta ha le coordinate a 2 decimali', () async {
      final asked = <Uri>[];
      final client = WeatherClient(fetch: (uri, timeout) async {
        asked.add(uri);
        return HttpReply(200, okBody);
      });
      final summary = await client.forecast(45.464211, 9.189982);
      expect(summary, isNotNull);
      expect(summary!.temperatureC, 12);
      expect(summary.feelsLikeC, 11);
      expect(asked.single, forecastUri(45.464211, 9.189982));
      expect(asked.single.queryParameters['latitude'], '45.46');
    });

    test('errore HTTP: null', () async {
      for (final status in [400, 404, 429, 500, 503, 204]) {
        final client = WeatherClient(fetch: (uri, timeout) async => HttpReply(status, okBody));
        expect(await client.forecast(1, 1), isNull, reason: '$status');
      }
    });

    test('errore di rete: null, senza lanciare', () async {
      final client = WeatherClient(fetch: (uri, timeout) async => throw const SocketException('nessuna rete'));
      expect(await client.forecast(1, 1), isNull);
    });

    test('tempo scaduto: null', () async {
      final never = Completer<HttpReply>();
      final client = WeatherClient(fetch: (uri, timeout) => never.future, timeout: const Duration(milliseconds: 20));
      expect(await client.forecast(1, 1), isNull);
    });

    test('il limite predefinito è 5 secondi', () {
      expect(WeatherClient().timeout, const Duration(seconds: 5));
    });

    test('JSON non valido o con la forma sbagliata: null', () async {
      for (final body in ['', 'non è json', '{', '[]', '"testo"', '42', 'null', '{}', '{"current":{}}']) {
        final client = WeatherClient(fetch: (uri, timeout) async => HttpReply(200, body));
        expect(await client.forecast(1, 1), isNull, reason: body);
      }
    });
  });

  group('defaultHttpGet (su un server locale, senza Internet)', () {
    late HttpServer server;
    var delay = Duration.zero;
    var status = 200;

    setUp(() async {
      delay = Duration.zero;
      status = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        try {
          request.response.statusCode = status;
          request.response.write(okBody);
          await request.response.close();
        } catch (_) {
          // Il client ha già chiuso: nessun problema.
        }
      });
    });

    tearDown(() => server.close(force: true));

    Uri local(String path) => Uri.http('127.0.0.1:${server.port}', path);

    test('200: stato e corpo', () async {
      final reply = await defaultHttpGet(local('/v1/forecast'), const Duration(seconds: 2));
      expect(reply.status, 200);
      expect(reply.body, okBody);
    });

    test('un errore HTTP si legge come stato, non come eccezione', () async {
      status = 503;
      final reply = await defaultHttpGet(local('/x'), const Duration(seconds: 2));
      expect(reply.status, 503);
    });

    test('server lento: scade il tempo e lancia', () async {
      delay = const Duration(seconds: 2);
      await expectLater(defaultHttpGet(local('/x'), const Duration(milliseconds: 100)), throwsA(isA<TimeoutException>()));
    });

    test('con il server lento WeatherClient dà null entro il suo limite', () async {
      delay = const Duration(seconds: 2);
      final client = WeatherClient(
        fetch: (uri, timeout) => defaultHttpGet(local('/x'), timeout),
        timeout: const Duration(milliseconds: 100),
      );
      final stopwatch = Stopwatch()..start();
      expect(await client.forecast(1, 1), isNull);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('porta chiusa: lancia', () async {
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close(force: true);
      await expectLater(
          defaultHttpGet(Uri.http('127.0.0.1:$port', '/x'), const Duration(seconds: 2)), throwsA(isA<SocketException>()));
    });
  });
}
