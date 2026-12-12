// «Oggi ho indossato» e «Confermo» salvano anche il meteo di oggi, ma solo se lo Stylist lo ha già letto.
// Armadio e servizi in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/today_weather.dart';
import 'package:dressit/wear_day.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);
final _today = localDay(_clock);

const _rainy = WeatherSummary(
  temperatureC: 9,
  feelsLikeC: 8,
  minC: 5,
  maxC: 11,
  precipitationProbability: 70,
);

MemoryWardrobe _wardrobe() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

Future<void> _openWornToday(WidgetTester tester, MemoryWardrobe w, TodayWeather? todayWeather) async {
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => WornTodayScreen(now: () => _clock, todayWeather: todayWeather))),
            child: const Text('Apri'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Apri'));
  await tester.pumpAndSettle();
}

Future<void> _selectAndSave(WidgetTester tester) async {
  await tester.tap(find.text('Maglione blu'));
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Salva'));
  await tester.pumpAndSettle();
}

void main() {
  group('Oggi ho indossato', () {
    testWidgets('con il meteo di oggi già letto lo salva con i capi', (tester) async {
      final w = _wardrobe();
      final today = TodayWeather()..publish(_rainy, _clock);
      await _openWornToday(tester, w, today);
      await _selectAndSave(tester);

      expect(w.setWornOnWeather.single, const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true));
      expect(w.dayWeather[_today], const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true));
      expect(w.wear['1'], {_today});
    });

    testWidgets('con il meteo letto ieri non salva il meteo, ma i capi sì', (tester) async {
      final w = _wardrobe();
      final today = TodayWeather()..publish(_rainy, DateTime(2026, 12, 10, 18));
      await _openWornToday(tester, w, today);
      await _selectAndSave(tester);

      expect(w.setWornOnWeather.single, isNull);
      expect(w.dayWeather, isEmpty);
      expect(w.wear['1'], {_today});
      expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
    });

    testWidgets('senza meteo letto (Senza meteo, posizione non letta) il salvataggio riesce', (tester) async {
      final w = _wardrobe();
      await _openWornToday(tester, w, TodayWeather());
      await _selectAndSave(tester);
      expect(w.setWornOnWeather.single, isNull);
      expect(w.wear['1'], {_today});

      final w2 = _wardrobe();
      await tester.pumpWidget(const SizedBox());
      await _openWornToday(tester, w2, null);
      await _selectAndSave(tester);
      expect(w2.setWornOnWeather.single, isNull);
      expect(w2.wear['1'], {_today});
    });

    testWidgets('un meteo con valori fuori scala non si salva ma i capi sì', (tester) async {
      final w = _wardrobe();
      final today = TodayWeather()
        ..publish(
            const WeatherSummary(feelsLikeC: 99, minC: 5, maxC: 11, precipitationProbability: 0), _clock);
      await _openWornToday(tester, w, today);
      await _selectAndSave(tester);
      expect(w.setWornOnWeather.single, isNull);
      expect(w.wear['1'], {_today});
    });
  });

  group('Confermo', () {
    Future<(MemoryWardrobe, MemoryPlans)> pump(WidgetTester tester, TodayWeather todayWeather) async {
      final wardrobe = _wardrobe();
      final looks = MemoryLooks(wardrobe);
      final plans = MemoryPlans(looks, now: () => _clock);
      await plans.planLook(_today, (await looks.createLook(title: 'Look', itemIds: ['1', '2'])).id);
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(WardrobeScope.scope(
        wardrobe,
        child: ServicesScope(
          services: fakeServices(looks: looks, plans: plans, todayWeather: todayWeather),
          child: MaterialApp(home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => _clock))),
        ),
      ));
      await tester.pumpAndSettle();
      return (wardrobe, plans);
    }

    testWidgets('con il meteo di oggi lo salva insieme ai capi del look', (tester) async {
      final (w, _) = await pump(tester, TodayWeather()..publish(_rainy, _clock));
      await tester.tap(find.text('Confermo'));
      await tester.pumpAndSettle();

      expect(w.setWornOnWeather.single, const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true));
      expect(w.dayWeather[_today]?.rain, isTrue);
      expect(find.text('Look di oggi confermato'), findsOneWidget);
    });

    testWidgets('senza meteo conferma lo stesso e non salva il meteo', (tester) async {
      final (w, plans) = await pump(tester, TodayWeather());
      await tester.tap(find.text('Confermo'));
      await tester.pumpAndSettle();

      expect(w.setWornOnWeather.single, isNull);
      expect(w.dayWeather, isEmpty);
      expect(w.wear['1'], {_today});
      expect(plans.stored[_today]!.confirmed, isTrue);
    });
  });
}
