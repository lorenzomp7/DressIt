// Stylist: «Cosa hai messo con questo tempo», i giorni passati più simili con i capi. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/wear_weather.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'stylist_screen_test.dart' show garment, pumpStylist, withoutWeather;

const _title = 'Cosa hai messo con questo tempo';

/// Il meteo freddo dei test ha 6 °C percepiti e niente pioggia.
WearWeather _dry(int feels) => WearWeather(feelsLikeC: feels, minC: feels - 3, maxC: feels + 3, rain: false);

MemoryWardrobe _wardrobe() => MemoryWardrobe([
      garment('a', 'top', 'Maglia A', lastWornAt: '2026-12-01'),
      garment('b', 'bottom', 'Jeans B', lastWornAt: '2026-12-01'),
      garment('c', 'shoes', 'Scarpe C', lastWornAt: '2026-12-01'),
    ]);

AppServices _withWeather() => fakeServices(
      settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
      location: FakeLocation(const LocationResult.ok(45.4642, 9.19)),
      weather: FakeWeather(coldWeather),
    );

/// Come pumpStylist, ma con una finestra alta: la sezione sta in fondo e la lista costruisce solo ciò che si vede.
Future<void> _pump(WidgetTester tester, MemoryWardrobe w, AppServices services) async {
  await pumpStylist(tester, w, services);
  tester.view.physicalSize = const Size(1200, 12000);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('mostra i giorni più simili in ordine di distanza, con i capi, e scarta gli altri', (tester) async {
    final w = _wardrobe()
      ..wear['a'] = {'2025-01-10', '2025-01-08', '2025-01-07'}
      ..wear['b'] = {'2025-01-10'}
      ..wear['c'] = {'2025-01-09', '2025-01-06'}
      ..dayWeather['2025-01-10'] = _dry(6) // distanza 0
      ..dayWeather['2025-01-09'] = _dry(8) // distanza 2, più recente dell'8 gennaio
      ..dayWeather['2025-01-08'] = _dry(4) // distanza 2
      ..dayWeather['2025-01-07'] =
          const WearWeather(feelsLikeC: 6, minC: 3, maxC: 9, rain: true) // altra pioggia
      ..dayWeather['2025-01-06'] = _dry(10); // distanza 4
    await _pump(tester, w, _withWeather());

    expect(find.text(_title), findsOneWidget);
    final lines = [
      wornWeatherLine('2025-01-10', _dry(6)),
      wornWeatherLine('2025-01-09', _dry(8)),
      wornWeatherLine('2025-01-08', _dry(4)),
    ];
    final tops = [for (final line in lines) tester.getTopLeft(find.text(line)).dy];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('Maglia A, Jeans B'), findsOneWidget);
    // «Scarpe C» sta anche nella proposta: qui conta solo quello dentro la sezione.
    expect(find.descendant(of: find.byKey(const ValueKey('stessi-giorni')), matching: find.text('Scarpe C')),
        findsOneWidget);
    expect(find.text(wornWeatherLine('2025-01-07', const WearWeather(feelsLikeC: 6, minC: 3, maxC: 9, rain: true))),
        findsNothing);
    expect(find.text(wornWeatherLine('2025-01-06', _dry(10))), findsNothing);
  });

  testWidgets('un giorno di oggi o futuro non compare', (tester) async {
    final w = _wardrobe()
      ..wear['a'] = {'2999-01-01'}
      ..dayWeather['2999-01-01'] = _dry(6);
    await _pump(tester, w, _withWeather());
    expect(find.text(_title), findsNothing);
  });

  testWidgets('senza meteo (Senza meteo) la sezione non c\'è', (tester) async {
    final w = _wardrobe()
      ..wear['a'] = {'2025-01-10'}
      ..dayWeather['2025-01-10'] = _dry(6);
    await _pump(tester, w, fakeServices(settings: MemorySettings(withoutWeather)));
    expect(find.text(_title), findsNothing);
    expect(find.text('Maglia A'), findsOneWidget);
  });

  testWidgets('senza giorni salvati o senza giorni simili la sezione non c\'è', (tester) async {
    await _pump(tester, _wardrobe(), _withWeather());
    expect(find.text(_title), findsNothing);

    final far = _wardrobe()
      ..wear['a'] = {'2025-01-10'}
      ..dayWeather['2025-01-10'] = _dry(15);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, far, _withWeather());
    expect(find.text(_title), findsNothing);
  });

  testWidgets('lettura dei giorni non riuscita: la proposta c\'è, la sezione no', (tester) async {
    final w = _wardrobe()
      ..wear['a'] = {'2025-01-10'}
      ..dayWeather['2025-01-10'] = _dry(6)
      ..failWeatherRead = true;
    await _pump(tester, w, _withWeather());
    expect(tester.takeException(), isNull);
    expect(find.text(_title), findsNothing);
    expect(find.text('Ti propongo questi capi, tra quelli che metti da più tempo.'), findsOneWidget);
  });

  testWidgets('i capi che non esistono più non si mostrano e un giorno senza capi noti si scarta', (tester) async {
    final w = _wardrobe()
      ..wear['a'] = {'2025-01-10'}
      ..wear['sparito'] = {'2025-01-10', '2025-01-09'}
      ..dayWeather['2025-01-10'] = _dry(6)
      ..dayWeather['2025-01-09'] = _dry(6);
    await _pump(tester, w, _withWeather());
    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('sparito'), findsNothing);
    expect(find.text(wornWeatherLine('2025-01-09', _dry(6))), findsNothing);
    expect(find.text(wornWeatherLine('2025-01-10', _dry(6))), findsOneWidget);
  });
}
